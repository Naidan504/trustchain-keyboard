package mn.trustchain.keyboard

import kotlin.math.ln

/**
 * On-device autocorrect (same model as tools/autocorrect.py, measured there on a real typing test: 46% → 86% words right).
 * A typed word is the intended word plus touch noise: each letter costs by the distance between the typed key and the
 * intended letter's key (a hidden letter lives on its parent key, so typing the parent costs almost nothing), each missing
 * or extra letter costs INDEL, and common words cost less. Nothing is stored or sent; the dictionary is bundled.
 */
class Autocorrect(letters: List<List<KeyDef>>, wordsTsv: String) {
    private companion object { const val SIGMA = 0.6f; const val INDEL = 4f; const val PARENT = 0.4f; const val MARGIN = 2f }

    private class Word(val ids: IntArray, val cost: Float, val text: String)

    private val index = HashMap<Char, Int>()
    private val n: Int
    private val sub: FloatArray
    private val byLen = HashMap<Int, ArrayList<Word>>()
    private val known = HashMap<String, Float>()

    init {
        val pos = HashMap<Char, Pair<Float, Float>>()
        val parent = HashMap<Char, Char>()
        letters.forEachIndexed { r, row ->
            val off = (10 - row.size) / 2f
            row.forEachIndexed { i, k ->
                val c = k.text.first()
                pos[c] = Pair(off + i + 0.5f, r.toFloat())
                for (l in k.long) if (l.isNotEmpty() && l[0] !in parent) parent[l[0]] = c
            }
        }
        val all = (pos.keys + parent.keys).toList()
        n = all.size
        all.forEachIndexed { i, c -> index[c] = i }
        fun key(c: Char) = pos[c] ?: parent[c]?.let { pos[it] }
        sub = FloatArray(n * n)
        for (x in all) for (y in all) {
            val a = key(x); val b = key(y)
            sub[index[x]!! * n + index[y]!!] = when {
                x == y -> 0f
                parent[y] == x -> PARENT
                a == null || b == null -> INDEL + 2
                else -> {
                    val dx = a.first - b.first; val dy = (a.second - b.second) * 1.1f
                    minOf(INDEL + 2, 1 + (dx * dx + dy * dy) / (2 * SIGMA * SIGMA))
                }
            }
        }
        val rows = ArrayList<Pair<String, Double>>()
        var total = 0.0
        for (line in wordsTsv.lineSequence()) {
            val tab = line.indexOf('\t')
            if (tab <= 0) continue
            val c = line.substring(tab + 1).toDoubleOrNull() ?: continue
            rows += Pair(line.substring(0, tab), c); total += c
        }
        for ((w, c) in rows) {
            val ids = IntArray(w.length) { index[w[it]] ?: -1 }
            if (ids.any { it < 0 }) continue
            val cost = (-ln(c / total)).toFloat()
            known[w] = cost
            byLen.getOrPut(ids.size) { ArrayList() }.add(Word(ids, cost, w))
        }
    }

    private fun dist(t: IntArray, w: IntArray, limit: Float): Float {
        var prev = FloatArray(w.size + 1) { it * INDEL }
        var cur = FloatArray(w.size + 1)
        for (i in 1..t.size) {
            cur[0] = i * INDEL
            var best = cur[0]
            for (j in 1..w.size) {
                val c = minOf(prev[j - 1] + sub[t[i - 1] * n + w[j - 1]], prev[j] + INDEL, cur[j - 1] + INDEL)
                cur[j] = c
                if (c < best) best = c
            }
            if (best > limit) return limit + 1
            val tmp = prev; prev = cur; cur = tmp
        }
        return prev[w.size]
    }

    /** The word to type instead of [typed], or null to leave it as it is. */
    fun fix(typed: String): String? {
        val low = typed.lowercase()
        if (low.length < 2) return null
        val t = IntArray(low.length) { index[low[it]] ?: -1 }
        if (t.any { it < 0 }) return null
        var best = (known[low] ?: 99f) - MARGIN
        var found: String? = null
        for (len in t.size - 1..t.size + 1) {
            for (w in byLen[len] ?: continue) {
                if (w.cost >= best) continue
                val d = dist(t, w.ids, best - w.cost)
                if (d + w.cost < best) { best = d + w.cost; found = w.text }
            }
        }
        val w = found ?: return null
        if (w == low) return null
        return when {
            typed.length > 1 && typed == typed.uppercase() -> w.uppercase()
            typed[0].isUpperCase() -> w.replaceFirstChar { it.uppercase() }
            else -> w
        }
    }
}
