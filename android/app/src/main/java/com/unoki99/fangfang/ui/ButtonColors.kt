package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unoki99.fangfang.tr

// MARK: - 按鈕與標示的顏色 (設定 → 顏色與外觀; the same as the iPhone app's ButtonColors.swift)
//
// Every button colour and every colour-coded box of the app can be chosen: one colour picks the whole set (its fill,
// edge and letters worked out from it), or each of the three on its own. What isn't chosen stays the theme's own.

class ColorFamily(
    val id: String, val name: String, val uses: String, val kind: Kind,
    /** which of fill (f), edge (e), letters (i) it has */
    val slots: List<String>,
    /** the theme's own (fill, edge, letters) */
    val defaults: () -> Triple<Long, Long, Long>,
) {
    enum class Kind { BUTTON, BOX, KEY, BACKGROUND, TEXT }

    companion object {
        private val fei = listOf("f", "e", "i")
        val groups: List<Triple<String, String, List<ColorFamily>>> = listOf(
            Triple("按鈕（跟著語言）", "每個語言的按鈕：開著那個語言的時候，App 裡的按鈕、選到的東西、進度都是這個顏色。", listOf(
                ColorFamily("tw", "台語", "台語的按鈕", Kind.BUTTON, fei) { Triple(0x1D4630L, 0x3FAE66L, 0xB6F0C8L) },
                ColorFamily("zh", "華語", "華語的按鈕", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.blue, p.blueEdge, p.blueInk) },
                ColorFamily("yue", "粵語", "粵語的按鈕", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.olive, p.oliveEdge, p.oliveInk) },
                ColorFamily("hak", "客語", "客語的按鈕", Kind.BUTTON, fei) { Triple(0x5A1E2AL, 0xD8434FL, 0xFFB3B8L) },
                ColorFamily("ja", "日語", "日語的按鈕", Kind.BUTTON, fei) { Triple(0x5A2346L, 0xFF8CC6L, 0xFFC9E4L) },
                ColorFamily("sv", "瑞典語", "瑞典語的按鈕", Kind.BUTTON, fei) { Triple(0x124A46L, 0x2EC4B6L, 0x9FF3E8L) },
                ColorFamily("en", "英語", "英語的按鈕", Kind.BUTTON, fei) { Triple(0x5A3214L, 0xF08A3CL, 0xFFD2A8L) },
            )),
            Triple("一般的按鈕和方塊", "沒有語言顏色的按鈕、清單的方塊、卡片，和鍵盤的按鍵。", listOf(
                ColorFamily("fn", "一般", "一般的按鈕、方塊、卡片", Kind.BOX, listOf("f", "e")) { val p = ThemePalette.now; Triple(p.fn, p.fnEdge, p.glyph) },
                ColorFamily("key", "按鍵", "鍵盤和輸入的按鍵", Kind.KEY, listOf("f", "e")) { val p = ThemePalette.now; Triple(p.key, p.keyEdge, p.glyph) },
            )),
            Triple("顏色標示", "用顏色表示意思的按鈕和方塊。", listOf(
                ColorFamily("green", "綠", "熟悉、答對、成功", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.green, p.greenEdge, p.greenInk) },
                ColorFamily("rust", "紅", "不熟、答錯、刪掉", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.rust, p.rustEdge, p.rustInk) },
                ColorFamily("olive", "黃", "收藏、不熟的詞、譯", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.olive, p.oliveEdge, p.oliveInk) },
                ColorFamily("blue", "藍", "可以點的詞、連結", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.blue, p.blueEdge, p.blueInk) },
                ColorFamily("pink", "粉紅", "在地詞、腔口", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.pink, p.pinkEdge, p.pinkInk) },
                ColorFamily("own", "紫", "自訂的詞", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.own, p.ownEdge, p.ownInk) },
            )),
            Triple("文字和背景", "", listOf(
                ColorFamily("bg", "背景", "整個 App 的底色", Kind.BACKGROUND, listOf("f")) { val p = ThemePalette.now; Triple(p.bg, p.bg, p.glyph) },
                ColorFamily("glyph", "文字", "一般的字", Kind.TEXT, listOf("f")) { val p = ThemePalette.now; Triple(p.glyph, p.glyph, p.glyph) },
                ColorFamily("muted", "淡的字", "說明、次要的字", Kind.TEXT, listOf("f")) { val p = ThemePalette.now; Triple(p.muted, p.muted, p.muted) },
            )),
        )
    }
}

/** the page: each set with how it looks right there, its colour, and its three colours one by one. Each change is put
 *  into the app at once (the colours are read while drawing, so the page stays where it is) */
@Composable
fun ButtonColorsBody() {
    val chosen = CustomColors.map
    var open by remember { mutableStateOf(setOf<String>()) }
    /** the colour being picked: family, slot ("" = the one that picks the set) */
    var picking by remember { mutableStateOf<Pair<ColorFamily, String>?>(null) }

    fun value(f: ColorFamily, s: String): Long = chosen["${f.id}.$s"] ?: f.defaults().let { d -> when (s) { "f" -> d.first; "e" -> d.second; else -> d.third } }
    fun col(f: ColorFamily, s: String) = hex(value(f, s))
    fun put(f: ColorFamily, s: String, v: Long) {
        val m = chosen.toMutableMap()
        if (s.isEmpty()) {
            if (f.slots.size == 1) m["${f.id}.f"] = v
            else {
                val (fill, edge, ink) = CustomColors.set(v)
                m["${f.id}.f"] = fill; m["${f.id}.e"] = edge
                if ("i" in f.slots) m["${f.id}.i"] = ink
            }
        } else m["${f.id}.$s"] = v
        CustomColors.save(m)
    }
    val glyphF = ColorFamily.groups[3].third[1]
    val bgF = ColorFamily.groups[3].third[0]

    Txt(tr("選一個顏色，按鈕的底色、邊框和字會一起配好；「細調」可以三個分開選。沒選的跟著主題。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp, vertical = 4.dp))
    for ((title, footer, families) in ColorFamily.groups) {
        Txt(tr(title), ff(FF.Footnote, FontWeight.SemiBold), T.muted, Modifier.padding(start = 4.dp, top = 12.dp, bottom = 2.dp))
        ListCard {
            families.forEachIndexed { i, f ->
                if (i > 0) RowDivider()
                Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        // how it looks, right there
                        when (f.kind) {
                            ColorFamily.Kind.BUTTON -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(tr("按鈕"), color = col(f, "i"), style = ff(FF.Subheadline, FontWeight.SemiBold),
                                    modifier = Modifier.clip(CircleShape).background(col(f, "f")).border(1.5.dp, col(f, "e"), CircleShape).padding(horizontal = 12.dp, vertical = 5.dp))
                                Box(Modifier.size(22.dp).clip(RoundedCornerShape(6.dp)).background(col(f, "f")).border(1.5.dp, col(f, "e"), RoundedCornerShape(6.dp)))
                            }
                            ColorFamily.Kind.BOX -> Text(tr("方塊"), color = col(glyphF, "f"), style = ff(FF.Subheadline),
                                modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(col(f, "f")).border(1.5.dp, col(f, "e"), RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 7.dp))
                            ColorFamily.Kind.KEY -> Box(Modifier.size(40.dp).clip(RoundedCornerShape(8.dp)).background(col(f, "f")).border(1.5.dp, col(f, "e"), RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
                                Text("ㄅ", color = col(glyphF, "f"), fontSize = 18.sp)
                            }
                            ColorFamily.Kind.BACKGROUND -> Box(Modifier.size(52.dp, 36.dp).clip(RoundedCornerShape(8.dp)).background(col(f, "f")).border(1.dp, T.fnEdge, RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
                                Text("字", color = col(glyphF, "f"), style = ff(FF.Subheadline))
                            }
                            ColorFamily.Kind.TEXT -> Text(tr("方方詞卡"), color = col(f, "f"), style = ff(FF.Subheadline, FontWeight.SemiBold),
                                modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(col(bgF, "f")).padding(horizontal = 10.dp, vertical = 7.dp))
                        }
                        Column(Modifier.weight(1f)) {
                            Txt(tr(f.name), ff(FF.Body, FontWeight.SemiBold), T.glyph)
                            Txt(tr(f.uses), ff(FF.Caption), T.muted)
                        }
                        if (f.slots.any { "${f.id}.$it" in chosen }) {
                            IconButton(onClick = { CustomColors.save(chosen - f.slots.map { "${f.id}.$it" }.toSet()) }) {
                                Icon(Icons.AutoMirrored.Filled.Undo, tr("還原"), tint = T.muted)
                            }
                        }
                        Swatch(col(f, if ("e" in f.slots) "e" else "f"), 30) { picking = f to "" }
                    }
                    if (f.slots.size > 1) {
                        val isOpen = f.id in open
                        Row(Modifier.clip(RoundedCornerShape(6.dp)).hand().clickable { open = if (isOpen) open - f.id else open + f.id }.padding(vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Txt(tr("細調"), ff(FF.Caption, FontWeight.SemiBold), T.muted)
                            Icon(if (isOpen) Icons.Filled.KeyboardArrowUp else Icons.Filled.KeyboardArrowDown, null, tint = T.muted, modifier = Modifier.size(16.dp))
                        }
                        if (isOpen) for (s in f.slots) {
                            Row(Modifier.fillMaxWidth().padding(start = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Txt(tr(when (s) { "f" -> "底色"; "e" -> "邊框"; else -> "字的顏色" }), ff(FF.Subheadline), T.glyph, Modifier.weight(1f))
                                Swatch(col(f, s), 24) { picking = f to s }
                            }
                        }
                    }
                }
            }
        }
        if (footer.isNotEmpty()) Txt(tr(footer), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp, vertical = 4.dp))
    }
    Spacer(Modifier.height(10.dp))
    ListCard {
        Txt(tr("全部還原成主題的顏色"), ff(FF.Body), if (chosen.isEmpty()) T.muted else Color(0xFFFF6B6B),
            Modifier.fillMaxWidth().clickable(enabled = chosen.isNotEmpty()) { CustomColors.save(emptyMap()) }.padding(14.dp))
    }

    picking?.let { (f, s) ->
        val start = value(f, if (s.isEmpty()) (if ("e" in f.slots) "e" else "f") else s)
        ColorPickDialog(tr(f.name) + (if (s.isEmpty()) "" else "・" + tr(when (s) { "f" -> "底色"; "e" -> "邊框"; else -> "字的顏色" })), start,
            onPick = { put(f, s, it) }, onClose = { picking = null })
    }
}

/** a round colour to tap */
@Composable
private fun Swatch(c: Color, size: Int, onClick: () -> Unit) {
    Box(Modifier.size(size.dp).clip(CircleShape).background(c).border(2.dp, T.keyEdge, CircleShape).hand().clickable(onClick = onClick))
}

/** picking a colour: ready-made ones, or hue, colour and lightness slid to it; the change shows at once */
@Composable
private fun ColorPickDialog(title: String, start: Long, onPick: (Long) -> Unit, onClose: () -> Unit) {
    val hsv0 = remember(start) { toHsv(start) }
    var h by remember(start) { mutableStateOf(hsv0[0]) }
    var sat by remember(start) { mutableStateOf(hsv0[1]) }
    var v by remember(start) { mutableStateOf(hsv0[2]) }
    fun now(): Long = Color.hsv(h.coerceIn(0f, 359.9f), sat.coerceIn(0f, 1f), v.coerceIn(0f, 1f)).let { c ->
        (Math.round(c.red * 255).toLong() shl 16) or (Math.round(c.green * 255).toLong() shl 8) or Math.round(c.blue * 255).toLong()
    }
    val presets = listOf(
        0xE5484D, 0xF08A3C, 0xF5C542, 0x9BD13F, 0x3FAE66, 0x2EC4B6, 0x3FA7E0, 0x4F7DFF, 0x7B61FF, 0xB45CE6, 0xFF8CC6, 0xA3A3A8,
        0x5A1E2A, 0x5A3214, 0x5A4A14, 0x2F4A14, 0x1D4630, 0x124A46, 0x163E5A, 0x1F3D6B, 0x33296B, 0x4C2A5E, 0x5A2346, 0x2B2B2D,
        0xFFB3B8, 0xFFD2A8, 0xFFE58A, 0xD8F2A8, 0xB6F0C8, 0x9FF3E8, 0xB8E3FF, 0xC8D6FF, 0xD9CCFF, 0xEBC8FF, 0xFFC9E4, 0xF2F2F2,
    )
    AlertDialog(
        onDismissRequest = onClose, containerColor = T.fn,
        title = { Txt(title, ff(FF.Headline)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                // the colour now
                Box(Modifier.fillMaxWidth().height(36.dp).clip(RoundedCornerShape(10.dp)).background(hex(now())).border(1.dp, T.fnEdge, RoundedCornerShape(10.dp)))
                for (row in presets.chunked(12)) Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    for (c in row) Box(Modifier.weight(1f).aspectRatio(1f).clip(CircleShape).background(hex(c.toLong())).hand().clickable {
                        val a = toHsv(c.toLong())
                        h = a[0]; sat = a[1]; v = a[2]; onPick(c.toLong())
                    })
                }
                Txt(tr("色相"), ff(FF.Caption), T.muted)
                Box(Modifier.fillMaxWidth().height(10.dp).clip(RoundedCornerShape(5.dp))
                    .background(Brush.horizontalGradient((0..6).map { Color.hsv(it * 60f % 360f, 1f, 1f) })))
                Slider(h, { h = it; onPick(now()) }, valueRange = 0f..359f, colors = SliderDefaults.colors(thumbColor = hex(now()), activeTrackColor = T.fnEdge, inactiveTrackColor = T.fnEdge))
                Txt(tr("鮮豔"), ff(FF.Caption), T.muted)
                Slider(sat, { sat = it; onPick(now()) }, colors = SliderDefaults.colors(thumbColor = hex(now()), activeTrackColor = hex(now()), inactiveTrackColor = T.fnEdge))
                Txt(tr("亮度"), ff(FF.Caption), T.muted)
                Slider(v, { v = it; onPick(now()) }, colors = SliderDefaults.colors(thumbColor = hex(now()), activeTrackColor = hex(now()), inactiveTrackColor = T.fnEdge))
            }
        },
        confirmButton = { TextButton(onClick = onClose) { Text(tr("好"), color = T.btnInk) } },
    )
}

/** a colour (0xRRGGBB) as hue (0–360), colour (0–1), lightness (0–1) */
private fun toHsv(c: Long): FloatArray {
    val r = ((c shr 16) and 0xff) / 255f; val g = ((c shr 8) and 0xff) / 255f; val b = (c and 0xff) / 255f
    val mx = maxOf(r, g, b); val mn = minOf(r, g, b); val d = mx - mn
    val h = when {
        d == 0f -> 0f
        mx == r -> 60f * (((g - b) / d) % 6f)
        mx == g -> 60f * ((b - r) / d + 2f)
        else -> 60f * ((r - g) / d + 4f)
    }.let { if (it < 0f) it + 360f else it }
    return floatArrayOf(h, if (mx == 0f) 0f else d / mx, mx)
}
