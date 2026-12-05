package app.mmogo.autoread

/** Plain-JVM check of AlertText (0.2.0 S10), run by tool/kotlin_selfcheck/run.ps1. Invented messages only. */
internal object AlertTextSelfCheck {
    fun runAll(): List<String> {
        val fails = ArrayList<String>()
        fun check(name: String, ok: Boolean) {
            if (!ok) fails.add(name)
        }
        val gt = "M-Pesa message received"
        val gx = "An M-Pesa message is waiting. Tap to parse it."

        // The default is Generic (binding until the Judge note J1 is signed).
        check("withdrawal alert names the agent, no number", AlertText.details("TFX2WLK013 Confirmed. on 2/12/26 at 9:40 AM Withdraw Ksh500.00 from 123456 - AGENT SHOP New M-PESA balance is Ksh100.00. Transaction cost, Ksh29.00.", true)?.title == "Withdrew Ksh 500 from AGENT SHOP")
        check("glued withdrawal alert", AlertText.details("ABC1D2E3F4 Confirmed.on 8/10/26 at 9:15 AMWithdraw Ksh2,000.00 from 1234567 - SAMPLE AGENT NAME  New M-PESA balance is Ksh4,100.00.", true)?.title == "Withdrew Ksh 2,000 from SAMPLE AGENT NAME")
        check("default is Generic", AlertText.DEFAULT_SHOW_DETAILS == false)
        check("bridge state default is Generic", BridgeLogic.stateResult(false, false, false, 0)["alertDetails"] == false)

        // J1 B3: only a details alert times out early; a generic one keeps the held window.
        check("details timeout is 15 min", AlertText.DETAILS_TIMEOUT_MS == 900_000L)
        check("details alert gets the short timeout", AlertText.timeoutMs(false, HeldWindow.WINDOW_MS) == 900_000L)
        check("generic alert keeps the held window", AlertText.timeoutMs(true, HeldWindow.WINDOW_MS) == HeldWindow.WINDOW_MS)
        check("state absent flag defaults false and carries", BridgeLogic.stateResult(false, false, false, 0)["alertDetailsAbsent"] == false &&
            BridgeLogic.stateResult(false, false, false, 0, alertDetailsAbsent = true)["alertDetailsAbsent"] == true)

        val sent = "ZZ11AA22BB Confirmed. Ksh500.00 sent to JANE WANJIKU 0700000001 on 3/11/26 at 10:15 AM. New M-PESA balance is Ksh9,999.00. Transaction cost, Ksh7.00."
        val paid = "ZZ11AA22BC Confirmed. Ksh1,250.50 paid to KPLC PREPAID. on 3/11/26 at 11:00 AM.New M-PESA balance is Ksh8,000.00."
        val recv = "ZZ11AA22BD Confirmed.You have received Ksh2,000.00 from JOHN DOE 0700000002 on 3/11/26 at 12:00 PM  New M-PESA balance is Ksh12,000.00."
        val air = "ZZ11AA22BE confirmed. You bought Ksh50.00 of airtime on 3/11/26 at 1:00 PM.New M-PESA balance is Ksh100.00."

        // Generic mode never reads the body.
        val g = AlertText.choose(false, sent, true, gt, gx)
        check("generic mode keeps generic words", g.generic && g.title == gt && g.text == gx)

        val d1 = AlertText.choose(true, sent, true, gt, gx)
        check("sent title (got ${d1.title})", d1.title == "Sent Ksh 500 to JANE WANJIKU" && !d1.generic)
        check("sent second line, parse on", d1.text == AlertText.DETAILS_LINE_PARSE)
        check("sent second line, parse off", AlertText.choose(true, sent, false, gt, gx).text == AlertText.DETAILS_LINE_OPEN)
        // 0.2.3 F2: the currency word may be KSH or KES (a real KCB text wrote KSH50.00).
        val sentUpper = sent.replace("Ksh", "KSH")
        val dU = AlertText.choose(true, sentUpper, true, gt, gx)
        check("KSH sent title (got ${dU.title})", dU.title == "Sent Ksh 500 to JANE WANJIKU")
        val dK = AlertText.choose(true, sent.replace("Ksh", "KES "), true, gt, gx)
        check("KES sent title (got ${dK.title})", dK.title == "Sent Ksh 500 to JANE WANJIKU")
        check("withdraw KES is tracked", SmsReceiverLogic.trackedKind("ZZ11AA22BF Confirmed.on 3/11/26 at 2:00 PMWithdraw KES500.00 from 123456 - TEST AGENT New M-PESA balance is KES9.00. Transaction cost, KES29.00."))
        check("withdraw KSH is tracked", SmsReceiverLogic.trackedKind("ZZ11AA22BG Confirmed.on 3/11/26 at 2:00 PMWithdraw KSH500.00 from 123456 - TEST AGENT"))
        val d2 = AlertText.choose(true, paid, true, gt, gx)
        check("paid title (got ${d2.title})", d2.title == "Paid Ksh 1,250.50 to KPLC PREPAID")
        val d3 = AlertText.choose(true, recv, true, gt, gx)
        check("received title (got ${d3.title})", d3.title == "Received Ksh 2,000 from JOHN DOE")
        val d4 = AlertText.choose(true, air, true, gt, gx)
        check("airtime title (got ${d4.title})", d4.title == "Bought airtime Ksh 50")

        // No code, phone number, balance or fee ever reaches the text.
        for (b in listOf(sent, paid, recv, air)) {
            val t = AlertText.choose(true, b, true, gt, gx)
            val all = t.title + " " + t.text
            check("no code in: $all", !all.contains("ZZ11AA22"))
            check("no phone in: $all", !Regex("[0-9]{7,}").containsMatchIn(all))
            check("no balance in: $all", !all.contains("balance", true) && !all.contains("9,999") && !all.contains("12,000") && !all.contains("8,000"))
        }

        // A locked phone gets Generic even with details on.
        val lk = AlertText.choose(true, sent, true, gt, gx, deviceLocked = true)
        check("locked phone is generic", lk.generic && lk.title == gt && lk.text == gx)
        check("unlocked phone still gets details", !AlertText.choose(true, sent, true, gt, gx, deviceLocked = false).generic)

        // Unrecognised, empty or missing body falls back to Generic, even with details on.
        for (b in listOf<String?>(null, "", "hello", "Fuliza M-PESA limit is Ksh 3,000", "Ksh 500 something else")) {
            val t = AlertText.choose(true, b, true, gt, gx)
            check("fallback generic for '$b'", t.generic && t.title == gt && t.text == gx)
        }
        // A very long name is cut.
        val longName = "ZZ11 Confirmed. Ksh10.00 sent to " + "A".repeat(80) + " 0700000003 on 3/11/26"
        check("long name cut", AlertText.choose(true, longName, true, gt, gx).title.length <= "Sent Ksh 10 to ".length + 30)
        check("money 5 digits", AlertText.money("12345.5") == "Ksh 12,345.5")

        // 0.2.3 A4: the title never ends mid-word and keeps the kind, amount and the name's start; every kind.
        val longBiz = "NAIROBI WATER AND SEWERAGE COMPANY LIMITED"
        val acct = "ACC" + "1234567890123456789"
        val tails = " on 3/11/26 at 10:15 AM. New M-PESA balance is Ksh9,999.00. Transaction cost, Ksh7.00."
        val paybill = "ZZ11AA22BH Confirmed. Ksh1,200.00 sent to DSTV KENYA Paybill AC for account $acct$tails"
        val pb = AlertText.choose(true, paybill, true, gt, gx)
        check("paybill title whole (got ${pb.title})", pb.title == "Sent Ksh 1,200 to DSTV KENYA Paybill AC" && !pb.generic)
        val pbLong = AlertText.choose(true, "ZZ11AA22BJ Confirmed. Ksh1,200.00 sent to $longBiz for account $acct$tails", true, gt, gx)
        check("paybill long name cut at a word (got ${pbLong.title})",
            pbLong.title == "Sent Ksh 1,200 to NAIROBI WATER AND SEWERAGE…" && pbLong.title.startsWith("Sent Ksh 1,200 to "))
        val bg = AlertText.choose(true, "ZZ11AA22BK Confirmed. Ksh350.00 paid to $longBiz. on 3/11/26 at 11:00 AM.New M-PESA balance is Ksh1.00.", true, gt, gx)
        check("buy goods long name cut at a word (got ${bg.title})", bg.title == "Paid Ksh 350 to NAIROBI WATER AND SEWERAGE…")
        val pochi = AlertText.choose(true, "ZZ11AA22BL Confirmed. Ksh80.00 sent to $longBiz on 3/11/26 at 10:15 AM.", true, gt, gx)
        check("pochi/send money long name cut at a word (got ${pochi.title})", pochi.title == "Sent Ksh 80 to NAIROBI WATER AND SEWERAGE…")
        val rc = AlertText.choose(true, "ZZ11AA22BM Confirmed.You have received Ksh900.00 from $longBiz 0700000009 on 3/11/26 at 12:00 PM", true, gt, gx)
        check("received long name cut at a word (got ${rc.title})", rc.title == "Received Ksh 900 from NAIROBI WATER AND SEWERAGE…")
        val oneWord = AlertText.choose(true, "ZZ11 Confirmed. Ksh10.00 sent to " + "B".repeat(60) + " on 3/11/26", true, gt, gx)
        check("one very long word gets an ellipsis (got ${oneWord.title})", oneWord.title == "Sent Ksh 10 to " + "B".repeat(29) + "…")
        check("short name is untouched", AlertText.cutAtWord("JANE WANJIKU", 30) == "JANE WANJIKU")
        check("cut exactly on a space", AlertText.cutAtWord("ABCDEFGHIJ ABCDEFGHIJ ABCDEFGHI KLMNOP", 30) == "ABCDEFGHIJ ABCDEFGHIJ…")
        check("account clause with a/c is dropped", AlertText.choose(true, "ZZ11 Confirmed. Ksh5.00 sent to KPLC PREPAID for a/c 1234 on 3/11/26", true, gt, gx).title == "Sent Ksh 5 to KPLC PREPAID")
        check("a name like ACCESS BANK is kept", AlertText.choose(true, "ZZ11 Confirmed. Ksh5.00 sent to ACCESS BANK on 3/11/26", true, gt, gx).title == "Sent Ksh 5 to ACCESS BANK")
        for (t in listOf(pb, pbLong, bg, pochi, rc, oneWord)) {
            check("title never shows the account: ${t.title}", !t.title.contains("ACC1") && !t.title.contains("account", true) && t.title.length <= 60)
        }
        // Airtime has no name; withdrawal and Fuliza are not summarised (Generic), so there is nothing to cut.
        check("airtime title short", AlertText.choose(true, air, true, gt, gx).title == "Bought airtime Ksh 50")
        val wd = AlertText.choose(true, "ZZ11AA22BN Confirmed.on 3/11/26 at 2:00 PMWithdraw Ksh500.00 from 123456 - " + "LONG AGENT NAME ".repeat(5) + "New M-PESA balance is Ksh9.00.", true, gt, gx)
        check("withdrawal now names the agent, cut short (got ${wd.title})", !wd.generic && wd.title.startsWith("Withdrew Ksh 500 from LONG AGENT") && wd.title.length <= 60)
        val fz = AlertText.choose(true, "ZZ11AA22BP Confirmed. Fuliza M-PESA amount is Ksh 300.00. Total Fuliza outstanding is Ksh 300.00. Pay Ksh 5.00 to " + "LONG BUSINESS ".repeat(5), true, gt, gx)
        check("fuliza stays generic or short (got ${fz.title})", fz.generic || fz.title.length <= 60)

        // 0.2.3 A5: the Parsed line is about THIS item first; a count only for OTHER items.
        check("parsed: this item only", AlertText.parsedText(1, null, true) == "Parsed. Choose a category.")
        check("parsed: count unknown (0)", AlertText.parsedText(0, null, true) == "Parsed. Choose a category.")
        check("parsed: one other", AlertText.parsedText(2, null, true) == "Parsed. Choose a category. 1 other is waiting.")
        check("parsed: several others", AlertText.parsedText(5, null, false) == "Parsed. Choose a category. 4 others are waiting.")
        check("parsed: no digit when alone", AlertText.parsedText(1, null, false).none { it.isDigit() })
        check("parsed: never says N waiting for a category", !AlertText.parsedText(3, null, true).contains("waiting for a category"))
        check("parsed: ordinary keeps buttons", AlertText.parsedHasButtons(1, null))
        check("queued, details, none waiting", AlertText.parsedText(0, 1000, true) == "Parsed. Ksh 10 airtime is queued for recording.")
        check("queued, generic hides amount", AlertText.parsedText(0, 1000, false) == "Parsed. Your airtime is queued for recording.")
        check("queued, generic, none waiting has no digit", AlertText.parsedText(0, 1000, false).none { it.isDigit() })
        check("queued with others", AlertText.parsedText(2, 1000, true) == "Parsed. Ksh 10 airtime is queued for recording. 2 others are waiting.")
        check("queued with one other", AlertText.parsedText(1, 1000, true) == "Parsed. Ksh 10 airtime is queued for recording. 1 other is waiting.")
        check("queued, one waiting generic", AlertText.parsedText(1, 550, false).startsWith("Parsed. Your airtime is queued for recording."))
        check("queued amount with cents", AlertText.parsedText(0, 12550, true) == "Parsed. Ksh 125.50 airtime is queued for recording.")
        check("queued, none waiting: no buttons", !AlertText.parsedHasButtons(0, 1000))
        check("queued, some waiting: buttons", AlertText.parsedHasButtons(2, 1000))
        check("queued arg", ParsePolicy.queuedCentsArg(mapOf("queuedAirtimeCents" to 1000)) == 1000L)
        check("queued arg missing", ParsePolicy.queuedCentsArg(mapOf("waiting" to 1)) == null)
        check("queued arg negative", ParsePolicy.queuedCentsArg(mapOf("queuedAirtimeCents" to -1)) == null)
        check("queued arg string", ParsePolicy.queuedCentsArg(mapOf("queuedAirtimeCents" to "10")) == null)
        return fails
    }
}
