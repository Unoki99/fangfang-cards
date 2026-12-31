package com.unoki99.fangfang

import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// 語法課程, 終極測驗, 聽力測驗 and 程度: where you are, kept with the progress (as GrammarCourse.swift, UltimateTest.swift,
// ListeningTest.swift and Proficiency.swift have it)

private fun nowSeconds() = System.currentTimeMillis() / 1000.0

/** "華語|<id>"; a 日語 or 瑞典語 point's id says its language */
private fun courseKey(id: String): String = Lang.all[GrammarCourse.langOf(id)] + "|" + id

fun Store.courseState(id: String) = CourseState(progress.course[courseKey(id)])

/** a lesson or a review done (test: 測驗, passed at once; helped: right only after another try) */
fun Store.courseDone(id: String, right: Int, wrong: Int, test: Boolean, helped: Boolean = false) {
    val s = courseState(id)
    s.done(right, wrong, test, helped, nowSeconds())
    keepCourse(courseKey(id), s.kept)
}

/** moved by hand, as a word: to 熟悉, or back to 不熟 */
fun Store.setCourse(id: String, known: Boolean) {
    val s = courseState(id); val now = nowSeconds()
    s.level = if (known) maxOf(s.level, GrammarCourse.KNOWN) else minOf(s.level, 1)
    s.due = if (known) now + GrammarCourse.steps[s.level] * 86_400 else now
    s.last = now
    keepCourse(courseKey(id), s.kept)
}

/** a whole unit marked 熟悉, or back to 不熟; what they were before, for 復原 */
fun Store.setCourse(points: List<CoursePoint>, known: Boolean): Map<String, List<Double>> {
    val now = nowSeconds()
    val before = HashMap<String, List<Double>>(); val after = HashMap<String, List<Double>>()
    val change = points.filter { courseState(it.id).known != known }
    for ((i, p) in change.withIndex()) {
        val s = courseState(p.id)
        before[p.id] = if (s.tried) s.kept else listOf(-1.0, 0.0, 0.0, 0.0, 0.0)
        s.level = if (known) GrammarCourse.KNOWN else minOf(s.level, 1)
        // (their reviews spread over the two weeks after the first, not all on one day)
        s.due = if (known) now + (GrammarCourse.steps[s.level] + i * 14.0 / change.size) * 86_400 else now
        s.last = now
        after[courseKey(p.id)] = s.kept
    }
    if (after.isNotEmpty()) keepCourses(after)
    return before
}
/** 復原 (as of now, so it's the newest on every device) */
fun Store.restoreCourse(before: Map<String, List<Double>>) {
    val now = nowSeconds()
    keepCourses(before.entries.associate { (id, v) -> courseKey(id) to v.mapIndexed { i, x -> if (i == 2) now else x } })
}

/** (of the language open) */
val Store.courseKnown: List<CoursePoint> get() = GrammarCourse.points(lang).filter { courseState(it.id).known }
val Store.courseLearning: List<CoursePoint> get() = GrammarCourse.points(lang).filter { val s = courseState(it.id); s.tried && !s.known }
val Store.courseDue: List<CoursePoint> get() = GrammarCourse.points(lang).filter { courseState(it.id).isDue }.sortedBy { courseState(it.id).due }
/** the next point of the course not begun yet */
val Store.courseNext: CoursePoint? get() = GrammarCourse.points(lang).firstOrNull { !courseState(it.id).tried }

/** (kept while the app is open; another dictionary: looked for again) */
private val foundSentences = HashMap<String, List<ZhEx>>()
private var foundIn: ZhDict? = null
/** the dictionary's sentences with these points' structures (looked for away from the page) */
suspend fun Store.courseSentences(points: List<CoursePoint>): Map<String, List<ZhEx>> {
    val z = zh
    if (z !== foundIn) { foundSentences.clear(); foundIn = z }
    val want = points.filter { !it.pattern.isEmpty && foundSentences[it.id] == null && it.lang == z?.lang }
    if (z != null && want.isNotEmpty()) {
        val known = if (z.lang == 1) zhCharSets().known.toSet() else emptySet()
        val got = withContext(Dispatchers.Default) { GrammarCourse.search(want, z, known) }
        for (p in want) foundSentences[p.id] = got[p.id] ?: emptyList()
    }
    return points.associate { it.id to (foundSentences[it.id] ?: emptyList()) }
}

// ── 終極測驗 ──

private fun ultKey(q: UltimateQuestion) = "華語|=" + q.plain
/** (kept with the course: right last time or not, when, how often) */
fun Store.ultimateRight(q: UltimateQuestion) = (progress.course[ultKey(q)]?.firstOrNull() ?: 0.0) >= 1
val Store.ultimateDone: Int get() = Ultimate.all.count { ultimateRight(it) }
private fun Store.note(k: String, right: Boolean) {
    val old = progress.course[k]
    keepCourse(k, listOf(if (right) 1.0 else 0.0, 0.0, nowSeconds(), (old?.getOrNull(3) ?: 0.0) + (if (right) 1 else 0), (old?.getOrNull(4) ?: 0.0) + (if (right) 0 else 1)))
}
fun Store.noteUltimate(q: UltimateQuestion, right: Boolean) = note(ultKey(q), right)
/** a round: the ones not right yet first, then the ones right longest ago */
fun Store.ultimateRound(): List<UltimateQuestion> {
    val not = Ultimate.all.filter { !ultimateRight(it) }.shuffled()
    val old = Ultimate.all.filter { ultimateRight(it) }.sortedBy { progress.course[ultKey(it)]?.getOrNull(2) ?: 0.0 }
    return (not + old).take(Ultimate.COUNT).shuffled()
}

// ── 聽力測驗 ──

val Store.listenLevel: ListenLevel get() = ListenLevel(progress.course)
fun Store.noteListen(q: ListenItem, right: Boolean) = note(q.key, right)
/** the next one at this level (or the nearest that has one left): not heard yet first, then the one heard longest ago */
fun Store.nextListen(level: Int, used: Set<String>): ListenItem? {
    for (l in listOf(0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5).map { level + it }.filter { it in 0..5 }) {
        val left = ListenItem.all.filter { it.level == l && it.id !in used }
        left.filter { progress.course[it.key] == null }.randomOrNull()?.let { return it }
        left.minByOrNull { progress.course[it.key]?.getOrNull(2) ?: 0.0 }?.let { return it }
    }
    return null
}

// ── 程度 ──

/** (null: no 華語 dictionary) */
suspend fun Store.proficiency(): Proficiency? {
    val z = zh?.takeIf { it.lang == 1 } ?: return null
    val points = List(6) { Proficiency.Points() }
    for (p in GrammarCourse.points(1)) {
        val g = points[p.level]; g.all++
        val s = courseState(p.id)
        if (s.tried) g.tried++
        if (s.known) g.claimed++
        if (s.known && !s.unproven) g.proven++
        if (s.tried && s.level == 0) g.failed++
        // (marked by hand and never answered: a little less, so a level isn't passed on that alone)
        g.known += if (s.known) (if (s.unproven) 0.75 else 1.0) else if (s.level > 0) 0.5 else 0.0
    }
    val videos = progress.seen.filter { it.value.size >= 2 && it.value[0] > 0 && seenLang(it.key) == "zh" }.values.sortedByDescending { it[1] }.take(20).map { it[0] }
    val listen = listenLevel
    val from = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date(System.currentTimeMillis() - Proficiency.DAYS * 86_400_000L))
    val p = progress.copy()
    return withContext(Dispatchers.Default) { Proficiency.work(p, z, points, videos, listen, from) }
}
