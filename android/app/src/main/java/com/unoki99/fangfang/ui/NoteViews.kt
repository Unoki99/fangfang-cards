package com.unoki99.fangfang.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.tr
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

// How a note's tables, 圖解, highlighted sentences, 內容圖 and marked lines look (as NoteBlocks.swift, NoteTree.swift,
// NoteMarks.swift)

object NoteMarkStyle {
    /** the highlighters: yellow, green, blue, pink, orange, red, purple, teal */
    val colours = listOf(0xFEDF65, 0x6FDB7E, 0x6DA8FC, 0xFE8BC5, 0xFBA74C, 0xFD6969, 0xC29AFE, 0x4ED7C3).map { Color(0xFF000000 or it.toLong()) }
    val names = listOf("黃", "綠", "藍", "粉紅", "橘", "紅", "紫", "青綠")
    /** (the AI's names for them) */
    val english = listOf("yellow", "green", "blue", "pink", "orange", "red", "purple", "teal")
    fun base(c: Int) = colours[c.coerceIn(0, colours.size - 1)]
    fun fill(c: Int) = base(c).copy(alpha = 0.26f)
}

/** each branch of the 內容圖 its own colour (the headings' numbers have it too) */
val notePalette = listOf(0x6EAAFF, 0x3FD6C6, 0xA66BFF, 0xFFA94D, 0xFF7AA8, 0x9AD65A, 0xF2C94C, 0x7AD0FF).map { Color(0xFF000000 or it.toLong()) }
fun noteTint(number: String): Color = notePalette[(((number.substringBefore('.').toIntOrNull() ?: 1) - 1) % notePalette.size + notePalette.size) % notePalette.size]
/** how a score looks: its colour */
fun noteScoreTint(s: Double): Color = if (s >= 0.8) T.greenInk else if (s >= 0.5) Color(0xFFF2C94C) else T.wrongInk

/** the highlighter's colours to pick from (the one picked ringed) */
@Composable
fun NoteMarkColours(color: Int, onPick: (Int) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) {
        for (i in NoteMarkStyle.colours.indices) Box(Modifier.size(26.dp).border(2.dp, if (i == color) T.glyph else Color.Transparent, CircleShape).padding(4.dp)
            .background(NoteMarkStyle.base(i), CircleShape).clip(CircleShape).clickable { onPick(i) }.hand())
    }
}

/** a table: its first row the headings; sideways when wide */
@Composable
fun NoteTableView(rows: List<List<String>>) {
    val cols = rows.maxOfOrNull { it.size } ?: return
    val shape = RoundedCornerShape(10.dp)
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val w = maxOf(130.dp, minOf(240.dp, maxWidth / cols))
        Column(Modifier.dragScrollX(rememberScrollState()).clip(shape).border(1.dp, T.fnEdge, shape)) {
            for ((r, row) in rows.withIndex()) {
                if (r > 0) Box(Modifier.width(w * cols).height(1.dp).background(T.fnEdge.copy(alpha = if (r == 1) 0.9f else 0.5f)))
                Row(Modifier.height(IntrinsicSize.Min).background(if (r == 0) T.btn.copy(alpha = 0.45f) else if (r % 2 == 0) T.fn.copy(alpha = 0.35f) else Color.Transparent)) {
                    for (c in 0 until cols) {
                        if (c > 0) Box(Modifier.width(1.dp).fillMaxHeight().background(T.fnEdge.copy(alpha = 0.6f)))
                        Txt(NoteScript.show(row.getOrElse(c) { "" }), sz(16f, if (r == 0) FontWeight.SemiBold else FontWeight.Normal), if (r == 0) T.btnInk else T.glyph,
                            Modifier.width(w - if (c > 0) 1.dp else 0.dp).padding(horizontal = 10.dp, vertical = 7.dp))
                    }
                }
            }
        }
    }
}

/** a 圖解: its boxes in rows, each row in its colour, the arrows drawn behind them, their words on them */
@Composable
fun NoteDiagramView(d: NoteDiagram) {
    val rects = remember(d) { mutableStateMapOf<String, Rect>() }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val ink = T.muted.copy(alpha = 0.85f)
    val shape = RoundedCornerShape(16.dp)
    Box(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.4f), shape).border(1.dp, T.fnEdge.copy(alpha = 0.6f), shape)
        .onGloballyPositioned { origin = it.positionInRoot() }
        .drawBehind {
            for (e in d.edges) {
                val a = rects[e.from]?.translate(-origin) ?: continue; val b = rects[e.to]?.translate(-origin) ?: continue
                val (p0, p1, c1) = arrow(a, b)
                val mid = c1.first
                drawPath(Path().apply { moveTo(p0.x, p0.y); cubicTo(mid.x, mid.y, c1.second.x, c1.second.y, p1.x, p1.y) }, ink, style = Stroke(1.4.dp.toPx(), cap = StrokeCap.Round))
                // the head, pointing the way the curve comes in
                val ang = atan2(p1.y - c1.second.y, p1.x - c1.second.x); val l = 8.dp.toPx()
                for (s in listOf(-0.45f, 0.45f)) drawLine(ink, p1, Offset(p1.x - l * cos(ang + s), p1.y - l * sin(ang + s)), 1.6.dp.toPx(), StrokeCap.Round)
            }
        }) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(38.dp)) {
            for ((li, row) in d.layers.withIndex()) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally)) {
                val tint = notePalette[li % notePalette.size]; val s = RoundedCornerShape(10.dp)
                for (n in row) Column(Modifier.weight(1f, fill = false).widthIn(max = 200.dp).onGloballyPositioned { rects[n.id] = it.boundsInRoot() }
                    .background(T.bg, s).background(tint.copy(alpha = 0.18f), s).border(1.5.dp, tint.copy(alpha = 0.85f), s).padding(horizontal = 10.dp, vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Txt(NoteScript.show(n.label), sz(15f, FontWeight.SemiBold).copy(textAlign = TextAlign.Center), T.glyph)
                    if (n.detail.isNotEmpty()) Txt(NoteScript.show(n.detail), sz(12f).copy(textAlign = TextAlign.Center), T.muted)
                }
            }
        }
        // (the arrows' words, half way along)
        val dens = androidx.compose.ui.platform.LocalDensity.current
        for (e in d.edges) if (e.label.isNotEmpty()) {
            val a = rects[e.from]?.translate(-origin) ?: continue; val b = rects[e.to]?.translate(-origin) ?: continue
            val (p0, p1, _) = arrow(a, b)
            androidx.compose.ui.layout.Layout({ Txt(NoteScript.show(e.label), sz(11f, FontWeight.Medium), T.muted, Modifier.background(T.bg.copy(alpha = 0.9f), CircleShape).padding(horizontal = 5.dp, vertical = 1.dp), maxLines = 1) },
                Modifier.matchParentSize()) { ms, c ->
                val m = ms[0].measure(androidx.compose.ui.unit.Constraints(maxWidth = with(dens) { 160.dp.roundToPx() }))
                layout(c.maxWidth, c.maxHeight) { m.place(((p0.x + p1.x) / 2 - m.width / 2).toInt().coerceIn(0, maxOf(0, c.maxWidth - m.width)), ((p0.y + p1.y) / 2 - m.height / 2).toInt()) }
            }
        }
    }
}
/** an arrow from one box to another: down from its bottom to the other's top (sideways, or back up, curved): its
 *  start, its end, and the curve's two handles */
private fun arrow(a: Rect, b: Rect): Triple<Offset, Offset, Pair<Offset, Offset>> {
    val down = b.top > a.bottom - 1; val up = b.bottom < a.top + 1
    if (down || up) {
        val p0 = Offset(a.center.x, if (down) a.bottom else a.top); val p1 = Offset(b.center.x, if (down) b.top else b.bottom)
        val y = (p0.y + p1.y) / 2
        return Triple(p0, p1, Offset(p0.x, y) to Offset(p1.x, y))
    }
    val right = b.center.x > a.center.x
    val p0 = Offset(if (right) a.right else a.left, a.center.y); val p1 = Offset(if (right) b.left else b.right, b.center.y)
    val x = (p0.x + p1.x) / 2
    return Triple(p0, p1, Offset(x, p0.y - 30) to Offset(x, p1.y - 30))
}

/** an example sentence with what it shows highlighted (each part in a colour of its own), its translation, and why */
@Composable
fun NoteSampleView(b: NoteBlock) {
    Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.width(3.dp).fillMaxHeight().background(T.linkInk.copy(alpha = 0.5f), CircleShape))
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Txt(buildAnnotatedString {
                NoteScript.show(b.text).split("**").forEachIndexed { i, p ->
                    if (i % 2 == 1) withStyle(SpanStyle(color = NoteMarkStyle.base(i / 2 % 8), background = NoteMarkStyle.fill(i / 2 % 8), fontWeight = FontWeight.Bold)) { append(p) } else append(p)
                }
            }, sz(19f), T.linkInk)
            if (b.trans.isNotEmpty()) Txt(b.trans, ff(FF.Subheadline), T.muted)
            if (b.word.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Icon(Icons.Rounded.Lightbulb, null, tint = T.muted, modifier = Modifier.size(16.dp)); Txt(b.word, ff(FF.Footnote), T.muted)
            }
        }
    }
}

/** a table being written: each cell a box; rows and columns added or taken off */
@Composable
fun NoteTableEditor(rows: List<List<String>>, onChange: (List<List<String>>) -> Unit) {
    var rs by remember { mutableStateOf(rows) }
    fun set(x: List<List<String>>) { rs = x; onChange(x) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Txt(tr("表格"), ff(FF.Caption2, FontWeight.Bold), T.muted)
        Column(Modifier.dragScrollX(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            for ((r, row) in rs.withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for ((c, cell) in row.withIndex()) androidx.compose.foundation.text.BasicTextField(cell, { v -> set(rs.mapIndexed { i, x -> if (i != r) x else x.mapIndexed { j, y -> if (j == c) v else y } }) },
                    Modifier.width(150.dp).background(if (r == 0) T.btn.copy(alpha = 0.4f) else T.fn.copy(alpha = 0.6f), RoundedCornerShape(6.dp)).padding(8.dp),
                    textStyle = sz(15f, if (r == 0) FontWeight.SemiBold else FontWeight.Normal).copy(color = T.glyph), cursorBrush = androidx.compose.ui.graphics.SolidColor(T.btnInk))
            }
        }
        Flow(Modifier.fillMaxWidth(), spacing = 8.dp, lineSpacing = 6.dp) {
            SoftButton({ set(rs + listOf(List(rs.firstOrNull()?.size ?: 2) { "" })) }) { Text(tr("加一列")) }
            SoftButton({ set(rs.map { it + "" }) }) { Text(tr("加一欄")) }
            SoftButton({ set(rs.dropLast(1)) }, enabled = rs.size > 2) { Text(tr("刪除末列")) }
            SoftButton({ set(rs.map { it.dropLast(1) }) }, enabled = (rs.firstOrNull()?.size ?: 0) > 1) { Text(tr("刪除末欄")) }
        }
    }
}

// MARK: - 內容圖

@Composable
fun NoteTreeView(n: Note, onOpen: (String) -> Unit) {
    val tree = n.tree; val nums = noteNumbers(tree); val scores = n.scores
    var shut by remember(n.id) { mutableStateOf<Set<String>>(emptySet()) }
    val shape = RoundedCornerShape(18.dp)
    Column(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.55f), shape).border(1.dp, T.fnEdge.copy(alpha = 0.6f), shape).padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Rounded.AccountTree, null, tint = T.muted, modifier = Modifier.size(20.dp))
            Txt(tr("內容圖"), ff(FF.Headline), T.glyph, Modifier.weight(1f))
            val groups = tree.flatMap { it.all }.filter { it.children.isNotEmpty() }.map { it.id }.toSet()
            if (groups.isNotEmpty()) SoftButton({ shut = if (shut.isEmpty()) groups else emptySet() }) { Text(if (shut.isEmpty()) tr("收起") else tr("展開")) }
        }
        // the whole: the note's title
        Txt(n.title, ff(FF.Subheadline, FontWeight.Bold), T.btnInk, Modifier.background(T.btn, RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 7.dp))
        Column(Modifier.padding(start = 14.dp)) {
            tree.forEachIndexed { i, t -> TreeNode(t, 0, i == tree.size - 1, nums, scores, shut, { shut = if (it in shut) shut - it else shut + it }, onOpen) }
        }
        // the links across branches: a part, how it relates, the other part
        val by = tree.flatMap { it.all }.associateBy { it.id }
        val ls = n.links.filter { it.from in by && it.to in by }
        if (ls.isNotEmpty()) {
            Txt(tr("關聯"), ff(FF.Caption, FontWeight.Bold), T.muted)
            for (l in ls) Flow(Modifier.fillMaxWidth(), spacing = 6.dp, lineSpacing = 4.dp) {
                TreePart(by[l.from]!!, nums[l.from] ?: "", onOpen)
                Row(Modifier.padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.AutoMirrored.Rounded.ArrowForward, null, tint = T.muted, modifier = Modifier.size(14.dp))
                    if (l.label.isNotEmpty()) Txt(l.label, ff(FF.Caption), T.muted)
                }
                TreePart(by[l.to]!!, nums[l.to] ?: "", onOpen)
            }
        }
        if (n.tested > 0) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for ((c, t) in listOf(T.greenInk to tr("記得"), Color(0xFFF2C94C) to tr("一半"), T.wrongInk to tr("要再看"))) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Box(Modifier.size(7.dp).background(c, CircleShape)); Txt(t, ff(FF.Caption2), T.muted)
            }
        }
    }
}
@Composable
private fun TreePart(t: NoteTopic, num: String, onOpen: (String) -> Unit) {
    val tint = noteTint(num)
    Row(Modifier.clip(CircleShape).background(tint.copy(alpha = 0.15f)).border(1.dp, tint.copy(alpha = 0.45f), CircleShape).clickable { onOpen(t.id) }.padding(horizontal = 8.dp, vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        Txt(num, ff(FF.Caption, FontWeight.Bold), tint); Txt(t.title, ff(FF.Caption, FontWeight.SemiBold), T.glyph, maxLines = 1)
    }
}
/** one part: a line from its parent, its box (number, title, how well it was known), the parts under it */
@Composable
private fun TreeNode(t: NoteTopic, depth: Int, last: Boolean, nums: Map<String, String>, scores: Map<String, Double>, shut: Set<String>, fold: (String) -> Unit, onOpen: (String) -> Unit) {
    val num = nums[t.id] ?: ""; val tint = noteTint(num); val line = tint.copy(alpha = if (depth == 0) 0.6f else 0.4f)
    Column(Modifier.drawBehind {
        val x = 1.dp.toPx(); val j = 21.dp.toPx(); val w = 1.6.dp.toPx()
        drawLine(line, Offset(x, 0f), Offset(x, if (last) j else size.height), w); drawLine(line, Offset(x, j), Offset(14.dp.toPx(), j), w)
    }.padding(start = 14.dp)) {
        Row(Modifier.padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            val s = RoundedCornerShape(10.dp)
            Row(Modifier.weight(1f, fill = false).clip(s).background(tint.copy(alpha = if (depth == 0) 0.24f else 0.12f)).border(1.dp, tint.copy(alpha = if (depth == 0) 0.6f else 0.35f), s)
                .clickable { onOpen(t.id) }.padding(horizontal = 10.dp, vertical = 7.dp), horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(num, sz(if (depth == 0) 15f else 13f, FontWeight.Bold), tint)
                Txt(t.title, sz(if (depth == 0) 16f else 14.5f, if (depth == 0) FontWeight.SemiBold else FontWeight.Medium), T.glyph, Modifier.weight(1f, fill = false))
                scores[t.id]?.let { Box(Modifier.size(8.dp).background(noteScoreTint(it), CircleShape)) }
            }
            if (t.children.isNotEmpty()) Row(Modifier.clip(CircleShape).clickable { fold(t.id) }.padding(5.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(if (t.id in shut) Icons.AutoMirrored.Rounded.ArrowForward else Icons.Rounded.KeyboardArrowDown, null, tint = T.muted, modifier = Modifier.size(16.dp))
                if (t.id in shut) Txt("${t.children.size}", ff(FF.Caption2, FontWeight.Bold), T.muted)
            }
        }
        if (t.id !in shut) t.children.forEachIndexed { i, c -> TreeNode(c, depth + 1, i == t.children.size - 1, nums, scores, shut, fold, onOpen) }
    }
}

// MARK: - a line that can be marked, saved or picked

/** what a tap on a line does: open its words (READ), 螢光筆, 重點, pick it for the AI */
enum class NoteMode { READ, MARK, SAVE, PICK }
class NoteLineLook(val mark: Int?, val saved: Boolean, val picked: Boolean, val flash: Boolean, val tap: () -> Unit)

@Composable
fun NoteLineBox(mode: NoteMode, look: NoteLineLook, content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(6.dp)
    val dashed = PathEffect.dashPathEffect(floatArrayOf(8f, 6f))
    val on = when (mode) { NoteMode.READ -> false; NoteMode.MARK -> look.mark != null; NoteMode.SAVE -> look.saved; NoteMode.PICK -> look.picked }
    val edge = if (look.flash) NoteMarkStyle.base(look.mark ?: 0) else if (mode == NoteMode.READ || (mode == NoteMode.MARK && on)) Color.Transparent else if (on) T.blueInk else T.fnEdge
    Box(Modifier.fillMaxWidth()) {
        Box(Modifier.background(if (mode == NoteMode.PICK && look.picked) T.blueInk.copy(alpha = 0.18f) else look.mark?.let { NoteMarkStyle.fill(it) } ?: Color.Transparent, shape)
            .drawBehind { if (edge != Color.Transparent) drawRoundRect(edge, cornerRadius = androidx.compose.ui.geometry.CornerRadius(6.dp.toPx()), style = Stroke((if (on || look.flash) 1.8.dp else 1.dp).toPx(), pathEffect = if (on || look.flash) null else dashed)) }
            .padding(horizontal = 6.dp, vertical = 2.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (look.saved) Icon(Icons.Rounded.Bookmark, null, tint = T.blueInk, modifier = Modifier.padding(top = 5.dp).size(13.dp))
                Box(Modifier.weight(1f, fill = false)) { content() }
            }
        }
        // (while marking, the whole line takes the tap: its words don't open the dictionary meanwhile)
        if (mode != NoteMode.READ) Box(Modifier.matchParentSize().clickable { look.tap() }.hand())
    }
}
