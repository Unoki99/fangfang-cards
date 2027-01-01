package com.unoki99.fangfang.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.Date
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

// 成就 (in 我的進度): medals for what you've done, each language its own (as Achievements.swift)
//
// Every achievement has eight steps: 銅, 銀, 金, 白金, 粉晶, 祖母綠, 紅寶石 and 鑽石. How far it is comes from your progress
// (nothing of its own is counted), so what you did before there were achievements counts too, and every device shows the
// same. The furthest each one has been is kept (achieveBest), so a word moved back to 不熟 takes no medal away.

enum class MedalTier(private val label: String, d: Long, m: Long, l: Long) {
    NONE("未取得", 0x3c3c40, 0x55555a, 0x707076), BRONZE("銅牌", 0x7a4420, 0xc27a3f, 0xffc794), SILVER("銀牌", 0x747b87, 0xb9c0cc, 0xffffff),
    GOLD("金牌", 0xa86a08, 0xf2b61e, 0xfff0a0), PLATINUM("白金", 0x5f8291, 0xa9cbd6, 0xf2feff), ROSE("粉晶", 0xd06a92, 0xf7a8c4, 0xffe6ef),
    EMERALD("祖母綠", 0x05694a, 0x1fb980, 0xa9ffd8), RUBY("紅寶石", 0x86061f, 0xe0203f, 0xff9aa6), DIAMOND("鑽石", 0x7fb6e8, 0xc9e8ff, 0xffffff);

    val title: String get() = tr(label)
    val dark = hex(d); val mid = hex(m); val light = hex(l)
    val ink: Color get() = if (this == NONE) T.muted else if (this == BRONZE) light else mid
    val next: MedalTier? get() = entries.getOrNull(ordinal + 1)
    companion object { val real = entries.drop(1) }
}

/** one achievement of the language shown, with how far it is. what: what is counted; steps: what each step takes */
class Achievement(val id: String, val group: Int, val name: String, val what: String, val icon: ImageVector, val steps: List<Int>, var value: Int) {
    val tier: MedalTier get() = MedalTier.entries[steps.count { value >= it }.coerceAtMost(8)]
    /** the step being worked on (null: 鑽石 already) */
    val goal: Int? get() = steps.firstOrNull { value < it }
    /** how far from the last step to the next, 0–1 */
    val part: Float get() {
        val g = goal ?: return 1f
        val from = if (tier == MedalTier.NONE) 0 else steps[tier.ordinal - 1]
        return ((value - from).toFloat() / max(1, g - from)).coerceIn(0f, 1f)
    }
}

object Achievements {
    /** the most common words, for 打好基礎 */
    private const val COMMONEST = 3000
    val groups get() = listOf(tr("詞彙"), tr("練習"), tr("找新詞"), tr("影音"), tr("筆記與語法"))

    private fun read(p: Pref<String>): MutableMap<String, Int> = try {
        val o = JSONObject(p.value.ifEmpty { "{}" }); o.keys().asSequence().associateWithTo(HashMap()) { o.optInt(it) }
    } catch (_: Exception) { HashMap() }
    private fun write(p: Pref<String>, m: Map<String, Int>) { val o = JSONObject(); for ((k, v) in m) o.put(k, v); p.value = o.toString() }

    /** the language's achievements, from your progress */
    fun all(): List<Achievement> {
        val p = Store.progress; val lang = Store.lang
        // the words
        val counts = WordCounts.of(p.status)
        var mature = 0; var back = 0; var rare = 0; var common = 0
        for ((k, st) in p.status) if (WordMark.knows(st) && Lang.kind(k) == lang) {
            p.srs[k]?.let { s -> if (s.size >= 5) { if (s[1] >= SRS.MATURE_DAYS) mature++; if (s[4] >= 1) back++ } }
            val r = Store.rankOf(k)
            if (r < COMMONEST) common++ else if (r != Int.MAX_VALUE && r >= 5000) rare++
        }
        // (how many of the most common words there are cards of)
        val commonAll = Store.cards.count { Store.rankOf(it.k) < COMMONEST }
        // the days (an answer or more on each)
        val prefix = Lang.names[lang] + "|"
        var answers = 0; var learned = 0; var most = 0; var sharp = 0
        val days = ArrayList<Long>()
        val fmt = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }
        for ((k, v) in p.log) if (k.startsWith(prefix)) {
            val right = v.getOrElse(0) { 0 }; val wrong = v.getOrElse(1) { 0 }
            if (right + wrong <= 0) continue
            answers += right + wrong; learned += v.getOrElse(2) { 0 }; most = max(most, right)
            if (right + wrong >= 20 && right >= 0.9 * (right + wrong)) sharp++
            try { fmt.parse(k.substring(prefix.length))?.let { days.add(it.time / 86_400_000L) } } catch (_: Exception) {}
        }
        days.sort()
        var run = 0; var longest = 0
        for ((i, d) in days.withIndex()) { run = if (i > 0 && d - days[i - 1] == 1L) run + 1 else 1; longest = max(longest, run) }
        // reading and videos
        val picked = HashSet<String>()
        for (k in p.found.keys) if (Lang.kind(k) == lang) picked.add(k)
        for ((wk, t) in p.groupWords) if (t > 0) { val i = wk.indexOf('\u0001'); if (i >= 0) wk.substring(i + 1).let { if (Lang.kind(it) == lang) picked.add(it) } }
        val code = Store.langCodes[lang]
        val videos = p.seen.filter { it.value.size >= 2 && it.value[0] > 0 && Store.seenLang(it.key) == code }
        val understood = videos.count { it.value.value0() >= 90 }
        val saved = p.saved.count { it.value > 0 && Lang.kind(it.key) == lang }
        val own = p.own.count { it.value > 0 && Lang.kind(it.key) == lang }

        val out = ArrayList<Achievement>()
        fun a(id: String, g: Int, name: String, what: String, icon: ImageVector, steps: List<Int>, v: Int) { out.add(Achievement(id, g, name, what, icon, steps, v)) }
        a("known", 0, tr("詞彙王"), tr("認識的詞"), Icons.Rounded.Verified, listOf(50, 200, 500, 1000, 2500, 5000, 10_000, 20_000), counts.known[lang])
        if (commonAll >= 100) a("common", 0, tr("打好基礎"), tr("認識最常用的 {0} 個詞", commonAll), Icons.Rounded.Layers, listOf(5, 15, 30, 45, 60, 75, 90, 100).map { max(1, commonAll * it / 100) }, common)
        if (rare > 0 || Store.cards.size > 5000) a("rare", 0, tr("冷門詞收藏家"), tr("認識的冷門詞（常用度 5000 名以後）"), Icons.Rounded.TravelExplore, listOf(10, 50, 150, 400, 1000, 2000, 4000, 8000), rare)
        // (漢字: the same count as 學習進度's 認識的漢字: the characters of the words you know, and the character cards)
        if (lang <= 4) { val known = Store.zhCharSets().known.size; if (known > 0) a("chars", 0, tr("識字"), tr("認識的漢字"), Icons.Rounded.AutoStories, listOf(50, 200, 500, 1000, 1500, 2000, 3000, 4000), known) }
        a("learned", 1, tr("學以致用"), tr("練習學會的詞"), Icons.Rounded.School, listOf(10, 50, 150, 400, 1000, 2000, 4000, 8000), learned)
        a("mature", 1, tr("過目不忘"), tr("記熟的詞（三週以上才複習一次）"), Icons.Rounded.Psychology, listOf(10, 50, 150, 400, 1000, 2000, 3500, 6000), mature)
        a("back", 1, tr("東山再起"), tr("忘記後又學回來的詞"), Icons.Rounded.Replay, listOf(1, 10, 30, 80, 200, 500, 1000, 2000), back)
        a("answers", 1, tr("千錘百鍊"), tr("答過的題"), Icons.Rounded.Hardware, listOf(100, 500, 1500, 4000, 10_000, 25_000, 50_000, 100_000), answers)
        a("streak", 1, tr("持之以恆"), tr("最長連續練習天數"), Icons.Rounded.LocalFireDepartment, listOf(3, 7, 14, 30, 60, 100, 200, 365), longest)
        a("days", 1, tr("老朋友"), tr("練習過的天數"), Icons.Rounded.CalendarMonth, listOf(5, 20, 50, 100, 200, 365, 600, 1000), days.size)
        a("most", 1, tr("火力全開"), tr("一天內答對的題數"), Icons.Rounded.Bolt, listOf(20, 50, 80, 120, 180, 250, 350, 500), most)
        a("sharp", 1, tr("神準"), tr("答對九成以上的天數（至少 20 題）"), Icons.Rounded.TrackChanges, listOf(1, 5, 15, 30, 60, 100, 200, 365), sharp)
        a("picked", 2, tr("新詞獵人"), tr("從網頁、影片和歌詞找到的詞"), Icons.Rounded.Explore, listOf(10, 50, 150, 400, 1000, 2000, 4000, 8000), picked.size)
        a("saved", 2, tr("愛不釋手"), tr("收藏的詞"), Icons.Rounded.Bookmark, listOf(10, 30, 100, 250, 600, 1200, 2500, 5000), saved)
        // 影音
        if (lang != 4) {
            // (日語 has no subtitles in the add-on)
            a("videos", 3, tr("追劇達人"), tr("看過的影片"), Icons.Rounded.SmartDisplay, listOf(1, 5, 15, 40, 100, 200, 400, 800), videos.size)
            a("understood", 3, tr("不用字幕"), tr("看懂九成以上的影片"), Icons.Rounded.ClosedCaption, listOf(1, 3, 10, 25, 60, 120, 250, 500), understood)
        }
        val heard = DoubleArray(3); val perDay = HashMap<String, Double>()
        for ((k, v) in p.heard) if (k.startsWith(prefix)) {
            for (i in 0 until min(3, v.size)) heard[i] += v[i]
            val d = k.substring(prefix.length).take(10); perDay[d] = (perDay[d] ?: 0.0) + v.sum()
        }
        val minutes = listOf(10, 60, 300, 900, 1800, 3600, 7200, 15_000)
        a("watch", 3, tr("沙發馬鈴薯"), tr("看影片的分鐘數"), Icons.Rounded.Weekend, minutes, heard[1].toInt())
        a("radio", 3, tr("空中知音"), tr("聽電台的分鐘數"), Icons.Rounded.Radio, minutes, heard[0].toInt())
        a("music", 3, tr("耳蟲"), tr("聽歌的分鐘數"), Icons.Rounded.Headphones, minutes, heard[2].toInt())
        a("songs", 3, tr("點歌王"), tr("聽過的歌"), Icons.Rounded.QueueMusic, listOf(1, 5, 15, 40, 100, 200, 400, 800), p.heardSongs.keys.count { it.startsWith(prefix) })
        a("mysongs", 3, tr("私房歌單"), tr("「我的歌」裡的歌"), Icons.Rounded.Favorite, listOf(1, 5, 10, 25, 50, 100, 200, 400), SongList.songs.count { it.lang == lang })
        a("ears", 3, tr("每天聽一點"), tr("聽或看了 10 分鐘以上的天數"), Icons.Rounded.Hearing, listOf(1, 7, 20, 50, 100, 200, 365, 600), perDay.values.count { it >= 10 })
        a("own", 4, tr("造詞者"), tr("自己加的詞"), Icons.Rounded.AddBox, listOf(1, 5, 15, 40, 100, 200, 400, 800), own)
        // (a language with a course: its own steps, up to every point of it, counted anew)
        if (GrammarCourse.has(lang)) a("course", 4, tr("語法通"), tr("語法課程裡認識的語法點"), Icons.Rounded.Book,
            GrammarCourse.points(lang).size.let { n -> listOf(0.02, 0.08, 0.18, 0.32, 0.5, 0.7, 0.88, 1.0).map { max(1, (n * it).roundToInt()) } }, Store.courseKnown.size)
        else a("grammar", 4, tr("語法通"), tr("練到第 3 級的語法點"), Icons.Rounded.Book, listOf(1, 3, 8, 15, 30, 50, 80, 120), GrammarPoints.of(lang).count { it.level >= 3 })
        // the furthest each has been
        val best = read(Prefs.achieveBest); var changed = false
        for (x in out) {
            val k = "$lang|${x.id}"
            if (x.value > (best[k] ?: 0)) { best[k] = x.value; changed = true } else x.value = best[k] ?: x.value
        }
        if (changed) write(Prefs.achieveBest, best)
        return out
    }
    private fun List<Double>.value0() = firstOrNull() ?: 0.0

    /** the ones with a medal not looked at yet */
    fun fresh(list: List<Achievement>, lang: Int): Set<String> { val seen = read(Prefs.achieveSeen); return list.filter { it.tier.ordinal > (seen["$lang|${it.id}"] ?: 0) }.map { it.id }.toSet() }
    fun markSeen(list: List<Achievement>, lang: Int) { val seen = read(Prefs.achieveSeen); for (a in list) seen["$lang|${a.id}"] = a.tier.ordinal; write(Prefs.achieveSeen, seen) }
}

// MARK: - the medal

/** a medal with its ring: how far the next one is, in that one's colour (a 鑽石's ring is whole, in every colour) */
@Composable
fun MedalView(tier: MedalTier, icon: ImageVector, modifier: Modifier = Modifier, part: Float? = null, size: Dp = 72.dp) {
    // (a 鑽石's facets change colour all the time, as light does in one)
    var time by remember { mutableFloatStateOf(0f) }
    if (tier == MedalTier.DIAMOND) LaunchedEffect(Unit) { while (true) { delay(50); time += 0.05f } }
    val ring = T.fnEdge.copy(alpha = 0.6f)
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        if (part != null) Canvas(Modifier.fillMaxSize()) {
            val w = max(3.dp.toPx(), this.size.minDimension * 0.065f); val o = Offset(w / 2, w / 2); val s = Size(this.size.width - w, this.size.height - w)
            drawArc(ring, 0f, 360f, false, o, s, style = Stroke(w))
            if (tier == MedalTier.DIAMOND) drawArc(Brush.sweepGradient((0..8).map { Color.hsv(it % 8 * 45f, 0.55f, 1f) }), 0f, 360f, false, o, s, style = Stroke(w))
            else if (part > 0f) drawArc((tier.next ?: MedalTier.DIAMOND).mid, -90f, 360f * max(0.015f, part), false, o, s, style = Stroke(w, cap = StrokeCap.Round))
        }
        val inner = if (part == null) size else size * 0.76f
        Box(Modifier.size(inner).graphicsLayer { alpha = if (tier == MedalTier.NONE) 0.75f else 1f }, contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) { if (tier.ordinal >= MedalTier.ROSE.ordinal) stone(tier, time) else coin(tier) }
            androidx.compose.material3.Icon(icon, null, Modifier.size(inner * 0.42f), when (tier) {
                MedalTier.NONE -> tier.light.copy(alpha = 0.7f)
                MedalTier.DIAMOND -> hex(0x33507a); MedalTier.ROSE -> hex(0x8a2f55)
                MedalTier.EMERALD, MedalTier.RUBY -> Color.White
                else -> tier.dark
            })
        }
    }
}

/** (a soft light around it, in its colour) */
private fun DrawScope.glow(c: Color, r: Float) = drawCircle(Brush.radialGradient(0.78f to c.copy(alpha = 0.55f), 1f to c.copy(alpha = 0f), center = center, radius = r * 1.18f), r * 1.18f)

/** 銅, 銀, 金, 白金 (and none yet): a struck coin */
private fun DrawScope.coin(t: MedalTier) {
    val r = size.minDimension / 2; val line = max(0.5f, r * 0.04f)
    if (t != MedalTier.NONE) glow(t.mid, r)
    drawCircle(Brush.sweepGradient(listOf(t.mid, t.light, t.mid, t.dark, t.mid, t.light, t.mid, t.dark, t.mid)), r)
    drawCircle(t.dark.copy(alpha = 0.7f), r * 0.98f, style = Stroke(line))
    drawCircle(Brush.linearGradient(listOf(t.light, t.mid, t.dark), center - Offset(r * 0.57f, r * 0.57f), center + Offset(r * 0.57f, r * 0.57f)), r * 0.8f)
    drawCircle(t.dark.copy(alpha = 0.55f), r * 0.8f, style = Stroke(line))
    drawCircle(t.mid.copy(alpha = 0.75f), r * 0.73f)
}

/** 粉晶, 祖母綠, 紅寶石, 鑽石: a cut stone, each facet with its own light */
private fun DrawScope.stone(t: MedalTier, time: Float) {
    val r = size.minDimension / 2; val c = center
    val sides = when (t) { MedalTier.EMERALD -> 8; MedalTier.RUBY -> 6; MedalTier.ROSE -> 10; else -> 12 }
    fun hue(x: Float) = ((x % 1f + 1f) % 1f) * 360f
    glow(if (t == MedalTier.DIAMOND) Color.hsv(hue(time * 0.09f), 0.5f, 1f) else t.mid, r)
    fun at(i: Float, k: Float): Offset { val a = i / sides * 2 * PI - PI / 2; return Offset(c.x + cos(a).toFloat() * r * k, c.y + sin(a).toFloat() * r * k) }
    fun shape(ps: List<Offset>) = Path().apply { moveTo(ps[0].x, ps[0].y); for (q in ps.drop(1)) lineTo(q.x, q.y); close() }
    fun facet(ps: List<Offset>, n: Int) {
        val path = shape(ps)
        val mx = ps.map { it.x }.average().toFloat() - c.x; val my = ps.map { it.y }.average().toFloat() - c.y
        // (lit from the upper left, and every other facet a little darker)
        val lit = (0.5f - (mx + my) / r * 0.42f + (if (n % 2 == 0) 0.12f else -0.12f)).coerceIn(0f, 1f)
        if (t == MedalTier.DIAMOND) {
            val flash = 0.5f + 0.5f * sin(time * 2.1f + n * 2.4f)
            drawPath(path, Color.hsv(hue(n / (sides * 2f) + time * 0.09f), 0.22f + 0.45f * (1 - flash), 0.8f + 0.2f * max(lit, flash)))
            if (flash > 0.93f) drawPath(path, Color.White.copy(alpha = ((flash - 0.93f) * 10).coerceIn(0f, 1f)))
        } else {
            drawPath(path, t.dark)
            drawPath(path, if (lit > 0.5f) t.light.copy(alpha = ((lit - 0.5f) * 1.7f).coerceIn(0f, 1f)) else t.mid.copy(alpha = (lit * 1.6f).coerceIn(0f, 1f)))
            if (lit > 0.5f) drawPath(path, t.mid.copy(alpha = 0.45f))
        }
        drawPath(path, t.light.copy(alpha = 0.35f), style = Stroke(max(0.5f, r * 0.018f)))
    }
    for (i in 0 until sides) {
        val a = i.toFloat()
        facet(listOf(at(a, 1f), at(a + 1, 1f), at(a + 0.5f, 0.74f)), i * 2)
        facet(listOf(at(a + 0.5f, 0.74f), at(a + 1, 1f), at(a + 1.5f, 0.74f)), i * 2 + 1)
    }
    // (the flat top)
    val top = shape((0 until sides).map { at(it + 0.5f, 0.74f) })
    val shine = if (t == MedalTier.DIAMOND) (0..3).map { Color.hsv(hue(it / 5f + time * 0.07f), 0.28f, 1f) } else listOf(t.light, t.mid, t.dark)
    drawPath(top, Brush.linearGradient(shine, at(sides * 0.875f, 0.8f), at(sides * 0.375f, 0.8f)))
    drawPath(top, Color.White.copy(alpha = 0.5f), style = Stroke(max(0.5f, r * 0.02f)))
}

@Composable
private fun BoxScope.NewDot() = Box(Modifier.align(Alignment.TopEnd).offset(5.dp, (-3).dp).background(hex(0xe0203f), CircleShape).padding(horizontal = 5.dp, vertical = 1.dp)) {
    Txt(tr("新"), sz(10f, FontWeight.Bold), Color.White, maxLines = 1)
}

// MARK: - 我的進度's card

@Composable
fun AchievementsCard() {
    var list by remember { mutableStateOf<List<Achievement>>(emptyList()) }
    var fresh by remember { mutableStateOf<Set<String>>(emptySet()) }
    val back = CourseUI.stack.isEmpty()
    // (the page shown first: with many words this takes a moment. Again when the language changes, and when you come back)
    LaunchedEffect(Store.lang, back) { if (!back) return@LaunchedEffect; delay(30); list = Achievements.all(); fresh = Achievements.fresh(list, Store.lang) }
    Column(Modifier.fillMaxWidth().clickable { CourseUI.open(CourseUI.Page.Medals()) }.hand(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        CardHead(Icons.Rounded.WorkspacePremium, tr("成就"), tr(Lang.names[Store.lang]), "${list.sumOf { it.tier.ordinal }}／${list.size * MedalTier.real.size}")
        // the ones just got first, then the ones nearest their next medal
        val shown = (list.filter { it.id in fresh }.sortedByDescending { it.tier.ordinal } + list.filter { it.id !in fresh && it.goal != null }.sortedByDescending { it.part }).take(4)
        Row(Modifier.fillMaxWidth().heightIn(min = 92.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (a in shown) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box { MedalView(a.tier, a.icon, part = a.part, size = 60.dp); if (a.id in fresh) NewDot() }
                Txt(a.name, ff(FF.Caption).copy(textAlign = TextAlign.Center), T.glyph, maxLines = 2)
            }
        }
    }
}

// MARK: - the page

private fun grouped(n: Int) = "%,d".format(java.util.Locale.US, n)

@Composable
fun AchievementsPage(onClose: () -> Unit) {
    val lang = Store.lang
    val list = remember { Achievements.all() }
    val fresh = remember { Achievements.fresh(list, lang).also { Achievements.markSeen(list, lang) } }
    var open by remember { mutableStateOf<Achievement?>(null) }
    CourseFrame(tr("成就") + "・" + tr(Lang.names[lang]), onClose, close = false, width = 760.dp) {
        // how many medals of each kind you have
        SoftBox(padding = PaddingValues(14.dp), spacing = 12.dp) {
            for (row in MedalTier.real.chunked(4)) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (t in row) {
                    val n = list.count { it.tier >= t }
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        MedalView(if (n > 0) t else MedalTier.NONE, Icons.Rounded.Star, size = 38.dp)
                        Txt("$n", ff(FF.Subheadline, FontWeight.Bold), if (n > 0) T.glyph else T.muted, maxLines = 1)
                        Txt(t.title, ff(FF.Caption2), if (n > 0) t.ink else T.muted, maxLines = 1)
                    }
                }
            }
        }
        for ((g, name) in Achievements.groups.withIndex()) {
            val l = list.filter { it.group == g }
            if (l.isNotEmpty()) SoftBox(padding = PaddingValues(14.dp), spacing = 12.dp) {
                Txt(name, ff(FF.Headline), T.glyph)
                BoxWithConstraints {
                    val cols = max(3, (maxWidth.value / 112).toInt())
                    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        for (row in l.chunked(cols)) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            for (a in row) Column(Modifier.weight(1f).clickable { open = a }.hand(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Box { MedalView(a.tier, a.icon, part = a.part, size = 78.dp); if (a.id in fresh) NewDot() }
                                Txt(a.name, ff(FF.Subheadline, FontWeight.SemiBold).copy(textAlign = TextAlign.Center), T.glyph, maxLines = 2)
                                Txt(a.goal?.let { "${grouped(a.value)}／${grouped(it)}" } ?: grouped(a.value), ff(FF.Caption).copy(textAlign = TextAlign.Center), T.muted, maxLines = 1)
                            }
                            repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            }
        }
    }
    open?.let { a -> AchievementSheet(a) { open = null } }
}

/** one achievement: the medal big (drag it to turn it), how far it is, and every step */
@Composable
private fun AchievementSheet(a: Achievement, onClose: () -> Unit) {
    val scope = rememberCoroutineScope()
    val x = remember { Animatable(0f) }; val y = remember { Animatable(0f) }
    NoteSheet(a.name, onClose) {
        Column(Modifier.weight(1f).fillMaxWidth().dragScrollY(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.widthIn(max = 520.dp).fillMaxWidth().padding(8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp)) {
                MedalView(a.tier, a.icon, Modifier.padding(top = 12.dp).pointerInput(Unit) {
                    fun home() { for (v in listOf(x, y)) scope.launch { v.animateTo(0f, spring(dampingRatio = 0.45f, stiffness = 110f)) } }
                    detectDragGestures(onDragEnd = { home() }, onDragCancel = { home() }) { c, d ->
                        c.consume()
                        val k = 1 / density
                        scope.launch { x.snapTo((x.value + d.x * k).coerceIn(-130f, 130f)) }
                        scope.launch { y.snapTo((y.value + d.y * k).coerceIn(-130f, 130f)) }
                    }
                }.graphicsLayer { rotationY = x.value / 2.5f; rotationX = -y.value / 2.5f; cameraDistance = 10f * density }, part = a.part, size = 170.dp)
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Txt(a.tier.title, ff(FF.Title3, FontWeight.Bold), a.tier.ink)
                    Txt(a.what, ff(FF.Subheadline).copy(textAlign = TextAlign.Center), T.muted)
                    val goal = a.goal; val next = a.tier.next
                    if (goal != null && next != null) Txt(tr("再 {0} 就得到{1}", goal - a.value, next.title), ff(FF.Subheadline, FontWeight.SemiBold), T.glyph)
                }
                SoftBox(padding = PaddingValues(horizontal = 14.dp, vertical = 6.dp), spacing = 0.dp) {
                    for (t in MedalTier.real) {
                        val need = a.steps[t.ordinal - 1]; val got = a.value >= need
                        Row(Modifier.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            MedalView(if (got) t else MedalTier.NONE, a.icon, size = 34.dp)
                            Txt(t.title, ff(FF.Body, if (got) FontWeight.SemiBold else FontWeight.Normal), if (got) T.glyph else T.muted, Modifier.weight(1f))
                            Txt(grouped(need), ff(FF.Body, FontWeight.SemiBold), if (got) T.glyph else T.muted, maxLines = 1)
                            androidx.compose.material3.Icon(if (got) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked, null, Modifier.size(20.dp), if (got) T.greenInk else T.muted.copy(alpha = 0.6f))
                        }
                    }
                }
                Spacer(Modifier.height(20.dp))
            }
        }
    }
}
