package com.unoki99.fangfang.engine

import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.pow

// 語法課程 (華語, 日語, 瑞典語): the courses themselves, and how far you are on them (as GrammarCourse.swift)
//
// The courses are the app's own (assets: grammar_course.json, grammar_ja.json, grammar_sv.json, the same files as the
// iPhone's): the points chosen, their order, the explanations, the sentences and the exercises were written for it. The
// dictionary's example sentences are found when they're needed, in the dictionary you have installed.
//
// A point is learned like a word: its lesson passed puts it on the ladder (level 1), and each review passed when it's
// due takes it up a step. From level 3 it's 熟悉; a review failed brings it back to 不熟.

class CoursePoint(
    val id: String, val titleZh: String, val titleEn: String,
    /** what to write when it's a sentence of your own (中文, English) */
    val taskZh: String, val taskEn: String,
    val pattern: CoursePattern,
    /** Lang: 1 華語, 4 日語, 5 瑞典語 */
    val lang: Int,
    /** (a dictionary sentence with one of these isn't this structure: 先生 for 先…再…) */
    val not: List<String>,
    val zh: String, val en: String,
    /** more sentences with it, and what they mean (only to read) */
    val more: List<Pair<String, String>>,
    val fills: List<Fill>, val orders: List<Order>,
    /** a sentence to put together when the AI can't check one of your own (null: one of the orders) */
    val puzzle: Order?,
    val pairs: List<Mistake>, val details: List<Detail>,
    /** 0 A1 … 5 C2 */
    val level: Int, val unit: Int,
) {
    /** a sentence with its parts in [ ], what it means, and three wrong ways to fill it */
    class Fill(val text: String, val en: String, val wrong: List<String>)
    /** pieces to put in order (the first stays first), what it means, and other orders that are right too */
    class Order(val pieces: List<String>, val en: String, val also: List<String>)
    /** a wrong sentence, the right one, and why */
    class Mistake(val wrong: String, val right: String, val zh: String, val en: String)
    /** a part of the explanation: w what it is, m how its words give it its meaning, h how it's formed, n when it's used,
     *  r where it goes, y why it's so, c what it contrasts with, e what to watch out for. The language's own words are
     *  in ⟦ ⟧ */
    class Detail(val kind: String, val zh: List<Row>, val en: List<Row>)
    /** one rule: the form or the case, what it says, and its examples (any of them can be empty) */
    class Row(val head: String, val body: String, val examples: List<String>)

    /** between the words of its sentences */
    val space: String get() = if (lang == 5) " " else ""

    /** where it is in a sentence (null: it isn't, or it's a word that only looks like it). readings: 華語, each
     *  character's reading there, when it's known: 將 read ㄑㄧㄤ isn't the 將 of the course */
    fun find(s: String, readings: List<String>? = null): List<IntRange>? {
        if (pattern.isEmpty || not.any { s.contains(it) }) return null
        return pattern.match(s, readings)
    }
    /** in one of the dictionary's sentences */
    fun find(x: ZhEx): List<IntRange>? = if (find(x.h) == null) null else find(x.h, if (lang == 1) CourseReading.of(x) else null)

    override fun equals(other: Any?) = other is CoursePoint && other.id == id
    override fun hashCode() = id.hashCode()

    companion object {
        /** "我[是]瑞典人。" → the text around the blanks, and what goes in them */
        fun cut(s: String): Pair<List<String>, List<String>> {
            val around = arrayListOf(StringBuilder()); val blanks = ArrayList<StringBuilder>(); var inside = false
            for (ch in s) when {
                ch == '[' -> { inside = true; blanks.add(StringBuilder()) }
                ch == ']' -> { inside = false; around.add(StringBuilder()) }
                inside -> blanks.last().append(ch)
                else -> around.last().append(ch)
            }
            return around.map { it.toString() } to blanks.map { it.toString() }
        }
        fun plain(s: String) = s.filter { it != '[' && it != ']' }
    }
}

class CourseUnit(val id: Int, val level: Int, val zh: String, val en: String, val points: List<CoursePoint>)

object GrammarCourse {
    val levels = listOf("A1", "A2", "B1", "B2", "C1", "C2")
    /** days to the next review at each level, and the level a point is 熟悉 from */
    val steps = listOf(0.0, 1.0, 3.0, 7.0, 16.0, 35.0, 80.0)
    const val KNOWN = 3

    /** a file of the app's assets as text (set by the app when it starts) */
    var source: (String) -> String? = { null }

    private val zhUnits by lazy { load("grammar_course", 1) }
    private val jaUnits by lazy { load("grammar_ja", 4) }
    private val svUnits by lazy { load("grammar_sv", 5) }
    private val zhPoints by lazy { zhUnits.flatMap { it.points } }
    private val jaPoints by lazy { jaUnits.flatMap { it.points } }
    private val svPoints by lazy { svUnits.flatMap { it.points } }

    /** the languages with a course */
    fun has(lang: Int) = lang == 1 || lang == 4 || lang == 5
    fun units(lang: Int): List<CourseUnit> = when (lang) { 1 -> zhUnits; 4 -> jaUnits; 5 -> svUnits; else -> emptyList() }
    fun points(lang: Int): List<CoursePoint> = when (lang) { 1 -> zhPoints; 4 -> jaPoints; 5 -> svPoints; else -> emptyList() }
    fun point(id: String): CoursePoint? = points(langOf(id)).firstOrNull { it.id == id }
    /** a 日語 or 瑞典語 point's id says its language */
    fun langOf(id: String) = if (id.startsWith("ja_")) 4 else if (id.startsWith("sv_")) 5 else 1

    private fun strs(a: Any?): List<String> = (a as? List<*>)?.map { it as? String ?: "" } ?: emptyList()

    fun parse(text: String, lang: Int): List<CourseUnit> {
        val top = JReader(text).any() as? Map<*, *> ?: return emptyList()
        return (top["units"] as? List<*> ?: emptyList<Any?>()).mapIndexedNotNull { n, u0 ->
            val u = u0 as? Map<*, *> ?: return@mapIndexedNotNull null
            val lv = levels.indexOf(u["lv"] as? String ?: "").coerceAtLeast(0)
            CourseUnit(n, lv, u["zh"] as? String ?: "", u["en"] as? String ?: "", (u["points"] as? List<*> ?: emptyList<Any?>()).mapNotNull { p0 ->
                val p = p0 as? Map<*, *> ?: return@mapNotNull null
                fun t(k: String) = p[k] as? String ?: ""
                fun rows(k: String) = (p[k] as? List<*> ?: emptyList<Any?>()).mapNotNull { it as? List<*> }
                fun order(r: List<*>) = if (r.size < 3) null else CoursePoint.Order(strs(r[0]), r[1] as? String ?: "", strs(r[2]))
                fun lines(x: Any?) = (x as? List<*> ?: emptyList<Any?>()).mapNotNull { l0 ->
                    (l0 as? List<*>)?.takeIf { it.size >= 3 }?.let { CoursePoint.Row(it[0] as? String ?: "", it[1] as? String ?: "", strs(it[2])) }
                }
                val wt = strs(p["wt"])
                CoursePoint(t("id"), t("t"), t("te"), wt.firstOrNull() ?: "", wt.lastOrNull() ?: "", CoursePattern(t("p"), lang == 5), lang,
                    t("n").split("／").filter { it.isNotEmpty() }, t("zh"), t("en"),
                    rows("e").filter { it.size == 2 }.map { (it[0] as? String ?: "") to (it[1] as? String ?: "") },
                    rows("s").filter { it.size >= 3 }.map { CoursePoint.Fill(it[0] as? String ?: "", it[1] as? String ?: "", strs(it[2])) },
                    rows("o").mapNotNull { order(it) }, (p["pz"] as? List<*>)?.let { order(it) },
                    rows("x").filter { it.size >= 4 }.map { r -> val s = strs(r); CoursePoint.Mistake(s[0], s[1], s[2], s[3]) },
                    rows("d").filter { it.size >= 3 }.map { CoursePoint.Detail(it[0] as? String ?: "", lines(it[1]), lines(it[2])) },
                    lv, n)
            })
        }
    }
    private fun load(file: String, lang: Int): List<CourseUnit> = try { source("$file.json")?.let { parse(it, lang) } ?: emptyList() } catch (_: Exception) { emptyList() }

    /** the dictionary's sentences with these points' structures, at most 12 each, the easiest first (few characters you
     *  don't know, then short) */
    fun search(want: List<CoursePoint>, zh: ZhDict, known: Set<String>): Map<String, List<ZhEx>> {
        val out = HashMap<String, ArrayList<ZhEx>>(); val seen = HashMap<String, HashSet<String>>()
        var left = want
        val n = zh.entries.size
        if (n == 0) return emptyMap()
        // (from anywhere in the dictionary, so it isn't always ㄅ's words)
        val start = kotlin.random.Random.nextInt(n)
        val sizes = when (zh.lang) { 5 -> 12..90; 4 -> 6..40; else -> 6..28 }
        for (i in 0 until n) {
            if (left.isEmpty()) break
            for (s in zh.entries[(start + i) % n].senses) for (x in s.ex) {
                if (x.h.length !in sizes || x.isQuote || x.h.contains("∥") || x.h.contains("《")) continue
                for (p in left) if (p.find(x) != null && seen.getOrPut(p.id) { HashSet() }.add(x.h)) out.getOrPut(p.id) { ArrayList() }.add(x)
            }
            if (left.any { (out[it.id]?.size ?: 0) >= 50 }) left = left.filter { (out[it.id]?.size ?: 0) < 50 }
        }
        fun hard(x: ZhEx) = x.h.cps().count { Zhuyin.isHan(it.firstCp()) && it !in known } * 6 + x.h.length
        return out.mapValues { (_, xs) -> xs.map { it to hard(it) }.sortedBy { it.second }.take(12).map { it.first } }
    }
}

/** a structure's written parts, to find it in a sentence: "雖然…但是／可是". words (瑞典語): each part is whole words, with
 *  a space at both ends of it */
class CoursePattern(s: String, val words: Boolean) {
    val parts: List<List<String>> = s.split("…").map { it.split("／").filter { a -> a.isNotEmpty() } }.filter { it.isNotEmpty() }
    val isEmpty: Boolean get() = parts.isEmpty()

    /** where each part is, one after the other (null: not all there) */
    fun match(text: String, readings: List<String>? = null): List<IntRange>? {
        if (isEmpty) return null
        // (in Swedish: small letters, and a space for whatever isn't a letter, one for one, so the places stay the same)
        val t = if (!words) text else buildString { append(' '); for (c in text) append(if (c.isLetterOrDigit()) c.lowercaseChar() else ' '); append(' ') }
        val out = ArrayList<IntRange>()
        var from = 0
        for (alts in parts) {
            var at = -1; var len = 0
            for (a in alts) {
                var i = t.indexOf(a, from)
                // (read another way there: the next place)
                if (readings != null && !words) while (i >= 0 && !CourseReading.fits(a, t.codePointCount(0, i), readings)) i = t.indexOf(a, i + 1)
                if (i < 0) continue
                if (at < 0 || i < at || (i == at && a.length > len)) { at = i; len = a.length }
            }
            if (at < 0) return null
            if (words) {
                // (without the spaces around it; the text itself has none before it. The space after it may be the next
                // one's space before)
                out.add(at until at + len - 2)
                from = at + len - 1
            } else { out.add(at until at + len); from = at + len }
        }
        return out
    }
}

/** 華語: how a structure's characters are read when they are that structure (將 ㄐㄧㄤ, not ㄐㄧㄤˋ or ㄑㄧㄤ; 得 ˙ㄉㄜ, not ㄉㄜˊ
 *  or ㄉㄟˇ). Only the characters with more than one reading; 一 and 不 change their tones by the next one */
object CourseReading {
    private val one: Map<Char, Set<String>> = mapOf(
        '將' to setOf("ㄐㄧㄤ"), '更' to setOf("ㄍㄥˋ"), '了' to setOf("˙ㄌㄜ"), '都' to setOf("ㄉㄡ"), '還' to setOf("ㄏㄞˊ"), '比' to setOf("ㄅㄧˇ"), '使' to setOf("ㄕˇ"),
        '於' to setOf("ㄩˊ"), '其' to setOf("ㄑㄧˊ"), '當' to setOf("ㄉㄤ"), '差' to setOf("ㄔㄚ", "ㄔㄚˋ"), '相' to setOf("ㄒㄧㄤ"), '禁' to setOf("ㄐㄧㄣ"),
        '便' to setOf("ㄅㄧㄢˋ"), '只' to setOf("ㄓˇ"), '難' to setOf("ㄋㄢˊ"), '與' to setOf("ㄩˇ"), '好' to setOf("ㄏㄠˇ"), '地' to setOf("˙ㄉㄜ"), '嗎' to setOf("˙ㄇㄚ"),
        '幾' to setOf("ㄐㄧ"), '否' to setOf("ㄈㄡˇ"), '著' to setOf("˙ㄓㄜ"), '為' to setOf("ㄨㄟˋ", "ㄨㄟˊ"), '要' to setOf("ㄧㄠˋ"), '說' to setOf("ㄕㄨㄛ"),
        '看' to setOf("ㄎㄢˋ"), '從' to setOf("ㄘㄨㄥˊ"), '的' to setOf("˙ㄉㄜ"), '過' to setOf("ㄍㄨㄛˋ"), '會' to setOf("ㄏㄨㄟˋ"), '乾' to setOf("ㄍㄢ"),
        '論' to setOf("ㄌㄨㄣˋ"), '既' to setOf("ㄐㄧˋ"))
    /** 得: by the word it's in */
    private val de = mapOf("得" to "˙ㄉㄜ", "免得" to "˙ㄉㄜ", "得以" to "ㄉㄜˊ", "不得不" to "ㄉㄜˊ", "難得" to "ㄉㄜˊ")

    /** a sentence's readings, one for each character ("": none known); null when it has none */
    fun of(x: ZhEx): List<String>? {
        if (x.code.isEmpty()) return null
        val out = ArrayList<String>()
        for (p in ZhDict.pieces(x)) for (i in p.text.indices) out.add(p.tw?.getOrNull(i) ?: "")
        return if (out.size == x.h.codePointCount(0, x.h.length)) out else null
    }
    fun fits(part: String, at: Int, readings: List<String>): Boolean {
        for ((i, c) in part.withIndex()) {
            val r = readings.getOrNull(at + i) ?: continue
            if (r.isEmpty() || r == "_" || r == "-") continue
            if (c == '得') { val want = de[part]; if (want != null && want != r) return false }
            else { val want = one[c]; if (want != null && r !in want) return false }
        }
        return true
    }
}

/** where you are with one point */
class CourseState(v: List<Double>? = null) {
    /** 0–6 (3 and up: 熟悉) */
    var level = 0
    var due = 0.0
    /** when it was last answered (0: never) */
    var last = 0.0
    var right = 0
    var wrong = 0
    init {
        // (a level under 0: marked and taken back, the same as never begun; kept so that the other devices take it back too)
        if (v != null && v.size >= 5 && v[0] >= 0) { level = v[0].toInt(); due = v[1]; last = v[2]; right = v[3].toInt(); wrong = v[4].toInt() }
    }
    val tried: Boolean get() = last > 0
    /** marked by hand, never answered */
    val unproven: Boolean get() = right == 0
    val known: Boolean get() = level >= GrammarCourse.KNOWN
    val isDue: Boolean get() = tried && due <= System.currentTimeMillis() / 1000.0
    val kept: List<Double> get() = listOf(level.toDouble(), due, last, right.toDouble(), wrong.toDouble())

    /** a lesson or a review done (test: 測驗, passed at once; helped: right only after another try) */
    fun done(r: Int, w: Int, test: Boolean, helped: Boolean, now: Double) {
        // (a review before it's due says little: it doesn't take the point up)
        val counts = !tried || due <= now
        right += r; wrong += w
        if (w > 0) { level = if (known) 1 else maxOf(0, level - 1); due = now + 600 }
        // (typed wrong, then chosen right: it stays where it is, and comes back tomorrow)
        else if (helped) due = now + 86_400
        else if (test && level < GrammarCourse.KNOWN) { level = GrammarCourse.KNOWN; due = now + GrammarCourse.steps[level] * 86_400 }
        else if (counts) { level = minOf(GrammarCourse.steps.size - 1, level + 1); due = now + GrammarCourse.steps[level] * 86_400 }
        last = now
    }
}

// MARK: - 終極測驗 (華語): sentences with their structures taken out (assets: ultimate_zh.json)

class UltimateQuestion(val text: String, val en: String, val wrong: List<String>, val zhWhy: String, val enWhy: String) {
    val plain: String get() = CoursePoint.plain(text)
    val answer: String get() = CoursePoint.cut(text).second.joinToString("…")
}

object Ultimate {
    const val COUNT = 20
    private val top: Map<*, *> by lazy { try { GrammarCourse.source("ultimate_zh.json")?.let { JReader(it).any() as? Map<*, *> } } catch (_: Exception) { null } ?: emptyMap<String, Any?>() }
    /** structure → what it's for (中文, English) */
    val uses: Map<String, List<String>> by lazy {
        (top["uses"] as? Map<*, *> ?: emptyMap<String, Any?>()).entries.associate { (k, v) -> k.toString() to ((v as? List<*>)?.map { it as? String ?: "" } ?: emptyList()) }
    }
    val all: List<UltimateQuestion> by lazy {
        (top["q"] as? List<*> ?: emptyList<Any?>()).mapNotNull { r0 ->
            val r = r0 as? List<*> ?: return@mapNotNull null
            if (r.size < 5) null else UltimateQuestion(r[0] as? String ?: "", r[1] as? String ?: "", (r[2] as? List<*>)?.map { it as? String ?: "" } ?: emptyList(), r[3] as? String ?: "", r[4] as? String ?: "")
        }
    }
}

// MARK: - 聽力測驗 (華語): something said, not shown, and a question about it (assets: listen_zh.json)

class ListenItem(
    val id: String,
    /** 0 A1 … 5 C2 */
    val level: Int,
    /** who says it (A a man, B a woman, N one voice alone), and what */
    val lines: List<Pair<String, String>>,
    val zh: String, val en: String,
    /** in Chinese and in English; the first is the right one */
    val choices: List<Pair<String, String>>,
) {
    /** kept with the course, so it's synced */
    val key: String get() = "華語|~l:$id"
    companion object {
        val all: List<ListenItem> by lazy {
            try {
                (GrammarCourse.source("listen_zh.json")?.let { JReader(it).any() as? List<*> } ?: emptyList<Any?>()).mapNotNull { x0 ->
                    val x = x0 as? Map<*, *> ?: return@mapNotNull null
                    fun pairs(k: String) = (x[k] as? List<*> ?: emptyList<Any?>()).mapNotNull { r -> (r as? List<*>)?.takeIf { it.size == 2 }?.let { (it[0] as? String ?: "") to (it[1] as? String ?: "") } }
                    val q = (x["q"] as? List<*>)?.map { it as? String ?: "" } ?: return@mapNotNull null
                    val s = pairs("s"); val o = pairs("o")
                    if (s.isEmpty() || o.size != 4 || q.size != 2) null else ListenItem(x["id"] as? String ?: "", (x["l"] as? Number)?.toInt() ?: 0, s, q[0], q[1], o)
                }
            } catch (_: Exception) { emptyList() }
        }
    }
}

/** how listening stands, from the last answer to each item. value: 0–6 as the others in 程度 (A1 is 1); null: not enough
 *  answered yet */
class ListenLevel(course: Map<String, List<Double>>, items: List<ListenItem> = ListenItem.all) {
    var value: Double? = null; private set
    var answered = 0; private set
    init {
        val got = items.mapNotNull { q -> course[q.key]?.firstOrNull()?.let { q.level.toDouble() to (it >= 1) } }
        answered = got.size
        if (answered >= ENOUGH) {
            // (how likely each level is, with these answers: at a level just reached, four in five of its questions are
            // right; far above it, one in four by luck alone. A little low is taken rather than the middle: it's strict)
            val s = (0..120).map { i ->
                val v = i * 0.05
                var x = -((v - 2) / 2.2).pow(2) / 2
                for ((l, ok) in got) { val p = 0.25 + 0.75 / (1 + exp(-2.5 * (v - (l + 0.6)))); x += ln(if (ok) p else 1 - p) }
                x
            }
            val top = s.max()
            val w = s.map { exp(it - top) }
            val part = w.sum() * 0.35
            var sum = 0.0
            for ((i, x) in w.withIndex()) { sum += x; if (sum >= part) { value = i * 0.05; break } }
        }
    }
    companion object { const val ENOUGH = 12 }
}
