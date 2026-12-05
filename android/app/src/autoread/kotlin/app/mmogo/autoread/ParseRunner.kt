package app.mmogo.autoread

import android.content.BroadcastReceiver
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin

/**
 * Runs the REAL Dart parser in a short-lived headless FlutterEngine for one held message.
 *
 * - ONE engine at a time ([ParseScheduler]); a few taps wait, the rest (and any burst over the rate
 *   limit) are left held, notification untouched.
 * - ONLY shared_preferences is registered (no plugin auto-registration): the engine can read and write
 *   preferences and nothing else. No foreground service, no wake lock, no battery request.
 * - A watchdog ([ParsePolicy.WATCHDOG_MS]) tears the engine down; the message then stays held.
 * - Sequence: peekHeld (this id only) -> Dart parses and writes the waiting item -> Dart reads it back
 *   -> ackHeld (refused when the generation moved or Parse is no longer allowed). The notification
 *   changes only after that. On any failure the notification stays and the message stays held (up to
 *   24 h), so the body tap still parses in the app.
 * - The body crosses the channel ONLY in the peekHeld answer. Nothing is logged.
 *
 * Everything runs on the main thread (receivers and the channel do), except the watchdog timers (0.2.3 F1c). Design proven by the stage 2 spike
 * on three phones (D:\Projects\mmogo-spike, 21-10-2026).
 *
 * 0.2.3 F1: a job started on ARRIVAL ([Job.arrival], from [ArrivalParser]) passes [ParsePolicy.ARRIVAL_ARG] so
 * Dart peeks first (only an Ask first / Auto-record person is stored), has the shorter
 * [ParsePolicy.ARRIVAL_WATCHDOG_MS], and ends through [ParsePolicy.arrivalEffect]: anything that is not a stored
 * result posts the normal Tap Parse alert ([Notifier.post]) plus one repeat, so no arrival is ever silent; that
 * includes an arrival turned away by the rate limit or a full wait list.
 *
 * 0.2.3 F1c: an arrival already has the silent SAFETY alert up (SmsReceiver, see [ArrivalSafety]); every arrival
 * result replaces it under the same id, and an arrival that ends with no alert (or whose alert could not be posted)
 * clears it ([ArrivalSafety.keepsAlert]). The watchdogs run on [WatchdogThread], not the main thread: there they
 * first finish the broadcast, then hand the teardown to the main thread. The broadcast travels as a [OnceFinish].
 * Judge F1c B1: an arrival whose own ack went through ([Job.ownAck]) and then hits the watchdog or a Dart error ends
 * as a stored result ([ArrivalSafety.endOutcome]), never with its alert cleared.
 *
 * The result-to-alert mapping (each effect's alert, the Tap Parse "ready" alert and its repeat) is in
 * [ParseResultAlert] (split out unchanged, Judge F1c N7); this file keeps the engine, the scheduling and the broadcast.
 */
object ParseRunner {
    private val main = Handler(Looper.getMainLooper())
    private val scheduler = ParseScheduler()
    private val jobs = HashMap<String, Job>()

    /** [arrival]: started on arrival (no alert is up yet); [arrivedAtMs]: elapsed-realtime of the arrival. */
    private class Job(
        val ctx: Context,
        val id: String,
        val pending: OnceFinish?,
        val arrival: Boolean,
        val arrivedAtMs: Long,
    ) {
        var engine: FlutterEngine? = null
        var finished = false
        var watchdog: Runnable? = null
        /** Judge F1c B1: this job's own ack deleted the held message (its result is stored). Main thread only. */
        var ownAck = false
        /** 0.2.3 H1: the lock token of this job's read-only history look-up (> 0 held, 0 none, -1 line switched off). */
        var lineToken = 0L
    }

    /**
     * [id] is claimed by the caller. This takes over the claim and releases it at the end. [arrival]: true only from
     * [ArrivalParser] (a parse started on arrival); a Parse tap passes false.
     */
    fun submit(ctx: Context, id: String, pending: BroadcastReceiver.PendingResult?, arrival: Boolean) {
        val now = SystemClock.elapsedRealtime()
        // The receiver started this after SmsReceiverLogic.ALERT_DELAY_MS; the arrival itself was that much earlier.
        val arrivedAt = if (arrival) now - SmsReceiverLogic.ALERT_DELAY_MS else now
        admit(ctx, id, pending?.let { p -> OnceFinish { p.finish() } }, arrival, arrivedAt, now)
    }

    /**
     * 0.2.3 F1c: a parse started on ARRIVAL ([ArrivalParser]). [hold] is the arrival broadcast (finished once; the
     * timer thread finishes it at the deadline anyway); [receivedAtMs] is the elapsed-realtime of onReceive, so the
     * repeat timing stays right even when the main thread ran this late. [id] is claimed by the caller.
     */
    internal fun submitArrival(ctx: Context, id: String, hold: OnceFinish, receivedAtMs: Long) {
        admit(ctx, id, hold, true, receivedAtMs, SystemClock.elapsedRealtime())
    }

    private fun admit(ctx: Context, id: String, pending: OnceFinish?, arrival: Boolean, arrivedAt: Long, now: Long) {
        when (scheduler.submit(id, now)) {
            ParseScheduler.Admit.START -> {
                val job = Job(ctx, id, pending, arrival, arrivedAt)
                jobs[id] = job
                val delay = scheduler.startDelayMs(now)
                if (delay <= 0L) start(job) else main.postDelayed({ start(job) }, delay)
            }
            ParseScheduler.Admit.QUEUED -> {
                // Waits for the running one. The broadcast is released now (it would time out while waiting);
                // if the process is gone before its turn the message simply stays held.
                jobs[id] = Job(ctx, id, null, arrival, arrivedAt)
                pending?.finish()
            }
            ParseScheduler.Admit.DUPLICATE -> {
                pending?.finish()
            }
            ParseScheduler.Admit.WAIT_FULL, ParseScheduler.Admit.RATE_LIMITED -> {
                // Left held: the body tap still parses it in the app. A tap leaves its notification untouched; an
                // ARRIVAL has only its silent safety alert, so it gets the Tap Parse pop-up now (0.2.3 F1: never silent).
                AutoReadStores.held(ctx).release(id)
                if (arrival) ParseResultAlert.postReady(ctx, id, arrivedAt, pending) else pending?.finish()
            }
        }
    }

    private fun start(job: Job) {
        // A queued tap may have waited: check the switches again before an engine starts.
        if (!ParseGuard.mayParse(job.ctx)) {
            finish(job, ParsePolicy.Outcome.ERROR.code, 0)
            return
        }
        scheduler.markStarted(SystemClock.elapsedRealtime())
        // 0.2.3 F1c: the watchdog runs on its own thread, armed BEFORE the engine is built (building it blocks the main
        // thread). It finishes the broadcast at once from there, then the main thread tears the engine down when it can.
        val wd = Runnable {
            job.pending?.finish()
            main.post { finish(job, ParsePolicy.Outcome.WATCHDOG.code, 0) }
        }
        job.watchdog = wd
        if (!WatchdogThread.schedule(ParsePolicy.watchdogMs(job.arrival), wd)) main.postDelayed(wd, ParsePolicy.watchdogMs(job.arrival))
        try {
            // automaticallyRegisterPlugins = false: only shared_preferences is registered below.
            val engine = FlutterEngine(job.ctx, null, false)
            job.engine = engine
            engine.plugins.add(SharedPreferencesPlugin())
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, ParsePolicy.BG_CHANNEL)
            channel.setMethodCallHandler { call, result -> onCall(job, call, result) }
            val path = FlutterInjector.instance().flutterLoader().findAppBundlePath()
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(path, ParsePolicy.ENTRY_LIBRARY, ParsePolicy.ENTRY_FUNCTION),
                ParsePolicy.entryArgs(job.id, job.arrival),
            )
        } catch (_: Throwable) {
            finish(job, ParsePolicy.Outcome.ERROR.code, 0)
        }
    }

    private fun onCall(job: Job, call: MethodCall, result: MethodChannel.Result) {
        try {
            // Only this job's message is visible to this engine.
            val argId = BridgeLogic.idArg(call.arguments)
            when (call.method) {
                "peekHeld" ->
                    result.success(if (argId == job.id) BridgeLogic.peekResult(AutoReadStores.held(job.ctx).peek(job.id)) else null)
                "claim" -> result.success(argId == job.id) // the receiver already holds the claim for this id
                "release" -> result.success(null) // released by [finish]
                "ackHeld" -> {
                    val dartGen = ParsePolicy.generationArg(call.arguments)
                    val allowed = argId == job.id &&
                        ParsePolicy.ackAllowed(dartGen, AutoReadSwitch.pendingGeneration(job.ctx), ParseGuard.mayParse(job.ctx))
                    if (allowed) {
                        AutoReadStores.held(job.ctx).ack(job.id)
                        job.ownAck = true // Judge F1c B1: a watchdog or error from here on is a stored result
                        result.success("acked")
                    } else {
                        result.success("stale") // the held copy stays; Dart removes the item it wrote
                    }
                }
                // 0.2.3 H1: the read-only history look-up asks the shared line before it opens the database file.
                "lineEnter" -> {
                    val t = if (argId == job.id && job.lineToken == 0L) SharedLine.readerEnter(job.ctx) else 0L
                    if (t != 0L) job.lineToken = t
                    result.success(t != 0L)
                }
                // ... and says when its handle is closed (the lock goes back).
                "lineLeave" -> {
                    if (argId == job.id && job.lineToken > 0L) SharedLine.readerLeave(job.ctx, job.lineToken, true)
                    job.lineToken = 0L
                    result.success(null)
                }
                "done" -> {
                    result.success(null)
                    finish(job, ParsePolicy.outcomeOf(ParsePolicy.outcomeArg(call.arguments)).code, ParsePolicy.waitingArg(call.arguments), ParsePolicy.queuedCentsArg(call.arguments), ParsePolicy.askCategoryArg(call.arguments), PickLogic.chipIdsArg(call.arguments))
                }
                else -> result.notImplemented()
            }
        } catch (_: Throwable) {
            try { result.error("failed", "failed", null) } catch (_: Throwable) {}
        }
    }

    private fun finish(job: Job, code: String, waiting: Int, queuedCents: Long? = null, dartAskCategoryId: Long? = null, chipIds: List<Long> = emptyList()) {
        if (job.finished) return
        job.finished = true
        val ctx = job.ctx
        // SHOW_READY on arrival hands the broadcast to its one repeat (finished there, inside the receiver budget).
        var pendingHandedOver = false
        // 0.2.3 F1c: whether an alert was posted for this result (an arrival that posts none clears the safety alert).
        var posted = true
        try {
            job.watchdog?.let {
                WatchdogThread.cancel(it)
                main.removeCallbacks(it)
            }
            // Judge F1c B1: an arrival whose OWN ack went through and then hit the watchdog or a Dart error ends as a
            // stored result (or as no alert when nothing was stored); only a message someone else took is cleared.
            val sent = ParsePolicy.outcomeOf(code)
            val outcome = ArrivalSafety.endOutcome(sent, job.arrival, job.ownAck) { ParseResultAlert.itemStored(ctx, job.id) }
            val effect = ParsePolicy.effectFor(outcome, job.arrival)
            // 0.2.3 H1: a queued entry stored by this result may be recorded now by a headless writer; it then keeps the
            // broadcast until it is done (SharedLine.takeHoldOf below).
            SharedLine.currentHold = job.pending
            when (effect) {
                ParsePolicy.Effect.SHOW_PARSED -> posted = ParseResultAlert.showParsed(
                    ctx, job.id, outcome.code, if (outcome != sent) ArrivalSafety.storedWaiting(waiting) else waiting,
                    queuedCents, dartAskCategoryId, chipIds, job.arrival,
                ).also {
                    // 0.2.3 H3: airtime the app will add on its own (Dart reported its amount: switch on, not paused) is recorded
                    // NOW through the shared line when that is safe (app alive: hand-off; no app: headless writer), and the
                    // "Recorded Ksh N ... Undo" alert replaces this "queued" line. Any doubt: nothing happens, the app records it on open.
                    if (queuedCents != null && outcome.code == ParsePolicy.Outcome.PARSED.code) {
                        SharedLine.queuedSignal(ctx, job.id, requireMark = false)
                    }
                }
                ParsePolicy.Effect.SHOW_COULD_NOT_READ -> posted = ParseNotifier.postCouldNotRead(ctx, job.id)
                ParsePolicy.Effect.CANCEL -> {
                    posted = false
                    Notifier.cancel(ctx, job.id)
                }
                ParsePolicy.Effect.LEAVE -> ParseResultAlert.leave(ctx, job.id)
                ParsePolicy.Effect.SHOW_READY -> {
                    // The claim is released in the finally below; a Parse tap runs on this same main thread, after it.
                    pendingHandedOver = true
                    posted = ParseResultAlert.postReady(ctx, job.id, job.arrivedAtMs, job.pending)
                }
            }
            if (SharedLine.takeHoldOf(job.id)) pendingHandedOver = true
            // 0.2.3 F1c: the arrival's safety alert never outlives a case that ends with no alert.
            if (job.arrival && !ArrivalSafety.keepsAlert(effect, posted, job.ownAck)) Notifier.cancel(ctx, job.id)
        } catch (_: Throwable) {
            // The notification is cosmetic; the data is already settled.
        } finally {
            SharedLine.currentHold = null
            // 0.2.3 H1: a history look-up that never said it closed (watchdog, Dart error): the gate decides (rule 5).
            if (job.lineToken > 0L) try { SharedLine.readerLeave(ctx, job.lineToken, false) } catch (_: Throwable) {}
            job.lineToken = 0L
            try { job.engine?.destroy() } catch (_: Throwable) {}
            AutoReadStores.held(ctx).release(job.id)
            jobs.remove(job.id)
            if (!pendingHandedOver) job.pending?.finish()
            var next = scheduler.finish(job.id)
            while (next != null && jobs[next] == null) next = scheduler.finish(next) // no job object: skip it
            val nextJob = if (next == null) null else jobs[next]
            if (nextJob != null) {
                main.postDelayed({ start(nextJob) }, scheduler.startDelayMs(SystemClock.elapsedRealtime()))
            }
        }
    }
}
