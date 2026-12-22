package com.unoki99.fangfang.engine

/** 結合鑲嵌: two words woven into one (生活 + 龍虎 → 生龍活虎), one word with a character after each of its syllables
 *  (憑藉 + 心 + 筆 → 憑心藉筆), or each character said twice (迂迂曲曲 → 迂曲) */
object Interleave {
    /** kind 1: ABAB, two words woven together; 2: ABAC; 3: AABB (its word, or its two characters when they aren't one) */
    data class Split(val kind: Int, val parts: List<String>) {
        /** which part each of the four characters belongs to */
        val owners: List<Int>
            get() = when (kind) {
                1 -> listOf(0, 1, 0, 1)
                2 -> listOf(0, 1, 0, 2)
                else -> if (parts.size == 1) listOf(0, 0, 0, 0) else listOf(0, 0, 1, 1)
            }
    }

    /** a four-character expression taken apart: AABB; or its 1st and 3rd characters a word, and its 2nd and 4th one
     *  too (ABAB) or each a word of its own (ABAC). Not when it's simply two words one after the other (中國人民 is
     *  中國 + 人民, not 中人 + 國民), nor a character said twice apart (人山人海, 不知不覺: another kind of expression) */
    fun split(q: String, isWord: (String) -> Boolean): Split? {
        val cs = q.cps()
        if (cs.size != 4 || !cs.all { Zhuyin.isHan(it.firstCp()) }) return null
        if (cs[0] == cs[1] && cs[2] == cs[3] && cs[0] != cs[2]) {
            val base = cs[0] + cs[2]
            return Split(3, if (isWord(base)) listOf(base) else listOf(cs[0], cs[2]))
        }
        if (cs[0] == cs[2] || cs[1] == cs[3]) return null
        val a = cs[0] + cs[2]
        if (!isWord(a)) return null
        if (isWord(cs[0] + cs[1]) && isWord(cs[2] + cs[3])) return null
        val b = cs[1] + cs[3]
        if (isWord(b)) return Split(1, listOf(a, b))
        if (!isWord(cs[1]) || !isWord(cs[3])) return null
        return Split(2, listOf(a, cs[1], cs[3]))
    }

    /** an expression of a list: 華語 its entry's index, 台語 its key */
    class ZhItem(val i: Int, val s: Split)
    class TwItem(val k: String, val s: Split)

    // the dictionaries' ABAB and AABB expressions (not ABAC: any four-character word whose 1st and 3rd characters
    // make a word fits it, 也就是說; it's only for taking apart one the dictionary doesn't have), worked out once
    private var zhKept: Pair<Int, List<ZhItem>>? = null
    private var twKept: Pair<Int, List<TwItem>>? = null

    @Synchronized fun zhList(d: ZhDict): List<ZhItem> {
        zhKept?.let { if (it.first == System.identityHashCode(d)) return it.second }
        val out = ArrayList<ZhItem>(); val seen = HashSet<String>()
        for ((i, e) in d.entries.withIndex()) {
            if (e.h.codePointCount(0, e.h.length) != 4 || e.h in seen) continue
            val s = split(e.h) { d.byHan.containsKey(it) } ?: continue
            if (s.kind == 2) continue
            seen.add(e.h); out.add(ZhItem(i, s))
        }
        zhKept = Pair(System.identityHashCode(d), out)
        return out
    }

    @Synchronized fun twList(d: Dict): List<TwItem> {
        twKept?.let { if (it.first == System.identityHashCode(d)) return it.second }
        val out = ArrayList<TwItem>(); val seen = HashSet<String>()
        for (w in d.raw.words) {
            if (w.size != 2 || w[0].codePointCount(0, w[0].length) != 4 || w[0] in seen) continue
            val s = split(w[0]) { d.hanMap.containsKey(it) } ?: continue
            if (s.kind == 2) continue
            seen.add(w[0]); out.add(TwItem(w[0] + "\t" + w[1], s))
        }
        twKept = Pair(System.identityHashCode(d), out)
        return out
    }
}
