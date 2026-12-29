package com.unoki99.fangfang.engine

import kotlin.math.sqrt

/** the boxes each short meaning at the top of a 華語, 粵語, 客語, 瑞典語 or 英語 entry belongs to (their numbers as shown;
 *  none: not known, and nothing lights up). 瑞典語, 英語 and 粵語: their English is the meanings' own. 華語 and 客語: the
 *  English is CC-CEDICT's, another dictionary with its own meanings; matched by what the words of the explanation mean in
 *  English, and only when one meaning fits clearly better than the others. (As MeaningLinks.swift.) */
object MeaningLinks {
    class Links(val zh: List<List<Int>> = emptyList(), val en: List<List<Int>> = emptyList(), val sv: List<List<Int>> = emptyList())

    fun of(dict: ZhDict, e: ZhEntry, zh: List<Pair<Int, String>>, zhPos: List<String>, en: List<String>, sv: List<String>): Links {
        val m = if (dict.lang == 1) dict else ZhSynonyms.dict?.takeIf { it.lang == 1 }
        val ss = e.shownSenses
        if (ss.isEmpty()) return Links()
        val only = if (ss.size == 1) listOf(ss[0].no) else null
        val none = emptyList<Int>()
        val outSv = sv.map { only ?: none }
        if (dict.isEn) {
            // (the Chinese: a line for each word class, which goes with every meaning of that class)
            fun cls(p: String) = if (p == "及物動詞" || p == "不及物動詞") "動詞" else p
            val ps = zhPos.map { cls(it) }
            return Links(zh.indices.map { i ->
                if (only != null && zh.size == 1) only
                else if (ps.getOrNull(i).isNullOrEmpty() || ps.count { it == ps[i] } != 1) none
                else ss.filter { cls(it.s.pos) == ps[i] }.map { it.no }
            }, en.map { g -> ss.filter { plain(g) in parts(it.s.text) }.map { it.no } }, outSv)
        }
        if (dict.isSv) return Links(zh.map { z ->
            if (only != null) only else if (m == null) none
            else best(ss.map { x -> x.s.text.split(';', ',').filter { it.isNotEmpty() }.maxOfOrNull { score(z.second, "", it, e.h, m) } ?: 0.0 })?.let { listOf(ss[it].no) } ?: none
        }, en.map { g -> only ?: ss.filter { plain(g) in parts(it.s.text) }.map { it.no } }, outSv)
        if (dict.isYue) return Links(en = en.map { g -> ss.filter { plain(it.s.text) == plain(g) }.map { it.no } }, sv = outSv)
        return Links(zh.map { listOf(it.first) }, chinese(ss, en, e.h, m), outSv)
    }

    private fun plain(t: String) = t.trim().lowercase()
    /** a meaning's English in its parts ("receive; get", "child; kid (young person…)"), each also without its note */
    private fun parts(t: String): Set<String> {
        val out = hashSetOf(plain(t))
        for (p in t.split(';')) { out.add(plain(p)); val r = p.indexOf(" ("); if (r >= 0) out.add(plain(p.substring(0, r))) }
        return out
    }

    /** the one that fits clearly best */
    private fun best(sc: List<Double>): Int? {
        val o = sc.sortedDescending()
        val top = o.firstOrNull() ?: return null
        if (top < 0.5 || top - (o.getOrNull(1) ?: 0.0) < 0.15) return null
        return sc.indexOf(top)
    }

    private val nameRe = Regex("^(〔大陸〕|〈書〉)?(姓|複姓|篇名|地名|山名|水名|河川名|朝代名|國名|古國名)氏?。?$")
    private val surnameRe = Regex("^(〔大陸〕|〈書〉)?姓")
    private val nameEn = Regex("surname|name of|short name|abbr|dynasty|province")

    private fun chinese(ss: List<ShownSense>, en: List<String>, h: String, m: ZhDict?): List<List<Int>> {
        if (ss.size == 1) return en.map { listOf(ss[0].no) }
        // (a surname, a place…: a meaning of its own)
        val real = ss.filter { !nameRe.containsMatchIn(it.s.text.trim()) }
        if (real.size == 1) return en.map { if (nameEn.containsMatchIn(it)) emptyList() else listOf(real[0].no) }
        if (m == null) return en.map { emptyList() }
        val out = en.map { g ->
            if (g.contains("surname")) ss.filter { surnameRe.containsMatchIn(it.s.text) }.let { if (it.size == 1) listOf(it[0].no) else emptyList() }
            else best(ss.map { score(it.s.text, it.s.pos, g, h, m) })?.let { listOf(ss[it].no) } ?: emptyList()
        }.toMutableList()
        // (as many of each, and only one of each left: each other's)
        if (ss.size >= 3 && en.size == ss.size && real.size == ss.size) {
            val none = out.indices.filter { out[it].isEmpty() }; val used = out.flatten().toSet()
            val left = ss.filter { it.no !in used }
            if (none.size == 1 && left.size == 1) out[none[0]] = listOf(left[0].no)
        }
        return out
    }

    // MARK: how well a Chinese explanation and an English meaning go together (0–1)

    private val stop = ("a an the of to in on at for with by and or be is are as from that this it its one sb sth somebody something someone " +
        "oneself etc esp used not into some any which who other so all no have has make do get being been variant old see also lit fig coll " +
        "loanword bound form classifier literary dialect tw taiwan pr abbr").split(" ").toSet()
    private val ends = listOf("iness" to "y", "ies" to "y", "ied" to "y", "ing" to "", "edly" to "", "ed" to "", "ness" to "", "ment" to "", "ly" to "", "es" to "", "s" to "", "e" to "")
    private val faint = "person people thing make take put give go come way kind type use used certain other time place part group able large small good great".split(" ").map { stem(it) }.toSet()
    private const val COMMON = "的了是在和或與及之以而就也不有指比喻形容表示用於某等一個人事物者所其為被把對從到使可能做這那"

    private fun stem(w0: String): String {
        var w = w0
        for ((a, b) in ends) if (w.endsWith(a) && w.length - a.length >= 3) { w = w.dropLast(a.length) + b; break }
        if (w.length > 3 && w[w.length - 1] == w[w.length - 2] && w.last() !in "aeiouls") w = w.dropLast(1)
        if (w.length > 3 && w.endsWith("e")) w = w.dropLast(1)
        if (w.length > 3 && w.endsWith("i")) w = w.dropLast(1) + "y"
        return w
    }
    private val square = Regex("\\[[^\\]]*\\]"); private val round = Regex("\\([^)]*\\)"); private val roundZh = Regex("（[^）]*）")
    private fun tokens(g: String): List<String> = g.lowercase().replace(square, "").replace("'s", "").split(Regex("[^a-z]+")).filter { it.length > 1 && it !in stop }.map { stem(it) }
    private fun core(g: String) = g.replace(round, "")

    /** a 華語 word's English, each word of it with how much of a meaning it is */
    private val englishOf = HashMap<String, Map<String, Double>>()
    @Synchronized private fun english(w: String, m: ZhDict): Map<String, Double> {
        englishOf[w]?.let { return it }
        val b = HashMap<String, Double>()
        for (i in m.byHan[w] ?: emptyList<Int>()) if (m.entries[i].h == w) for (g in m.entries[i].enList.take(8)) {
            val ts = tokens(core(g)).ifEmpty { tokens(g) }
            val v = minOf(1.0, 1.15 / sqrt(maxOf(ts.size, 1).toDouble()))
            for (t in ts) b[t] = maxOf(b[t] ?: 0.0, v)
        }
        if (englishOf.size > 4000) englishOf.clear()
        englishOf[w] = b
        return b
    }

    /** the words of an explanation (the longest the dictionary has), the first ones counting for more */
    private fun words(t: String, h: String, m: ZhDict): List<Pair<String, Double>> {
        fun han(c: Char) = Zhuyin.isHan(c.code)
        val out = ArrayList<Pair<String, Double>>(); var i = 0; var at = 0
        while (i < t.length) {
            if (!han(t[i])) { if (t[i] == '。') at += 6; i++; continue }
            var j = i
            while (j < t.length && j - i < 6 && han(t[j])) j++
            while (j > i + 1 && m.byHan[t.substring(i, j)] == null) j--
            val w = t.substring(i, j)
            if (w != h && !(j - i == 1 && t[i] in COMMON)) out.add(w to if (at < 5) 1.0 else 0.7)
            at++; i = j
        }
        return out
    }

    private fun score(text: String, pos: String, g: String, h: String, m: ZhDict): Double {
        if (g.contains("classifier") != (pos == "量詞" || text.contains("量詞"))) return 0.0
        var want = tokens(core(g)).toSet(); var noted = emptySet<String>()
        if (want.isEmpty()) want = tokens(g).toSet() else noted = tokens(g).toSet() - want
        if (want.isEmpty()) return 0.0
        val ws = words(text.replace(roundZh, "").ifEmpty { text }, h, m).map { english(it.first, m) to it.second * if (it.first.length > 1) 1.0 else 0.75 }
        var all = 0.0; var got = 0.0
        for (t in want + noted) {
            val x = (if (t in faint) 0.5 else 1.0) * (if (t in noted) 0.5 else 1.0)
            all += x
            got += x * (ws.maxOfOrNull { (it.first[t] ?: 0.0) * it.second } ?: 0.0)
        }
        val s = got / all; val verb = g.trim().startsWith("to ")
        if (verb && pos.isNotEmpty() && !pos.contains("動")) return s * 0.6
        if (!verb && pos == "動詞") return s * 0.8
        return s
    }
}
