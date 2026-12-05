package app.mmogo.autoread

/** Plain-JVM check of PickLogic (0.2.3 F1b, the suggestion alert), run by tool/kotlin_selfcheck/run.ps1. Not part of the app. */
internal object PickSelfCheck {
    // Made-up ids and keys only.
    private const val ID = "0123456789abcdef0123456789abcdef"

    private fun item(type: String, rc: String?, rk: String?, sg: String, rl: String? = null): String {
        val parts = ArrayList<String>()
        parts.add("\"id\":\"$ID\"")
        parts.add("\"type\":\"$type\"")
        parts.add("\"amountCents\":1000")
        if (rl != null) parts.add("\"rl\":\"$rl\"")
        if (rc != null) parts.add("\"rc\":\"$rc\"")
        if (rk != null) parts.add("\"rk\":\"$rk\"")
        parts.add("\"sg\":$sg")
        return "{" + parts.joinToString(",") + "}"
    }

    fun runAll(): List<String> {
        val fails = ArrayList<String>()
        fun check(name: String, ok: Boolean) {
            if (!ok) fails.add(name)
        }

        // --- the mark value (Dart mirror kPickMarkTag / pickMarkValue)
        check("mark value", PickLogic.markValue(7L, 1700000000000L) == "pick:7:1700000000000")
        check("is pick mark", PickLogic.isPickMark("pick:7:1"))
        check("a Yes mark (number) is not a pick", !PickLogic.isPickMark(1700000000000L))
        check("an automatic mark is not a pick", !PickLogic.isPickMark(HardRuleLogic.autoMarkValue(1L)))
        check("null is not a pick", !PickLogic.isPickMark(null))

        // --- chipIds of done
        check("chips Int list", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(3, 5))) == listOf(3L, 5L))
        check("chips Long list", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(3L))) == listOf(3L))
        check("chips missing", PickLogic.chipIdsArg(mapOf("outcome" to "parsed")).isEmpty())
        check("chips not a list", PickLogic.chipIdsArg(mapOf("chipIds" to 3)).isEmpty())
        check("chips too many", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(1, 2, 3))).isEmpty())
        check("chips zero", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(0))).isEmpty())
        check("chips negative", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(-4))).isEmpty())
        check("chips decimal", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(2.0))).isEmpty())
        check("chips text", PickLogic.chipIdsArg(mapOf("chipIds" to listOf("2"))).isEmpty())
        check("chips repeat", PickLogic.chipIdsArg(mapOf("chipIds" to listOf(2, 2))).isEmpty())
        check("chips not a map", PickLogic.chipIdsArg(listOf(2)).isEmpty())
        // the one button is the most used = the LAST (the in-app chip order, most used on the right)
        check("top chip is the last", PickLogic.topChip(listOf(3L, 5L)) == 5L)
        check("top chip of one", PickLogic.topChip(listOf(9L)) == 9L)
        check("no chips, no button", PickLogic.topChip(emptyList()) == null)

        // --- the category on the tapped intent
        check("category arg ok", PickLogic.categoryArg(7L) == 7L)
        check("category arg missing (-1)", PickLogic.categoryArg(-1L) == null)
        check("category arg zero", PickLogic.categoryArg(0L) == null)

        // --- the button label
        check("label trims and collapses", PickLogic.buttonLabel("  Family   and friends ") == "Family and friends")
        check("label clipped to 30", PickLogic.buttonLabel("A".repeat(40)) == "A".repeat(30))
        check("label blank", PickLogic.buttonLabel("   ") == null)
        check("label null", PickLogic.buttonLabel(null) == null)

        // --- the item still offers the category (same person, chip kind, its own suggestions)
        val sm = item("sendMoney", "SM", "0700000001", "[7,9]")
        check("send money offers 7", PickLogic.itemOffers(sm, 7L))
        check("send money offers 9", PickLogic.itemOffers(sm, 9L))
        check("not one of its suggestions (wrong person)", !PickLogic.itemOffers(sm, 8L))
        check("pochi offers", PickLogic.itemOffers(item("pochi", "PO", "SAMPLE NAME", "[4]"), 4L))
        check("till offers", PickLogic.itemOffers(item("buyGoods", "BG", "SAMPLE SHOP", "[4]"), 4L))
        check("paybill never", !PickLogic.itemOffers(item("payBill", "PB", "SAMPLE#1", "[4]"), 4L))
        check("kind differs from the payment", !PickLogic.itemOffers(item("sendMoney", "PO", "X", "[4]"), 4L))
        check("Ask first item is not a suggestion", !PickLogic.itemOffers(item("sendMoney", "SM", "X", "[4]", rl = "ask"), 4L))
        check("Auto-record item is not a suggestion", !PickLogic.itemOffers(item("sendMoney", "SM", "X", "[4]", rl = "auto"), 4L))
        check("no person key", !PickLogic.itemOffers(item("sendMoney", "SM", null, "[4]"), 4L))
        check("empty person key", !PickLogic.itemOffers(item("sendMoney", "SM", "", "[4]"), 4L))
        check("no hint at all", !PickLogic.itemOffers(item("sendMoney", null, null, "[4]"), 4L))
        check("item gone (stale alert)", !PickLogic.itemOffers(null, 4L))
        check("corrupt item", !PickLogic.itemOffers("{not json", 4L))
        check("decimal in sg", !PickLogic.itemOffers(item("sendMoney", "SM", "X", "[4.0]"), 4L))

        // --- may a mark be written (one tap = one mark; active category = a name the app wrote)
        val names = "{\"7\":\"Family\",\"9\":\"Rent\"}"
        check("write: all ok", PickLogic.mayWrite(null, sm, 7L, names))
        check("write: a mark already there (double tap)", !PickLogic.mayWrite("pick:7:1", sm, 7L, names))
        check("write: a Yes mark already there", !PickLogic.mayWrite(5L, sm, 7L, names))
        check("write: category no longer active (no name)", !PickLogic.mayWrite(null, sm, 7L, "{\"9\":\"Rent\"}"))
        check("write: no names at all", !PickLogic.mayWrite(null, sm, 7L, null))
        check("write: item gone", !PickLogic.mayWrite(null, null, 7L, names))
        check("write: not offered", !PickLogic.mayWrite(null, sm, 8L, "{\"8\":\"Other\"}"))

        // --- Pochi has a rule kind (0.2.3, PM 01-12-2026)
        check("kind of pochi", HardRuleLogic.kindOfSource("pochi") == "PO")
        check("chip kinds", PickLogic.CHIP_KINDS == setOf("SM", "PO", "BG"))
        // a Pochi Auto-record item, keyed by the name, is recorded by Kotlin's own decision (made-up name)
        val poKey = "FAKENAME TESTPERSON"
        val poRule = "{\"v\":1,\"t\":\"PO\",\"lv\":2,\"k\":\"$poKey\",\"name\":\"F\",\"run\":0,\"created\":1,\"changed\":1,\"cat\":5}"
        val poItem = "{\"type\":\"pochi\",\"rl\":\"auto\",\"rc\":\"PO\",\"rk\":\"$poKey\",\"sg\":[5],\"amountCents\":10000}"
        val poStore = mapOf(HardRuleLogic.ruleKey("PO", poKey) to poRule)
        check("pochi auto item may record", HardRuleLogic.mayRecord(poItem) { poStore[it] })
        check("pochi auto item paused asks", !HardRuleLogic.mayRecord(poItem) { if (it == HardRuleLogic.PAUSED_KEY) true else poStore[it] })
        check("pochi item under another name's rule never records",
            !HardRuleLogic.mayRecord(poItem.replace("\"rk\":\"$poKey\"", "\"rk\":\"OTHER NAME\"")) { poStore[it] })
        return fails
    }
}
