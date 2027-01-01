package com.unoki99.fangfang.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import kotlin.math.ceil

// 語法課程: the course (from 不熟), a point's page, and the points in 不熟 and 認識 (as CourseViews.swift); and the pages
// that open over everything with it: its exercises, 終極測驗, 聽力測驗, 程度, 成就

/** the pages open now, the last one on top. (The ones under it stay as they were: a lesson closed, the course is where
 *  you left it) */
object CourseUI {
    sealed class Page {
        class Course : Page()
        class Point(val point: CoursePoint, val practise: Boolean = true) : Page()
        class Session(val run: CourseRun) : Page()
        class UltimateTest : Page()
        class Listening : Page()
        class Level : Page()
        class Medals : Page()
        class Videos : Page()
    }
    val stack = mutableStateListOf<Page>()
    fun open(p: Page) { stack.add(p) }
    fun close(p: Page) { stack.remove(p) }
}

/** (off in the course's own pages: there the point is what's being asked) */
val LocalCourseMarks = staticCompositionLocalOf { true }

@Composable
fun CourseHost() {
    // (another language, another user: nothing of the last one stays open)
    val now = Store.lang to Profiles.version
    var was by remember { mutableStateOf(now) }
    LaunchedEffect(now) { if (was != now) { was = now; CourseUI.stack.clear() } }
    val last = CourseUI.stack.lastOrNull()
    CompositionLocalProvider(LocalCourseMarks provides false) {
        for (p in CourseUI.stack.toList()) key(p) {
            BackHandler { CourseUI.close(p) }
            Box(Modifier.fillMaxSize().drawWithContent { if (p === last) drawContent() }) {
                StackHost(remember { NavStack() }) {
                    AppBackground(Modifier.pointerInput(Unit) { detectTapGestures { } }) {
                        val close = { CourseUI.close(p) }
                        when (p) {
                            is CourseUI.Page.Course -> CoursePage(close)
                            is CourseUI.Page.Point -> CoursePointPage(p.point, p.practise, close)
                            is CourseUI.Page.Session -> CourseSessionPage(p.run, close)
                            is CourseUI.Page.UltimateTest -> UltimatePage(close)
                            is CourseUI.Page.Listening -> ListeningPage(close)
                            is CourseUI.Page.Level -> ProficiencyPage(close)
                            is CourseUI.Page.Medals -> AchievementsPage(close)
                            is CourseUI.Page.Videos -> VideoDaysPage(close)
                        }
                    }
                }
            }
        }
    }
}

/** Enter presses the page's button (null: nothing to press now). (Always there: put on and taken off as there was
 *  something to press, the focus inside it was lost track of, and the next click stopped the app) */
@Composable
fun Modifier.enterPresses(act: (() -> Unit)?): Modifier {
    val fr = remember { FocusRequester() }
    val now by rememberUpdatedState(act)
    val on = act != null
    LaunchedEffect(on) { if (on) try { fr.requestFocus() } catch (_: Exception) {} }
    return this.focusRequester(fr).onKeyEvent { e ->
        val f = now
        if (f != null && e.type == KeyEventType.KeyDown && (e.key == Key.Enter || e.key == Key.NumPadEnter)) { f(); true } else false
    }.focusable()
}

/** a page of these: its title, and what's on it down the middle; bottom: buttons that stay at the foot */
@Composable
fun CourseFrame(title: String, onClose: () -> Unit, close: Boolean = true, width: Dp = 680.dp, scroll: ScrollState = rememberScrollState(),
                onEnter: (() -> Unit)? = null, bottom: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().navigationBarsPadding().imePadding().enterPresses(onEnter)) {
        TopBar(title, onClose, close = close, settings = false)
        Column(Modifier.weight(1f).fillMaxWidth().dragScrollY(scroll), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.widthIn(max = width).fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp), content = content)
            Spacer(Modifier.height(24.dp))
        }
        if (bottom != null) Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.widthIn(max = width).fillMaxWidth()) { bottom() }
        }
    }
}

/** the pages' own panel */
@Composable
fun SoftBox(modifier: Modifier = Modifier, radius: Dp = 18.dp, edge: Color = T.fnEdge, width: Dp = 1.dp, padding: PaddingValues = PaddingValues(16.dp),
            spacing: Dp = 14.dp, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(radius)
    Column(modifier.fillMaxWidth().clip(shape).background(T.fn.copy(alpha = 0.6f)).border(width, edge, shape).padding(padding),
        verticalArrangement = Arrangement.spacedBy(spacing), content = content)
}

/** a level's colour, the same as the word lists' levels */
fun cefrColour(level: Int): Color = levelColor(level + 1)

@Composable
fun LevelTag(level: Int) {
    val c = cefrColour(level)
    Box(Modifier.clip(CircleShape).background(c.copy(alpha = 0.28f)).border(1.5.dp, c, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp)) {
        Txt(GrammarCourse.levels[level.coerceIn(0, 5)], sz(13f, FontWeight.ExtraBold), T.glyph, maxLines = 1)
    }
}

/** an explanation in 中文, in 簡體 when the app is (the language's own words between ⟦ and ⟧ as they are) */
private fun rowText(s: String) = if (UILang.english) s else UILang.zh(s)
val CoursePoint.title: String get() = if (UILang.english && titleEn.isNotEmpty()) titleEn else UILang.zh(titleZh)
val CoursePoint.why: String get() = if (UILang.english) en else UILang.zh(zh)
val CoursePoint.task: String get() = if (UILang.english) taskEn else UILang.zh(taskZh)
val CourseUnit.title: String get() = if (UILang.english) en else UILang.zh(zh)

/** how far a point is: three dots to 認識, then a check */
@Composable
fun CourseDots(state: CourseState) {
    if (state.known) androidx.compose.material3.Icon(Icons.Rounded.Verified, null, Modifier.size(20.dp), T.knownInk)
    else Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        repeat(GrammarCourse.KNOWN) { i -> Box(Modifier.size(7.dp).background(if (i < state.level) T.unknownInk else T.muted.copy(alpha = 0.25f), CircleShape)) }
    }
}

// MARK: - the course

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CoursePage(onClose: () -> Unit) {
    Store.rev
    val lang = Store.lang
    val units = remember(lang) { GrammarCourse.units(lang) }
    val next = Store.courseNext
    // the units folded open (the one you're at, to begin with)
    val open = remember { mutableStateListOf<Int>().apply { next?.let { add(it.unit) } } }
    val here = remember { BringIntoViewRequester() }
    val start = remember { next?.unit ?: 0 }
    LaunchedEffect(Unit) { if (start > 0) { kotlinx.coroutines.delay(350); try { here.bringIntoView() } catch (_: Exception) {} } }
    // the unit just marked, and what its points were: 復原
    var undo by remember { mutableStateOf<Pair<Int, Map<String, List<Double>>>?>(null) }
    CourseFrame(tr("語法課程"), onClose, width = 720.dp) {
        HelpNote(tr("從 A1 到 C2 一步一步學語法。每個語法點先看說明再練習，之後按時複習；過了兩次複習就到「認識」。已經會的單元，直接按「測驗」：全部答對的語法點馬上算認識。"))
        // the six levels side by side, each as full as you know its points
        SoftBox(radius = 22.dp, padding = PaddingValues(horizontal = 10.dp, vertical = 14.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (l in 0..5) {
                    val ps = GrammarCourse.points(lang).filter { it.level == l }
                    val k = ps.count { Store.courseState(it.id).known }
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        LevelRing(l, k.toFloat() / maxOf(1, ps.size))
                        Txt("$k／${ps.size}", ff(FF.Caption2), T.muted, maxLines = 1)
                    }
                }
            }
        }
        val due = Store.courseDue
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            if (next != null) ProminentButton({ CourseUI.open(CourseUI.Page.Point(next)) }, Modifier.weight(1f)) {
                IconLabel(Icons.Rounded.PlayArrow, if (Store.courseLearning.isEmpty() && Store.courseKnown.isEmpty()) tr("開始") else tr("繼續"))
            }
            SoftButton({ CourseUI.open(CourseUI.Page.Session(CourseRun(CourseRun.Kind.REVIEW, due.take(12)))) }, Modifier.weight(1f), enabled = due.isNotEmpty()) {
                IconLabel(Icons.Rounded.History, tr("複習 {0}", due.size))
            }
        }
        if (lang == 1) SoftButton({ CourseUI.open(CourseUI.Page.UltimateTest()) }, Modifier.fillMaxWidth()) {
            IconLabel(Icons.Rounded.EmojiEvents, tr("終極測驗（{0}／{1}）", Store.ultimateDone, Ultimate.all.size))
        }
        for (u in units) key(u.id) {
            val known = u.points.count { Store.courseState(it.id).known }
            val isOpen = u.id in open
            Box(if (u.id == start) Modifier.bringIntoViewRequester(here) else Modifier) {
                SoftBox(radius = 22.dp, edge = if (isOpen) cefrColour(u.level).copy(alpha = 0.7f) else T.fnEdge, width = if (isOpen) 1.5.dp else 1.dp,
                    padding = PaddingValues(horizontal = 16.dp), spacing = 0.dp) {
                    Row(Modifier.fillMaxWidth().clickable { if (isOpen) open.remove(u.id) else open.add(u.id) }.hand().padding(vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        LevelTag(u.level)
                        Txt(u.title, ff(FF.Headline), T.glyph, Modifier.weight(1f))
                        if (known == u.points.size) androidx.compose.material3.Icon(Icons.Rounded.Verified, null, Modifier.size(20.dp), T.knownInk)
                        else Txt("$known／${u.points.size}", ff(FF.Subheadline), T.muted, maxLines = 1)
                        androidx.compose.material3.Icon(Icons.Rounded.KeyboardArrowDown, null, Modifier.size(20.dp).rotate(if (isOpen) 180f else 0f), T.muted)
                    }
                    AnimatedVisibility(isOpen) {
                        Column {
                            for (p in u.points) PointRow(p, first = p == u.points.first(), last = p == u.points.last(), next = p == next)
                            UnitButtons(u, known == u.points.size, undo?.takeIf { it.first == u.id }?.second,
                                onMark = { k -> undo = u.id to Store.setCourse(u.points, k) },
                                onUndo = { undo?.let { Store.restoreCourse(it.second) }; undo = null },
                                onTest = {
                                    undo = null
                                    CourseUI.open(CourseUI.Page.Session(CourseRun(CourseRun.Kind.TEST, u.points.filter { !Store.courseState(it.id).known })))
                                })
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LevelRing(level: Int, part: Float) {
    val c = cefrColour(level)
    Box(Modifier.size(44.dp).drawBehind {
        val w = 5.dp.toPx(); val o = androidx.compose.ui.geometry.Offset(w / 2, w / 2); val s = Size(size.width - w, size.height - w)
        drawArc(c.copy(alpha = 0.22f), 0f, 360f, false, o, s, style = Stroke(w))
        if (part > 0f) drawArc(c, -90f, 360f * part, false, o, s, style = Stroke(w, cap = StrokeCap.Round))
    }, contentAlignment = Alignment.Center) { Txt(GrammarCourse.levels[level], sz(14f, FontWeight.ExtraBold), T.glyph, maxLines = 1) }
}

/** under a unit's points: all of them 認識 at once (and taken back), or its test */
@Composable
private fun UnitButtons(u: CourseUnit, all: Boolean, undo: Map<String, List<Double>>?, onMark: (Boolean) -> Unit, onUndo: () -> Unit, onTest: () -> Unit) {
    Row(Modifier.padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        if (undo != null) SoftButton(onUndo, Modifier.weight(1f)) { IconLabel(Icons.Rounded.Undo, tr("復原"), ff(FF.Subheadline, FontWeight.SemiBold)) }
        else SoftButton({ onMark(!all) }, Modifier.weight(1f)) {
            IconLabel(if (all) Icons.Rounded.Close else Icons.Rounded.Check, if (all) tr("全部移回不熟") else tr("全部標為認識"), ff(FF.Subheadline, FontWeight.SemiBold))
        }
        if (!all) SoftButton(onTest, Modifier.weight(1f)) { IconLabel(Icons.Rounded.Checklist, tr("測驗"), ff(FF.Subheadline, FontWeight.SemiBold)) }
    }
}

/** a point on the track: its place on the line, its name, its dots */
@Composable
private fun PointRow(p: CoursePoint, first: Boolean, last: Boolean, next: Boolean) {
    val s = Store.courseState(p.id)
    val c = cefrColour(p.level); val line = T.muted.copy(alpha = 0.3f); val off = T.muted.copy(alpha = 0.5f); val paper = T.fn
    Row(Modifier.fillMaxWidth().clickable { CourseUI.open(CourseUI.Page.Point(p)) }.hand().drawBehind {
        val x = 11.dp.toPx(); val w = 2.dp.toPx(); val y = size.height / 2
        fun at(yy: Float) = androidx.compose.ui.geometry.Offset(x, yy)
        if (!first) drawLine(line, at(0f), at(y), w)
        if (!last) drawLine(line, at(y), at(size.height), w)
        drawCircle(if (s.known) c else paper, 9.dp.toPx(), at(y))
        drawCircle(if (s.tried || next) c else off, 9.dp.toPx(), at(y), style = Stroke(w))
        if (s.tried && !s.known) drawCircle(c, 4.dp.toPx(), at(y))
    }.padding(start = 34.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Txt(p.title, ff(FF.Body, if (next) FontWeight.Bold else null), T.glyph, Modifier.weight(1f).padding(vertical = 12.dp))
        if (s.isDue) androidx.compose.material3.Icon(Icons.Rounded.History, null, Modifier.size(16.dp), T.rustInk)
        if (s.tried) CourseDots(s)
        androidx.compose.material3.Icon(Icons.Rounded.ChevronRight, null, Modifier.size(18.dp), T.muted)
    }
}

// MARK: - a point: what it means and how it's made, sentences with it, the mistakes to avoid, and its practice

@Composable
private fun CoursePointPage(point: CoursePoint, practise: Boolean, onClose: () -> Unit) {
    Store.rev
    val s = Store.courseState(point.id)
    CourseFrame(tr("語法"), onClose, close = !practise, bottom = if (!practise) null else {
        {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                SoftButton({ Store.setCourse(point.id, !s.known) }) {
                    IconLabel(if (s.known) Icons.Rounded.Undo else Icons.Rounded.Check, if (s.known) tr("不熟") else tr("認識"))
                }
                ProminentButton({ CourseUI.open(CourseUI.Page.Session(CourseRun(CourseRun.Kind.LESSON, listOf(point)))) }, Modifier.weight(1f)) {
                    IconLabel(Icons.Rounded.School, tr("練習"))
                }
            }
        }
    }) { CoursePointBody(point) }
}

@Composable
fun ColumnScope.CoursePointBody(point: CoursePoint) {
    val s = Store.courseState(point.id)
    var found by remember(point) { mutableStateOf<List<ZhEx>>(emptyList()) }
    LaunchedEffect(point) { found = (Store.courseSentences(listOf(point))[point.id] ?: emptyList()).take(8) }
    Row(verticalAlignment = Alignment.CenterVertically) { LevelTag(point.level); Spacer(Modifier.weight(1f)); if (s.tried) CourseDots(s) }
    Txt(point.title, sz(28f, FontWeight.Bold), T.glyph)
    CourseExplanation(point)
    PointSection(tr("例句")) {
        for (f in point.fills) CourseSentence(CoursePoint.plain(f.text), f.en)
        for (o in point.orders) CourseSentence(o.pieces.joinToString(point.space), o.en)
        for ((t, en) in point.more) CourseSentence(t, en)
    }
    if (found.isNotEmpty()) PointSection(tr("詞典例句")) { for (x in found) CourseExample(x) }
    if (point.pairs.isNotEmpty()) PointSection(tr("常見錯誤")) {
        for (x in point.pairs) Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
            for (right in listOf(false, true)) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                androidx.compose.material3.Icon(if (right) Icons.Rounded.Check else Icons.Rounded.Close, null, Modifier.padding(top = 3.dp).size(18.dp), AnswerShine.colour(right))
                Txt(if (right) x.right else x.wrong, ff(FF.Body), T.glyph)
            }
            Txt(if (UILang.english) x.en else UILang.zh(x.zh), ff(FF.Footnote), T.muted)
        }
    }
}

@Composable
private fun PointSection(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Txt(title, ff(FF.Headline), T.btnInk)
        SoftBox(content = content)
    }
}

/** a sentence with the words that open, when its language's dictionary is there */
@Composable
fun CourseExample(x: ZhEx) {
    val z = Store.zh
    if (z != null) ZhExampleBlock(z, x) else Txt(x.h, ff(FF.Body), T.glyph)
}
@Composable
private fun CourseSentence(text: String, en: String) {
    val x = remember(text) { ZhEx(text, "", "") }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        CourseExample(x)
        if (en.isNotEmpty()) Txt(en, ff(FF.Footnote), T.muted)
    }
}

/** what a point is, how, when and why it's used, and what it contrasts with: a rule a line, its examples under it */
@Composable
fun CourseExplanation(point: CoursePoint) {
    Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
        if (point.details.isEmpty()) Txt(point.why, ff(FF.Body), T.glyph)
        for (d in point.details) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Txt(when (d.kind) {
                "w" -> tr("是什麼"); "m" -> tr("意思怎麼來的"); "h" -> tr("怎麼用"); "n" -> tr("什麼時候用"); "r" -> tr("放在哪裡")
                "y" -> tr("為什麼"); "c" -> tr("比較"); else -> tr("小心")
            }, ff(FF.Headline), T.btnInk)
            SoftBox(padding = PaddingValues(horizontal = 16.dp, vertical = 4.dp), spacing = 0.dp) {
                for ((i, r) in (if (UILang.english) d.en else d.zh).withIndex()) {
                    if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(T.fnEdge.copy(alpha = 0.7f)))
                    SelectionContainer {
                        Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            if (r.head.isNotEmpty() || r.body.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                if (r.head.isNotEmpty()) Txt(inked(rowText(r.head)), ff(FF.Body, FontWeight.SemiBold), T.glyph)
                                if (r.body.isNotEmpty()) Txt(inked(rowText(r.body)), ff(FF.Body), T.glyph)
                            }
                            if (r.examples.isNotEmpty()) {
                                val bar = T.correctInk.copy(alpha = 0.55f)
                                Column(Modifier.drawBehind { drawRoundRect(bar, size = Size(3.dp.toPx(), size.height), cornerRadius = CornerRadius(2.dp.toPx())) }.padding(start = 14.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)) { for (x in r.examples) Txt(inked(x), ff(FF.Body), T.glyph) }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** the words in ⟦ ⟧ in their own colour */
private fun inked(s: String): AnnotatedString = buildAnnotatedString {
    for ((n, piece) in s.split("⟦").withIndex()) {
        val end = piece.indexOf('⟧')
        if (n == 0 || end < 0) { append(piece); continue }
        withStyle(SpanStyle(color = T.correctInk)) { append(piece.substring(0, end)) }
        append(piece.substring(end + 1))
    }
}

// MARK: - the points in the lists of 不熟 and 認識

@Composable
fun CourseRow(p: CoursePoint) {
    val s = Store.courseState(p.id)
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        LevelTag(p.level)
        Txt(p.title, ff(FF.Body), T.glyph, Modifier.weight(1f))
        if (s.known) {
            val days = ceil((s.due - System.currentTimeMillis() / 1000.0) / 86_400).toInt()
            Txt(if (days <= 0) tr("今天複習") else tr("{0} 天後複習", days), ff(FF.Caption), if (days <= 0) T.rustInk else T.muted, maxLines = 1)
        } else CourseDots(s)
    }
}

/** 不熟: the course's points begun and not known yet, over the words */
@Composable
fun CourseLearningSection() {
    val ps = Store.courseLearning
    if (ps.isEmpty()) return
    SectionTitle(tr("不熟的語法（{0}）", ps.size))
    for (p in ps) key(p.id) {
        SwipeRow(start = tr("認識") to T.btnEdge, end = null, onStart = { Store.setCourse(p.id, true) }, onClick = { CourseUI.open(CourseUI.Page.Point(p)) }) { CourseRow(p) }
        RowDivider()
    }
}

/** 認識 → 語法: the course's points you know, by unit */
@Composable
fun CourseKnownList() {
    Store.rev
    val known = Store.courseKnown.map { it.id }.toSet()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
        if (known.isEmpty()) item { Txt(tr("還沒有認識的語法"), ff(FF.Body), T.muted, Modifier.padding(8.dp)) }
        for (u in GrammarCourse.units(Store.lang)) {
            val ps = u.points.filter { it.id in known }
            if (ps.isEmpty()) continue
            item(key = "u${u.id}") { SectionTitle(tr("{0}（{1}／{2}）", u.title, ps.size, u.points.size)) }
            for (p in ps) item(key = p.id) {
                SwipeRow(start = null, end = tr("不熟") to T.rustEdge, onEnd = { Store.setCourse(p.id, false) }, onClick = { CourseUI.open(CourseUI.Page.Point(p)) }) { CourseRow(p) }
                RowDivider()
            }
        }
    }
}

// MARK: - grammar you don't know yet, in the dictionary's sentences: underlined, with its name under the sentence (tap:
// its page)

object CourseMarks {
    private val kept = HashMap<String, List<CoursePoint>>()

    /** (what's in a sentence is looked for once; which of them you don't know, each time) */
    fun unknown(x: ZhEx): List<CoursePoint> {
        val l = Store.lang
        if (!Prefs.courseMarks.value || !GrammarCourse.has(l) || x.h.length > 200) return emptyList()
        val k = "$l|${x.h}|${x.code}"
        if (kept.size > 3000) kept.clear()
        return kept.getOrPut(k) { GrammarCourse.points(l).filter { it.find(x) != null } }.filter { !Store.courseState(it.id).known }
    }
    /** a word that is a grammar point's (雖然, 把, trots), read as the point is: the points you don't know */
    fun ofWord(word: String, reading: List<String>): List<CoursePoint> {
        val l = Store.lang
        if (!Prefs.courseMarks.value || !GrammarCourse.has(l) || word.isEmpty() || (l == 1 && !CourseReading.fits(word, 0, reading))) return emptyList()
        val w = if (l == 5) word.lowercase() else word
        return GrammarCourse.points(l).filter { p -> !Store.courseState(p.id).known && p.pattern.parts.any { a -> a.any { it.trim() == w } } }
    }
    fun places(x: ZhEx, points: List<CoursePoint>): List<IntRange> = points.flatMap { it.find(x) ?: emptyList() }

    /** the characters of this piece that are inside one of the places, underlined (from: where the piece begins) */
    fun marked(s: AnnotatedString, from: Int, places: List<IntRange>): AnnotatedString {
        val cut = places.mapNotNull { r -> val a = maxOf(r.first - from, 0); val b = minOf(r.last + 1 - from, s.length); if (a < b) a to b else null }
        if (cut.isEmpty()) return s
        return buildAnnotatedString {
            append(s)
            for ((a, b) in cut) addStyle(SpanStyle(textDecoration = TextDecoration.Underline, background = T.unknownInk.copy(alpha = 0.16f)), a, b)
        }
    }
}

/** the names of the points under a sentence */
@Composable
fun CourseMarkTags(points: List<CoursePoint>) {
    if (points.isEmpty()) return
    var shown by remember { mutableStateOf<CoursePoint?>(null) }
    Flow(Modifier.padding(top = 2.dp), spacing = 6.dp) {
        for (p in points) Row(Modifier.clip(CircleShape).background(T.unknownInk.copy(alpha = 0.1f)).border(1.dp, T.unknownInk.copy(alpha = 0.45f), CircleShape)
            .clickable { shown = p }.hand().padding(horizontal = 9.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Txt(GrammarCourse.levels[p.level.coerceIn(0, 5)], sz(10f, FontWeight.ExtraBold), T.unknownInk, maxLines = 1)
            Txt(p.title, ff(FF.Caption), T.unknownInk)
        }
    }
    // (over the entry it's in, which can be a sheet itself)
    shown?.let { p -> CoursePointSheet(p) { shown = null } }
}

@Composable
fun CoursePointSheet(p: CoursePoint, onClose: () -> Unit) {
    Store.rev
    val known = Store.courseState(p.id).known
    NoteSheet(tr("語法"), onClose, actions = {
        SoftButton({ Store.setCourse(p.id, !known) }) { Text(if (known) tr("不熟") else tr("認識")) }
        ProminentButton({ onClose(); UI.sheets.clear(); CourseUI.open(CourseUI.Page.Session(CourseRun(CourseRun.Kind.LESSON, listOf(p)))) }) { Text(tr("練習")) }
    }) {
        CompositionLocalProvider(LocalCourseMarks provides false) {
            Box(Modifier.weight(1f)) {
                StackHost(remember { NavStack() }) {
                    Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
                        Column(Modifier.widthIn(max = 680.dp).fillMaxWidth().padding(4.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) { CoursePointBody(p); Spacer(Modifier.height(20.dp)) }
                    }
                }
            }
        }
    }
}
