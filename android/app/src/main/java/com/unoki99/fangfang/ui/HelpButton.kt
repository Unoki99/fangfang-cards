package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.UILang
import com.unoki99.fangfang.tr
import org.json.JSONObject

// 問號 (設定's title → the ? on its right), as Help.swift
//
// A round ? over every page. Clicked, it turns the help on: what can be explained gets a bright outline, and the pages'
// own notes (HelpNote) come out where they belong. A click on a button then shows a card with its name and what it does,
// and the button itself isn't pressed; the page still scrolls. The ? is a ✕ meanwhile.
//
// What the cards say is in assets/help.json (the same file as the iPhone's), by the button's name in 中文. The buttons
// need no marks of their own: every label and icon in this package goes through Text and Icon below, which look their
// name up in it.

object HelpMode {
    var on by mutableStateOf(false)

    class Entry(val name: String, val text: String)
    private class Say(val zh: String, val en: String, val nameZh: String, val nameEn: String)

    private var exact: Map<String, Say>? = null
    private var shaped: List<Pair<Regex, Say>> = emptyList()
    private val found = HashMap<String, Say?>()

    /** 加入 {0} 個 → 加入; 分享（{0} 頁） → 分享 */
    private fun clean(s: String) = s.replace(Regex("[（(][^（）()]*\\{\\d\\}[^（）()]*[）)]"), "").replace(Regex("[「“]\\{\\d\\}[」”]"), "…")
        .replace(Regex("[：:]?\\s*\\{\\d\\}\\s*%?"), " ").trim(' ', '　', '…', '：', ':', '（', '(', '・')

    private fun load() {
        if (exact != null) return
        val ex = HashMap<String, Say>(); val sh = ArrayList<Pair<Regex, Say>>()
        try {
            val j = JSONObject(Store.app.assets.open("help.json").bufferedReader().use { it.readText() })
            // (a name of one page only: used when no other page has it)
            for (k in j.keys().asSequence().sortedBy { if ('|' in it) 1 else 0 }) {
                val o = j.getJSONObject(k)
                val key = k.substringAfter('|')
                if (key.startsWith("#") || key.length < 2) continue
                val en = UILang.english(key) ?: key
                val s = Say(o.optString("t"), o.optString("e"), clean(o.optString("n").ifEmpty { key }), clean(o.optString("m").ifEmpty { en }))
                for (t in setOf(key, en, UILang.toHans(key))) {
                    if (!Regex("\\{\\d\\}").containsMatchIn(t)) { if (t !in ex) ex[t] = s }
                    else if (clean(t).length >= 2) sh.add(Regex(t.split(Regex("\\{\\d\\}")).joinToString(".{1,40}") { Regex.escape(it) }) to s)
                }
            }
        } catch (_: Exception) {}
        exact = ex; shaped = sh
    }

    fun find(label: String): Entry? {
        val k = label.trim().trimEnd('…', '：', ':')
        if (k.length !in 2..60) return null
        load()
        val s = found.getOrPut(k) { exact!![k] ?: exact!![label.trim()] ?: shaped.firstOrNull { it.first.matches(k) }?.second } ?: return null
        return if (UILang.english) Entry(s.nameEn, s.en) else Entry(UILang.zh(s.nameZh), UILang.zh(s.zh))
    }

    // where each one is in the window, in the order they're on top of each other
    internal class Spot(val order: Int, val entry: Entry, val icon: ImageVector?) { var at: Rect = Rect.Zero }
    internal val spots = LinkedHashSet<Spot>()
    /** full pages on top of others: only what's on the top one can be asked about */
    private val floors = LinkedHashSet<Int>()
    private var count = 0
    internal fun next() = ++count
    internal fun at(p: Offset, reach: Float): Spot? {
        val floor = floors.maxOrNull() ?: 0
        val live = spots.filter { it.order > floor && it.at.width > 0 && it.at.height > 0 }
        return live.filter { it.at.contains(p) }.maxByOrNull { it.order }
            ?: live.map { it to away(it.at, p) }.filter { it.second <= reach }.minByOrNull { it.second }?.first
    }
    private fun away(r: Rect, p: Offset): Float {
        val dx = maxOf(r.left - p.x, 0f, p.x - r.right); val dy = maxOf(r.top - p.y, 0f, p.y - r.bottom)
        return kotlin.math.hypot(dx, dy)
    }

    /** (AppBackground: a page that covers the ones under it) */
    @Composable
    fun Floor() {
        if (!on) return
        val n = remember { next() }
        DisposableEffect(n) { floors.add(n); onDispose { floors.remove(n) } }
    }
}

/** the outline of what can be explained; nothing at all while the help is off */
private fun Modifier.helpSpot(label: String?, icon: ImageVector? = null): Modifier {
    if (label == null || !HelpMode.on) return this
    val e = HelpMode.find(label) ?: return this
    return composed {
        val spot = remember(label) { HelpMode.Spot(HelpMode.next(), e, icon) }
        DisposableEffect(spot) { HelpMode.spots.add(spot); onDispose { HelpMode.spots.remove(spot) } }
        val ink = T.btnInk
        onGloballyPositioned { spot.at = it.boundsInWindow() }.drawWithContent {
            drawContent()
            val g = 4.dp.toPx()
            drawRoundRect(ink.copy(alpha = 0.8f), Offset(-g, -g), Size(size.width + 2 * g, size.height + 2 * g), CornerRadius(8.dp.toPx()), Stroke(1.5.dp.toPx()))
        }
    }
}

// (the package's own Text and Icon: Material's, with what 問號 needs)

@Composable
fun Text(text: String, modifier: Modifier = Modifier, color: Color = Color.Unspecified, style: TextStyle = LocalTextStyle.current,
         maxLines: Int = Int.MAX_VALUE, overflow: TextOverflow = TextOverflow.Clip, softWrap: Boolean = true,
         fontSize: TextUnit = TextUnit.Unspecified, fontWeight: FontWeight? = null, textAlign: TextAlign? = null) =
    androidx.compose.material3.Text(text, Modifier.helpSpot(text).then(modifier), color = color, fontSize = fontSize, fontWeight = fontWeight, textAlign = textAlign, style = style, maxLines = maxLines, overflow = overflow, softWrap = softWrap)

@Composable
fun Text(text: AnnotatedString, modifier: Modifier = Modifier, color: Color = Color.Unspecified, style: TextStyle = LocalTextStyle.current,
         maxLines: Int = Int.MAX_VALUE, overflow: TextOverflow = TextOverflow.Clip, softWrap: Boolean = true, onTextLayout: (TextLayoutResult) -> Unit = {}) =
    androidx.compose.material3.Text(text, modifier, color = color, style = style, maxLines = maxLines, overflow = overflow, softWrap = softWrap, onTextLayout = onTextLayout)

@Composable
fun Icon(imageVector: ImageVector, contentDescription: String?, modifier: Modifier = Modifier, tint: Color = LocalContentColor.current) =
    androidx.compose.material3.Icon(imageVector, contentDescription, Modifier.helpSpot(contentDescription, imageVector).then(modifier), tint)

/** a page's own note, there only while the help is on */
@Composable
fun HelpNote(text: String, modifier: Modifier = Modifier) {
    if (HelpMode.on) Txt(text, ff(FF.Footnote), T.muted, modifier.padding(horizontal = 4.dp, vertical = 4.dp))
}

/** everything on the screen, with the ? over it */
@Composable
fun HelpHost(content: @Composable () -> Unit) {
    var shown by remember { mutableStateOf<HelpMode.Spot?>(null) }
    var origin by remember { mutableStateOf(Offset.Zero) }
    var button by remember { mutableStateOf(Rect.Zero) }
    val wanted = Prefs.helpButton.value && Store.loaded && Prefs.pickedLanguage.value
    LaunchedEffect(wanted, HelpMode.on) { if (!wanted) HelpMode.on = false; if (!HelpMode.on) shown = null }
    BoxWithConstraints(Modifier.fillMaxSize().onGloballyPositioned { origin = it.boundsInWindow().topLeft }.pointerInput(HelpMode.on) {
        if (!HelpMode.on) return@pointerInput
        // (seen before the buttons under it: a click asks about one instead of pressing it; a drag goes on to the page)
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            if (button.contains(down.position + origin)) return@awaitEachGesture
            var far = false
            while (true) {
                val c = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.id == down.id } ?: break
                if ((c.position - down.position).getDistance() > viewConfiguration.touchSlop) far = true
                if (!c.pressed) {
                    if (!far) { c.consume(); shown = if (shown != null) null else HelpMode.at(c.position + origin, 26.dp.toPx()) }
                    break
                }
            }
        }
    }) {
        content()
        shown?.let { s ->
            // (the card at the end away from what was clicked)
            val top = s.at.center.y - origin.y > constraints.maxHeight * 0.55f
            Column(Modifier.align(if (top) Alignment.TopCenter else Alignment.BottomCenter).systemBarsPadding().padding(20.dp).widthIn(max = 460.dp)
                .glass(RoundedCornerShape(22.dp), strong = true).background(T.fn.copy(alpha = 0.9f), RoundedCornerShape(22.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    s.icon?.let { androidx.compose.material3.Icon(it, null, Modifier.size(24.dp), T.btnInk) }
                    androidx.compose.material3.Text(s.entry.name, color = T.glyph, style = ff(FF.Headline, FontWeight.Bold))
                }
                androidx.compose.material3.Text(s.entry.text, color = T.glyph, style = ff(FF.Body))
            }
        }
        if (wanted) {
            // (where you dragged it, kept)
            val side = 42.dp
            val w = maxWidth - side - 16.dp; val h = maxHeight - side - 16.dp
            Box(Modifier.offset(8.dp + w * Prefs.helpX.value, 8.dp + h * Prefs.helpY.value).onGloballyPositioned { button = it.boundsInWindow() }
                .pointerInput(w, h) {
                    detectDragGestures { c, d ->
                        c.consume()
                        Prefs.helpX.value = (Prefs.helpX.value + d.x / w.toPx()).coerceIn(0f, 1f)
                        Prefs.helpY.value = (Prefs.helpY.value + d.y / h.toPx()).coerceIn(0f, 1f)
                    }
                }) {
                GlassCircle(if (HelpMode.on) Icons.Rounded.Close else Icons.Rounded.QuestionMark, null, size = side, iconTint = T.btnInk) { HelpMode.on = !HelpMode.on }
            }
        }
    }
}
