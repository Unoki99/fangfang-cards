package com.unoki99.fangfang.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.launch
import java.util.Date
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

// 聽力測驗 and 程度 (as ListeningTest.swift and Proficiency.swift)

/** a level's name: 0 to 6 (6: C2 reached) */
fun levelName(v: Double): String = if (v < 1) tr("A1 以下") else GrammarCourse.levels[minOf(5, v.toInt() - 1)]

// MARK: - 聽力測驗: something said, not shown; the question comes when it has been heard, what was said after the answer

@Composable
fun ListeningPage(onClose: () -> Unit) {
    val count = 12; val most = 2
    val scope = rememberCoroutineScope()
    val used = remember { HashSet<String>() }
    var now by remember { mutableStateOf<ListenItem?>(null) }
    var picked by remember { mutableStateOf<String?>(null) }
    // (how often this one has been started, and whether it was heard to the end once)
    var plays by remember { mutableIntStateOf(0) }
    var heard by remember { mutableStateOf(false) }
    var speaking by remember { mutableStateOf(false) }
    var asked by remember { mutableIntStateOf(0) }
    var right by remember { mutableIntStateOf(0) }
    var level by remember { mutableIntStateOf(1) }
    var streak by remember { mutableIntStateOf(0) }
    var over by remember { mutableStateOf(false) }

    fun stop() { if (speaking) { speaking = false; ZhSpeech.stop() } }
    fun next() {
        stop()
        val q = if (asked < count) Store.nextListen(level, used) else null
        if (q == null) { over = true; now = null; return }
        used.add(q.id); picked = null; plays = 0; heard = false; now = q
    }
    fun start() {
        // (from where it stands; the first time from A2)
        level = (Store.listenLevel.value?.toInt() ?: 1).coerceIn(0, 5)
        used.clear(); asked = 0; right = 0; streak = 0; over = false
        next()
    }
    fun play(q: ListenItem) {
        if (speaking || (picked == null && plays >= most)) return
        val counted = picked == null
        if (counted) plays++
        speaking = true
        Player.stop()
        scope.launch {
            // (slower for the first levels, a natural pace from B2)
            val ok = ZhSpeech.speakLines(q.lines, listOf(0.76f, 0.82f, 0.9f, 0.96f, 1f, 1.02f)[q.level.coerceIn(0, 5)])
            if (now !== q) return@launch
            speaking = false
            // (no voice, or it couldn't be said: that wasn't a hearing)
            if (ok) heard = true else if (counted && picked == null) plays--
        }
    }
    LaunchedEffect(Unit) { if (now == null && !over) start() }
    DisposableEffect(Unit) { onDispose { ZhSpeech.stop() } }
    val scroll = rememberScrollState()
    LaunchedEffect(now) { scroll.scrollTo(0) }
    val q = now
    val onward: () -> Unit = { asked++; next() }
    CourseFrame(if (q == null) tr("聽力測驗") else "${asked + 1}／$count", onClose, scroll = scroll, onEnter = if (over) onClose else if (picked != null) onward
        else if (q != null && !heard && !speaking && plays < most) ({ play(q) }) else null) {
        if (over) {
            Column(Modifier.fillMaxWidth().padding(vertical = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Txt(Store.listenLevel.value?.let { levelName(it) } ?: tr("沒有測"), sz(52f, FontWeight.ExtraBold).copy(textAlign = TextAlign.Center), T.btnInk)
                Txt(tr("聽力"), ff(FF.Headline), T.muted)
                Txt("$right／$asked", ff(FF.Title3, FontWeight.SemiBold), T.glyph)
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                SoftButton({ start() }) { Text(tr("再來一次")) }
                ProminentButton(onClose) { Text(tr("完成")) }
            }
        }
        if (q != null) ListenQuestion(q, speaking, plays, most, heard, picked, onPlay = { play(q) }, onNext = onward) { o ->
            stop()
            picked = o
            val ok = o == heardText(q.choices[0])
            Store.tally(ok); Store.noteListen(q, ok)
            // (two right in a row: harder; one wrong: easier)
            if (ok) { right++; streak++; if (streak >= 2) { level = minOf(5, q.level + 1); streak = 0 } }
            else { streak = 0; level = maxOf(0, q.level - 1) }
        }
    }
}

private fun heardText(c: Pair<String, String>) = if (UILang.english) c.second else c.first

@Composable
private fun ColumnScope.ListenQuestion(q: ListenItem, speaking: Boolean, plays: Int, most: Int, heard: Boolean, picked: String?,
                                       onPlay: () -> Unit, onNext: () -> Unit, onPick: (String) -> Unit) {
    Panel {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
            androidx.compose.material3.Icon(if (speaking) Icons.Rounded.GraphicEq else Icons.Rounded.Headphones, null, Modifier.size(60.dp), T.btnInk)
            ProminentButton(onPlay, enabled = !speaking && (picked != null || plays < most)) { IconLabel(Icons.Rounded.PlayArrow, if (plays == 0) tr("播放") else tr("再聽一次")) }
        }
    }
    if (heard) {
        Txt(if (UILang.english) q.en else UILang.zh(q.zh), sz(22f, FontWeight.SemiBold), T.glyph)
        val choices = remember(q) { q.choices.shuffled() }
        CourseChoices(choices.map { heardText(it) }, heardText(q.choices[0]), picked, picked != null, 1, 18f) { if (picked == null) onPick(it) }
    }
    if (picked != null) {
        SoftBox { for (l in q.lines) CourseExample(remember(l) { ZhEx(l.second, "", "") }) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            LevelTag(q.level)
            ProminentButton(onNext) { Text(tr("下一題")) }
        }
    }
}

// MARK: - 程度

private fun scaleColour(v: Double): Color = levelColor(v.toInt().coerceIn(1, 6))

@Composable
private fun PartBar(f: Double, c: Color, modifier: Modifier = Modifier, height: androidx.compose.ui.unit.Dp = 7.dp, under: Color = T.muted.copy(alpha = 0.18f)) {
    Box(modifier.fillMaxWidth().height(height).clip(CircleShape).background(under)) {
        if (f > 0) Box(Modifier.fillMaxWidth(f.coerceIn(0.0, 1.0).toFloat()).fillMaxHeight().clip(CircleShape).background(c))
    }
}

/** A1 … C2 in a row, filled as far as you are */
@Composable
private fun LevelScale(value: Double) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (i in 0..5) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
            PartBar(value - i, levelColor(i + 1), height = 10.dp, under = levelColor(i + 1).copy(alpha = 0.2f))
            Txt(GrammarCourse.levels[i], sz(11f, FontWeight.Bold), if (value >= i + 1) T.glyph else T.muted, maxLines = 1)
        }
    }
}

private suspend fun estimate(): Proficiency? {
    val e = Store.proficiency() ?: return null
    Store.keepLevels("華語|" + java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(Date()),
        listOf(e.overall, e.words, e.chars, e.grammar ?: 0.0).map { (it * 100).roundToInt() / 100.0 })
    return e
}

private fun onTheWay(v: Double): String? = Proficiency.next(v)?.let { tr("往 {0}：{1}%", it, (Proficiency.part(v) * 100).toInt()) }

/** 我的進度: the level, and the way to its page */
@Composable
fun ProficiencyCard() {
    var est by remember { mutableStateOf<Proficiency?>(null) }
    // (again when you come back from its page)
    LaunchedEffect(Store.zh, CourseUI.stack.isEmpty()) { if (CourseUI.stack.isEmpty()) estimate()?.let { est = it } }
    Column(Modifier.fillMaxWidth().clickable { CourseUI.open(CourseUI.Page.Level()) }.hand(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        CardHead(Icons.Rounded.TrendingUp, tr("程度"), tr(Lang.names[1]))
        val e = est
        if (e != null) {
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt(levelName(e.overall), sz(38f, FontWeight.ExtraBold), T.btnInk, maxLines = 1)
                onTheWay(e.overall)?.let { Txt(it, ff(FF.Subheadline), T.muted, Modifier.padding(bottom = 7.dp)) }
            }
            LevelScale(e.overall)
        } else Box(Modifier.fillMaxWidth().height(80.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(26.dp), color = T.btnInk) }
    }
}

/** the top line of a card that opens a page */
@Composable
fun CardHead(icon: ImageVector, title: String, sub: String, end: String? = null) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        androidx.compose.material3.Icon(icon, null, Modifier.size(20.dp), T.glyph)
        Txt(title, ff(FF.Headline), T.glyph, maxLines = 1)
        Txt(sub, ff(FF.Subheadline), T.muted, Modifier.weight(1f), maxLines = 1)
        if (end != null) Txt(end, ff(FF.Subheadline, FontWeight.Bold), T.btnInk, maxLines = 1)
        androidx.compose.material3.Icon(Icons.Rounded.ChevronRight, null, Modifier.size(18.dp), T.muted)
    }
}

@Composable
fun ProficiencyPage(onClose: () -> Unit) {
    var est by remember { mutableStateOf<Proficiency?>(null) }
    // (again when the course or a test over it closes)
    val top = CourseUI.stack.lastOrNull() is CourseUI.Page.Level
    LaunchedEffect(top) { if (top) estimate()?.let { est = it } }
    CourseFrame(tr("程度"), onClose, close = false, width = 720.dp) {
        HelpNote(tr("用這個 App 看得到的來估計，故意估得很嚴：詞彙、漢字、語法、聽力裡最弱的一項影響最大；語法或聽力沒測過、聽得不夠或最近答題太少，最高只給到 B1。只滑過、沒練過的詞也打折。詞彙看詞表的等級，漢字看數量，語法看語法課程。這不是考試成績，口說和寫作完全沒有算進去。"))
        val e = est
        if (e == null) Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.btnInk) }
        else ProficiencyBody(e)
    }
}

@Composable
private fun ColumnScope.ProficiencyBody(e: Proficiency) {
    SoftBox(radius = 22.dp, padding = PaddingValues(18.dp)) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Txt(levelName(e.overall), sz(64f, FontWeight.ExtraBold).copy(textAlign = TextAlign.Center, shadow = Shadow(scaleColour(e.overall).copy(alpha = 0.6f), blurRadius = 28f)), T.btnInk)
            onTheWay(e.overall)?.let { Txt(it, ff(FF.Title3, FontWeight.SemiBold), T.muted) }
        }
        LevelScale(e.overall)
        Row {
            Txt(tr("可信度"), ff(FF.Subheadline), T.muted, Modifier.weight(1f))
            val i = e.evidence.coerceIn(0, 3)
            Txt(listOf(tr("低"), tr("偏低"), tr("中等"), tr("高"))[i], ff(FF.Subheadline, FontWeight.Bold), listOf(T.rustInk, T.oliveInk, T.blueInk, T.greenInk)[i])
        }
    }
    SoftBox(radius = 22.dp, padding = PaddingValues(18.dp)) {
        LevelPart(tr("詞彙"), Icons.Rounded.MenuBook, e.words, tr("{0} 個詞", e.knownWords))
        LevelPart(tr("漢字"), Icons.Rounded.Translate, e.chars, tr("{0} 個字", e.knownChars))
        val g = maxOf(e.claimed, e.grammar ?: 0.0)
        LevelPart(tr("語法"), Icons.Rounded.Map, g.takeIf { it > 0 }, tr("{0}／{1} 個語法點", Store.courseKnown.size, GrammarCourse.points(1).size),
            // (marked further than what has been answered right)
            waiting = e.claimed.toInt() > (e.grammar ?: 0.0).toInt())
        LevelPart(tr("聽力"), Icons.Rounded.Headphones, e.listening, tr("{0} 小時", "%.1f".format(java.util.Locale.US, e.hours)))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            SoftButton({ CourseUI.open(CourseUI.Page.Listening()) }) { IconLabel(Icons.Rounded.Headphones, tr("聽力測驗")) }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            androidx.compose.material3.Icon(Icons.Rounded.MicOff, null, Modifier.size(24.dp), T.muted)
            Txt(tr("口說、寫作"), ff(FF.Body, FontWeight.SemiBold), T.muted, Modifier.weight(1f))
            Txt(tr("沒有測"), ff(FF.Subheadline), T.muted)
        }
    }
    if (e.needs.isNotEmpty()) SoftBox(radius = 22.dp, padding = PaddingValues(18.dp)) {
        Txt(tr("往 {0}，還要看到", Proficiency.next(e.overall) ?: "C2"), ff(FF.Headline), T.glyph)
        for (n in e.needs) NeedRow(n)
    }
    val days = remember(e) {
        Store.progress.levels.entries.filter { it.key.startsWith("華語|") && it.value.isNotEmpty() }.sortedBy { it.key }
            .mapNotNull { (k, v) -> try { java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).parse(k.substring(3))?.let { it.time to v[0] } } catch (_: Exception) { null } }
    }
    if (days.size > 1) SoftBox(radius = 22.dp, padding = PaddingValues(18.dp)) { Txt(tr("變化"), ff(FF.Headline), T.glyph); LevelLine(days) }
}

@Composable
private fun LevelPart(name: String, icon: ImageVector, v: Double?, note: String, waiting: Boolean = false) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            androidx.compose.material3.Icon(icon, null, Modifier.size(24.dp), T.btnInk)
            Txt(name, ff(FF.Body, FontWeight.SemiBold), T.glyph, maxLines = 1)
            Txt(note, ff(FF.Caption), T.muted, Modifier.weight(1f), maxLines = 1)
            if (waiting) Txt(tr("待驗證"), ff(FF.Caption, FontWeight.SemiBold), T.rustInk, maxLines = 1)
            Txt(v?.let { levelName(it) } ?: tr("沒有測"), ff(FF.Headline), if (v == null) T.muted else T.glyph, maxLines = 1)
        }
        PartBar((v ?: 0.0) / 6, v?.let { scaleColour(it) } ?: T.muted, Modifier.padding(start = 36.dp))
    }
}

/** something it needs to see; the grammar and the listening open what shows it */
@Composable
private fun NeedRow(n: Proficiency.Need) {
    val more = maxOf(1.0, ceil(n.goal - n.have)).toInt()
    val icon = when (n.kind) {
        Proficiency.Kind.WORDS -> Icons.Rounded.MenuBook; Proficiency.Kind.VERIFY -> Icons.Rounded.Verified; Proficiency.Kind.CHARS -> Icons.Rounded.Translate
        Proficiency.Kind.GRAMMAR -> Icons.Rounded.Map; Proficiency.Kind.PROVE -> Icons.Rounded.Checklist; Proficiency.Kind.LISTENING -> Icons.Rounded.Hearing
        Proficiency.Kind.HOURS -> Icons.Rounded.Headphones; Proficiency.Kind.VIDEOS -> Icons.Rounded.SmartDisplay; Proficiency.Kind.ANSWERS -> Icons.Rounded.Edit
        Proficiency.Kind.ACCURACY -> Icons.Rounded.TrackChanges
    }
    val text = when (n.kind) {
        Proficiency.Kind.WORDS -> tr("再學會約 {0} 個 {1} 的詞", more, n.text)
        Proficiency.Kind.VERIFY -> tr("練習只滑過的詞（現在只算 {0}）", n.text)
        Proficiency.Kind.CHARS -> tr("再認識約 {0} 個漢字", more)
        Proficiency.Kind.GRAMMAR -> tr("學會 {0} 的語法", n.text)
        Proficiency.Kind.PROVE -> tr("答對標為認識的 {0} 語法題", n.text)
        Proficiency.Kind.LISTENING -> if (n.text.isEmpty()) tr("做一輪聽力測驗") else tr("聽力測驗達到 {0}", n.text)
        Proficiency.Kind.HOURS -> tr("多聽、多看華語")
        Proficiency.Kind.VIDEOS -> tr("看得懂更多影片裡的詞")
        Proficiency.Kind.ANSWERS -> tr("多做練習（最近 60 天）")
        Proficiency.Kind.ACCURACY -> tr("提高答對率（最近 60 天）")
    }
    val amount = when (n.kind) {
        Proficiency.Kind.HOURS -> tr("{0}／{1} 小時", "%.1f".format(java.util.Locale.US, n.have), n.goal.toInt())
        Proficiency.Kind.LISTENING -> if (n.text.isEmpty()) "${n.have.toInt()}／${n.goal.toInt()}" else levelName(n.have)
        Proficiency.Kind.VIDEOS, Proficiency.Kind.ACCURACY -> "${n.have.toInt()}%／${n.goal.toInt()}%"
        else -> "${n.have.toInt()}／${n.goal.toInt()}"
    }
    val act: (() -> Unit)? = when (n.kind) {
        Proficiency.Kind.GRAMMAR -> ({ CourseUI.open(CourseUI.Page.Course()) })
        Proficiency.Kind.LISTENING -> ({ CourseUI.open(CourseUI.Page.Listening()) })
        // (a level's points marked 認識 but never answered: tested)
        Proficiency.Kind.PROVE -> ({
            val l = GrammarCourse.levels.indexOf(n.text).coerceAtLeast(0)
            val ps = GrammarCourse.points(1).filter { val s = Store.courseState(it.id); it.level == l && s.known && s.unproven }.shuffled()
            if (ps.isNotEmpty()) CourseUI.open(CourseUI.Page.Session(CourseRun(CourseRun.Kind.TEST, ps.take((n.goal - n.have).toInt().coerceIn(5, 12)))))
        })
        else -> null
    }
    Column((if (act != null) Modifier.clickable(onClick = act).hand() else Modifier).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            androidx.compose.material3.Icon(icon, null, Modifier.size(24.dp), if (n.blocks) T.rustInk else T.btnInk)
            Txt(text, ff(FF.Body, if (n.blocks) FontWeight.Bold else null), T.glyph, Modifier.weight(1f))
            Txt(amount, ff(FF.Caption), T.muted, maxLines = 1)
            if (act != null) androidx.compose.material3.Icon(Icons.Rounded.ChevronRight, null, Modifier.size(18.dp), T.muted)
        }
        PartBar(n.have / maxOf(1.0, n.goal), if (n.blocks) T.rustInk else T.btnInk, Modifier.padding(start = 34.dp))
    }
}

/** how the estimate has changed: a line over the days, the levels at the side */
@Composable
private fun LevelLine(days: List<Pair<Long, Double>>) {
    val low = maxOf(0.0, floor(days.minOf { it.second })); val high = minOf(6.0, maxOf(low + 1, ceil(days.maxOf { it.second })))
    val from = days.first().first; val span = maxOf(1L, days.last().first - from).toDouble()
    val ink = T.btnInk; val line = T.muted.copy(alpha = 0.3f)
    val h = 160.dp
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.width(26.dp).height(h + 16.dp)) {
            for (v in low.toInt()..high.toInt()) Txt(if (v < 1) "0" else GrammarCourse.levels[minOf(5, v - 1)], ff(FF.Caption2), T.muted,
                Modifier.align(Alignment.TopEnd).offset(y = h * (1 - (v - low) / (high - low)).toFloat()), maxLines = 1)
        }
        Canvas(Modifier.weight(1f).height(h + 16.dp)) {
            val pad = 8.dp.toPx(); val hh = h.toPx()
            fun y(v: Double) = pad + hh * (1 - (v - low) / (high - low)).toFloat()
            for (v in low.toInt()..high.toInt()) drawLine(line, Offset(0f, y(v.toDouble())), Offset(size.width, y(v.toDouble())), 1.dp.toPx())
            val at = days.map { Offset(pad + (size.width - 2 * pad) * ((it.first - from) / span).toFloat(), y(it.second)) }
            for (i in 1 until at.size) drawLine(ink, at[i - 1], at[i], 2.5.dp.toPx(), StrokeCap.Round)
            for (p in at) drawCircle(ink, 3.5.dp.toPx(), p)
        }
    }
    val f = java.text.SimpleDateFormat("M/d", java.util.Locale.US)
    Row(Modifier.padding(start = 34.dp).fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Txt(f.format(Date(days.first().first)), ff(FF.Caption2), T.muted); Txt(f.format(Date(days.last().first)), ff(FF.Caption2), T.muted)
    }
}
