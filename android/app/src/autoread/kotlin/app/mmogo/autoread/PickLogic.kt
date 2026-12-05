package app.mmogo.autoread

import org.json.JSONArray
import org.json.JSONObject

/**
 * §AUTOREAD.PICK_LOGIC - 0.2.3 F1b: the suggestion alert after a Parse tap. Pure (no Android class), so the plain
 * JVM self-check runs it (tool/kotlin_selfcheck/ParseSelfCheck.kt) and a Dart test pins its constants.
 *
 * After a Parse tap, an item of a Suggested person with history gets: [Top category] | Change category | Later
 * (PM 01-12-2026: Later on the RIGHT, Change category in the MIDDLE; only the top suggestion as a button). Dart
 * sends the suggested ids in `done` (`chipIds`, the in-app chip order: most used LAST); the button shows the last.
 * No chips: today's "Parsed. N waiting" line with Categorize now | Later. Paybill never gets chips (Dart).
 *
 * A tap on the category is like Yes: ONE mark under the item's Yes key ([AskStore.yesKey]), value
 * "pick:CATEGORY:MS" (a STRING; a Yes mark is a number, an automatic mark "auto:MS"). It is written only when no
 * mark is there yet (a second tap writes nothing), the stored item is still a Suggested one of a chip kind whose
 * own suggestions hold that category, and the category is still in the names the app wrote (active). The app
 * records it when it next opens, after its own re-check (lib/autoread/data/queued_pick.dart, Dart mirror of the
 * value: kPickMarkTag). Nothing here sees message text: ids, a category id and its name only.
 */
internal object PickLogic {
    /** Dart mirror: kPickMarkTag (queued_pick.dart). */
    const val PICK_TAG = "pick:"

    /** Receiver action of the category button (our own non-exported receiver). */
    const val ACTION_PICK = "app.mmogo.autoread.PICK"

    /** The category id on the category button's intent (a number, never text). */
    const val EXTRA_CATEGORY_ID = "app.mmogo.autoread.CATEGORY_ID"

    // WORDING-DRAFT (PM signs): the line of the suggestion alert. The buttons reuse AskAlert.LABEL_CHANGE and the
    // existing "Later" string; the category button is the category's own name.
    const val TEXT_SUGGEST = "Parsed. Choose a category."

    /** Kinds that get chips (Dart kChipReceiverTypes): Send Money, Pochi, Till. Never Paybill. */
    val CHIP_KINDS = setOf("SM", "PO", "BG")

    /** At most this many ids are read from `chipIds` (Dart sends at most 2). */
    const val MAX_CHIPS = 2

    private const val MAX_NAME = 30

    fun markValue(categoryId: Long, nowMs: Long): String = "$PICK_TAG$categoryId:$nowMs"

    fun isPickMark(raw: Any?): Boolean = raw is String && raw.startsWith(PICK_TAG)

    private fun validId(n: Long): Boolean = n in 1L..2_000_000_000L

    /** The `chipIds` argument of done: whole numbers 1..2e9 only, at most [MAX_CHIPS], order kept; else empty. */
    fun chipIdsArg(args: Any?): List<Long> {
        if (args !is Map<*, *>) return emptyList()
        val raw = args["chipIds"] as? List<*> ?: return emptyList()
        if (raw.size > MAX_CHIPS) return emptyList()
        val out = ArrayList<Long>()
        for (x in raw) {
            if (x !is Int && x !is Long) return emptyList()
            val n = (x as Number).toLong()
            if (!validId(n) || out.contains(n)) return emptyList()
            out.add(n)
        }
        return out
    }

    /** The one button: the most used suggestion (the LAST id), or null. */
    fun topChip(chipIds: List<Long>): Long? = chipIds.lastOrNull()

    /** The category id on a tapped button's intent, or null (missing, not positive, odd). */
    fun categoryArg(raw: Long): Long? = if (validId(raw)) raw else null

    /** The button label: the category name, spaces collapsed, clipped to 30 characters; null when blank. */
    fun buttonLabel(name: String?): String? {
        val n = name?.trim()?.replace(Regex("\\s+"), " ")
        if (n.isNullOrEmpty()) return null
        return if (n.length > MAX_NAME) n.substring(0, MAX_NAME).trimEnd() else n
    }

    private fun JSONObject.raw(name: String): Any? = if (has(name)) get(name).let { if (it == JSONObject.NULL) null else it } else null

    /**
     * True when the stored waiting item ([itemJson], as Dart's encodePendingItem writes it) still offers [categoryId]
     * as a suggestion: no Ask first / Auto-record level (`rl` absent), its rule kind `rc` is a chip kind and equals
     * the kind of its payment (`type`), a person key `rk`, and `sg` holds the category. Anything else: false.
     */
    fun itemOffers(itemJson: String?, categoryId: Long): Boolean {
        if (itemJson.isNullOrEmpty() || !validId(categoryId)) return false
        return try {
            val m = JSONObject(itemJson)
            if (m.has("rl")) return false
            val rc = m.raw("rc") as? String ?: return false
            val rk = m.raw("rk") as? String ?: return false
            if (rk.isEmpty() || rc !in CHIP_KINDS) return false
            if (HardRuleLogic.kindOfSource(m.raw("type") as? String) != rc) return false
            val sg = m.raw("sg") as? JSONArray ?: return false
            (0 until sg.length()).any { val v = sg.opt(it); (v is Int || v is Long) && (v as Number).toLong() == categoryId }
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * May a pick mark be written now? Only when the Yes key holds nothing yet ([existing] null: one tap, one mark),
     * the item still offers the category ([itemOffers]) and the category still has a name the app wrote ([namesJson],
     * written only for ACTIVE categories).
     */
    fun mayWrite(existing: Any?, itemJson: String?, categoryId: Long, namesJson: String?): Boolean =
        existing == null && itemOffers(itemJson, categoryId) && AskStore.categoryName(namesJson, categoryId) != null
}
