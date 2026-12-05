package app.mmogo.autoread

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin

/**
 * 0.2.3 H1: the headless WRITER, used only for the WRITE_ALONE decision of [SharedLine] (no app engine exists in this
 * process). A short-lived headless FlutterEngine runs `lineRecordEntry` (lib/main.dart -> lib/autoread/line/line_writer.dart),
 * which runs the app's OWN queued import (the same RealWaitingRepository code the app uses, so every check and every
 * ledger step is the same) against a database it opens itself, and closes it before it says it is done.
 *
 * Only two plugins are registered: shared_preferences (the marks, the waiting items, the rules) and sqflite (Android's own
 * SQLite, the same library the app uses; never a second SQLite copy in the process). No automatic registration.
 *
 * The lock ([LineGate.bgHeld], token [Job.token]) is held from before the engine starts until the Dart side reports
 * the database CLOSED (`closed`), or the job ends:
 *  - normal end: `closed` came first, the lock is released then;
 *  - Dart's own cap ([LineConfig.WRITER_DART_CAP_MS]) fires first in nearly every slow case: it rolls back, closes, reports;
 *  - the Kotlin watchdog ([LineConfig.WRITER_WATCHDOG_MS], on [WatchdogThread]) is only for a hung isolate. It never
 *    releases the lock on its own: [SharedLine.settle] / [LineGate.timeoutAction] decide (rule 5). No close reported =
 *    a native handle may stay open in this process, so with no app engine here the process is ended (an open
 *    transaction dies with it, rolled back); with an app engine here the lock is kept.
 * Whatever happens the entry is not lost: its mark is removed only AFTER its row is committed (queued_yes.dart).
 *
 * The broadcast ([hold], an arrival's or a tap's) is kept until the job ends so Android does not freeze the process
 * mid-write; it is finished at the latest by its own timer ([ArrivalSafety.BROADCAST_DEADLINE_MS]).
 * Nothing is logged except the optional words-only line log. Main thread, except the watchdog timer.
 */
internal object LineWriter {
    const val CHANNEL = "app.mmogo/autoread_line_bg"
    const val ENTRY_FUNCTION = "lineRecordEntry"

    /** H2: the second entry argument of an Undo job (`[heldId, "undo", "<rowId>"]`). Dart mirror: kLineUndoArg. */
    const val UNDO_ARG = "undo"

    private val main = Handler(Looper.getMainLooper())

    private class Job(val ctx: Context, val id: String, val token: Long, val hold: OnceFinish?, val undoRowId: Long?) {
        var undoReported = false
        var engine: FlutterEngine? = null
        var finished = false
        var closedConfirmed = false
        var watchdog: Runnable? = null
    }

    /**
     * Starts the writer for [id], whose lock [token] is already taken. Returns true when [hold] was taken over (the
     * caller must not finish it). On any failure the lock is released at once and false is returned.
     */
    fun start(ctx: Context, id: String, token: Long, hold: OnceFinish?, undoRowId: Long? = null): Boolean {
        val job = Job(ctx, id, token, hold, undoRowId)
        val wd = Runnable { main.post { finish(job, timedOut = true) } }
        job.watchdog = wd
        if (!WatchdogThread.schedule(LineConfig.WRITER_WATCHDOG_MS, wd)) main.postDelayed(wd, LineConfig.WRITER_WATCHDOG_MS)
        return try {
            val engine = FlutterEngine(ctx, null, false)
            job.engine = engine
            engine.plugins.add(SharedPreferencesPlugin())
            engine.plugins.add(com.tekartik.sqflite.SqflitePlugin())
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result -> onCall(job, call, result) }
            val path = FlutterInjector.instance().flutterLoader().findAppBundlePath()
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(path, ParsePolicy.ENTRY_LIBRARY, ENTRY_FUNCTION),
                if (undoRowId == null) listOf(id) else listOf(id, UNDO_ARG, undoRowId.toString()),
            )
            hold != null
        } catch (_: Throwable) {
            // The engine never ran Dart: no handle can be open. Release at once; the mark stays queued.
            job.closedConfirmed = true
            finish(job, timedOut = false)
            false
        }
    }

    private fun onCall(job: Job, call: MethodCall, result: MethodChannel.Result) {
        try {
            val argId = BridgeLogic.idArg(call.arguments)
            when (call.method) {
                // Dart reports its database handle CLOSED (or never opened): the lock goes back now.
                "closed" -> {
                    job.closedConfirmed = true
                    if (!job.finished) SharedLine.settle(job.ctx, job.token, true, "writer")
                    result.success(null)
                }
                // H2: Dart recorded a row (the headless writer has no screen): the "Recorded ... Undo" alert.
                "recorded" -> {
                    SharedLine.postRecordedFrom(job.ctx, call.arguments)
                    result.success(null)
                }
                // H2: the Undo's result, reported by Dart after it closed the database ("done" | "gone").
                "undone" -> {
                    val word = (call.arguments as? Map<*, *>)?.get("result") as? String
                    if (job.undoRowId != null && !job.undoReported) {
                        job.undoReported = true
                        SharedLine.undoEnded(job.ctx, job.id, word)
                    }
                    result.success(null)
                }
                "ackHeld" -> {
                    // The held copy of the saved item (usually already gone). Same guard as the Parse runner.
                    val dartGen = ParsePolicy.generationArg(call.arguments)
                    val allowed = argId != null && ParsePolicy.ackAllowed(dartGen, AutoReadSwitch.pendingGeneration(job.ctx), ParseGuard.mayParse(job.ctx))
                    if (allowed) {
                        AutoReadStores.held(job.ctx).ack(argId!!)
                        result.success("acked")
                    } else {
                        result.success("stale")
                    }
                }
                // The app's importer clears a finished item's alert (only this item's notification id).
                "cancelAlert" -> {
                    if (argId != null) Notifier.cancel(job.ctx, argId)
                    result.success(null)
                }
                "done" -> {
                    result.success(null)
                    main.post { finish(job, timedOut = false) }
                }
                else -> result.notImplemented()
            }
        } catch (_: Throwable) {
            try { result.error("failed", "failed", null) } catch (_: Throwable) {}
        }
    }

    private fun finish(job: Job, timedOut: Boolean) {
        if (job.finished) return
        job.finished = true
        try {
            job.watchdog?.let {
                WatchdogThread.cancel(it)
                main.removeCallbacks(it)
            }
            // The lock: released once. If `closed` already released it this is a stale release (does nothing).
            SharedLine.settle(job.ctx, job.token, job.closedConfirmed, if (timedOut) "writer-watchdog" else "writer")
        } catch (_: Throwable) {
        } finally {
            try { job.engine?.destroy() } catch (_: Throwable) {}
            // H2: an Undo job that never reported (refused open, error, timeout): nothing is known to have changed.
            if (job.undoRowId != null && !job.undoReported) {
                job.undoReported = true
                SharedLine.undoEnded(job.ctx, job.id, null)
            }
            job.hold?.finish()
        }
    }
}
