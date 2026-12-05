package app.mmogo.autoread

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 0.2.3 H1 ("one shared line"): the Android side of the gate. One [LineGate] per process (a Kotlin object: one per
 * process, in memory, gone when the process dies). Design and evidence: SPIKE-SHARED-LINE-2026-12-01.md.
 *
 * What it does, in plain words. A queued entry (an Auto-record arrival, a Yes tap, a category pick) is stored as a mark
 * in the preferences; today the APP records it when it next imports (open, resume, or the push while it is in front).
 * With [LineConfig.ENABLED] the moment the mark is stored ([queuedSignal], called right after the "Queued" alert is
 * posted) the gate decides:
 *  - HAND_OFF  the app process is alive with its database open and its engine reachable: Kotlin asks the app to run its
 *              OWN queued import now (channel [APP_CHANNEL] `importQueued`, [LineConfig.HANDOFF_TIMEOUT_MS]). The app
 *              records through its own write line (RealWaitingRepository._locked); Kotlin never opens the database.
 *  - WRITE_ALONE no app engine exists in this process: [LineWriter] runs the SAME import in a headless engine, holding
 *              the lock for as long as it has the database open; an app open that starts meanwhile waits for it.
 *  - QUEUE     anything else (or any doubt): nothing happens, the mark stays, the app imports it later as before.
 * The entry's mark IS the queue: no second queue file exists, and every "no" is simply "do nothing".
 *
 * App side (channel [APP_CHANNEL], registered on the app's own engine by FeatureHooks):
 *   Dart -> Kotlin  `opening`  asked BEFORE the app opens its database; answered when the line is free (waits for a
 *                              background job that holds it). `closed` after the app closed it.
 *   Kotlin -> Dart  `importQueued`  the hand-off; answer "done" | "late" | error.
 * Everything runs on the main thread (receivers and channels do). No message text, amount, name or code is ever put
 * in a log; the optional log (only while the file files/line_debug exists) holds words, ms and counts.
 */
internal object SharedLine {
    const val APP_CHANNEL = "app.mmogo/line"

    val gate = LineGate()
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var appChannel: MethodChannel? = null

    /**
     * The broadcast the caller is running in (an arrival's, or a Yes/pick tap's), set around the post of a queued alert
     * so a headless write can keep the process alive until it is done. Main thread only.
     */
    var currentHold: OnceFinish? = null

    /** Ids whose [currentHold] a writer took over (the caller then must not finish it). Main thread only. */
    private val tookHold = HashSet<String>()

    fun takeHoldOf(id: String): Boolean = tookHold.remove(id)

    /** Optional words-only log, only while the tester created files/line_debug (never in normal use). */
    fun log(ctx: Context, s: String) {
        try {
            val dir = ctx.filesDir
            if (File(dir, "line_debug").exists()) File(dir, "line_log.txt").appendText("LINE $s\n")
        } catch (_: Throwable) {
        }
    }

    // ------------------------------------------------------------------ app side

    fun attachApp(ctx: Context, engine: FlutterEngine) {
        val app = ctx.applicationContext
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, APP_CHANNEL)
        appChannel = ch
        if (LineConfig.ENABLED) gate.setAppReachable(true)
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "opening" -> if (LineConfig.ENABLED) onAppOpening(app, result) else result.success(0)
                "closed" -> {
                    if (LineConfig.ENABLED) gate.appClosed()
                    log(app, "ev=app-closed")
                    result.success(null)
                }
                "recorded" -> {
                    // H2: Dart recorded a row while the app is not in front: the "Recorded ... Undo" alert.
                    postRecordedFrom(app, call.arguments)
                    result.success(null)
                }
                "state" -> result.success(
                    mapOf("violations" to gate.violations, "appOpen" to gate.appLineOpen, "bgHeld" to gate.bgHeld),
                )
                else -> result.notImplemented()
            }
        }
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {}
            override fun onEngineWillDestroy() {
                if (appChannel === ch) {
                    appChannel = null
                    gate.setAppReachable(false) // the line stays "open": sqflite keeps its native handle
                    log(app, "ev=app-engine-gone appLineOpen=${gate.appLineOpen}")
                }
            }
        })
    }

    private fun onAppOpening(ctx: Context, result: MethodChannel.Result) {
        val t0 = SystemClock.elapsedRealtime()
        var replied = false
        lateinit var proceed: Runnable
        proceed = Runnable {
            if (!replied) {
                replied = true
                val waited = SystemClock.elapsedRealtime() - t0
                log(ctx, "ev=app-open waitedMs=$waited")
                try { result.success(waited.toInt()) } catch (_: Throwable) {}
            }
        }
        val now = gate.appOpening(proceed)
        if (!now) {
            log(ctx, "ev=app-open-waits")
            main.postDelayed({
                if (gate.appForced(proceed)) log(ctx, "ev=app-open-FORCED violations=${gate.violations}")
            }, LineConfig.OPEN_WAIT_MAX_MS)
        }
    }

    // ------------------------------------------------------------ queued entry

    /**
     * A queued mark for [heldId] is stored and its alert is up. Never throws, never blocks. With the switch off this
     * does nothing at all (the caller's own push to an app in front is untouched).
     */
    fun queuedSignal(ctx: Context, heldId: String, requireMark: Boolean = true) {
        if (!LineConfig.ENABLED) return
        try {
            val app = ctx.applicationContext ?: ctx
            if (!HeldId.isValid(heldId)) return
            // 0.2.3 H3: a parsed AIRTIME item that the app records on its own has no mark (the item itself waits in the store, and
            // the same import records it when the switch is on and not paused); every other caller still needs its mark.
            if (requireMark && !markStored(app, heldId)) return // nothing queued for it any more (the app already took it)
            when (gate.bgAcquire()) {
                LineGate.Decision.HAND_OFF -> {
                    val why = gate.lastWhy.name.lowercase()
                    log(app, "ev=decide d=handoff why=$why")
                    handOff(app)
                }
                LineGate.Decision.WRITE_ALONE -> {
                    val token = gate.holderToken()
                    log(app, "ev=decide d=alone")
                    val hold = currentHold
                    val took = LineWriter.start(app, heldId, token, hold)
                    if (took && hold != null) tookHold.add(heldId)
                }
                LineGate.Decision.QUEUE -> log(app, "ev=decide d=queue why=${gate.lastWhy.name.lowercase()}")
            }
        } catch (_: Throwable) {
            // Any failure: the mark stays; the app records it when it next imports.
        }
    }

    /** The mark of [heldId] (Yes, automatic or pick, they share one key) is still in the plugin's preference file. */
    private fun markStored(ctx: Context, heldId: String): Boolean =
        try {
            ctx.getSharedPreferences(AskStore.FLUTTER_PREFS, Context.MODE_PRIVATE).all[AskStore.yesKey(heldId)] != null
        } catch (_: Throwable) {
            false // unreadable: leave it queued
        }

    private fun handOff(ctx: Context) {
        handOffCall(ctx, "importQueued", emptyMap(), "handoff") { _, _ -> }
    }

    /**
     * One call to the running app's engine with a deadline ([LineConfig.HANDOFF_TIMEOUT_MS]); [onDone] runs exactly once
     * with the result and the word the app answered. No channel, no answer in time, an error: FALLBACK (never a write
     * alongside the app).
     */
    private fun handOffCall(
        ctx: Context, method: String, args: Map<String, Any?>, tag: String, onDone: (HandOff.Result, String?) -> Unit,
    ) {
        val ch = appChannel
        val sent = SystemClock.elapsedRealtime()
        var word: String? = null
        val h = HandOff { r ->
            log(ctx, "ev=$tag result=${r.name.lowercase()} ms=${SystemClock.elapsedRealtime() - sent}")
            onDone(r, word)
        }
        if (ch == null) {
            h.noAnswer()
            return
        }
        main.postDelayed({ h.noAnswer() }, LineConfig.HANDOFF_TIMEOUT_MS)
        try {
            ch.invokeMethod(
                method,
                args + mapOf("deadline" to System.currentTimeMillis() + LineConfig.HANDOFF_TIMEOUT_MS - LineConfig.HANDOFF_DEADLINE_MARGIN_MS),
                object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        word = result as? String
                        h.answer(word)
                    }
                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) = h.noAnswer()
                    override fun notImplemented() = h.noAnswer()
                },
            )
        } catch (_: Throwable) {
            h.noAnswer()
        }
    }

    // ------------------------------------------- H2: "Recorded ... Undo" alert and its Undo

    private val recorded = RecordedAlert.Memory()

    /**
     * Dart says it recorded a row while the app is not in front (a hand-off to a backgrounded app, or the headless
     * writer). [args] is the map of lib/autoread/line/recorded_notice.dart. Posts ONE alert that replaces the "Queued"
     * alert (same id); a second report for the same entry posts nothing. Never throws.
     */
    fun postRecordedFrom(ctx: Context, args: Any?) {
        try {
            val m = args as? Map<*, *> ?: return
            val id = m["id"] as? String ?: return
            if (!HeldId.isValid(id)) return
            val notice = RecordedAlert.Notice(
                rowId = (m["rowId"] as? Number)?.toLong() ?: return,
                amountCents = (m["cents"] as? Number)?.toLong() ?: return,
                automatic = m["auto"] == true,
                name = m["name"] as? String,
                category = m["category"] as? String,
            )
            if (!notice.isValid()) return
            if (!recorded.firstPost(id)) {
                log(ctx, "ev=recorded-repeat")
                return
            }
            val posted = RecordedNotifier.postRecorded(ctx, id, notice)
            log(ctx, "ev=recorded posted=$posted auto=${notice.automatic}")
        } catch (_: Throwable) {
        }
    }

    /**
     * The Undo button of the Recorded alert: remove THAT row only, through the same shared line as every write. Never
     * writes beside a live app: hand-off to the app, or the headless writer only when no app engine exists, else
     * "open mmogo to remove it" (nothing changed). One Undo per entry in flight; once it finished, a second tap does
     * nothing. Never throws.
     */
    fun undoRecorded(ctx: Context, heldId: String, rowId: Long) {
        val app = ctx.applicationContext ?: ctx
        if (!HeldId.isValid(heldId) || rowId <= 0L) return
        if (!recorded.beginUndo(heldId)) {
            log(app, "ev=undo-ignored")
            return
        }
        try {
            if (!LineConfig.ENABLED) {
                undoEnded(app, heldId, null)
                return
            }
            when (RecordedAlert.undoPlan(gate.bgAcquire())) {
                RecordedAlert.UndoPlan.HAND_OFF_TO_APP -> {
                    log(app, "ev=undo d=handoff")
                    handOffCall(app, "undoRecorded", mapOf("rowId" to rowId), "undo-handoff") { _, word -> undoEnded(app, heldId, word) }
                }
                RecordedAlert.UndoPlan.WRITE_HEADLESS -> {
                    log(app, "ev=undo d=alone")
                    val token = gate.holderToken()
                    val hold = currentHold
                    val took = LineWriter.start(app, heldId, token, hold, undoRowId = rowId)
                    if (took && hold != null) tookHold.add(heldId)
                }
                RecordedAlert.UndoPlan.LEAVE_AND_OPEN_APP -> {
                    log(app, "ev=undo d=leave why=${gate.lastWhy.name.lowercase()}")
                    undoEnded(app, heldId, null)
                }
            }
        } catch (_: Throwable) {
            undoEnded(app, heldId, null)
        }
    }

    /** An Undo is over: [word] is what the app or the headless writer answered (null = nothing known). Posts the follow-up once. */
    fun undoEnded(ctx: Context, heldId: String, word: String?) {
        try {
            val f = RecordedAlert.followUp(word)
            recorded.endUndo(heldId, settled = f != RecordedAlert.FollowUp.OPEN_APP)
            val posted = RecordedNotifier.postFollowUp(ctx, heldId, f)
            log(ctx, "ev=undo-end f=${f.name.lowercase()} posted=$posted")
        } catch (_: Throwable) {
        }
    }

    // ------------------------------------------------- headless parse: history read

    /**
     * The headless Parse's read-only history look-up asks before it opens the database file (FfiHistoryReader reads it
     * through its own SQLite copy, which must never overlap the app's handle). Returns the lock token (> 0) when the
     * read may go ahead holding the lock; 0 = do not read (the summary fallback is used). Switch off: -1 = go, nothing
     * to release (exactly the pre-H1 behaviour).
     */
    fun readerEnter(ctx: Context): Long {
        if (!LineConfig.ENABLED) return -1L
        return try {
            if (gate.bgAcquire() == LineGate.Decision.WRITE_ALONE) {
                log(ctx, "ev=reader-enter")
                gate.holderToken()
            } else {
                log(ctx, "ev=reader-skip why=${gate.lastWhy.name.lowercase()}")
                0L
            }
        } catch (_: Throwable) {
            0L
        }
    }

    /** The reader's database handle is closed ([confirmed]) or its job ended without saying so. */
    fun readerLeave(ctx: Context, token: Long, confirmed: Boolean) {
        if (token <= 0L) return
        settle(ctx, token, confirmed, "reader")
    }

    // ---------------------------------------------------------------- settling

    /**
     * Gives back the lock of a finished (or timed out) holder. [closedConfirmed]: its handle was reported closed.
     * Otherwise [LineGate.timeoutAction] decides (rule 5): release, end the process, or keep the lock.
     */
    fun settle(ctx: Context, token: Long, closedConfirmed: Boolean, who: String) {
        val action = gate.timeoutAction(closedConfirmed)
        when (action) {
            LineGate.TimeoutAction.RELEASE -> {
                val released = gate.bgRelease(token)
                log(ctx, "ev=release who=$who released=$released violations=${gate.violations}")
            }
            LineGate.TimeoutAction.KEEP_HELD -> log(ctx, "ev=keep-held who=$who")
            LineGate.TimeoutAction.KILL_PROCESS -> {
                log(ctx, "ev=kill-process who=$who")
                // After a short delay so the broadcast and the log line are finished first.
                main.postDelayed({ android.os.Process.killProcess(android.os.Process.myPid()) }, 300L)
            }
        }
    }
}
