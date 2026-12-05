package app.mmogo.autoread

import java.util.concurrent.atomic.AtomicBoolean

/**
 * 0.2.3 F1c, "never silent on arrival": the decisions and timings that need no Android class, so the plain JVM
 * self-check (tool/kotlin_selfcheck/ArrivalSafetySelfCheck.kt) can run them.
 *
 * Shape: right after the held file is written and the cheap Kotlin gates passed (Read on, consent, permission,
 * a tracked kind), [SmsReceiver] posts a SAFETY alert: the normal Tap Parse alert with its Parse button, on the
 * quiet channel and silenced (no pop-up, no sound), under the SAME notification id every later alert of that
 * message uses. Whatever comes next (the Tap Parse pop-up, the Ask first question, the Auto-record "Queued" line,
 * the suggestion alert) REPLACES it under that id, so the normal case still has exactly one pop-up. A case that
 * ends with no alert (a repeat of an undone code, item gone, Read off mid-peek, a post that was refused) CLEARS
 * it. If the process is killed at any moment after the safety post, the Tap Parse alert is still there.
 *
 * The arrival broadcast (SMS_RECEIVED, a foreground broadcast, about [RECEIVER_BUDGET_MS] before Android
 * calls it not responding) is finished at the latest [BROADCAST_DEADLINE_MS] after onReceive by a timer on its
 * own thread ([WatchdogThread]), never the main thread: the main thread is where the headless engine starts and
 * it can be blocked for seconds when the phone is short of memory (01-12 emulator walk: the main-thread watchdog
 * could not fire, Android killed the process).
 */
internal object ArrivalSafety {
    /** Android's limit for a foreground broadcast receiver (goAsync included). */
    const val RECEIVER_BUDGET_MS = 10_000L

    /**
     * The arrival broadcast is finished no later than this after onReceive, whatever else is still running. The
     * rest of the budget ([RECEIVER_BUDGET_MS] minus this) is left for process start and dispatch, which Android
     * counts too.
     */
    const val BROADCAST_DEADLINE_MS = 7_500L

    /** At least this much of the budget stays unused (selfcheck). */
    const val MIN_MARGIN_MS = 2_000L

    /** Name of the one timer thread (watchdogs and the broadcast deadline). */
    const val WATCHDOG_THREAD = "mmogo-parse-watchdog"

    /**
     * After an arrival parse ends with [effect]: true when the alert under the message's id stays (it was replaced
     * by the result, [resultPosted]); false when it must be cleared (no alert is wanted, or the result could not
     * be posted, e.g. Read turned off mid-peek), so the safety alert never outlives a case that ends quietly.
     * Judge F1c B1: [ownAck] = this job's own ack deleted the held message (the result is stored). Such a job is
     * routed to a stored result by [endOutcome]; should it still end in SHOW_READY with nothing posted (the held
     * file is gone, so the Tap Parse post finds nothing), the alert is KEPT, never cleared.
     */
    fun keepsAlert(effect: ParsePolicy.Effect, resultPosted: Boolean, ownAck: Boolean): Boolean =
        effect != ParsePolicy.Effect.CANCEL && (resultPosted || (ownAck && effect == ParsePolicy.Effect.SHOW_READY))

    /**
     * Judge F1c B1: the outcome an arrival job ends with. Dart acks the held message (this job's [ownAck]: the held
     * file is deleted by THIS job) before it sends `done`; a watchdog or a Dart error in that gap is not a failure:
     * - the waiting item is stored ([itemStored], read only then) -> [ParsePolicy.Outcome.PARSED], a stored result
     *   (Auto-record decided from the stored prefs, else the arrival Parsed pop-up);
     * - nothing was stored (the ack was for a repeat of an undone code or a dropped notice) ->
     *   [ParsePolicy.Outcome.GONE]: no alert, as Dart would have ended it.
     * Everything else (a Parse tap, no own ack, any other outcome) is unchanged. A held message taken by someone
     * else (the app, a tap) never has [ownAck], so only that may still end with the alert cleared.
     */
    fun endOutcome(outcome: ParsePolicy.Outcome, arrival: Boolean, ownAck: Boolean, itemStored: () -> Boolean): ParsePolicy.Outcome {
        if (!arrival || !ownAck) return outcome
        if (outcome != ParsePolicy.Outcome.WATCHDOG && outcome != ParsePolicy.Outcome.ERROR) return outcome
        return if (itemStored()) ParsePolicy.Outcome.PARSED else ParsePolicy.Outcome.GONE
    }

    /** The waiting count for a stored result whose `done` never came (Dart's count is missing): this item waits. */
    fun storedWaiting(waiting: Int): Int = if (waiting < 1) 1 else waiting

    /**
     * Judge F1c N1: the receiver's own Tap Parse pop-up (at 3 s) and its repeat go up only while the message is
     * still held AND no one holds its claim: a Parse tap in flight posts its own result under the same id, so a
     * late Tap Parse must not overwrite it.
     */
    fun receiverMayPost(stillHeld: Boolean, claimed: Boolean): Boolean = stillHeld && !claimed

    /** Milliseconds left until the broadcast deadline for a message received at [receivedAtMs] (elapsed-realtime). */
    fun deadlineDelayMs(receivedAtMs: Long, nowMs: Long): Long {
        val left = receivedAtMs + BROADCAST_DEADLINE_MS - nowMs
        return if (left < 0L) 0L else left
    }
}

/**
 * Finishes a held broadcast exactly ONCE, from any thread (the receiver thread, the main thread, the watchdog
 * thread). A second call does nothing and returns false. The finisher never throws out of here.
 */
internal class OnceFinish(private val finisher: () -> Unit) {
    private val done = AtomicBoolean(false)

    val finished: Boolean get() = done.get()

    fun finish(): Boolean {
        if (!done.compareAndSet(false, true)) return false
        try {
            finisher()
        } catch (_: Throwable) {
        }
        return true
    }
}
