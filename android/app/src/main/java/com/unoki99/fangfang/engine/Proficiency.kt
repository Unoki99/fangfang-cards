package com.unoki99.fangfang.engine

import kotlin.math.floor
import kotlin.math.roundToInt

// 程度 (華語): an estimate of your level, A1 to C2, from what the app has seen (as Proficiency.swift)
//
// It's meant to be strict. The words, the characters, the grammar and the listening are each measured, and the weakest
// weighs most. What hasn't been seen isn't given: without tested grammar, tested listening, hours and recent answers it
// stops at B1, and the page says what it needs to see to go on. A word only swiped to 熟悉 counts for less than one that
// has held in reviews. Speaking and writing aren't measured at all.

class Proficiency {
    enum class Kind { WORDS, VERIFY, CHARS, GRAMMAR, PROVE, LISTENING, HOURS, VIDEOS, ANSWERS, ACCURACY }
    /** something it needs to see more of, for the next level. text: the level's name in it, or the unit; blocks: it alone
     *  keeps the estimate where it is */
    class Need(val kind: Kind, val text: String, val have: Double, val goal: Double, val blocks: Boolean)
    /** how many of a level's grammar points are known, marked, answered right, begun, failed */
    class Points { var known = 0.0; var claimed = 0; var proven = 0; var tried = 0; var failed = 0; var all = 0 }

    /** 0–6: below A1, A1 reached (1) … C2 reached (6) */
    var overall = 0.0; var words = 0.0; var chars = 0.0
    /** null: not tested yet */
    var grammar: Double? = null
    var listening: Double? = null
    /** how far listening and watching lets it go */
    var media = 0.0
    var knownWords = 0; var knownChars = 0; var hours = 0.0
    /** 0–3: how much there is to judge by (grammar, listening, answers) */
    var evidence = 0
    var needs: List<Need> = emptyList()
    /** the level the grammar's marks say, when it's higher than what has been answered right */
    var claimed = 0.0

    companion object {
        fun next(v: Double): String? = if (v >= 6) null else GrammarCourse.levels[minOf(5, v.toInt())]
        fun part(v: Double): Double = if (v >= 6) 1.0 else v - floor(v)
        const val WORD_SHARE = 0.65
        const val GRAMMAR_SHARE = 0.8
        val CHAR_GOALS = listOf(300.0, 700.0, 1300.0, 2000.0, 2800.0, 3800.0)
        /** (C2 has no word list: this many words) */
        const val C2_WORDS = 14_000.0
        const val DAYS = 60
        const val ENOUGH = 200

        /** log: the answers of the last DAYS days; videos: how much of the newest 20 in 華語 was understood (%) */
        fun work(p: Progress, zh: ZhDict, points: List<Points>, videos: List<Double>, listen: ListenLevel, from: String): Proficiency {
            val out = Proficiency()
            val prefix = "華語|"

            // ── the answers of the last 60 days: how far a word only swiped can be believed ──
            var right = 0; var answers = 0
            for ((k, v) in p.log) if (k.startsWith(prefix) && k.substring(prefix.length) >= from) {
                right += v.getOrElse(0) { 0 }; answers += v.getOrElse(0) { 0 } + v.getOrElse(1) { 0 }
            }
            val accuracy = if (answers > 0) right.toDouble() / answers else 0.0
            val sure = minOf(1.0, answers.toDouble() / ENOUGH)
            val trust = 0.7 + (minOf(0.95, maxOf(0.6, accuracy - 0.05)) - 0.7) * sure

            // ── the words ──
            val weight = HashMap<String, Double>()           // word key → how sure it's known
            val solid = HashSet<String>(); val other = HashSet<String>(); val notChars = HashSet<String>()
            var swiped = 0; var held = 0
            for ((k, st) in p.status) {
                if (st == 0 || Lang.kind(k) != 1) continue
                val card = Lang.charOf(k)
                if (st == 2) { card?.let { notChars.add(it) }; continue }
                var w = trust; var practised = false
                val s = p.srs[k]
                if (s != null && s.size >= 2 && s[1] >= 1) { w = if (s[1] >= SRS.MATURE_DAYS) 1.0 else 0.85; practised = true }
                if (card == null) { weight[k] = w; if (practised) held++ else swiped++ }
                for (c in k.substringBefore('\t').cps()) if (Zhuyin.isHan(c.firstCp())) (if (practised) solid else other).add(c)
            }
            out.knownWords = weight.size
            val allKnown = weight.values.sum()

            // the word lists' levels as CEFR's (TOCFL; without it, HSK)
            val tocfl = intArrayOf(0, 1, 1, 1, 2, 3, 4, 5); val hsk = intArrayOf(0, 1, 1, 2, 3, 3, 4, 5)
            val useTocfl = zh.entries.count { it.tocfl > 0 } > 1000
            val have = DoubleArray(6); val total = DoubleArray(6)
            for (e in zh.entries) {
                val l = if (useTocfl) e.tocfl else e.hsk
                if (l !in 1..7) continue
                val c = if (useTocfl) tocfl[l] else hsk[l]
                total[c] += 1.0; have[c] += weight[e.k] ?: 0.0
            }
            var haveSum = 0.0; var totalSum = 0.0; var wordNeed: Pair<Double, Double>? = null
            out.words = 5.0
            for (l in 1..5) {
                haveSum += have[l]; totalSum += total[l]
                if (total[l] <= 0) continue
                if (haveSum < WORD_SHARE * totalSum) {
                    out.words = (l - 1) + minOf(0.99, haveSum / (WORD_SHARE * totalSum)); wordNeed = haveSum to WORD_SHARE * totalSum
                    break
                }
            }
            if (out.words >= 5) { out.words = if (allKnown >= C2_WORDS) 6.0 else 5 + minOf(0.99, allKnown / C2_WORDS); wordNeed = allKnown to C2_WORDS }

            // ── the characters ──
            other.removeAll(solid); other.removeAll(notChars); solid.removeAll(notChars)
            out.knownChars = solid.size + other.size
            val chars = solid.size + other.size * trust
            out.chars = 6.0
            for ((i, g) in CHAR_GOALS.withIndex()) if (chars < g) {
                val before = if (i == 0) 0.0 else CHAR_GOALS[i - 1]
                out.chars = i + minOf(0.99, (chars - before) / (g - before)); break
            }

            // ── the grammar: the first level not passed. Not learned yet, it's only a limit; much of it tried and got
            //    wrong, it counts as the weakest ──
            var limit = 6.0; var grammarLevel = 6; var failing = false
            for (l in 0 until 6) {
                val g = points[l]
                if (g.all == 0 || g.known >= GRAMMAR_SHARE * g.all) continue
                grammarLevel = l
                if (l > 0 || g.tried > 0) out.grammar = l + minOf(0.99, g.known / (GRAMMAR_SHARE * g.all))
                failing = g.tried * 2 >= g.all && g.failed >= 0.4 * g.all
                limit = maxOf(l, 3) + 0.99
                break
            }
            if (grammarLevel == 6) out.grammar = 6.0
            // (what the points marked 熟悉 come to, answered or not: shown, while the estimate waits for some answers)
            out.claimed = 6.0
            for (l in 0 until 6) if (points[l].all > 0) {
                val part = points[l].claimed / (GRAMMAR_SHARE * points[l].all)
                if (part < 1) { out.claimed = l + minOf(0.99, part); break }
            }

            // ── listening and watching ──
            for ((k, v) in p.heard) if (k.startsWith(prefix)) out.hours += v.sum() / 60
            val understood = if (videos.isEmpty()) 0.0 else videos.average()
            val hourGoals = listOf(Triple(4.0, 5.0, 85.0), Triple(5.0, 20.0, 92.0), Triple(6.0, 60.0, 97.0))
            out.media = 6.0
            for (g in hourGoals) if (out.hours < g.second || (videos.size >= 5 && understood < g.third)) { out.media = g.first - 0.01; break }
            // (what was heard has to have been understood: without the test it stops at B1, like the rest)
            val heard = listen.value
            out.listening = heard
            val listenLimit = if (heard == null) 3.99 else 6.0

            // ── together: the weakest weighs most, and nothing goes past what has been seen ──
            val parts = arrayListOf(out.words, out.chars)
            val gr = out.grammar
            if ((failing || grammarLevel == 6) && gr != null) parts.add(gr)
            if (heard != null) parts.add(heard)
            val core = 0.7 * parts.min() + 0.3 * parts.average()
            val answerLimit = if (answers >= ENOUGH) (if (accuracy >= 0.7) 6.0 else 3.99) else 3.99
            val stop = minOf(minOf(limit, out.media), minOf(answerLimit, listenLimit))
            out.overall = maxOf(0.0, minOf(core, stop))
            out.evidence = (if (grammarLevel >= 3) 1 else 0) + (if (out.hours >= 5 && heard != null) 1 else 0) + (if (answers >= ENOUGH) 1 else 0)

            // ── what the next level needs ──
            val goal = floor(out.overall) + 1
            if (goal > 6) return out
            val level = GrammarCourse.levels[goal.toInt() - 1]
            val stopped = stop < core
            val needs = ArrayList<Need>()
            if (grammarLevel < 6 && (limit < goal || (gr ?: 0.0) < goal)) {
                val g = points[grammarLevel]; val name = GrammarCourse.levels[grammarLevel]; val blocks = failing || (stopped && limit < goal)
                if (g.claimed >= GRAMMAR_SHARE * g.all) {
                    // (marked, enough of them: only not shown yet. Each one answered right adds the quarter its mark lacks)
                    val more = maxOf(1.0, Math.ceil((GRAMMAR_SHARE * g.all - g.known) / 0.25))
                    needs.add(Need(Kind.PROVE, name, g.proven.toDouble(), g.proven + more, blocks))
                } else needs.add(Need(Kind.GRAMMAR, name, g.claimed.toDouble(), Math.ceil(GRAMMAR_SHARE * g.all), blocks))
            }
            if (answers < ENOUGH && (answerLimit < goal || answers < ENOUGH / 2)) needs.add(Need(Kind.ANSWERS, "", answers.toDouble(), ENOUGH.toDouble(), stopped && answerLimit < goal))
            else if (accuracy < 0.7) needs.add(Need(Kind.ACCURACY, "", (accuracy * 100).roundToInt().toDouble(), 70.0, stopped && answerLimit < goal))
            if ((heard ?: 0.0) < goal) {
                if (heard == null) needs.add(Need(Kind.LISTENING, "", listen.answered.toDouble(), ListenLevel.ENOUGH.toDouble(), stopped && listenLimit < goal))
                else needs.add(Need(Kind.LISTENING, level, floor(heard * 10) / 10, goal, false))
            }
            if (out.media < goal) hourGoals.firstOrNull { it.first == goal }?.let { g ->
                if (out.hours < g.second) needs.add(Need(Kind.HOURS, level, out.hours, g.second, stopped))
                if (videos.size >= 5 && understood < g.third) needs.add(Need(Kind.VIDEOS, level, understood.roundToInt().toDouble(), g.third, stopped))
            }
            if (out.words < goal) wordNeed?.let { needs.add(Need(Kind.WORDS, GrammarCourse.levels[minOf(5, out.words.toInt())], floor(it.first), Math.ceil(it.second), false)) }
            if (swiped > held && (out.words < goal || out.chars < goal)) needs.add(Need(Kind.VERIFY, "${(trust * 100).roundToInt()}%", held.toDouble(), (held + swiped).toDouble(), false))
            if (out.chars < goal) { val i = minOf(5, out.chars.toInt()); needs.add(Need(Kind.CHARS, GrammarCourse.levels[i], floor(chars), CHAR_GOALS[i], false)) }
            // (what holds it back first, then the furthest from done)
            out.needs = needs.sortedBy { if (it.blocks) 0 else 1 }
            return out
        }
    }
}
