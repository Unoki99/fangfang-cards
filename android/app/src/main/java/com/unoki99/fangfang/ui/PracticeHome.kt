package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import java.util.Calendar
import java.util.Date

// 不熟's top, the same as the iPhone / iPad's (PracticeHome.swift): how the practising is going (today, the days in a
// row, the last 7 days, where the words are; 要複習), in the app's bright colours

object PracticeNumbers {
    class Counts { var unknown = 0; var learning = 0; var young = 0; var mature = 0; var due = 0; var swiped = 0; var familiar = 0 }

    fun counts(): Counts {
        val c = Counts()
        val p = Store.progress
        val now = System.currentTimeMillis() / 1000.0
        for ((k, st) in p.status) {
            if (Lang.kind(k) != Store.lang) continue
            if (st == 2) { if ((p.streak[k] ?: 0) > 0) c.learning++ else c.unknown++ }
            else if (st == WordMark.FAMILIAR) c.familiar++
            else if (st == 1) {
                val s = p.srs[k]
                if (s != null && s.size >= 2 && s[1] >= 1) {
                    if (s[1] >= SRS.MATURE_DAYS) c.mature++ else c.young++
                    if (s[0] <= now) c.due++
                } else c.swiped++
            }
        }
        return c
    }

    private fun day(offset: Int): Date = Calendar.getInstance().apply { add(Calendar.DAY_OF_MONTH, offset) }.time

    /** right / wrong on each of the last n days, in the language shown (oldest first) */
    fun lastDays(n: Int): List<Pair<Int, Int>> {
        val name = Lang.names[Store.lang]
        return (n - 1 downTo 0).map { back ->
            val l = Store.progress.log[SRS.dayKey(name, day(-back))] ?: emptyList<Int>()
            l.getOrElse(0) { 0 } to l.getOrElse(1) { 0 }
        }
    }

    /** how many words were learned today, in the language shown */
    fun learnedToday(): Int = Store.progress.log[SRS.dayKey(Lang.names[Store.lang], Date())]?.getOrNull(2) ?: 0

    /** the days in a row with practice (any language), up to today; today without practice yet doesn't break it */
    fun streak(): Int {
        val p = Store.progress
        var n = 0
        for (back in 0 until 3650) {
            val d = day(-back)
            var any = false
            for (name in Lang.names) { val v = p.log[SRS.dayKey(name, d)] ?: continue; if (v.getOrElse(0) { 0 } + v.getOrElse(1) { 0 } > 0) { any = true; break } }
            if (any) n++ else if (back > 0) break
        }
        return n
    }

    /** 一 … 日: the weekday `offset` days from today */
    fun weekday(offset: Int): String {
        val c = Calendar.getInstance().apply { add(Calendar.DAY_OF_MONTH, offset) }
        val i = (c.get(Calendar.DAY_OF_WEEK) - 1) % 7
        // (not through tr: 日 there is 日語's short name)
        return if (UILang.english) listOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")[i] else listOf("日", "一", "二", "三", "四", "五", "六")[i]
    }
}

/** bars of the same width each (a: the bottom part, b: on top of it); the labels under them are drawn over the row,
 *  so a long one ("12/27") doesn't make its bar wider. scale: lines at round numbers, the numbers at the side; days: a
 *  tap on a bar (or the pointer over it) says its day and its numbers */
@Composable
fun EqualBars(values: List<Pair<Double, Double>>, labels: List<String>, numbers: Boolean = false,
              colors: Pair<Color, Color> = T.greenInk to T.rustInk, height: Dp = 110.dp, scale: Boolean = false, days: List<String> = emptyList()) {
    val most = maxOf(1.0, values.maxOfOrNull { it.first + it.second } ?: 1.0)
    // (a round number at the top, and a line at each step to it)
    val step = barStep(most)
    val top = if (scale) Math.ceil(most / step) * step else most
    val lines = if (scale) Math.round(top / step).toInt() else 0
    val gap = if (values.size > 10) 3.dp else 8.dp
    val head = if (numbers) 16.dp else if (scale) 24.dp else 0.dp
    val left = if (scale) (barNumber(top).length * 7 + 8).dp else 0.dp
    var on by remember(values.size) { mutableStateOf<Int?>(null) }
    var width by remember { mutableIntStateOf(0) }
    val line = T.muted
    fun at(x: Float, d: androidx.compose.ui.unit.Density): Int? = with(d) {
        val l = left.toPx(); val g = gap.toPx(); val n = values.size.coerceAtLeast(1)
        val w = (width - l - g * (n - 1)) / n
        if (x < l) null else ((x - l + g / 2) / (w + g)).toInt().takeIf { it in values.indices }
    }
    val touch = if (days.isEmpty()) Modifier else Modifier
        .pointerInput(values.size) { detectTapGestures { p -> val i = at(p.x, this); on = if (on == i) null else i } }
        .pointerInput(values.size) {
            awaitPointerEventScope {
                while (true) {
                    val e = awaitPointerEvent()
                    val c = e.changes.firstOrNull() ?: continue
                    if (c.type != androidx.compose.ui.input.pointer.PointerType.Mouse) continue
                    if (e.type == PointerEventType.Move || e.type == PointerEventType.Enter) on = at(c.position.x, this) else if (e.type == PointerEventType.Exit) on = null
                }
            }
        }
    Layout(content = {
        for ((i, v) in values.withIndex()) {
            Column(Modifier.graphicsLayer { alpha = if (on == null || on == i) 1f else 0.45f }.clip(RoundedCornerShape(5.dp)), verticalArrangement = Arrangement.Bottom) {
                val hb = (height.value * v.second / top).dp
                val ha = if (v.first > 0) maxOf(3.dp, (height.value * v.first / top).dp) else 0.dp
                if (hb > 0.dp) Box(Modifier.fillMaxWidth().height(hb).background(colors.second))
                if (ha > 0.dp) Box(Modifier.fillMaxWidth().height(ha).background(colors.first))
            }
        }
        for ((i, v) in values.withIndex()) Txt(if (numbers && v.first + v.second > 0) "${(v.first + v.second).toInt()}" else "", ff(FF.Caption2), T.muted, maxLines = 1)
        for (i in values.indices) Txt(labels.getOrElse(i) { "" }, ff(FF.Caption2), T.muted, maxLines = 1)
        if (scale) for (i in 0..lines) Txt(barNumber(i * step), sz(10f, FontWeight.Medium), T.muted, maxLines = 1)
        // (the bar chosen: its day and numbers, over it)
        val i = on ?: -1
        if (i in values.indices) {
            val v = values[i]
            Row(Modifier.clip(CircleShape).background(T.fn).border(1.dp, T.fnEdge, CircleShape).padding(horizontal = 8.dp, vertical = 2.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Txt(days.getOrElse(i) { "" }, sz(12f, FontWeight.Bold), T.glyph, maxLines = 1)
                Txt(barNumber(v.first), sz(12f, FontWeight.Bold), colors.first, maxLines = 1)
                Txt(barNumber(v.second), sz(12f, FontWeight.Bold), colors.second, maxLines = 1)
            }
        }
    }, modifier = Modifier.fillMaxWidth().onSizeChanged { width = it.width }.then(touch).drawBehind {
        if (scale) for (i in 0..lines) {
            val y = head.toPx() + height.toPx() * (1 - i * step / top).toFloat()
            drawLine(line.copy(alpha = if (i == 0) 0.45f else 0.2f), Offset(left.toPx(), y), Offset(size.width, y), 1.dp.toPx())
        }
    }) { ms, c ->
        val n = values.size.coerceAtLeast(1)
        val g = gap.roundToPx(); val l = left.roundToPx()
        val w = (c.maxWidth - l - g * (n - 1)).toFloat() / n
        val h = height.roundToPx(); val headH = head.roundToPx()
        val labelH = 18.dp.roundToPx()
        val m = values.size
        val bars = ms.take(m).map { it.measure(Constraints.fixed(w.toInt().coerceAtLeast(2), h)) }
        val nums = ms.subList(m, 2 * m).map { it.measure(Constraints()) }
        val labs = ms.subList(2 * m, 3 * m).map { it.measure(Constraints()) }
        val marks = if (scale) ms.subList(3 * m, 3 * m + lines + 1).map { it.measure(Constraints()) } else emptyList()
        val told = ms.getOrNull(3 * m + marks.size)?.measure(Constraints())
        layout(c.maxWidth, headH + h + labelH) {
            for ((i, k) in marks.withIndex()) k.place(l - 6.dp.roundToPx() - k.width, headH + (h * (1 - i * step / top)).toInt() - k.height / 2)
            for (i in bars.indices) {
                val x = l + (i * (w + g)).toInt()
                bars[i].place(x, headH)
                val v = values[i]
                val barTop = headH + h - (h * (v.first + v.second) / top).toInt()
                nums[i].let { it.place(x + (w.toInt() - it.width) / 2, maxOf(0, barTop - it.height)) }
                labs[i].let { it.place(x + (w.toInt() - it.width) / 2, headH + h + 3.dp.roundToPx()) }
            }
            // (kept inside the chart)
            told?.let { t -> val x = l + ((on ?: 0) * (w + g) + w / 2).toInt() - t.width / 2; t.place(x.coerceIn(0, maxOf(0, c.maxWidth - t.width)), 0) }
        }
    }
}

/** 1, 2 or 5 (times ten…), so there are two to five lines */
private fun barStep(most: Double): Double {
    var s = 1.0
    while (true) { for (k in listOf(1.0, 2.0, 5.0)) if (most / (s * k) <= 4) return s * k; s *= 10 }
}
private fun barNumber(v: Double): String = "%,d".format(java.util.Locale.US, Math.round(v))

/** a number that shines, with what it is under it */
@Composable
private fun GlowNumber(value: String, title: String, icon: ImageVector, ink: Color, modifier: Modifier) {
    Column(modifier.clip(RoundedCornerShape(16.dp)).background(ink.copy(alpha = 0.12f)).border(1.dp, ink.copy(alpha = 0.35f), RoundedCornerShape(16.dp))
        .padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Icon(icon, null, tint = ink, modifier = Modifier.size(15.dp))
            Txt(value, ff(FF.Title2, FontWeight.Bold).copy(shadow = androidx.compose.ui.graphics.Shadow(ink.copy(alpha = 0.6f), blurRadius = 16f)), ink, maxLines = 1)
        }
        Txt(title, ff(FF.Caption), T.muted, maxLines = 1)
    }
}

/** 不熟's first card: today, the days in a row, the last 7 days, where the words are; 要複習 and the whole 練習統計 */
@Composable
fun PracticeStatsCard(due: Int, onStats: () -> Unit, onReview: (Boolean) -> Unit) {
    Store.rev
    val c = PracticeNumbers.counts()
    val week = PracticeNumbers.lastDays(7)
    val today = week.last()
    val answered = today.first + today.second
    ShineCard(glow = T.purpleInk) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt(tr("今天"), ff(FF.Headline, FontWeight.Bold), T.glyph, Modifier.weight(1f))
            GlassCircle(Icons.Rounded.BarChart, tr("練習統計"), size = 32.dp, onClick = onStats)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            GlowNumber("$answered", tr("答題"), Icons.Rounded.CheckCircle, T.blueInk, Modifier.weight(1f))
            GlowNumber(if (answered > 0) "${Math.round(today.first * 100.0 / answered)}%" else "–", tr("答對率"), Icons.Rounded.TrackChanges, T.greenInk, Modifier.weight(1f))
            GlowNumber("${PracticeNumbers.streak()}", tr("連續天數"), Icons.Rounded.LocalFireDepartment, T.pinkInk, Modifier.weight(1f))
        }
        EqualBars(week.map { it.first.toDouble() to it.second.toDouble() }, (0 until 7).map { PracticeNumbers.weekday(it - 6) }, height = 56.dp)
        WordSpread(c)
        if (due > 0) Box(Modifier.fillMaxWidth()) {
            var menu by remember { mutableStateOf(false) }
            ProminentButton({ menu = true }, Modifier.fillMaxWidth().heightIn(min = 44.dp)) {
                Icon(Icons.Rounded.History, null, modifier = Modifier.size(20.dp)); Spacer(Modifier.width(8.dp))
                Txt(tr("要複習"), ff(FF.Headline), Color.White); Spacer(Modifier.width(8.dp))
                Txt("$due", ff(FF.Headline, FontWeight.Bold), Color.White)
            }
            DropdownMenu(menu, { menu = false }, containerColor = T.fn) {
                DropdownMenuItem(text = { Txt(tr("一般練習"), ff(FF.Body)) }, leadingIcon = { Icon(Icons.Rounded.School, null, tint = T.greenInk) }, onClick = { menu = false; onReview(false) })
                DropdownMenuItem(text = { Txt(if (Store.lang == 5) tr("拼寫") else tr("手寫練習"), ff(FF.Body)) },
                    leadingIcon = { Icon(if (Store.lang == 5) Icons.Rounded.Keyboard else Icons.Rounded.Gesture, null, tint = T.blueInk) }, onClick = { menu = false; onReview(true) })
            }
        }
    }
}

/** where the words are: one bar in the five colours, the counts under it */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun WordSpread(c: PracticeNumbers.Counts) {
    val parts = listOf(Triple(tr("不熟"), c.unknown, T.rustInk), Triple(tr("學習中"), c.learning, T.pinkInk), Triple(tr("熟悉"), c.familiar, T.familiarInk), Triple(tr("複習中"), c.young, T.blueInk),
        Triple(tr("記熟了"), c.mature, T.greenInk), Triple(tr("直接滑過去的"), c.swiped, T.purpleInk))
    val total = maxOf(1, parts.sumOf { it.second })
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth().height(12.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            for ((_, n, ink) in parts) if (n > 0) Box(Modifier.weight(maxOf(0.02f, n.toFloat() / total)).fillMaxHeight()
                .shadow(4.dp, CircleShape, ambientColor = ink, spotColor = ink)
                .background(Brush.verticalGradient(listOf(ink, ink.copy(alpha = 0.7f))), CircleShape))
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            for ((t, n, ink) in parts) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Box(Modifier.size(8.dp).shadow(3.dp, CircleShape, ambientColor = ink, spotColor = ink).background(ink, CircleShape))
                Txt(t, ff(FF.Caption), T.muted, maxLines = 1)
                Txt("$n", ff(FF.Caption, FontWeight.Bold), ink, maxLines = 1)
            }
        }
    }
}

/** a small round glass button with its name under it (本週學習's) */
@Composable
fun RoundLabelButton(title: String, icon: ImageVector, ink: Color, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        GlassCircle(icon, title, enabled = enabled, size = 44.dp, iconTint = ink, onClick = onClick)
        Txt(title, ff(FF.Caption2).copy(textAlign = androidx.compose.ui.text.style.TextAlign.Center), if (enabled) T.glyph else T.muted, maxLines = 2)
    }
}
