package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Brush
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
    /** what it is unless chosen (fill, edge, letters) */
    val defaults: () -> Triple<Long, Long, Long>,
) {
    enum class Kind { BUTTON, BOX, KEY, BACKGROUND, TEXT }

    companion object {
        private val fei = listOf("f", "e", "i")
        private fun l(c: Color): Long = c.argbInt().toLong() and 0xFFFFFF
        private fun now(f: Color, e: Color, i: Color) = Triple(l(f), l(e), l(i))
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
            Triple("卡片和練習", "", listOf(
                ColorFamily("known", "認識", "認識的按鈕、往右滑的印章和光、認識的標籤", Kind.BUTTON, fei) { now(T.green, T.greenEdge, T.greenInk) },
                ColorFamily("familiar", "熟悉", "熟悉的按鈕、往下滑的印章和光、熟悉的標籤", Kind.BUTTON, fei) { now(T.olive, T.oliveEdge, T.oliveInk) },
                ColorFamily("unknown", "不熟", "不熟的按鈕、往左滑的印章和光、不熟的標籤", Kind.BUTTON, fei) { now(T.rust, T.rustEdge, T.rustInk) },
                ColorFamily("correct", "答對", "選對的答案、「答對了」", Kind.BUTTON, fei) { now(T.green, T.greenEdge, T.greenInk) },
                ColorFamily("wrong", "答錯", "選錯的答案、「答錯了」", Kind.BUTTON, fei) { now(T.rust, T.rustEdge, T.rustInk) },
                ColorFamily("done", "學會了", "練完一輪、學會的詞", Kind.TEXT, listOf("i")) { now(T.greenInk, T.greenInk, T.greenInk) },
            )),
            Triple("詞典", "", listOf(
                ColorFamily("save", "收藏", "收藏了的按鈕", Kind.BUTTON, fei) { now(T.olive, T.oliveEdge, T.oliveInk) },
                ColorFamily("trans", "譯", "例句的翻譯按鈕和翻譯", Kind.BUTTON, fei) { now(T.olive, T.oliveEdge, T.oliveInk) },
                ColorFamily("reading", "讀音", "詞和句子下面的拼音、羅馬字", Kind.TEXT, listOf("i")) { now(T.greenInk, T.greenInk, T.greenInk) },
                ColorFamily("link", "可以點的詞", "例句裡點了會打開的詞", Kind.TEXT, listOf("i")) { now(T.blueInk, T.blueInk, T.blueInk) },
                ColorFamily("own", "自訂的詞", "你自己加的詞", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.own, p.ownEdge, p.ownInk) },
                ColorFamily("pink", "在地詞", "腔口的在地詞", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.pink, p.pinkEdge, p.pinkInk) },
            )),
            Triple("一般的按鈕和方塊", "沒有語言顏色的按鈕、清單的方塊、卡片，和鍵盤的按鍵。", listOf(
                ColorFamily("fn", "一般", "一般的按鈕、方塊、卡片", Kind.BOX, listOf("f", "e")) { val p = ThemePalette.now; Triple(p.fn, p.fnEdge, p.glyph) },
                ColorFamily("key", "按鍵", "鍵盤和輸入的按鍵", Kind.KEY, listOf("f", "e")) { val p = ThemePalette.now; Triple(p.key, p.keyEdge, p.glyph) },
            )),
            Triple("其他地方", "上面沒有分開的地方，照顏色一起選。上面的東西沒選的話，也跟著這裡的顏色。", listOf(
                ColorFamily("green", "其他綠色的地方", "成功、完成的提示", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.green, p.greenEdge, p.greenInk) },
                ColorFamily("rust", "其他紅色的地方", "警告、刪掉", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.rust, p.rustEdge, p.rustInk) },
                ColorFamily("olive", "其他黃色的地方", "標記、提示", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.olive, p.oliveEdge, p.oliveInk) },
                ColorFamily("blue", "其他藍色的地方", "連結、選到的東西", Kind.BUTTON, fei) { val p = ThemePalette.now; Triple(p.blue, p.blueEdge, p.blueInk) },
            )),
            Triple("文字和背景", "", listOf(
                ColorFamily("bg", "背景", "整個 App 的底色", Kind.BACKGROUND, listOf("f")) { val p = ThemePalette.now; Triple(p.bg, p.bg, p.glyph) },
                ColorFamily("glyph", "文字", "一般的字", Kind.TEXT, listOf("f")) { val p = ThemePalette.now; Triple(p.glyph, p.glyph, p.glyph) },
                ColorFamily("muted", "淡的字", "說明、次要的字", Kind.TEXT, listOf("f")) { val p = ThemePalette.now; Triple(p.muted, p.muted, p.muted) },
            )),
        )
        val glyphFamily get() = groups[5].third[1]
        val bgFamily get() = groups[5].third[0]
    }
}

private fun slotName(s: String) = when (s) { "f" -> "底色"; "e" -> "邊框"; else -> "字的顏色" }

/** the page: each thing with how it looks right there; tap one to pick its colour from the same balls as the tone
 *  colours. Each change is put into the app at once (the colours are read while drawing, so the page stays where it is) */
@Composable
fun ButtonColorsBody() {
    val chosen = CustomColors.map
    /** the one being picked */
    var editing by remember { mutableStateOf<ColorFamily?>(null) }

    fun value(f: ColorFamily, s: String): Long = chosen["${f.id}.$s"] ?: f.defaults().let { d -> when (s) { "f" -> d.first; "e" -> d.second; else -> d.third } }
    fun col(f: ColorFamily, s: String) = hex(value(f, s))
    fun mainSlot(f: ColorFamily) = if ("e" in f.slots) "e" else f.slots[0]

    HelpNote(tr("點一個，從聲調顏色一樣的球裡選顏色。選「整組」的話，底色、邊框和字會一起配好；也可以三個分開選。沒選的跟著主題。"))
    for ((title, footer, families) in ColorFamily.groups) {
        Txt(tr(title), ff(FF.Footnote, FontWeight.SemiBold), T.muted, Modifier.padding(start = 4.dp, top = 12.dp, bottom = 2.dp))
        ListCard {
            families.forEachIndexed { i, f ->
                if (i > 0) RowDivider()
                Row(Modifier.fillMaxWidth().hand().clickable { editing = f }.padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Preview(f, ::col, 1f)
                    Column(Modifier.weight(1f)) {
                        Txt(tr(f.name), ff(FF.Body, FontWeight.SemiBold), T.glyph)
                        Txt(tr(f.uses), ff(FF.Caption), T.muted)
                    }
                    if (f.slots.any { "${f.id}.$it" in chosen }) Icon(Icons.Rounded.Brush, null, tint = T.muted, modifier = Modifier.size(16.dp))
                    Box(Modifier.size(24.dp).clip(CircleShape).background(col(f, mainSlot(f))).border(1.5.dp, T.keyEdge, CircleShape))
                }
            }
        }
        if (footer.isNotEmpty()) Txt(tr(footer), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp, vertical = 4.dp))
    }
    Spacer(Modifier.height(10.dp))
    ListCard {
        Txt(tr("還原主題顏色"), ff(FF.Body), if (chosen.isEmpty()) T.muted else Color(0xFFFF6B6B),
            Modifier.fillMaxWidth().clickable(enabled = chosen.isNotEmpty()) { CustomColors.save(emptyMap()) }.padding(14.dp))
    }

    editing?.let { f ->
        /** which of its colours: "" = all three from one */
        var part by remember(f.id) { mutableStateOf("") }
        val slot = if (part.isEmpty()) mainSlot(f) else part
        val now = value(f, slot)
        AlertDialog(
            onDismissRequest = { editing = null }, containerColor = T.fn,
            title = { Txt(tr(f.name), ff(FF.Headline)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Box(Modifier.fillMaxWidth().padding(vertical = 6.dp), contentAlignment = Alignment.Center) { Preview(f, ::col, 1.4f) }
                    if (f.slots.size > 1)
                        Segmented(listOf("" to tr("整組")) + f.slots.map { it to tr(slotName(it)) }, part, { part = it })
                    // the same balls as the tone colours: a column per colour, light at the top and dark at the bottom
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (r in 0 until 5) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            for ((name, shades) in com.unoki99.fangfang.engine.ToneColors.palette) {
                                val c = shades[r].toLong() and 0xFFFFFF
                                val on = c == now
                                Box(Modifier.size(30.dp).border(2.5.dp, if (on) T.glyph else Color.Transparent, CircleShape).padding(3.dp)
                                    .clip(CircleShape).background(hex(c)).hand().clickable {
                                        val m = chosen.toMutableMap()
                                        if (part.isEmpty() && f.slots.size > 1) {
                                            val (fill, edge, ink) = CustomColors.set(c)
                                            m["${f.id}.f"] = fill; m["${f.id}.e"] = edge
                                            if ("i" in f.slots) m["${f.id}.i"] = ink
                                        } else m["${f.id}.${if (part.isEmpty()) f.slots[0] else part}"] = c
                                        CustomColors.save(m)
                                    })
                            }
                        }
                    }
                    Txt(if (part.isEmpty() && f.slots.size > 1) tr("中間那一排是原本的顏色，往上越淺，往下越深。整組：選的顏色當邊框，底色和字照它配。")
                        else tr("中間那一排是原本的顏色，往上越淺，往下越深。"), ff(FF.Footnote), T.muted)
                }
            },
            confirmButton = { TextButton(onClick = { editing = null }) { Text(tr("完成"), color = T.btnInk) } },
            dismissButton = {
                if (f.slots.any { "${f.id}.$it" in chosen })
                    TextButton(onClick = { CustomColors.save(chosen - f.slots.map { "${f.id}.$it" }.toSet()) }) { Text(tr("還原"), color = T.rustInk) }
            },
        )
    }
}

/** how it looks, right there */
@Composable
private fun Preview(f: ColorFamily, col: (ColorFamily, String) -> Color, k: Float) {
    val glyph = col(ColorFamily.glyphFamily, "f")
    when (f.kind) {
        ColorFamily.Kind.BUTTON -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy((6 * k).dp)) {
            Text(tr("按鈕"), color = col(f, "i"), fontWeight = FontWeight.SemiBold, fontSize = (14 * k).sp,
                modifier = Modifier.clip(CircleShape).background(col(f, "f")).border(1.5.dp, col(f, "e"), CircleShape).padding(horizontal = (12 * k).dp, vertical = (5 * k).dp))
            Box(Modifier.size((22 * k).dp).clip(RoundedCornerShape(6.dp)).background(col(f, "f")).border(1.5.dp, col(f, "e"), RoundedCornerShape(6.dp)))
        }
        ColorFamily.Kind.BOX -> Text(tr("方塊"), color = glyph, fontSize = (14 * k).sp,
            modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(col(f, "f")).border(1.5.dp, col(f, "e"), RoundedCornerShape(10.dp)).padding(horizontal = (12 * k).dp, vertical = (7 * k).dp))
        ColorFamily.Kind.KEY -> Box(Modifier.size((40 * k).dp).clip(RoundedCornerShape(8.dp)).background(col(f, "f")).border(1.5.dp, col(f, "e"), RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
            Text("ㄅ", color = glyph, fontSize = (18 * k).sp)
        }
        ColorFamily.Kind.BACKGROUND -> Box(Modifier.size((52 * k).dp, (36 * k).dp).clip(RoundedCornerShape(8.dp)).background(col(f, "f")).border(1.dp, T.fnEdge, RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
            Text("字", color = glyph, fontSize = (14 * k).sp)
        }
        ColorFamily.Kind.TEXT -> Text(when (f.id) { "reading" -> "Hong-hong"; "link" -> "詞卡"; else -> tr(f.name) }, color = col(f, f.slots[0]),
            fontWeight = FontWeight.SemiBold, fontSize = (14 * k).sp, fontFamily = if (f.id == "reading") T.lat else null,
            modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(col(ColorFamily.bgFamily, "f")).padding(horizontal = (10 * k).dp, vertical = (7 * k).dp))
    }
}
