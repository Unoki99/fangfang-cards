package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import com.unoki99.fangfang.tr

// MARK: - 字的組成: the second page of a 華語 (粵語, 客語) entry, beside 解釋 (the same as the iPhone app's ZhComponents.swift)
//
// As the 台語 dictionary's 各地讀音: swipe to it, or tap its tab. Each character of the word: its 部首 and strokes, the
// parts 部首組合 finds it by (tap one for the other characters with it), and its 倉頡 code as 字根 and letters.

/** a word with 漢字, in a dictionary that has the parts (華語; 粵語 when zh.json is there; 客語) */
fun zhComponentsShown(z: ZhDict, e: ZhEntry): Boolean =
    z.lang in 1..3 && z.radicalInside.isNotEmpty() && e.h.cps().any { Zhuyin.isHan(it.codePointAt(0)) }

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ZhComponentsPage(z: ZhDict, word: String) {
    val chars = remember(word) { word.cps().filter { Zhuyin.isHan(it.codePointAt(0)) }.distinct() }
    /** the part tapped (its characters shown under it), per character */
    var open by remember(word) { mutableStateOf(mapOf<String, String>()) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (ch in chars) {
            val parts = remember(ch) { z.components(ch) }
            val cj = remember(ch) { Store.inputCodes.cangjie(ch) }
            val info = z.charIndex[ch]?.let { z.chars[it] }
            val strokes = info?.strokes ?: z.strokesOf[ch]
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.55f)).padding(12.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                // the character (tap: its own entry)
                Box(Modifier.size(64.dp).clip(RoundedCornerShape(14.dp)).background(T.btn.copy(alpha = 0.35f))
                    .border(1.5.dp, T.btnEdge, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) { CompCharLink(z, ch, 40) }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    // 部首, strokes
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        info?.radical?.let { r ->
                            Txt(tr("部首"), ff(FF.Caption, FontWeight.Bold), T.muted)
                            Txt(Simp.show(r), ff(FF.Subheadline, FontWeight.SemiBold), T.glyph)
                        }
                        if (strokes != null) Txt(tr("{0} 畫", strokes), ff(FF.Caption), T.muted)
                    }
                    // 組成 (部首組合's parts)
                    if (parts.isNotEmpty()) {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            CompLabel(tr("組成"))
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                for (p in parts) {
                                    val on = open[ch] == p
                                    Box(Modifier.defaultMinSize(34.dp, 34.dp).clip(RoundedCornerShape(9.dp)).background(if (on) T.btn else T.key)
                                        .border(1.5.dp, if (on) T.btnEdge else T.keyEdge, RoundedCornerShape(9.dp)).hand()
                                        .clickable { open = if (on) open - ch else open + (ch to p) }.padding(horizontal = 4.dp),
                                        contentAlignment = Alignment.Center) {
                                        Text(p, color = if (on) T.btnInk else T.glyph, fontSize = 18.sp, fontWeight = FontWeight.Medium)
                                    }
                                }
                            }
                        }
                        open[ch]?.let { p ->
                            val cs = remember(p, ch) { z.charsWith(listOf(p)).filter { it != ch && z.usual(it) != null } }
                            Column(Modifier.clip(RoundedCornerShape(10.dp)).background(T.btn.copy(alpha = 0.18f)).padding(8.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Txt(tr("有「{0}」的字（{1}）", p, cs.size), ff(FF.Caption), T.muted)
                                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    for (c in cs.take(60)) Box(Modifier.size(34.dp).clip(RoundedCornerShape(8.dp)).background(T.fn.copy(alpha = 0.8f)),
                                        contentAlignment = Alignment.Center) { CompCharLink(z, c, 18) }
                                }
                            }
                        }
                    }
                    // 倉頡
                    if (!cj.isNullOrEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        CompLabel(tr("倉頡"))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                            for ((r, l) in cj) Column(Modifier.defaultMinSize(32.dp, 38.dp).clip(RoundedCornerShape(8.dp)).background(T.fn.copy(alpha = 0.8f))
                                .border(1.dp, T.fnEdge, RoundedCornerShape(8.dp)).padding(horizontal = 4.dp, vertical = 2.dp),
                                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                                Text(r, color = T.glyph, fontSize = 17.sp, fontWeight = FontWeight.Medium)
                                Text(l, color = T.muted, fontSize = 10.sp, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                    if (parts.isEmpty() && cj.isNullOrEmpty()) Txt(tr("這個字沒有組成的資料。"), ff(FF.Footnote), T.muted)
                }
            }
        }
        Txt(tr("組成：用「部首組合」查字時，這個字裡面找得到的部件；點一個看有它的其他字。倉頡：第一個碼，字根和字母。"), ff(FF.Caption2), T.muted)
    }
}

@Composable
private fun CompLabel(t: String) = Txt(t, ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.width(34.dp).padding(top = 8.dp))

/** a character, opening its entry (when the dictionary has it as a word of its own) */
@Composable
private fun CompCharLink(z: ZhDict, ch: String, size: Int) {
    val nav = LocalNav.current
    val i = z.usual(ch)
    Text(Simp.show(ch), color = T.glyph, fontSize = size.sp,
        modifier = if (i != null) Modifier.hand().clickable { nav.push(Route.ZhEntry(z.entries[i].k)) } else Modifier)
}
