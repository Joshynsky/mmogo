package app.mmogo.autoread

/**
 * §AUTOREAD.ALERTTEXT (0.2.0 S10). Pure (no Android classes): what the "a message is ready"
 * alert may say. Two modes, chosen by the "What alerts show" setting:
 *  - Generic (the fallback when nothing is stored, and what an alert posted on a locked phone gets): no amount, no name.
 *  - Show details: one short line (kind, amount, and the other party's name). Never the M-Pesa
 *    code, a phone number, the balance, a fee or the rest of the body.
 * The stored-absent fallback stays Generic; a new consent writes the choice explicitly (J1 B1).
 * A body that is not recognised falls back to Generic, and so does any alert posted while the phone is
 * locked. Nothing here logs.
 */
internal object AlertText {
    /** "What alerts show": false = Generic. Do NOT change without a signed J1 (a test pins this). */
    const val DEFAULT_SHOW_DETAILS = false

    private const val MAX_NAME = 30

    /** A details alert goes away after this long (PM 12-11-2026, J1 B3); the held message itself stays. */
    const val DETAILS_TIMEOUT_MS: Long = 15L * 60L * 1000L

    /** "Hide details after" choices in minutes; 0 = Never (PM 19-11-2026). Default 15. */
    val DETAILS_MINUTES_CHOICES: List<Int> = listOf(0, 5, 15, 30, 60)
    const val DETAILS_MINUTES_DEFAULT = 15

    /** [minutes] if it is one of the offered choices, else the default. */
    fun cleanMinutes(minutes: Int?): Int =
        if (minutes != null && minutes in DETAILS_MINUTES_CHOICES) minutes else DETAILS_MINUTES_DEFAULT

    /**
     * The notification timeout: a details alert gets the chosen minutes ([detailsMinutes]; 0 = Never gives 0 = no
     * timeout), a generic one keeps [heldWindowMs]. The alert only: the held message's own window is not touched.
     */
    fun timeoutMs(generic: Boolean, heldWindowMs: Long, detailsMinutes: Int = DETAILS_MINUTES_DEFAULT): Long =
        if (generic) heldWindowMs else cleanMinutes(detailsMinutes) * 60L * 1000L

    /** [title] and [text] of one alert; [generic] is true when no detail was used. */
    data class Text(val title: String, val text: String, val generic: Boolean)

    // WORDING-DRAFT (details mode second line); the generic words live in strings.xml.
    const val DETAILS_LINE_PARSE = "Tap Parse to record it."
    const val DETAILS_LINE_OPEN = "Tap to open mmogo."

    private val amountRe = Regex("""\b(?:Ksh|Kes)\.?\s?([0-9][0-9,]*(?:\.[0-9]{1,2})?)""", RegexOption.IGNORE_CASE)
    private val sentRe = Regex("""\bsent to\s+(.+?)(?=\s+\+?[0-9]{7,}|\s+on\s+[0-9]|\.\s|\.$|$)""", RegexOption.IGNORE_CASE)
    private val paidRe = Regex("""\bpaid to\s+(.+?)(?=\.\s|\.$|\s+on\s+[0-9]|$)""", RegexOption.IGNORE_CASE)
    private val fromRe = Regex("""\breceived\s+(?:Ksh|Kes)\.?\s?[0-9][0-9,]*(?:\.[0-9]{1,2})?\s+from\s+(.+?)(?=\s+\+?[0-9]{7,}|\s+on\s+[0-9]|\.\s|\.$|$)""", RegexOption.IGNORE_CASE)
    // 0.2.3: "Withdraw Ksh500.00 from 123456 - AGENT SHOP" (the agent number is never shown, the name is).
    private val withdrawRe = Regex("""withdraw\s+(?:Ksh|Kes)\.?\s?[0-9][0-9,]*(?:\.[0-9]{1,2})?\s+from\s+(?:[0-9]+\s*-\s*)?(.+?)(?=\s+New\s+M-PESA|\.\s|\.$|$)""", RegexOption.IGNORE_CASE)
    private val airtimeRe = Regex("""\bbought\s+(?:Ksh|Kes)\.?\s?[0-9][0-9,]*(?:\.[0-9]{1,2})?\s+of\s+airtime""", RegexOption.IGNORE_CASE)

    /** The Generic alert: the words from strings.xml, passed in so this file stays Android-free. */
    fun generic(title: String, text: String) = Text(title, text, true)

    /**
     * The Show-details alert for [body], or null when the body is not a shape we can summarise
     * (the caller then uses Generic). [parseOn] picks the second line.
     */
    fun details(body: String, parseOn: Boolean): Text? {
        val amount = amountRe.find(body)?.groupValues?.get(1)?.let(::money) ?: return null
        val second = if (parseOn) DETAILS_LINE_PARSE else DETAILS_LINE_OPEN
        val title = when {
            airtimeRe.containsMatchIn(body) -> "Bought airtime $amount"
            withdrawRe.containsMatchIn(body) -> name(withdrawRe.find(body))?.let { "Withdrew $amount from $it" }
            fromRe.containsMatchIn(body) -> name(fromRe.find(body))?.let { "Received $amount from $it" }
            sentRe.containsMatchIn(body) -> name(sentRe.find(body))?.let { "Sent $amount to $it" }
            paidRe.containsMatchIn(body) -> name(paidRe.find(body))?.let { "Paid $amount to $it" }
            else -> null
        } ?: return null
        return Text(title, second, false)
    }

    /** "500.00" -> "Ksh 500"; "1,250.50" -> "Ksh 1,250.50". */
    internal fun money(raw: String): String {
        val clean = raw.replace(",", "")
        val shown = if (clean.endsWith(".00") || clean.endsWith(".0")) clean.substringBefore('.') else clean
        val dot = shown.indexOf('.')
        val whole = if (dot >= 0) shown.substring(0, dot) else shown
        val frac = if (dot >= 0) shown.substring(dot) else ""
        val grouped = whole.reversed().chunked(3).joinToString(",").reversed()
        return "Ksh $grouped$frac"
    }

    private fun name(m: MatchResult?): String? {
        val n = m?.groupValues?.get(1)?.trim()?.replace(Regex("\\s+"), " ") ?: return null
        // 0.2.3 A4: a Paybill text reads "sent to NAME for account 123456"; the account is never shown, so the
        // name ends where that clause starts.
        val named = accountClauseRe.replace(n, "").trim()
        if (named.isEmpty()) return null
        return cutAtWord(named, MAX_NAME)
    }

    private val accountClauseRe = Regex("""\s+(?:for\s+)?(?:account|a/c|acc(?:ount)?\.?)(?:\s.*|$)""", RegexOption.IGNORE_CASE)

    /**
     * 0.2.3 A4: [s] whole when it fits in [max]; else cut at the last space (a whole-word name, then an ellipsis).
     * A single word longer than [max] is cut with an ellipsis too; the result is never longer than [max] and
     * never ends mid-word without the ellipsis showing it was cut.
     */
    internal fun cutAtWord(s: String, max: Int): String {
        if (s.length <= max) return s
        val room = s.substring(0, max - 1)
        val space = room.lastIndexOf(' ')
        // The cut falls inside a word unless the next character is a space.
        val head = if (s[max - 1] == ' ' ) room.trimEnd() else if (space > 0) room.substring(0, space).trimEnd() else room
        return head.trimEnd(',', '.', '-', '&') + "…"
    }

    // WORDING-DRAFT B (PM 12-11-2026, option A): the line after Parse on airtime the app will add
    // on its own. The amount is shown only in Show details mode (never on a locked phone).
    const val QUEUED_AMOUNT_SHOWN = "Parsed. %s airtime is queued for recording."
    const val QUEUED_AMOUNT_HIDDEN = "Parsed. Your airtime is queued for recording."

    /**
     * The text of the notification the Parse tap leaves behind. [queuedCents] is set only for airtime that
     * the app will add to your list on its own; that item is not part of [waiting], so [waiting] is all OTHER items.
     * With nothing else waiting the line is just the queued sentence; otherwise the others line follows it.
     *
     * 0.2.3 A5: the line is about THIS item first. [waiting] is the count of every waiting item and, when no airtime
     * is queued, it includes this one; so the ordinary line is "Parsed. Choose a category." and only when more
     * than this one waits does it add how many OTHERS wait (waiting - 1). One waiting (this item) shows no count.
     */
    fun parsedText(waiting: Int, queuedCents: Long?, showAmount: Boolean): String {
        if (queuedCents == null) return PARSED_CHOOSE + othersLine(waiting - 1)
        val first = if (showAmount) QUEUED_AMOUNT_SHOWN.format(money(centsToRaw(queuedCents))) else QUEUED_AMOUNT_HIDDEN
        return first + othersLine(waiting)
    }

    // WORDING-DRAFT A5 (PM signs): this item first, then how many other items wait.
    const val PARSED_CHOOSE = "Parsed. Choose a category."

    /** " 1 other is waiting." / " 3 others are waiting."; nothing for 0 or fewer. */
    internal fun othersLine(others: Int): String = when {
        others <= 0 -> ""
        others == 1 -> " 1 other is waiting."
        else -> " $others others are waiting."
    }

    /** True when the Parsed notification should offer Categorize now and Later (something waits for a category). */
    fun parsedHasButtons(waiting: Int, queuedCents: Long?): Boolean = queuedCents == null || waiting > 0

    internal fun centsToRaw(cents: Long): String = "${cents / 100}.${(cents % 100).toString().padStart(2, '0')}"

    /** The text an alert uses: details when asked for AND recognised, else Generic. The public (lock screen) text never calls this. */
    fun choose(
        showDetails: Boolean, body: String?, parseOn: Boolean, genericTitle: String, genericText: String,
        deviceLocked: Boolean = false,
    ): Text {
        // A locked phone always gets the generic words: the lock screen shows whatever was posted unless the
        // user has told Android to hide sensitive content, and the app cannot force that setting.
        if (showDetails && !deviceLocked && body != null) details(body, parseOn)?.let { return it }
        return generic(genericTitle, genericText)
    }
}
