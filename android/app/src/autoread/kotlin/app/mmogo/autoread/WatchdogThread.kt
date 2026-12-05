package app.mmogo.autoread

import android.content.BroadcastReceiver
import android.os.Handler
import android.os.HandlerThread

/**
 * 0.2.3 F1c: ONE timer thread of our own (a HandlerThread, not the main thread) for the parse watchdogs and the
 * arrival broadcast deadline ([ArrivalSafety.BROADCAST_DEADLINE_MS]). It keeps running while the main thread is
 * blocked (a headless engine starting on a phone short of memory), so the broadcast is always finished inside
 * Android's budget. Started on first use; it only sleeps between timers. No service, no alarm, no wake lock.
 * Nothing is logged; never throws.
 */
internal object WatchdogThread {
    private var handler: Handler? = null

    @Synchronized
    private fun handler(): Handler {
        handler?.let { return it }
        val t = HandlerThread(ArrivalSafety.WATCHDOG_THREAD)
        t.start()
        return Handler(t.looper).also { handler = it }
    }

    /** Runs [r] on the timer thread after [delayMs]. False when it could not be scheduled. */
    fun schedule(delayMs: Long, r: Runnable): Boolean =
        try {
            handler().postDelayed(r, if (delayMs < 0L) 0L else delayMs)
        } catch (_: Throwable) {
            false
        }

    fun cancel(r: Runnable) {
        try {
            handler().removeCallbacks(r)
        } catch (_: Throwable) {
        }
    }

    /**
     * Wraps [pending] so it is finished once, and arms the hard deadline: it is finished on the timer thread
     * [delayMs] from now at the latest, whatever the main thread or the receiver thread is doing.
     */
    fun hold(pending: BroadcastReceiver.PendingResult, delayMs: Long): OnceFinish {
        val h = OnceFinish { pending.finish() }
        schedule(delayMs, Runnable { h.finish() })
        return h
    }
}
