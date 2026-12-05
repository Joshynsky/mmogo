package app.mmogo.autoread

/**
 * 0.2.3 H1 ("one shared line"). PURE decision logic, no Android types, so the plain-JVM self-check
 * (tool/kotlin_selfcheck/run.ps1, [LineGateSelfCheck]) runs the real file. Ported from the 01-12 spike (LineGate.kt,
 * 27 checks) with two conservative changes, both marked "H1".
 *
 * The "line" is the app's one-at-a-time way of writing to its own database. This gate lives in ONE process, in
 * memory, so it dies with the process. It knows:
 *  - [appLineOpen]: the app's own database handle is open in this process (set when the app opens it, cleared when
 *    it closes; NOT cleared when the app's engine goes away, because sqflite keeps the native handle open then);
 *  - [bgHeld]: a background job holds the lock, alone, for the whole time it has the database open (a queued-entry
 *    write, or the read-only history look-up of the headless Parse);
 *  - [appReachable]: the app's Flutter engine exists in this process and can be called.
 *
 * Rules (the whole design):
 *  - background asks [bgAcquire]: app line open -> HAND_OFF if the app's engine can be reached, else QUEUE; the
 *    background never opens the database. H1: app line NOT open but the app's engine exists (the app is starting, or
 *    has the database closed on purpose: a retry, a reset) -> QUEUE too: the app imports its own queue when it opens.
 *    Nothing there (no app engine at all) -> if no other background holds it, WRITE_ALONE and the lock is taken in
 *    the SAME call (check and take are one step); otherwise QUEUE.
 *  - app asks [appOpening]: no background holding -> opens at once (marker on); a background holds -> the app waits;
 *    [bgRelease] lets the waiters through and sets the marker for them.
 * Invariant: [appLineOpen] and [bgHeld] are never both true. [violations] counts any time it would have been.
 * Everything is called from the main thread by [SharedLine]; the methods are still @Synchronized.
 */
object LineConfig {
    /**
     * THE one switch (H1, rule 7). false: [SharedLine] does nothing, no writer ever starts, no hand-off is sent and the
     * queued entries wait for the app exactly as before H1 (the app's own import on open / resume / the in-front push).
     * The app's database hooks stay in place but only ask a gate that always answers "go".
     */
    const val ENABLED = true

    /** The app has this long to answer a hand-off. No answer: the entry stays queued (its mark is the queue). */
    const val HANDOFF_TIMEOUT_MS = 2500L

    /** A hand-off refuses to start its write after this margin before the limit (it answers "late"). */
    const val HANDOFF_DEADLINE_MARGIN_MS = 300L

    /** An app database open waits at most this long for a background job that holds the lock. */
    const val OPEN_WAIT_MAX_MS = 12000L

    /** Dart's own cap on a headless write (open, import, close). Shorter than [WRITER_WATCHDOG_MS] on purpose. */
    const val WRITER_DART_CAP_MS = 4000L

    /** The Kotlin watchdog of the headless writer: past it the engine is torn down ([LineGate.timeoutAction]). */
    const val WRITER_WATCHDOG_MS = 6000L

    /** The cap of the headless Parse's read-only history look-up (mirror of Dart kFfiHistoryCap + open/close slack). */
    const val READER_WATCHDOG_MS = 3000L
}

class LineGate {
    enum class Decision { HAND_OFF, WRITE_ALONE, QUEUE }

    /** Why a background job was not done by the background itself (for the log line, words only). */
    enum class Why { APP_OPEN, APP_UNREACHABLE, APP_STARTING, BG_BUSY, NONE }

    /** What to do when a lock holder ran out of time ([timeoutAction]). */
    enum class TimeoutAction { RELEASE, KILL_PROCESS, KEEP_HELD }

    var appLineOpen = false
        private set
    var bgHeld = false
        private set
    var appReachable = false
        private set
    var violations = 0
        private set
    var lastWhy = Why.NONE
        private set

    private var token = 0L
    private var holder = 0L
    private val waiters = ArrayList<Runnable>()

    @Synchronized
    fun setAppReachable(on: Boolean) {
        appReachable = on
    }

    /** The background asks to write. Returns the decision; for WRITE_ALONE [holderToken] says whom to release. */
    @Synchronized
    fun bgAcquire(): Decision {
        lastWhy = Why.NONE
        if (appLineOpen) {
            if (appReachable) {
                lastWhy = Why.APP_OPEN
                return Decision.HAND_OFF
            }
            lastWhy = Why.APP_UNREACHABLE
            return Decision.QUEUE
        }
        if (appReachable) {
            lastWhy = Why.APP_STARTING // H1: an app engine exists but its line is not open yet: leave it to the app
            return Decision.QUEUE
        }
        if (bgHeld) {
            lastWhy = Why.BG_BUSY
            return Decision.QUEUE
        }
        bgHeld = true
        token += 1
        holder = token
        return Decision.WRITE_ALONE
    }

    /** The token of the current holder, 0 when none. */
    @Synchronized
    fun holderToken(): Long = if (bgHeld) holder else 0L

    /** The holder is done (or its engine was torn down). A stale or repeated release does nothing. */
    @Synchronized
    fun bgRelease(forToken: Long): Boolean {
        if (!bgHeld || forToken != holder) return false
        bgHeld = false
        holder = 0L
        if (waiters.isNotEmpty()) {
            appLineOpen = true
            val go = ArrayList(waiters)
            waiters.clear()
            for (w in go) w.run()
        }
        return true
    }

    /**
     * The app wants to open its database. [proceed] runs now if the line is free, or later when the holder releases.
     * Returns true when it ran at once.
     */
    @Synchronized
    fun appOpening(proceed: Runnable): Boolean {
        if (bgHeld) {
            waiters.add(proceed)
            return false
        }
        appLineOpen = true
        proceed.run()
        return true
    }

    /** A waiting app open gave up (its own time limit). It opens anyway; this counts as a violation. */
    @Synchronized
    fun appForced(proceed: Runnable): Boolean {
        if (!waiters.remove(proceed)) return false
        violations += 1
        appLineOpen = true
        proceed.run()
        return true
    }

    @Synchronized
    fun appClosed() {
        appLineOpen = false
    }

    @Synchronized
    fun waiting(): Int = waiters.size

    /** For checks: both set at one instant (must never be true). */
    @Synchronized
    fun bothSet(): Boolean = appLineOpen && bgHeld

    /**
     * H1, rule 5 (watchdog). The holder's time is up. [closedConfirmed]: its database handle was reported closed
     * (the lock is then simply released). Not confirmed, the engine may have been torn down in the middle of a
     * transaction and a native handle may still be open in this process; nothing in-process can close it:
     *  - no app engine exists here ([appReachable] false): KILL_PROCESS (the process only exists for the background
     *    job; an open transaction dies with it, rolled back; the entry's mark is still stored, so nothing is lost);
     *  - an app engine exists: KEEP_HELD (the lock is NOT released, so no second write starts and the app's open
     *    waits its own limit; never kill a process that shows the app).
     */
    @Synchronized
    fun timeoutAction(closedConfirmed: Boolean): TimeoutAction =
        if (closedConfirmed) TimeoutAction.RELEASE else if (!appReachable) TimeoutAction.KILL_PROCESS else TimeoutAction.KEEP_HELD
}

/** One hand-off to the running app: answered in time, or not. Completes exactly once. Pure. */
class HandOff(private val onDone: (Result) -> Unit) {
    /**
     * DONE: the app ran its own import ("done"). LATE: it refused (deadline passed). FALLBACK: no answer / error.
     * GONE (H2, an Undo only): the row was already removed or never existed, nothing changed ("gone").
     */
    enum class Result { DONE, LATE, FALLBACK, GONE }

    private var done = false

    @Synchronized
    fun answer(word: String?) {
        finish(
            when (word) {
                "done" -> Result.DONE
                "late" -> Result.LATE
                "gone" -> Result.GONE
                else -> Result.FALLBACK // failed, anything else: leave it queued
            },
        )
    }

    /** No answer in time, the channel is missing, or Dart raised an error: fallback, never a write alongside. */
    @Synchronized
    fun noAnswer() = finish(Result.FALLBACK)

    private fun finish(r: Result) {
        if (done) return
        done = true
        onDone(r)
    }

    @Synchronized
    fun isDone(): Boolean = done
}
