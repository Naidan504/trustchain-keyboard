package mn.trustchain.keyboard

import org.json.JSONArray
import org.json.JSONObject

/**
 * One key on screen. [text] is what a tap types; [long] is what the long-press popup offers, after [longMs]
 * (null = the layout's default). PAGE keys switch the symbol pages (text "1" = 123 page, "2" = #+= page).
 */
data class KeyDef(
    val type: Type,
    val text: String = "",
    val label: String = text,
    val long: List<String> = emptyList(),
    val weight: Float = 1f,
    val longMs: Long? = null,
) {
    enum class Type { CHAR, SHIFT, BACKSPACE, SYMBOLS, LETTERS, PAGE, SWITCH, SPACE, ENTER }
}

/** Parsed spec/layout.json (bundled as assets/layout.json). */
class Layout(
    val letters: List<List<KeyDef>>,
    val symbols: List<List<KeyDef>>,   // 123 page
    val symbols2: List<List<KeyDef>>,  // #+= page
    val longPressMs: Long,
    val fillRows: Boolean,
    val brand: String,
    val brandUrl: String,
    val shareLabel: String,
    val shareText: String,
    val shareUrl: String,
) {
    companion object {
        fun parse(json: String): Layout {
            val o = JSONObject(json)
            val bottomJson = o.getJSONArray("bottom")

            fun strings(a: JSONArray?): List<String> =
                if (a == null) emptyList() else List(a.length()) { a.getString(it) }

            // Apple's bottom row: 123 / 🌐 / space / return. Space takes what the other keys leave of 10 key widths.
            fun bottomRow(symbolsMode: Boolean): List<KeyDef> {
                val row = List(bottomJson.length()) { i ->
                    val b = bottomJson.getJSONObject(i)
                    val w = b.optDouble("w", 1.0).toFloat()
                    when (b.getString("type")) {
                        "symbols" -> if (symbolsMode) KeyDef(KeyDef.Type.LETTERS, label = "АБВ", weight = w)
                                     else KeyDef(KeyDef.Type.SYMBOLS, label = b.optString("label", "123"), weight = w)
                        "switch" -> KeyDef(KeyDef.Type.SWITCH, label = b.optString("label", "🌐"), weight = w)
                        "space" -> KeyDef(KeyDef.Type.SPACE, text = " ", label = b.optString("label", ""))
                        "enter" -> KeyDef(KeyDef.Type.ENTER, label = b.optString("label", "⏎"), weight = w)
                        else -> KeyDef(KeyDef.Type.CHAR, text = b.getString("k"), long = strings(b.optJSONArray("long")), weight = w)
                    }
                }
                val others = row.filter { it.type != KeyDef.Type.SPACE }.sumOf { it.weight.toDouble() }.toFloat()
                return row.map { if (it.type == KeyDef.Type.SPACE) it.copy(weight = maxOf(2f, 10f - others)) else it }
            }

            val lettersJson = o.getJSONArray("letters")
            val letters = MutableList(lettersJson.length()) { r ->
                val row = lettersJson.getJSONArray(r)
                MutableList(row.length()) { i ->
                    val k = row.getJSONObject(i)
                    KeyDef(KeyDef.Type.CHAR, text = k.getString("k"), long = strings(k.optJSONArray("long")),
                        longMs = if (k.has("ms")) k.getLong("ms") else null)
                }
            }
            letters.last().add(0, KeyDef(KeyDef.Type.SHIFT, label = "⇧", weight = 1.4f))
            letters.last().add(KeyDef(KeyDef.Type.BACKSPACE, label = "⌫", weight = 1.4f))

            val symLong = o.optJSONObject("symbolsLong") ?: JSONObject()
            // A symbol page: the last row gets the page key on the left and backspace on the right, its
            // punctuation keys widened to fill the row (as on Apple's keyboard).
            fun page(symJson: JSONArray, key: KeyDef): List<List<KeyDef>> {
                val rows = MutableList(symJson.length()) { r ->
                    val row = symJson.getJSONArray(r)
                    MutableList(row.length()) { i ->
                        val s = row.getString(i)
                        KeyDef(KeyDef.Type.CHAR, text = s, long = strings(symLong.optJSONArray(s)))
                    }
                }
                val side = 1.5f
                val n = rows.last().size
                val each = if (n > 0) maxOf(1f, (10f - 2 * side) / n) else 1f
                val last = rows.last().map { it.copy(weight = each) }.toMutableList()
                last.add(0, key.copy(weight = side))
                last.add(KeyDef(KeyDef.Type.BACKSPACE, label = "⌫", weight = side))
                rows[rows.size - 1] = last
                return rows
            }
            val symJson = o.getJSONArray("symbols")
            val symbols = page(symJson, KeyDef(KeyDef.Type.PAGE, text = "2", label = "#+="))
            val symbols2 = page(o.optJSONArray("symbols2") ?: symJson, KeyDef(KeyDef.Type.PAGE, text = "1", label = "123"))

            val top = o.optJSONObject("topBar") ?: JSONObject()
            val share = top.optJSONObject("share") ?: JSONObject()
            return Layout(
                letters = letters + listOf(bottomRow(false)),
                symbols = symbols + listOf(bottomRow(true)),
                symbols2 = symbols2 + listOf(bottomRow(true)),
                longPressMs = o.optLong("longPressMs", 300),
                fillRows = o.optBoolean("fillRows", false),
                brand = top.optString("brand", "TrustChain"),
                brandUrl = top.optString("brandUrl", "https://trustchain.mn"),
                shareLabel = share.optString("label", "Share"),
                shareText = share.optString("text", ""),
                shareUrl = share.optString("url", "https://trustchain.mn/keyboard"),
            )
        }
    }
}
