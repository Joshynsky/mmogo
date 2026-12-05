package app.mmogo.autoread

/**
 * Stage 2 (Wave C, "Parse from the notification"): the decisions that need no Android class, so a
 * plain JVM check can run them (tool/kotlin_selfcheck/ParseSelfCheck.kt). ParseActionReceiver,
 * ParseRunner and ParseNotifier call these; nothing else decides.
 *
 * The Judge's NARROW conditions (18-10-2026, spike note 21-10-2026): one engine at a time, a watchdog
 * that tears the engine down and leaves the message held, a rate limit, a generation check and a claim
 * so a second tap or an expired item cannot double-parse, and an ack only after the Dart side has
 * read its own write back.
 */
internal object ParsePolicy {
    /** The headless channel. Dart mirror: kBackgroundChannel in lib/autoread/background/parse_entry.dart (a test pins them). */
    const val BG_CHANNEL = "app.mmogo/autoread_bg"

    /**
     * The Dart entry point run by the headless engine: a function in the program's main library (lib/main.dart)
     * that calls the auto-read code only when the build has the auto-read flag. Dart mirror: parseFromNotificationEntry.
     */
    const val ENTRY_LIBRARY = "package:mmogo/main.dart"
    const val ENTRY_FUNCTION = "parseFromNotificationEntry"

    /**
     * The Dart generation counter as shared_preferences stores it (the plugin prefixes "flutter.").
     * Dart mirror: kPendingGenerationKey in lib/autoread/data/pending_items_store.dart (a test pins them).
     */
    const val GENERATION_KEY = "flutter.autoread_generation_v1"

    /**
     * The engine is torn down after this long and the message stays held (the broadcast limit is 10 s). 0.2.3 F1c:
     * the timer runs on [WatchdogThread], not the main thread.
     */
    const val WATCHDOG_MS = 8000L

    /**
     * 0.2.3 F1: the watchdog of a parse started ON ARRIVAL. The receiver already waited
     * SmsReceiverLogic.ALERT_DELAY_MS (3 s). 0.2.3 F1c: 6 s -> 4 s, so 3 s + 4 s = 7 s ends before the hard broadcast
     * deadline (ArrivalSafety.BROADCAST_DEADLINE_MS, 7.5 s) and leaves more than 2 s of the ~10 s receiver budget
     * for process start and dispatch (the 01-12 emulator walk: 3 s + 6 s = 9 s was ANR-killed under memory
     * pressure). A Parse tap keeps [WATCHDOG_MS]. On a watchdog the Tap Parse alert goes up and the message stays held.
     */
    const val ARRIVAL_WATCHDOG_MS = 4000L

    /** The second entry argument of a parse started on arrival. Dart mirror: kArrivalArg (arrival_gate.dart; a test pins them). */
    const val ARRIVAL_ARG = "arrival"

    /**
     * 0.2.3 F1: the Tap Parse alert of an arrival is posted again ONCE (it pops up after the Messages app's own
     * heads-up), at about [ARRIVAL_REPEAT_AT_MS] after arrival, never later than [ARRIVAL_REPEAT_LATEST_MS] after
     * arrival (inside the receiver budget) and never sooner than [ARRIVAL_REPEAT_MIN_GAP_MS] after the first post.
     * 0.2.3 F1c: latest 9 s -> 7 s, before the hard broadcast deadline (ArrivalSafety.BROADCAST_DEADLINE_MS).
     */
    const val ARRIVAL_REPEAT_AT_MS = 7000L
    const val ARRIVAL_REPEAT_LATEST_MS = 7000L
    const val ARRIVAL_REPEAT_MIN_GAP_MS = 1500L

    /**
     * 0.2.3 F1 (PM 01-12-2026: "6 s is the pop-up; else they stay in the notification centre"): how long a result
     * line (the Parsed line, the queued line after Yes) stays in the shade. No line removes itself after 6 s any more:
     * the heads-up shows for about 6 s (Android's own), then the line STAYS until handled, dismissed, or the user's
     * alert time: [HeldWindow.WINDOW_MS] for a Generic line, "Hide details after" minutes for a line with details.
     */
    fun shadeTimeoutMs(detailed: Boolean, detailsMinutes: Int): Long =
        AlertText.timeoutMs(!detailed, HeldWindow.WINDOW_MS, detailsMinutes)

    /** The watchdog for a job: [ARRIVAL_WATCHDOG_MS] on arrival, [WATCHDOG_MS] for a Parse tap. */
    fun watchdogMs(arrival: Boolean): Long = if (arrival) ARRIVAL_WATCHDOG_MS else WATCHDOG_MS

    /** The entry arguments: the held id, plus [ARRIVAL_ARG] for a parse started on arrival. */
    fun entryArgs(id: String, arrival: Boolean): List<String> = if (arrival) listOf(id, ARRIVAL_ARG) else listOf(id)

    /**
     * Milliseconds from [nowMs] to the one repeat of the Tap Parse alert of a message that arrived at [arrivedAtMs]
     * (both elapsed-realtime), or null when it is too late for a repeat.
     */
    fun arrivalRepeatDelayMs(arrivedAtMs: Long, nowMs: Long): Long? {
        val at = maxOf(arrivedAtMs + ARRIVAL_REPEAT_AT_MS, nowMs + ARRIVAL_REPEAT_MIN_GAP_MS)
        return if (at > arrivedAtMs + ARRIVAL_REPEAT_LATEST_MS) null else at - nowMs
    }

    /** At most this many taps wait behind the running one; more are left held. */
    const val MAX_WAIT = 5

    /** Minimum gap between two engine starts. */
    const val MIN_START_INTERVAL_MS = 250L

    /** At most this many accepted taps in [RATE_WINDOW_MS]; more are left held. */
    const val MAX_STARTS = 10
    const val RATE_WINDOW_MS = 60_000L

    /** Parse needs the Read switch, the CURRENT consent, the SMS permission (all in [captureOk]) AND the Parse switch. */
    fun mayParse(captureOk: Boolean, parseOn: Boolean): Boolean = captureOk && parseOn

    /**
     * An ack (the held copy is deleted) is allowed only when the generation Dart wrote under is still
     * the current one and Parse is still allowed. Anything unknown (null) is not allowed.
     */
    fun ackAllowed(dartGeneration: Long?, currentGeneration: Long?, mayAct: Boolean): Boolean =
        mayAct && dartGeneration != null && currentGeneration != null && dartGeneration == currentGeneration

    /** The `generation` argument of ackHeld, or null when missing or not a number. */
    fun generationArg(args: Any?): Long? {
        if (args !is Map<*, *>) return null
        val g = args["generation"]
        return if (g is Number) g.toLong() else null
    }

    /** The `outcome` argument of done, or null. */
    fun outcomeArg(args: Any?): String? {
        if (args !is Map<*, *>) return null
        val o = args["outcome"]
        return if (o is String) o else null
    }

    /** The `waiting` count of done: 0 to 9999, 0 when missing or odd. A number only, never content. */
    fun waitingArg(args: Any?): Int {
        if (args !is Map<*, *>) return 0
        val w = args["waiting"]
        if (w !is Number) return 0
        val n = w.toLong()
        return if (n < 0L) 0 else if (n > 9999L) 9999 else n.toInt()
    }

    /**
     * The `queuedAirtimeCents` argument of done: the amount of an airtime item the app will add on its
     * own, or null when missing, negative or odd. A number only, never content.
     */
    fun queuedCentsArg(args: Any?): Long? {
        if (args !is Map<*, *>) return null
        val q = args["queuedAirtimeCents"]
        if (q !is Number) return null
        val n = q.toLong()
        return if (n < 0L || n > 100_000_000_000L) null else n
    }

    /**
     * The `askCategoryId` argument of done: the category an Ask first hint offers for the item just parsed, or
     * null when missing, not positive or odd. A number only, never content.
     */
    fun askCategoryArg(args: Any?): Long? {
        if (args !is Map<*, *>) return null
        val a = args["askCategoryId"]
        if (a !is Number) return null
        val n = a.toLong()
        return if (n < 1L || n > 2_000_000_000L) null else n
    }

    /** What the Dart side reports at the end. Dart mirror: kBackgroundOutcomeCodes (a test pins the codes). */
    enum class Outcome(val code: String) {
        PARSED("parsed"),
        DUPLICATE("duplicate"),
        UNREADABLE("unreadable"),
        GONE("gone"),
        NOT_SAVED("not_saved"),
        FULL("full"),
        STALE("stale"),
        ERROR("error"),
        WATCHDOG("watchdog"),

        /** 0.2.3 F1: the arrival peek found a person who is not parsed on arrival; nothing stored, nothing acked. */
        SUGGESTED("suggested"),
    }

    /** The outcome for a code from Dart; anything unknown is [Outcome.ERROR]. */
    fun outcomeOf(code: String?): Outcome = Outcome.values().firstOrNull { it.code == code } ?: Outcome.ERROR

    /**
     * What the notification does for each outcome. [SHOW_READY] (0.2.3 F1): the normal "Tap Parse" alert on the
     * pop-up channel (Notifier.post), the message stays held.
     */
    enum class Effect { SHOW_PARSED, SHOW_COULD_NOT_READ, CANCEL, LEAVE, SHOW_READY }

    /** A Parse TAP (the user is watching). */
    fun effectOf(o: Outcome): Effect = when (o) {
        Outcome.PARSED, Outcome.DUPLICATE -> Effect.SHOW_PARSED
        Outcome.UNREADABLE -> Effect.SHOW_COULD_NOT_READ
        Outcome.GONE, Outcome.STALE -> Effect.CANCEL
        // not saved, queue full, error, watchdog: the notification stays as it was and the message stays held.
        // (SUGGESTED is only ever sent for an arrival; should a tap get it, it is left the same way.)
        Outcome.NOT_SAVED, Outcome.FULL, Outcome.ERROR, Outcome.WATCHDOG, Outcome.SUGGESTED -> Effect.LEAVE
    }

    /**
     * 0.2.3 F1: a parse started ON ARRIVAL (no alert is up yet). Parsed: the result alert (question, queued or
     * Parsed line). Duplicate (a code the user just undid, or one already waiting), gone, stale: no alert. Everything
     * else (the peek said Suggested, unreadable, not saved, queue full, error, watchdog): the Tap Parse pop-up, the
     * message stays held, so no arrival is ever silent.
     */
    fun arrivalEffect(o: Outcome): Effect = when (o) {
        Outcome.PARSED -> Effect.SHOW_PARSED
        Outcome.DUPLICATE, Outcome.GONE, Outcome.STALE -> Effect.CANCEL
        Outcome.SUGGESTED, Outcome.UNREADABLE, Outcome.NOT_SAVED, Outcome.FULL, Outcome.ERROR, Outcome.WATCHDOG -> Effect.SHOW_READY
    }

    /** The effect table for a job: [arrivalEffect] on arrival, [effectOf] for a Parse tap. */
    fun effectFor(o: Outcome, arrival: Boolean): Effect = if (arrival) arrivalEffect(o) else effectOf(o)
}

/**
 * One engine at a time. Pure bookkeeping (ids and times in milliseconds); the runner owns the engines.
 * [submit] says what to do with a tap; [finish] ends the running one and names the next.
 */
internal class ParseScheduler(
    private val maxWait: Int = ParsePolicy.MAX_WAIT,
    private val minIntervalMs: Long = ParsePolicy.MIN_START_INTERVAL_MS,
    private val maxStarts: Int = ParsePolicy.MAX_STARTS,
    private val windowMs: Long = ParsePolicy.RATE_WINDOW_MS,
) {
    enum class Admit { START, QUEUED, DUPLICATE, WAIT_FULL, RATE_LIMITED }

    private var running: String? = null
    private val waiting = ArrayDeque<String>()
    private val accepted = ArrayDeque<Long>()
    private var lastStartMs: Long = Long.MIN_VALUE / 4

    val runningId: String? get() = running
    val waitingCount: Int get() = waiting.size

    fun submit(id: String, nowMs: Long): Admit {
        if (id == running || waiting.contains(id)) return Admit.DUPLICATE
        while (accepted.isNotEmpty() && nowMs - accepted.first() >= windowMs) accepted.removeFirst()
        if (accepted.size >= maxStarts) return Admit.RATE_LIMITED
        if (running != null) {
            if (waiting.size >= maxWait) return Admit.WAIT_FULL
            accepted.addLast(nowMs)
            waiting.addLast(id)
            return Admit.QUEUED
        }
        accepted.addLast(nowMs)
        running = id
        return Admit.START
    }

    /** Milliseconds to wait before the running job's engine may start (the minimum gap between starts). */
    fun startDelayMs(nowMs: Long): Long {
        val wait = lastStartMs + minIntervalMs - nowMs
        return if (wait < 0L) 0L else wait
    }

    fun markStarted(nowMs: Long) {
        lastStartMs = nowMs
    }

    /** Ends the running job [id] (a second call, or another id, does nothing) and returns the next id, now running, or null. */
    fun finish(id: String): String? {
        if (id != running) return null
        running = waiting.removeFirstOrNull()
        return running
    }
}

/**
 * The Parse button's claim, with ONE retry. The app's own list can hold the same claim for a moment while it
 * reads a held message to describe it; a tap that lands then must not be dropped. [run] tries the claim; when
 * it is busy it asks [later] to run the second try after [WAIT_MS] (the caller must not block its thread while
 * it waits, the app's release call needs that thread); if that is busy too it gives up, exactly as before.
 * Never more than two tries. Pure: no Android class, so ParseSelfCheck can run it.
 */
internal object ClaimRetry {
    /** The one wait before the one retry. */
    const val WAIT_MS = 150L

    fun run(claim: () -> Boolean, later: (Long, () -> Unit) -> Unit, onClaimed: () -> Unit, onGaveUp: () -> Unit) {
        if (claim()) {
            onClaimed()
            return
        }
        later(WAIT_MS) { if (claim()) onClaimed() else onGaveUp() }
    }
}
