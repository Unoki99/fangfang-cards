package com.unoki99.fangfang.ui

import com.unoki99.fangfang.UILang
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import com.unoki99.fangfang.tr
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.border
import androidx.compose.material3.HorizontalDivider
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import kotlin.math.cos
import kotlin.math.roundToInt

// MARK: - two pages side by side (swipe between them, or tap a tab): both take the room of the taller one, so
// nothing below them moves when you switch

@Composable
fun SwipePages(titles: List<String>, keptId: String, content: @Composable (Int) -> Unit) {
    var page by rememberKept(keptId) { 0 }
    val scope = rememberCoroutineScope()
    val at = remember { Animatable(page.toFloat()) }
    var width by remember { mutableIntStateOf(1) }
    // (a source's name tapped: the page with the meanings first)
    val light = LocalSenseLight.current
    LaunchedEffect(light?.goTop) { if ((light?.goTop ?: 0) > 0) page = 0 }
    LaunchedEffect(page) { if (at.value != page.toFloat()) at.animateTo(page.toFloat(), tween(260)) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // (plain glass; the one shown has its words lit in the colour of the app's borders)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally)) {
            for ((i, t) in titles.withIndex()) {
                val on = page == i; val light = T.edgeLight
                SoftButton({ page = i }) {
                    Text(t, style = ff(FF.Subheadline, FontWeight.SemiBold).let { if (on) it.copy(shadow = androidx.compose.ui.graphics.Shadow(light.copy(alpha = 0.8f), blurRadius = 14f)) else it }, color = if (on) light else T.glyph)
                }
            }
        }
        // (one Box per page, in order: made in the content itself, not as a list of composable lambdas, which the
        // computer version couldn't load: "Illegal method name <anonymous>")
        Layout(
            content = { for (i in titles.indices) Box { content(i) } },
            // (cut a little outside the page: a lit box's glow goes past its edge, and was cut off straight)
            modifier = Modifier.fillMaxWidth().drawWithContent {
                val x = 16.dp.toPx(); val y = 8.dp.toPx()
                clipRect(-x, -y, size.width + x, size.height + y) { this@drawWithContent.drawContent() }
            }.onSizeChanged { width = maxOf(1, it.width) }
                // (two fingers sideways on a trackpad: one page a swipe; up and down is left to the page itself)
                .pointerInput(titles.size) {
                    var sum = 0f; var last = 0L; var turned = false
                    awaitPointerEventScope {
                        while (true) {
                            val e = awaitPointerEvent(PointerEventPass.Initial)
                            if (e.type != PointerEventType.Scroll) continue
                            val c = e.changes.firstOrNull() ?: continue
                            val d = c.scrollDelta
                            if (kotlin.math.abs(d.x) <= kotlin.math.abs(d.y)) continue
                            c.consume()
                            if (c.uptimeMillis - last > 250) { sum = 0f; turned = false }
                            last = c.uptimeMillis
                            if (turned) continue
                            sum += d.x
                            if (kotlin.math.abs(sum) > 1.5f) { page = (page + if (sum > 0) 1 else -1).coerceIn(0, titles.size - 1); turned = true }
                        }
                    }
                }
                .draggable(rememberDraggableState { delta ->
                    scope.launch { at.snapTo((at.value - delta / width).coerceIn(0f, (titles.size - 1).toFloat())) }
                }, Orientation.Horizontal, onDragStopped = { v ->
                    val target = when {
                        v < -600f -> kotlin.math.ceil(at.value.toDouble()).toInt()
                        v > 600f -> kotlin.math.floor(at.value.toDouble()).toInt()
                        // (let go standing still: a sixth of the way is enough)
                        at.value - page > 1f / 6 -> page + 1
                        at.value - page < -1f / 6 -> page - 1
                        else -> page
                    }.coerceIn(0, titles.size - 1)
                    if (target == page) at.animateTo(target.toFloat(), tween(220)) else page = target
                })
        ) { measurables, constraints ->
            val w = constraints.maxWidth
            val ps = measurables.map { it.measure(Constraints(minWidth = w, maxWidth = w)) }
            // (as tall as the page shown, not the taller one: going from one to the other while swiping)
            val a = at.value.coerceIn(0f, (ps.size - 1).toFloat())
            val lo = kotlin.math.floor(a).toInt()
            val hi = minOf(lo + 1, ps.size - 1)
            val f = a - lo
            val h = (ps[lo].height + (ps[hi].height - ps[lo].height) * f).roundToInt()
            layout(w, h) {
                for ((i, p) in ps.withIndex()) p.placeRelative(((i - at.value) * (w + 40.dp.toPx())).roundToInt(), 0)
            }
        }
    }
}

// MARK: - a map of Taiwan: the outline, and where each 腔口 of the dictionary was recorded (the reading there)

/** the coast (longitude, latitude), going round from 富貴角; drawn simply, for showing where the places are */
private val TAIWAN = listOf(
    121.54 to 25.30, 121.64 to 25.21, 121.75 to 25.15, 121.84 to 25.12, 122.00 to 25.01, 121.92 to 24.93, 121.86 to 24.87,
    121.83 to 24.72, 121.87 to 24.59, 121.84 to 24.52, 121.80 to 24.44, 121.72 to 24.28, 121.68 to 24.18, 121.62 to 23.98,
    121.58 to 23.80, 121.52 to 23.60, 121.47 to 23.40, 121.40 to 23.18, 121.35 to 23.06, 121.22 to 22.88, 121.15 to 22.75,
    121.03 to 22.62, 120.92 to 22.40, 120.88 to 22.25, 120.86 to 22.06, 120.85 to 21.90, 120.79 to 21.94, 120.73 to 21.93,
    120.70 to 22.02, 120.70 to 22.10, 120.62 to 22.27, 120.58 to 22.37, 120.45 to 22.46, 120.35 to 22.55, 120.28 to 22.62,
    120.24 to 22.75, 120.20 to 22.86, 120.15 to 23.00, 120.08 to 23.10, 120.09 to 23.22, 120.14 to 23.35, 120.15 to 23.46,
    120.17 to 23.62, 120.21 to 23.73, 120.26 to 23.86, 120.36 to 23.98, 120.43 to 24.07, 120.51 to 24.20, 120.55 to 24.30,
    120.61 to 24.42, 120.67 to 24.51, 120.74 to 24.60, 120.83 to 24.68, 120.90 to 24.78, 120.96 to 24.86, 121.02 to 24.95,
    121.10 to 25.05, 121.20 to 25.10, 121.33 to 25.14, 121.40 to 25.18, 121.47 to 25.25,
)
private val PENGHU = listOf(119.54 to 23.70, 119.62 to 23.68, 119.70 to 23.62, 119.66 to 23.53, 119.58 to 23.54, 119.52 to 23.60)
/** 金門 (drawn in the box at the top left: it's far to the west) */
private val KINMEN = listOf(118.24 to 24.45, 118.31 to 24.50, 118.40 to 24.50, 118.47 to 24.46, 118.44 to 24.41, 118.36 to 24.40, 118.29 to 24.42)
private const val KINMEN_DX = 0.80
private const val KINMEN_DY = 0.55

/** where each place is (by the first two characters of its name), and which side its label goes on */
private val SPOTS = mapOf(
    "鹿港" to Triple(120.43, 24.06, -1), "三峽" to Triple(121.37, 24.93, -1), "臺北" to Triple(121.52, 25.04, 1),
    "宜蘭" to Triple(121.75, 24.75, 1), "臺南" to Triple(120.20, 23.00, -1), "高雄" to Triple(120.30, 22.63, -1),
    "金門" to Triple(118.37 + KINMEN_DX, 24.45 + KINMEN_DY, 1), "馬公" to Triple(119.57, 23.57, 0),
    "新竹" to Triple(120.97, 24.80, -1), "臺中" to Triple(120.68, 24.15, 1),
)
private const val LON0 = 118.85
private const val LON1 = 122.25
private const val LAT0 = 25.45
private const val LAT1 = 21.80
private val KX = cos(Math.toRadians(23.7))

// (plain functions and a composable of their own for each place: no local functions or early returns inside the
// composable lambdas, which the computer version couldn't load: "Illegal method name <anonymous>")
private val MAP_W = (LON1 - LON0) * KX
private val MAP_H = LAT0 - LAT1

private fun mapX(lon: Double, width: Float): Float = ((lon - LON0) * KX / MAP_W * width).toFloat()
private fun mapY(lat: Double, height: Float): Float = ((LAT0 - lat) / MAP_H * height).toFloat()

private fun mapShape(ps: List<Pair<Double, Double>>, dx: Double, dy: Double, width: Float, height: Float): Path {
    val path = Path()
    for (i in ps.indices) {
        val x = mapX(ps[i].first + dx, width); val y = mapY(ps[i].second + dy, height)
        if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
    }
    path.close()
    return path
}

private fun drawCoast(scope: androidx.compose.ui.graphics.drawscope.DrawScope, land: androidx.compose.ui.graphics.Color, edge: androidx.compose.ui.graphics.Color) {
    val wd = scope.size.width; val ht = scope.size.height
    val line = Stroke(width = 1.5f * scope.density)
    for (shape in listOf(mapShape(TAIWAN, 0.0, 0.0, wd, ht), mapShape(PENGHU, 0.0, 0.0, wd, ht), mapShape(KINMEN, KINMEN_DX, KINMEN_DY, wd, ht))) {
        scope.drawPath(shape, land.copy(alpha = 0.55f))
        scope.drawPath(shape, edge.copy(alpha = 0.8f), style = line)
    }
    // (金門's box)
    val ax = mapX(118.17 + KINMEN_DX, wd); val ay = mapY(24.58 + KINMEN_DY, ht)
    val bx = mapX(118.55 + KINMEN_DX, wd); val by = mapY(24.33 + KINMEN_DY, ht)
    scope.drawRect(edge.copy(alpha = 0.5f), Offset(ax, ay), androidx.compose.ui.geometry.Size(bx - ax, by - ay),
        style = Stroke(width = 1f * scope.density, pathEffect = PathEffect.dashPathEffect(floatArrayOf(6f, 5f))))
}

@Composable
fun TaiwanMap(d: Dict, key: String, modifier: Modifier = Modifier, height: androidx.compose.ui.unit.Dp = 300.dp, width: androidx.compose.ui.unit.Dp? = null) {
    if (d.raw.places.isEmpty()) return
    val local = d.raw.loc?.get(key)?.filter { it < d.raw.places.size }
    // (a usual word some places say another way, 讀書 / 讀冊: lit where it is the one said)
    val usage = remember(key) { d.usage(key) }
    val shown = (local ?: d.raw.places.indices.filter { usage?.other?.containsKey(it) != true }).toSet()
    val edge = T.muted; val land = T.fn
    var boxW by remember { mutableIntStateOf(0) }
    var boxH by remember { mutableIntStateOf(0) }
    val spots = d.raw.places.indices.filter { SPOTS.containsKey(d.raw.places[it].take(2)) }
    // (a width given: the map as big as fits in width × height, at the top; else as wide as the height makes it)
    val outer = if (width != null) modifier.width(width).height(height) else modifier.height(height)
    Box(outer, contentAlignment = Alignment.TopCenter) {
        Box(Modifier.aspectRatio((MAP_W / MAP_H).toFloat(), matchHeightConstraintsFirst = true).onSizeChanged { boxW = it.width; boxH = it.height }) {
            Canvas(Modifier.fillMaxSize()) { drawCoast(this, land, edge) }
            for (p in spots) MapSpot(d, key, p, p in shown, boxW, boxH, usage?.other?.get(p))
        }
    }
}

/** the place pointed at (or tapped) on 各地讀音: on the map, its dot and reading swell and light up; beside the map,
 *  its square lights up. Either side points it out to the other */
object TwMapHover {
    var place by mutableStateOf<Int?>(null)
        private set
    private var clear: Job? = null
    private val scope = MainScope()
    /** the pointer onto a place (null: off it again) */
    fun point(p: Int?, from: Int) {
        clear?.cancel()
        if (p != null) place = p else if (place == from) place = null
    }
    /** a tap (no pointer, on a touch screen): lit for a moment */
    fun flash(p: Int) {
        clear?.cancel()
        place = p
        clear = scope.launch { delay(1400); place = null }
    }
}

/** pointed at: tells TwMapHover (on and off) */
@Composable
fun Modifier.twHover(p: Int): Modifier {
    if (p < 0) return this
    val src = remember { MutableInteractionSource() }
    val hovered by src.collectIsHoveredAsState()
    LaunchedEffect(hovered) { TwMapHover.point(if (hovered) p else null, p) }
    return this.hoverable(src)
}

/** one place on the map: its dot, its name and the reading there */
@Composable
private fun MapSpot(d: Dict, key: String, p: Int, on: Boolean, boxW: Int, boxH: Int, instead: String? = null) {
    val name = d.raw.places[p].take(2)
    val s = SPOTS[name] ?: Triple(121.0, 24.0, 0)
    val mine = p == Prefs.place.value
    val rom = TwRom.lat(Prefs.rom.value)
    val tk = textKey()
    val density = LocalDensity.current
    val x = mapX(s.first, boxW.toFloat()); val y = mapY(s.second, boxH.toFloat())
    val dot = 10f * density.density
    val gap = 8f * density.density
    val up = 9f * density.density
    // (the dot in its 腔's colour: every place's with 通行 in 設定, else only the place chosen)
    val lit = if (on && twLit(p, Prefs.place.value)) twGroupColor(d, p) else null
    // (pointed at, or its square beside the map: the dot and its reading swell and light up)
    val hot = TwMapHover.place == p
    val grow by animateFloatAsState(if (hot) 1f else 0f, spring(dampingRatio = 0.55f, stiffness = 380f), label = "spot")
    val glow = lit ?: if (on) T.btnEdge else T.muted
    val hit = 26f * density.density
    Box(Modifier.offset { IntOffset((x - hit / 2).roundToInt(), (y - hit / 2).roundToInt()) }.size(26.dp)
        .twHover(p).clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { TwMapHover.flash(p) },
        contentAlignment = Alignment.Center) {
        // (the light round it)
        Box(Modifier.size(24.dp).graphicsLayer { alpha = grow * 0.55f; scaleX = 0.6f + 0.4f * grow; scaleY = scaleX }
            .background(glow.copy(alpha = 0.6f), CircleShape))
        Box(Modifier.size(10.dp).graphicsLayer { scaleX = 1f + 0.8f * grow; scaleY = scaleX }
            .background(lit ?: if (on) T.muted.copy(alpha = 0.75f + 0.25f * grow) else T.muted.copy(alpha = 0.3f), CircleShape))
    }
    val reading = remember(key, p, tk) { if (on) d.wordText(key, rom, p).plain() else "" }
    var lw by remember { mutableIntStateOf(0) }
    val lx = if (s.third == -1) x - gap - lw else if (s.third == 1) x + gap else x - lw / 2f
    val ly = if (s.third == 0) y + gap else y - up
    Column(Modifier.offset { IntOffset(lx.roundToInt(), ly.roundToInt()) }.onSizeChanged { lw = it.width }
        .graphicsLayer {
            scaleX = 1f + 0.18f * grow; scaleY = scaleX
            transformOrigin = TransformOrigin(if (s.third == -1) 1f else if (s.third == 1) 0f else 0.5f, if (s.third == 0) 0f else 0.5f)
        }
        .background(glow.copy(alpha = 0.16f * grow), RoundedCornerShape(6.dp)),
        horizontalAlignment = if (s.third == -1) Alignment.End else if (s.third == 1) Alignment.Start else Alignment.CenterHorizontally) {
        Txt(tr(name), ff(FF.Caption2, FontWeight.Bold), if (mine) (lit ?: T.twInk) else if (on) T.glyph else T.muted.copy(alpha = 0.6f), maxLines = 1)
        if (reading.isNotEmpty()) Txt(reading, lat(11f), if (mine) (lit ?: T.twInk) else T.readingInk, maxLines = 1)
        // (what's said there instead)
        else if (instead != null) Txt(instead, ff(FF.Caption2), T.muted, maxLines = 1)
    }
}

/** the readings of every 腔口 and the map: side by side when there's room, the map under them when not */
@Composable
fun TwPlacesAndMap(d: Dict, key: String) {
    BoxWithConstraints {
        // (wide: 通行 on top, then the three groups (泉, 混, 漳) with the map beside them, just as tall as they are)
        if (maxWidth > 620.dp) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            TwPlaceRows(d, key, groups = false)
            var groupsH by remember { mutableIntStateOf(0) }
            val density = LocalDensity.current
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
                Box(Modifier.weight(1f).onSizeChanged { groupsH = it.height }) { TwPlaceRows(d, key, common = false) }
                // (a set width: the groups beside it don't change width as it grows, so nothing goes round in circles)
                TaiwanMap(d, key, height = with(density) { groupsH.toDp() }.coerceIn(200.dp, 420.dp), width = 260.dp)
            }
        } else Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            TwPlaceRows(d, key)
            TaiwanMap(d, key, height = 280.dp)
        }
    }
    HelpNote(tr("地圖上的點是辭典記錄各地讀音的地方，不是腔口的界線。"))
    // (where each worked-out reading comes from, so you can judge it yourself: right under the map)
    Spacer(Modifier.height(10.dp))
    PlaceSources(d, key)
}

/** 讀音推測來源 (under the map), only the readings worked out (the dictionary's own aren't listed): for each 字 of
 *  the word, each place whose reading of it is 推測 (by rule) or 照字 (from the 字's own reading), and how many of
 *  the dictionary's words have the 字 said that way there. Tap the number: those words open right below with their
 *  meanings; tap one for its entry. Laid out like 各地讀音 above: by 腔, each place a chip with its reading. */
@Composable
fun PlaceSources(d: Dict, key: String) {
    if (d.raw.places.isEmpty()) return
    val rom = TwRom.lat(Prefs.rom.value)
    val place = Prefs.place.value
    val han = Dict.hanOf(key).cps()
    val n = d.sylCount(key)
    val places = d.raw.places.indices.toList()
    fun estimated(j: Int, p: Int): Boolean {
        val s = d.sylAt(key, j, p)
        val stated = !s.guessed && d.raw.dia[key] != null && d.isStated(key, p)
        return !stated && (s.guessed || (s.charKey != null && s.charKey != key))
    }
    val shownSyl = remember(key, place) { (0 until n).filter { j -> places.any { estimated(j, it) } } }
    if (shownSyl.isEmpty()) return
    var shown by remember(key) { mutableStateOf<Pair<Int, Int>?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Txt(tr("讀音推測來源"), ff(FF.Headline), T.glyph)
        HelpNote(tr("只列出辭典沒有記錄、照規則推測的讀音（「推測」）或照那個字自己的讀音（「照字」）。數字是辭典裡有幾個詞，這個字在那個地方也這樣講；點數字看那些詞。"))
        for ((idx, j) in shownSyl.withIndex()) {
            val ch = if (han.size == n) han[j] else null
            // (a line between the characters, in the theme's own edge colour)
            if (idx > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(T.fnEdge))
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (ch != null) Txt(ch, ff(FF.Title2, FontWeight.SemiBold), T.glyph)
                    Txt(d.codes(d.sylAt(key, j, -1).code, rom, -1), lat(15f), T.readingInk)
                    Txt(tr("（通行）"), ff(FF.Caption), T.muted)
                }
                for (k in listOf("泉", "混", "漳")) {
                    val ps = places.filter { d.raw.places[it].contains(k) && estimated(j, it) }
                    if (ps.isEmpty()) continue
                    SourcesKindRow(d, key, j, ch, k, ps, place, rom, shown) { shown = it }
                }
                val sh = shown
                if (sh != null && sh.first == j && ch != null) SourcesWords(d, ch, sh.second, d.sylAt(key, j, sh.second).code, rom)
            }
        }
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun SourcesKindRow(d: Dict, key: String, j: Int, ch: String?, k: String, ps: List<Int>, place: Int, rom: Int,
                           shown: Pair<Int, Int>?, onShow: (Pair<Int, Int>?) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        // (the same look as 各地讀音 above: the 腔 in its colour, each place as a chip with its reading)
        val on = twLit(-2, place) || ps.contains(place)
        val kc = twKindColor(k)
        TwGroupBadge(k, kc, on)
        FlowRow(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (p in ps) SourcesCell(d, key, j, ch, p, place, rom, shown == (j to p)) { onShow(if (shown == (j to p)) null else j to p) }
        }
    }
}

@Composable
private fun SourcesCell(d: Dict, key: String, j: Int, ch: String?, p: Int, place: Int, rom: Int, on: Boolean, onTap: () -> Unit) {
    val s = d.sylAt(key, j, p)
    val words = remember(ch, s.code, p) { if (ch != null) d.placeEvidence(ch, s.code, p) else emptyList() }
    val mine = p == place
    val lit = if (twLit(p, place)) twGroupColor(d, p) else null
    val name = tr(d.raw.places[p].take(2))
    Column(Modifier.widthIn(min = 78.dp).width(IntrinsicSize.Max), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp)) {
        if (lit != null) Chip(name, lit.copy(alpha = 0.28f), lit, T.glyph)
        else Chip(name, if (mine) T.twFill else T.fn, if (mine) T.twEdge else T.fnEdge, if (mine) T.twInk else T.muted)
        Txt(d.codes(s.code, rom, p), lat(15f), T.readingInk, maxLines = 1)
        if (TwRom.line) Txt(d.codes(s.code, 3, p), ff(FF.Caption), T.purpleInk, maxLines = 1)
        // where it's from
        Txt(if (s.guessed) tr("推測") else tr("照字"), ff(FF.Caption2), if (s.guessed) T.rustInk else T.muted)
        val ck = s.charKey
        if (ck != null && ck != key) Txt(tr("從「") + Dict.hanOf(ck) + tr("」"), ff(FF.Caption2), T.muted, maxLines = 1)
        if (words.isNotEmpty()) {
            Txt(tr("{0} 個詞", words.size) + if (on) " ▴" else " ▾", ff(FF.Caption2, FontWeight.SemiBold), if (on) T.glyph else T.btnInk,
                Modifier.clip(CircleShape).background(if (on) T.btn else T.fn).border(1.dp, if (on) T.btnInk.copy(alpha = 0.5f) else T.fnEdge, CircleShape)
                    .clickable { onTap() }.hand().padding(horizontal = 7.dp, vertical = 2.dp))
        }
    }
}

/** the words with the 字 said this way in the place, most common first; tap one for its entry */
@Composable
private fun SourcesWords(d: Dict, ch: String, p: Int, code: String, rom: Int) {
    val nav = LocalNav.current
    val ws = remember(ch, code, p) { d.placeEvidence(ch, code, p) }
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.6f)).padding(10.dp)) {
        Txt(tr("{0}：「{1}」這樣講的詞", tr(d.raw.places[p].take(2)), ch), ff(FF.Subheadline, FontWeight.SemiBold), T.muted, Modifier.padding(bottom = 4.dp))
        for (k in ws.take(200)) {
            Row(Modifier.fillMaxWidth().clickable { nav.push(Route.Entry(k)) }.hand().padding(vertical = 7.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(Dict.hanOf(k), ff(FF.Title3, FontWeight.SemiBold), T.glyph)
                Txt(d.wordText(k, rom, p).plain(), lat(14f), T.readingInk, maxLines = 1)
                val g = d.gl[k]
                val m = if (!g.isNullOrEmpty()) g.joinToString("、") { it.t } else d.defText(k)?.replace("\n", " ")
                if (m != null) Txt(m, ff(FF.Footnote), T.muted, Modifier.weight(1f), maxLines = 1) else Spacer(Modifier.weight(1f))
            }
            HorizontalDivider(color = T.fnEdge)
        }
        if (ws.size > 200) Txt(tr("前 200 個"), ff(FF.Caption), T.muted, Modifier.padding(top = 4.dp))
    }
}

/** 泉, 混, 漳 in a circle; in English their names are words, so a capsule as wide as the longest (the rows after them line up) */
@Composable
fun TwGroupBadge(k: String, color: Color, on: Boolean) =
    Box(Modifier.size(if (UILang.english) 54.dp else 24.dp, 24.dp).background(color.copy(alpha = if (on) 0.55f else 0.18f), CircleShape)
        .border(1.5.dp, color.copy(alpha = if (on) 1f else 0.4f), CircleShape), contentAlignment = Alignment.Center) {
        Txt(tr(k), ff(FF.Caption), if (on) T.glyph else T.muted, maxLines = 1)
    }

/** the three 腔 the places lean to, each in a colour of its own: 泉 teal (台語's 6th tone), 混 orange, 漳 purple */
fun twKindColor(kind: String): Color = when (kind) {
    "泉" -> Color(0xFF4FD8C4)
    "混" -> Color(0xFFFFA94D)
    else -> Color(0xFFC39BFF)
}

/** a place's 腔 colour (none for 通行) */
fun twGroupColor(d: Dict, p: Int): Color? {
    val n = d.raw.places.getOrNull(p) ?: return null
    for (k in listOf("泉", "混", "漳")) if (n.contains(k)) return twKindColor(k)
    return null
}

/** in colour: every place when 通行 is the one chosen, else only the chosen place */
fun twLit(p: Int, chosen: Int): Boolean = chosen == -1 || (p >= 0 && p == chosen)
