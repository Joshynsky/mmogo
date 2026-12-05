package app.mmogo.autoread

/**
 * 0.2.3 H2: PURE (no Android types, checked on a plain JVM by tool/kotlin_selfcheck/RecordedAlertSelfCheck.kt). The
 * "Recorded ... Undo" alert a background write leaves behind (hand-off to an app that is not in front, or the headless
 * writer), and the decision of what its Undo button does. The Android side is [RecordedNotifier]; the line is [SharedLine].
 *
 * Words (all SIGNED (PM 04-12-2026), the PM signs them): with "What alerts show" = details and an unlocked phone the title is
 * "Recorded Ksh 321 to LINE TESTER" and the text "Family/Friends. Tap Undo to remove it." (name and category only when
 * known); otherwise ([AlertText.generic] rule: details off, or the phone is locked) it says nothing about the entry.
 * Never the M-Pesa code, a phone number, the balance or the message text: only the amount, the plain name and the
 * category name Dart sent, and only in details mode.
 */
internal object RecordedAlert {
    /** Receiver action of the Undo button (our own non-exported receiver). */
    const val ACTION_UNDO = "app.mmogo.autoread.RECORDED_UNDO"

    /** The ledger row number (a Long) the alert's Undo removes. */
    const val EXTRA_ROW_ID = "app.mmogo.autoread.ROW_ID"

    // SIGNED (PM 04-12-2026): the button and the recorded alert.
    const val LABEL_UNDO = "Undo"
    const val TITLE_GENERIC = "Recorded an entry"
    const val TEXT_UNDO_HINT = "Tap Undo to remove it."

    // SIGNED (PM 04-12-2026): what replaces it once Undo was tapped. Same words as the in-app Undo for the first.
    const val TITLE_UNDONE = "Entry removed"
    const val TEXT_UNDONE = "Moved to Recently deleted. You can restore it there within 1 hour."
    const val TITLE_GONE = "Nothing to undo"
    const val TEXT_GONE = "That entry was already removed."
    const val TITLE_OPEN_APP = "Could not undo from here"
    const val TEXT_OPEN_APP = "Open mmogo to remove it."

    private const val MAX_NAME = 30
    private const val MAX_CATEGORY = 30

    /** What the background wrote, as Dart reports it (lib/autoread/line/recorded_notice.dart). */
    data class Notice(
        val rowId: Long,
        val amountCents: Long,
        val automatic: Boolean,
        val name: String?,
        val category: String?,
    ) {
        /** A row number and an amount only; anything else means "do not post" (nothing is invented). */
        fun isValid(): Boolean = rowId > 0 && amountCents > 0
    }

    /** The recorded alert's words; [AlertText.Text.generic] is true when no detail was used. */
    fun recordedText(n: Notice, showDetails: Boolean, deviceLocked: Boolean): AlertText.Text {
        if (!showDetails || deviceLocked) return AlertText.generic(TITLE_GENERIC, TEXT_UNDO_HINT)
        val amount = AlertText.money(AlertText.centsToRaw(n.amountCents))
        val name = plain(n.name, MAX_NAME)
        val category = plain(n.category, MAX_CATEGORY)
        val title = if (name != null) "Recorded $amount to $name" else "Recorded $amount"
        val text = if (category != null) "$category. $TEXT_UNDO_HINT" else TEXT_UNDO_HINT
        return AlertText.Text(title, text, false)
    }

    /** Every word that holds a digit or a mask star is dropped (no number is ever shown), then cut at a whole word. */
    internal fun plain(raw: String?, max: Int): String? {
        val words = raw?.trim()?.split(Regex("\\s+"))?.filter { it.isNotEmpty() && it.none { c -> c.isDigit() || c == '*' } }
        val joined = words?.joinToString(" ")
        if (joined.isNullOrEmpty()) return null
        return AlertText.cutAtWord(joined, max)
    }

    /**
     * How long the alert stays: the "Hide details after" minutes when it carries details, the held window when generic
     * (the other alerts' rule, [ParsePolicy.shadeTimeoutMs]; 0 = Never = no timeout).
     */
    fun timeoutMs(text: AlertText.Text, detailsMinutes: Int): Long = ParsePolicy.shadeTimeoutMs(!text.generic, detailsMinutes)

    // ------------------------------------------------------------------ the Undo button

    /** What an Undo tap does, from the shared line's decision ([LineGate.bgAcquire]); the same three answers as a queued entry. */
    enum class UndoPlan { HAND_OFF_TO_APP, WRITE_HEADLESS, LEAVE_AND_OPEN_APP }

    fun undoPlan(d: LineGate.Decision): UndoPlan =
        when (d) {
            LineGate.Decision.HAND_OFF -> UndoPlan.HAND_OFF_TO_APP
            LineGate.Decision.WRITE_ALONE -> UndoPlan.WRITE_HEADLESS
            LineGate.Decision.QUEUE -> UndoPlan.LEAVE_AND_OPEN_APP
        }

    /** What replaces the alert after an Undo. */
    enum class FollowUp { UNDONE, GONE, OPEN_APP }

    /**
     * The answer of the app (hand-off) or the headless writer: "done" = the row was moved to Recently deleted; "gone" =
     * it already was (or no such row): nothing changed; anything else (late, error, no answer, closed) = nothing
     * is known to have changed: say so and leave it to the app. Never claims a removal that was not confirmed.
     */
    fun followUp(answer: String?): FollowUp =
        when (answer) {
            "done" -> FollowUp.UNDONE
            "gone" -> FollowUp.GONE
            else -> FollowUp.OPEN_APP
        }

    fun followUpTitle(f: FollowUp): String =
        when (f) {
            FollowUp.UNDONE -> TITLE_UNDONE
            FollowUp.GONE -> TITLE_GONE
            FollowUp.OPEN_APP -> TITLE_OPEN_APP
        }

    fun followUpText(f: FollowUp): String =
        when (f) {
            FollowUp.UNDONE -> TEXT_UNDONE
            FollowUp.GONE -> TEXT_GONE
            FollowUp.OPEN_APP -> TEXT_OPEN_APP
        }

    /**
     * In-process memory (the gate's own life: one per process) that keeps one alert per entry and one Undo per entry:
     *  - [firstPost]: true once per held id (a repeat report, e.g. a late duplicate, posts nothing);
     *  - [beginUndo]: true when no Undo of this id is running and none finished (a second tap does nothing);
     *  - [endUndo]: [settled] true = the Undo is finished (done or gone): later taps are ignored; false = it could not
     *    be done (the alert said so): a new try is allowed.
     * A second process (after a kill) starts with an empty memory; the row itself then answers "gone" (Dart).
     */
    class Memory {
        private val posted = HashSet<String>()
        private val running = HashSet<String>()
        private val settled = HashSet<String>()

        @Synchronized
        fun firstPost(id: String): Boolean = posted.add(id)

        @Synchronized
        fun beginUndo(id: String): Boolean {
            if (id in settled || id in running) return false
            running.add(id)
            return true
        }

        @Synchronized
        fun endUndo(id: String, settled: Boolean) {
            running.remove(id)
            if (settled) this.settled.add(id)
        }
    }
}
