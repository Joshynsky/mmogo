package app.mmogo.autoread

/**
 * 0.2.3 H2: plain-JVM checks of [RecordedAlert]: the words of the "Recorded ... Undo" alert (details / generic / locked),
 * its timeout (the other alerts' rule), what the Undo button does for each decision of the shared line, what replaces the
 * alert after Undo, and the once-per-entry memory (one alert, one Undo, a second tap does nothing). Invented data only.
 * Returns the names of the failed checks (empty = all pass); [count] is how many ran.
 */
object RecordedAlertSelfCheck {
    var count = 0
        private set

    fun runAll(): List<String> {
        val fails = ArrayList<String>()
        count = 0
        fun check(name: String, ok: Boolean) {
            count++
            if (!ok) fails.add(name)
        }
        fun notice(name: String? = "LINE TESTER", category: String? = "Family/Friends", auto: Boolean = true, cents: Long = 32100L) =
            RecordedAlert.Notice(rowId = 7L, amountCents = cents, automatic = auto, name = name, category = category)

        // --- words: details on, unlocked
        run {
            val t = RecordedAlert.recordedText(notice(), showDetails = true, deviceLocked = false)
            check("details: title is 'Recorded Ksh 321 to LINE TESTER'", t.title == "Recorded Ksh 321 to LINE TESTER")
            check("details: text is 'Family/Friends. Tap Undo to remove it.'", t.text == "Family/Friends. Tap Undo to remove it.")
            check("details: not generic", !t.generic)
            check("details: amount with cents and thousands", RecordedAlert.recordedText(notice(cents = 125050L), true, false).title == "Recorded Ksh 1,250.50 to LINE TESTER")
            check("details: no name -> amount only (airtime has no name)", RecordedAlert.recordedText(notice(name = null), true, false).title == "Recorded Ksh 321")
            check("details: no category -> hint only", RecordedAlert.recordedText(notice(category = null), true, false).text == "Tap Undo to remove it.")
            check("details: a name with a number drops that word", RecordedAlert.recordedText(notice(name = "Mama 0722123456 Mboga"), true, false).title == "Recorded Ksh 321 to Mama Mboga")
            check("details: a name that is only a number shows no name", RecordedAlert.recordedText(notice(name = "0722***456"), true, false).title == "Recorded Ksh 321")
            check("details: a long name is cut", RecordedAlert.recordedText(notice(name = "Wanjiku Njeri Mwangi Kamau Otieno"), true, false).title.length <= "Recorded Ksh 321 to ".length + 30)
        }
        // --- 0.2.3 H3: the airtime alert (no name: title is the amount only, text is the kind, button Undo)
        run {
            val my = RecordedAlert.recordedText(notice(name = null, category = "For myself", cents = 5000L), true, false)
            val ot = RecordedAlert.recordedText(notice(name = null, category = "For another number", cents = 5000L), true, false)
            check("airtime: title is 'Recorded Ksh 50'", my.title == "Recorded Ksh 50")
            check("airtime: text for myself is 'For myself. Tap Undo to remove it.'", my.text == "For myself. Tap Undo to remove it.")
            check("airtime: title for another number is 'Recorded Ksh 50'", ot.title == "Recorded Ksh 50")
            check("airtime: text for another number is 'For another number. Tap Undo to remove it.'", ot.text == "For another number. Tap Undo to remove it.")
            check("airtime: the button word is Undo", RecordedAlert.LABEL_UNDO == "Undo")
            val off = RecordedAlert.recordedText(notice(name = null, category = "For myself", cents = 5000L), false, false)
            val lk = RecordedAlert.recordedText(notice(name = null, category = "For myself", cents = 5000L), true, true)
            check("airtime: details off is generic (no amount, no kind)", off.generic && off.title == RecordedAlert.TITLE_GENERIC && !off.text.contains("myself") && !off.title.contains("50"))
            check("airtime: locked phone is generic (no amount, no kind)", lk.generic && lk.title == RecordedAlert.TITLE_GENERIC && !lk.text.contains("myself") && !lk.title.contains("50"))
        }
        // --- words: generic (details off, or a locked phone)
        run {
            val off = RecordedAlert.recordedText(notice(), showDetails = false, deviceLocked = false)
            val locked = RecordedAlert.recordedText(notice(), showDetails = true, deviceLocked = true)
            for ((n, t) in listOf("details off" to off, "locked" to locked)) {
                check("$n: generic title", t.title == RecordedAlert.TITLE_GENERIC)
                check("$n: generic text", t.text == RecordedAlert.TEXT_UNDO_HINT)
                check("$n: marked generic", t.generic)
                check("$n: no amount, name or category", !t.title.contains("321") && !t.text.contains("Family") && !t.title.contains("LINE") && !t.title.contains("Ksh"))
            }
        }
        // --- a notice that is not valid posts nothing
        check("invalid: row 0", !notice().copy(rowId = 0L).isValid())
        check("invalid: amount 0", !notice().copy(amountCents = 0L).isValid())
        check("valid: row and amount", notice().isValid())
        // --- timeout: the other alerts' rule (details = the chosen minutes, generic = the held window, 0 = never)
        run {
            val d = RecordedAlert.recordedText(notice(), true, false)
            val g = RecordedAlert.recordedText(notice(), false, false)
            check("timeout: details uses 'Hide details after' (15 min)", RecordedAlert.timeoutMs(d, 15) == 15L * 60_000L)
            check("timeout: details Never = 0 (no timeout)", RecordedAlert.timeoutMs(d, 0) == 0L)
            check("timeout: generic uses the held window", RecordedAlert.timeoutMs(g, 15) == HeldWindow.WINDOW_MS)
            check("timeout: same as the Parsed line's rule", RecordedAlert.timeoutMs(d, 30) == ParsePolicy.shadeTimeoutMs(true, 30))
        }
        // --- the Undo decision goes through the same three answers as a queued entry
        check("undo plan: app alive -> hand off to the app", RecordedAlert.undoPlan(LineGate.Decision.HAND_OFF) == RecordedAlert.UndoPlan.HAND_OFF_TO_APP)
        check("undo plan: no app engine -> headless writer", RecordedAlert.undoPlan(LineGate.Decision.WRITE_ALONE) == RecordedAlert.UndoPlan.WRITE_HEADLESS)
        check("undo plan: any doubt -> leave it and open the app", RecordedAlert.undoPlan(LineGate.Decision.QUEUE) == RecordedAlert.UndoPlan.LEAVE_AND_OPEN_APP)
        run {
            // Through the real gate: a live app (line open, engine reachable) never gets a writer beside it.
            val g = LineGate()
            g.appOpening { }
            g.setAppReachable(true)
            check("gate: live app -> hand off, no lock taken", RecordedAlert.undoPlan(g.bgAcquire()) == RecordedAlert.UndoPlan.HAND_OFF_TO_APP && !g.bgHeld)
            val back = LineGate() // Back pressed: engine gone, line still open
            back.appOpening { }
            check("gate: engine gone, line open -> leave it", RecordedAlert.undoPlan(back.bgAcquire()) == RecordedAlert.UndoPlan.LEAVE_AND_OPEN_APP && !back.bgHeld)
            val none = LineGate()
            check("gate: no app at all -> headless writer", RecordedAlert.undoPlan(none.bgAcquire()) == RecordedAlert.UndoPlan.WRITE_HEADLESS && none.bgHeld)
        }
        // --- what replaces the alert: only a confirmed answer claims a removal
        check("follow-up: done -> UNDONE", RecordedAlert.followUp("done") == RecordedAlert.FollowUp.UNDONE)
        check("follow-up: gone -> GONE (quiet 'already removed')", RecordedAlert.followUp("gone") == RecordedAlert.FollowUp.GONE)
        for (w in listOf("late", "closed", "failed", "", null)) {
            check("follow-up: '$w' never claims a removal", RecordedAlert.followUp(w) == RecordedAlert.FollowUp.OPEN_APP)
        }
        run {
            val all = RecordedAlert.FollowUp.values().toList()
            val texts = all.map { RecordedAlert.followUpTitle(it) + "|" + RecordedAlert.followUpText(it) }
            check("follow-up: three different texts", texts.toSet().size == 3)
            check("follow-up: none carries an amount", texts.none { it.contains("Ksh") })
            check("follow-up: the removed text says Recently deleted and 1 hour", RecordedAlert.TEXT_UNDONE.contains("Recently deleted") && RecordedAlert.TEXT_UNDONE.contains("1 hour"))
        }
        // --- the hand-off word 'gone' (an Undo of an already removed row)
        run {
            var r: HandOff.Result? = null
            HandOff { r = it }.answer("gone")
            check("handoff: 'gone' is its own result", r == HandOff.Result.GONE)
            var r2: HandOff.Result? = null
            HandOff { r2 = it }.answer("done")
            check("handoff: 'done' unchanged", r2 == HandOff.Result.DONE)
        }
        // --- once-per-entry memory
        run {
            val m = RecordedAlert.Memory()
            check("memory: first alert for an entry posts", m.firstPost("a"))
            check("memory: a repeat report for the same entry posts nothing", !m.firstPost("a"))
            check("memory: another entry posts", m.firstPost("b"))
            check("memory: first Undo starts", m.beginUndo("a"))
            check("memory: a second tap while running does nothing", !m.beginUndo("a"))
            m.endUndo("a", settled = true)
            check("memory: a tap after it finished does nothing", !m.beginUndo("a"))
            check("memory: another entry's Undo is independent", m.beginUndo("b"))
            m.endUndo("b", settled = false)
            check("memory: an Undo that could not be done may be tried again", m.beginUndo("b"))
        }
        // --- the action / extra names and the button label
        check("names: action and extra are ours", RecordedAlert.ACTION_UNDO.startsWith("app.mmogo.autoread.") && RecordedAlert.EXTRA_ROW_ID.startsWith("app.mmogo.autoread."))
        check("names: the button says Undo", RecordedAlert.LABEL_UNDO == "Undo")
        return fails
    }
}
