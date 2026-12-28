package com.unoki99.fangfang.engine

import org.json.JSONObject

// MARK: - the word class of each meaning (the same as the iPhone app's ZhPos.swift)
//
// 《兩岸常用詞典》 has the word classes of a word (from the HSK / TOCFL lists), but not which meaning is which. Here each
// meaning gets its own: from its own words when it says so ("連詞。用於連接…"), else worked out from how it's written, its
// sentences and the English (zh_pos.json: weights learned from 《重編國語辭典修訂本》, whose meanings are classed).

/** 英語: ECDICT writes a meaning's word class in front of it ("n. 呼叫", "vt. 召集", "[醫] 發作"): taken off, and shown as a tag */
object EnClass {
    private val names = mapOf(
        "n" to "名詞", "v" to "動詞", "vt" to "及物動詞", "vi" to "不及物動詞", "adj" to "形容詞", "a" to "形容詞", "adv" to "副詞", "ad" to "副詞",
        "prep" to "介詞", "conj" to "連詞", "pron" to "代名詞", "interj" to "感嘆詞", "int" to "感嘆詞", "num" to "數詞", "art" to "冠詞",
        "aux" to "助動詞", "abbr" to "縮寫", "pref" to "前綴", "suf" to "後綴", "pl" to "名詞")
    /** (a line of a field's own words: "[計] 調用") */
    private val fields = mapOf("計" to "電腦", "醫" to "醫學", "法" to "法律", "化" to "化學", "經" to "經濟", "機" to "機械", "電" to "電學", "建" to "建築", "域" to "網域")

    fun split(t: String): Pair<String, String> {
        if (t.startsWith("[")) {
            val e = t.indexOf(']')
            if (e < 0) return "" to t
            val f = t.substring(1, e); val rest = t.substring(e + 1).trim()
            return if (f.isNotEmpty() && f.length <= 4 && rest.isNotEmpty()) (fields[f] ?: f) to rest else "" to t
        }
        val d = t.take(7).indexOf('.')
        val c = (if (d < 0) null else names[t.substring(0, d)]) ?: return "" to t
        val rest = t.substring(d + 1).trim()
        return if (rest.isEmpty()) "" to t else c to rest
    }
    fun tagged(s: ZhSense): ZhSense { val x = split(s.text); return if (x.first.isEmpty()) s else s.withPos(x.first, x.second) }
}

/** a class written at the start of a meaning ("連詞。用於連接句子…"): taken off, to be shown as a tag */
object ZhClassLead {
    /** (longest first: 指示代詞 before 代詞) */
    private val names = listOf(
        "指示代詞" to "代詞", "人稱代詞" to "代詞", "疑問代詞" to "代詞", "語尾助詞" to "助詞",
        "擬聲詞" to "擬聲詞", "感嘆詞" to "嘆詞", "形容詞" to "形容詞", "助動詞" to "助動詞", "語氣詞" to "助詞", "語助詞" to "助詞", "代名詞" to "代詞",
        "量詞" to "量詞", "連詞" to "連詞", "介詞" to "介詞", "助詞" to "助詞", "嘆詞" to "嘆詞", "代詞" to "代詞", "數詞" to "數詞",
        "副詞" to "副詞", "動詞" to "動詞", "名詞" to "名詞", "詞綴" to "詞綴", "前綴" to "前綴", "後綴" to "後綴")

    fun split(t: String): Pair<String, String> {
        var rest = t; var lead = ""
        // (〈書〉, 〔大陸〕 in front of it: kept, in front of the meaning)
        for (i in 0 until 3) {
            val f = rest.firstOrNull()
            if (f != '〈' && f != '〔') break
            val e = rest.take(8).indexOf(if (f == '〈') '〉' else '〕')
            if (e < 0) break
            lead += rest.substring(0, e + 1); rest = rest.substring(e + 1)
        }
        for ((name, cls) in names) if (rest.startsWith(name)) {
            val p = rest.getOrNull(name.length)
            if (p == null || p !in "。：，；") return "" to t
            val r = rest.substring(name.length + 1).trim()
            return if (r.isEmpty()) "" to t else cls to lead + r
        }
        return "" to t
    }
    fun tagged(s: ZhSense): ZhSense { val x = split(s.text); return if (x.first.isEmpty()) s else s.withPos(x.first, x.second) }
}

/** which of 名詞, 動詞, 形容詞 and 副詞 a meaning is */
object ZhPos {
    /** reads zh_pos.json (set by the app) */
    @Volatile var source: (() -> String?)? = null
    private class Table(val classes: List<String>, val base: IntArray, val w: Map<String, IntArray>)
    private val table: Table? by lazy {
        try {
            val o = JSONObject(source?.invoke() ?: "")
            val cs = o.getJSONArray("classes"); val b = o.getJSONArray("base"); val w = o.getJSONObject("w")
            val m = HashMap<String, IntArray>()
            for (k in w.keys()) { val a = w.getJSONArray(k); m[k] = IntArray(a.length()) { a.getInt(it) } }
            Table((0 until cs.length()).map { cs.getString(it) }, IntArray(b.length()) { b.getInt(it) }, m)
        } catch (_: Exception) { null }
    }

    /** an entry's meanings as they're shown, each with its class where it's known or can be worked out */
    fun shown(z: ZhDict, e: ZhEntry): List<ShownSense> {
        val plain = e.shownSenses
        if (z.lang != 1 || e.pos.isEmpty() || plain.none { it.s.pos.isEmpty() }) return plain
        return plain.map { x -> if (x.s.pos.isNotEmpty()) x else classOf(z, e, x.s)?.let { ShownSense(x.no, x.s.withPos(it)) } ?: x }
    }

    /** the word's classes: the lists', then any other its meanings have */
    fun tags(z: ZhDict, e: ZhEntry, shown: List<ShownSense>): List<String> =
        if (z.lang != 1 || e.pos.isEmpty()) e.pos else (e.pos + shown.map { it.s.pos }.filter { it.isNotEmpty() }).distinct()

    private fun classOf(z: ZhDict, e: ZhEntry, s: ZhSense): String? {
        val t = table ?: return null
        if (t.base.size != t.classes.size) return null
        // (參見, "see another word": nothing to go by)
        if (s.text.isEmpty() || s.text.startsWith("參見")) return null
        // (a word that's none of the four: its one class, or not known)
        if (e.pos.none { it in t.classes }) return e.pos.singleOrNull()
        val score = t.base.copyOf()
        for (f in features(z, e, s)) {
            val w = t.w[f] ?: continue
            if (w.size == score.size) for (i in w.indices) score[i] += w[i]
        }
        // (the lists' classes for the word count for a lot: more for a longer word, whose classes they have in full)
        val more = if (e.h.cpCount > 1) 100 else 25
        for ((i, c) in t.classes.withIndex()) if (c in e.pos) score[i] += more
        var best = 0
        for (i in score.indices) if (score[i] > score[best]) best = i
        return t.classes[best]
    }

    private val marks = Regex("〈.*?〉|〔.*?〕|（.*?）")
    private val four = setOf("名詞", "動詞", "形容詞", "副詞")

    /** the lists' classes of another word (one of the four), in their order */
    private fun classes(z: ZhDict, w: String): List<String> {
        val out = ArrayList<String>()
        for (i in z.byHan[w] ?: emptyList<Int>()) if (z.entries[i].h == w) for (c in z.entries[i].pos) if (c in four && c !in out) out.add(c)
        return out
    }

    /** what the weights are for (the same names as when they were learned) */
    private fun features(z: ZhDict, e: ZhEntry, s: ZhSense): Set<String> {
        val f = HashSet<String>()
        val h = e.h; val hs = h.cps()
        if (hs.isEmpty()) return f
        val text = s.text.replace(marks, "").trim()
        fun cut(x: String, at: String): List<String> = x.split(*at.toCharArray()).filter { it.isNotEmpty() }
        fun List<String>.str() = joinToString("")

        val first = cut(text, "。；").firstOrNull() ?: ""
        val parts = cut(first, "，：")
        val head = (parts.firstOrNull() ?: "").cps(); val tail = (parts.lastOrNull() ?: "").cps()
        for (n in 1..3) {
            f.add("b$n" + head.take(n).str()); f.add("e$n" + tail.takeLast(n).str()); f.add("h$n" + head.takeLast(n).str())
        }
        val cs = first.cps()
        for (c in cs) f.add("u$c")
        for (i in 0 until cs.size - 1) f.add("g" + cs[i] + cs[i + 1])
        f.add("l" + minOf(cs.size / 3, 6))
        if (first.isNotEmpty() && tail.lastOrNull() == hs.last()) f.add("same")

        for (x in s.ex.take(4)) {
            val at = x.h.indexOf(h)
            if (at < 0) continue
            f.add("p" + (x.h.substring(0, at).cps().lastOrNull() ?: "^"))
            f.add("n" + (x.h.substring(at + h.length).cps().firstOrNull() ?: "$"))
            if (x.h == h) f.add("xsame")
        }
        f.add("L" + minOf(hs.size, 4)); f.add("z" + hs.last()); f.add("a" + hs.first())

        // words in the meaning that have a class of their own (an explanation is often a word like it)
        for (c in cut(text, "。；，").take(4)) if (c != h) {
            val k = classes(z, c)
            for (x in k) f.add("c$x")
            if (k.size == 1) f.add("C" + k[0])
        }
        val start = text.takeWhile { it !in "。；，：" }.cps()
        for (n in listOf(4, 3, 2)) if (start.size > n) {
            val w = start.takeLast(n).str()
            if (w == h) continue
            val c = classes(z, w).firstOrNull() ?: continue
            f.add("t$c"); break
        }
        for (n in listOf(3, 2)) if (start.size > n) {
            val w = start.take(n).str()
            if (w == h) continue
            val c = classes(z, w).firstOrNull() ?: continue
            f.add("s$c"); break
        }
        // the English
        val en = e.enList
        if (en.isNotEmpty()) {
            val to = en.count { it.startsWith("to ") }
            f.add("E" + (if (to == en.size) "a" else if (to == 0) "n" else "m"))
            if (en.any { it.endsWith("ly") }) f.add("Ely")
            if (en.any { it.startsWith("a ") || it.startsWith("an ") || it.startsWith("the ") }) f.add("Ea")
        }
        return f
    }
}
