package com.unoki99.fangfang.engine

// 台語 and 華語 searched in English: the word people would use first (apple/FangfangCards/EnglishRank.swift, the same).
//
// How a word's English matches says little about which word to give first: 夕 and 下昏 are both "night, evening". So the
// English is also turned into 華語 (assets install/en_zh.txt: night → 晚上), and a 台語 word whose meaning in its dictionary
// is that 華語 word is what was asked for. With that: how common the word is, how often the dictionary's sentences use it,
// and how close and how early its English is. For the most common words en_zh.txt says which 台語 words come first. The
// weights were tried out on the words of apple/tools/english_rank.

/** the text files that come with the app (assets install/…), read by the engine */
object EngineFiles {
    /** reads one of them (set by the app; null when it isn't there) */
    @Volatile var source: ((String) -> String?)? = null
    fun text(name: String): String? = try { source?.invoke(name) } catch (_: Exception) { null }
}

object EnglishZh {
    /** the 華語 for an English word, each with how close it is (0–1); sure: written for the app, not worked out from
     *  CC-CEDICT; tw: the 台語 words that come first; word: the word it was found under (ate → eat, dogs → dog) */
    class Hit(val word: String, val zh: List<Pair<String, Double>>, val sure: Boolean, val tw: List<String>)

    private class Table(val words: Map<String, String>, val forms: Map<String, String>)
    private val table: Table by lazy {
        val t = HashMap<String, String>(112_000); val f = HashMap<String, String>()
        EngineFiles.text("en_zh.txt")?.lineSequence()?.forEach { l ->
            if (l.startsWith("#") || l.length < 4) return@forEach
            val b = l.indexOf('\t', 2)
            if (b < 0) return@forEach
            val key = l.substring(2, b)
            if (l[0] == 'f') f[key] = l.substring(b + 1).trimEnd('\r') else t[key] = l.trimEnd('\r')
        }
        Table(t, f)
    }

    /** small letters, without "a", "an", "the" before it */
    fun plain(q: String): String {
        var s = q.enFold().trim()
        for (a in listOf("a ", "an ", "the ")) if (s.startsWith(a) && s.length > a.length) s = s.drop(a.length)
        return s
    }

    fun find(q: String): Hit? {
        val s = plain(q); val b = if (s.startsWith("to ")) s.drop(3) else s
        // (written by hand before worked out; "to close" apart from "close" when it means something else)
        table.words[b]?.let { if (it[0] == 'h') return read(b, it) }
        (table.words[s] ?: table.words[b])?.let { return read(b, it) }
        for (w in base(b)) table.words[w]?.let { return read(w, it) }
        return null
    }

    private fun read(word: String, line: String): Hit {
        val f = line.split('\t')
        val ws = f.getOrNull(2)?.split(' ')?.filter { it.isNotEmpty() } ?: emptyList()
        if (f[0] == "h") return Hit(word, ws.mapIndexed { i, w -> w to maxOf(0.4, 1 - 0.12 * i) }, true,
            f.getOrNull(3)?.split(' ')?.filter { it.isNotEmpty() } ?: emptyList())
        return Hit(word, ws.map { x -> x.dropLast(1) to (if (x.last() == 'a') 1.0 else (x.last().digitToIntOrNull() ?: 5) / 10.0) }, false, emptyList())
    }

    /** what a form may be of: children → child, running → run, tried → try */
    fun base(w: String): List<String> {
        table.forms[w]?.let { return listOf(it) }
        val out = ArrayList<String>()
        fun cut(end: String, put: String = "") { if (w.endsWith(end) && w.length - end.length >= 2) out.add(w.dropLast(end.length) + put) }
        cut("ies", "y"); cut("ied", "y"); cut("s"); cut("es")
        for (end in listOf("ing", "ed")) {
            if (!w.endsWith(end) || w.length - end.length < 2) continue
            val stem = w.dropLast(end.length)
            if (stem.length > 2 && stem[stem.length - 1] == stem[stem.length - 2]) out.add(stem.dropLast(1))
            out.add(stem); out.add(stem + "e")
        }
        return out
    }
}

/** How close English meanings are to a search. */
class EnglishQuery private constructor(val bare: String, val wantVerb: Boolean) {
    private val words = bare.split(" ").count { it.isNotEmpty() }
    private val inside = Regex("[^a-z]" + Regex.escape(bare) + "[^a-z]")

    /** tier: under 10 a meaning that's just the word, under 20 nearly, from 20 on the word inside something longer, 99 not at
     *  all; pos: which meaning (0 the first). "To park" (a verb) before "park" (a noun) and the other way round; each word
     *  more that the meaning says a little lower. (meanings: in small letters) */
    fun of(meanings: List<String>): IntArray {
        var best = 99; var at = 9
        for ((pos, g0) in meanings.withIndex()) {
            if (!g0.contains(bare)) continue
            var g = g0; var noted = false
            while (true) { val m = notes.find(g) ?: break; g = g.removeRange(m.range); noted = true }
            // (several meanings in one: "to eat, to have a meal")
            for (part in g.split(",")) {
                val p = part.trim()
                // ("to be happy" is "happy")
                val be = p.startsWith("to be ") && !bare.startsWith("be ")
                val verb = p.startsWith("to ") && !be
                var v = if (be) p.drop(6) else if (verb) p.drop(3) else p
                for (a in articles) if (v.startsWith(a)) { v = v.drop(a.length); break }
                var t = if (v == bare) 0 else if (v.startsWith("$bare ")) 2 else if (inside.containsMatchIn(" $v ")) 4 else continue
                if (verb != wantVerb && (wantVerb || t == 0)) t += if (wantVerb) 2 else 1
                if (noted) t += 1
                val extra = maxOf(0, v.split(" ").count { it.isNotEmpty() } - words)
                t = t * 10 + minOf(extra, 9) + (if (extra > 4) 20 else 0)
                if (t < best || (t == best && pos < at)) { best = t; at = pos }
            }
        }
        return intArrayOf(best, at)
    }

    companion object {
        private val notes = Regex("\\([^()]*\\)")
        private val articles = listOf("a ", "an ", "the ")
        fun of(q0: String): EnglishQuery? {
            val q = EnglishZh.plain(q0)
            if (!(q.length >= 2 || q == "i" || q == "a") || q.any { it.code > 127 }) return null
            val verb = q.startsWith("to ") && q.length > 3
            return EnglishQuery(if (verb) q.drop(3) else q, verb)
        }
        /** the search, and the word it's a form of ("dogs" is "dog") */
        fun all(q0: String, to: EnglishZh.Hit?): List<EnglishQuery> {
            val q = of(q0) ?: return emptyList()
            val w = to?.word ?: return listOf(q)
            return if (w == q.bare) listOf(q) else listOfNotNull(q, of(if (q.wantVerb) "to $w" else w))
        }
    }
}

object EnglishRank {
    /** the 台語 deck's order: how common its words are (set by the app) */
    @Volatile var twRank: Map<String, Int> = emptyMap()

    /** how common a 台語 word is, as a number that grows as it gets rarer: from the 台語 deck's order (the words counted in
     *  real text), else from how common its characters are */
    fun rarity(d: Dict, k: String): Double {
        twRank[k]?.let { return Math.log(it + 2.0) / ln2 }
        val cs = Dict.hanOf(k).cps()
        val f = if (cs.isEmpty()) 0.0 else cs.sumOf { d.raw.freq[it] ?: 0.0 } / cs.size
        return 15 + maxOf(0.0, 12 - f) * 0.4
    }
    private val ln2 = Math.log(2.0)
    private fun log2(x: Double) = Math.log(x) / ln2

    /** 台語: the words for an English search, the one people would use first */
    fun taigi(d: Dict, q0: String, limit: Int = 200): List<String> {
        val to = EnglishZh.find(q0)
        val qs = EnglishQuery.all(q0, to)
        if (qs.isEmpty()) return emptyList()
        // what the words' own English says
        val hits = HashMap<String, IntArray>()
        for ((k, en) in TwEnglish.folded) for (q in qs) { val m = q.of(en); if (m[0] < 90 && m[0] < (hits[k]?.get(0) ?: 99)) hits[k] = m }
        // what their 華語 meanings say
        val near = HashMap<String, Double>()
        if (to != null) {
            // (w: the 華語 word. One of a single character often means several things, 元 both "primary" and "dollar", 想 both
            // "think" and "want": a word found only through it (箍, 欲) isn't shown when its own English says something else)
            fun put(k: String, s: Double, w: String) {
                if (w.cpCount == 1 && k !in hits && TwEnglish.meanings(k).isNotEmpty()) return
                if (s > (near[k] ?: 0.0)) near[k] = s
            }
            fun meaning(g: String, s: Double, w: String) {
                for (k in d.termIndex[g] ?: emptyList<String>()) {
                    val i = (d.gl[k]?.indexOfFirst { it.t == g } ?: 0).coerceAtLeast(0)
                    put(k, s * maxOf(0.5, 1 - 0.1 * i), w)
                }
            }
            for ((w, s) in to.zh) {
                meaning(w, s, w)
                // (the same word in both languages)
                for (c in d.hanMap[w]?.toList() ?: emptyList()) { val k = w + "\t" + c; if (k in d.baseKeys) put(k, s * (if (to.sure) 0.75 else 0.5), w) }
            }
            // (撿 in 撿到: a meaning that only starts with it; not 表示意願: that says how the word is used)
            val longer = to.zh.filter { it.first.length in 2..3 && it.first !in setOf("表示", "形容", "比喻") }
            if (longer.isNotEmpty()) for (g in d.termIndex.keys) for ((w, s) in longer)
                if (g.length > w.length && g.length <= w.length + 2 && g.startsWith(w)) meaning(g, s * 0.45, w)
        }
        val sure = to?.sure ?: false
        val use = used(d)
        val keys = HashSet(hits.keys)
        for ((k, s) in near) if (s >= (if (sure) 0.3 else 0.45)) keys.add(k)
        val scored = keys.map { k ->
            val han = Dict.hanOf(k); val n = han.cpCount; val b = near[k] ?: 0.0
            var s = rarity(d, k) * 1.5; var exact = false
            val m = hits[k]
            if (m != null) {
                exact = m[0] < 20
                s += 2.9 * minOf(m[1], 3)
                s += if (exact) (m[0] / 10) * 2.9 + (m[0] % 10) * 1.3 else 9 + (m[0] - 20) * 0.3
                if (m[1] > 0) exact = false
            } else s += 11.5
            s -= log2(1.0 + (use[han] ?: 0)) * (if (exact || b > 0.7) 1.2 else 0.87)
            if (n == 1) s += 1.7
            if (d.gl[k].isNullOrEmpty()) s += if (n == 1) 1.7 else 1.0
            if (d.raw.reg[k] == "文") s += 3.6
            if (d.raw.loc?.get(k) != null) s += 5.3
            s -= b * (if (sure) 9.3 else 10.6)
            // (the search only inside something longer, "primary school student": after all the words that mean it)
            if (m != null && m[0] >= 20 && b < 0.5) s += 100
            s to k
        }.sortedWith(compareBy({ it.first }, { it.second })).map { it.second }
        // the ones known to come first (each in the reading that came highest)
        val first = (to?.tw ?: emptyList()).mapNotNull { h ->
            scored.firstOrNull { Dict.hanOf(it) == h } ?: d.hanMap[h]?.toList()?.map { h + "\t" + it }?.firstOrNull { it in d.baseKeys }
        }.distinct()
        val f = first.toHashSet()
        return (first + scored.filter { it !in f }).take(limit)
    }

    /** how many of the dictionary's sentences use each word (the longest word at each place; its own sentences don't
     *  count), counted once */
    private var uses: Pair<Int, Map<String, Int>>? = null
    @Synchronized private fun used(d: Dict): Map<String, Int> {
        uses?.let { if (it.first == System.identityHashCode(d)) return it.second }
        val u = HashMap<String, Int>()
        for ((key, senses) in d.raw.ex) {
            val own = Dict.hanOf(key)
            for (sense in senses) for (x in sense) {
                val h = x.firstOrNull() ?: continue
                if (h == own) continue
                val cs = h.cps()
                var i = 0
                while (i < cs.size) {
                    var n = minOf(4, cs.size - i)
                    while (n > 0) {
                        val w = cs.subList(i, i + n).joinToString("")
                        if (d.hanMap.containsKey(w)) { u[w] = (u[w] ?: 0) + 1; break }
                        n--
                    }
                    i += maxOf(n, 1)
                }
            }
        }
        uses = System.identityHashCode(d) to u
        return u
    }

    /** 華語: the words for an English search, the one people would use first: the words written for it in en_zh.txt, then by how
     *  close and early the English is, how common the word is and whether it's on the HSK list; and how close the best one
     *  is (0 = a meaning that's exactly the words). texts: each entry's English, in small letters */
    fun mandarin(d: ZhDict, q0: String, texts: List<String>): Pair<List<Int>, Int> {
        val to = EnglishZh.find(q0)
        val qs = EnglishQuery.all(q0, to)
        if (qs.isEmpty()) return emptyList<Int>() to 9
        var best = 9
        val hits = ArrayList<Pair<Double, Int>>()
        for ((i, t) in texts.withIndex()) {
            if (t.isEmpty() || qs.none { t.contains(it.bare) }) continue
            val en = t.split(";")
            val m = qs.map { it.of(en) }.minByOrNull { it[0] } ?: continue
            if (m[0] >= 90) continue
            best = minOf(best, m[0] / 10)
            val e = d.entries[i]
            var s = log2(i + 2.0) * 1.05 + 2.3 * minOf(m[1], 4)
            s += if (m[0] < 20) (m[0] / 10) * 1.9 + (m[0] % 10) * 1.2 else 2.4 + m[0] * 0.1
            if (e.hsk > 0) s -= 9 - 0.65 * e.hsk
            if (e.h.cpCount == 1) s += 0.35
            if (t.startsWith("(bound form)") || t.startsWith("(literary)")) s += 5.4
            hits.add(s to i)
        }
        hits.sortWith(compareBy({ it.first }, { it.second }))
        var out = hits.take(250).map { it.second }
        if (to != null && to.sure) {
            val first = to.zh.mapNotNull { z -> hits.firstOrNull { d.entries[it.second].h == z.first }?.second ?: d.usual(z.first) }.distinct()
            if (first.isNotEmpty()) { best = 0; val f = first.toHashSet(); out = first + out.filter { it !in f } }
        }
        return out to best
    }
}
