package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*

// 設定 → 語言與讀音 → 華語: a card of a word as the settings there make it look (字形, 拼寫, 讀音, 詞表), with its two languages'
// names over their meanings: tap one to choose another, or swap them. The first is on the left on the cards and in the
// entries, and the only one in lists and practice, as in the row at the bottom. As ZhMeaningSample.swift.

/** 0 中文, 1 瑞典文, 2 英文 */
private val PAIRS = listOf(0 to 2, 0 to 1, 1 to 2)
private const val SAMPLE = "研究\tㄧㄢˊ ㄐㄧㄡˋ"
private val SAMPLE_MEANINGS = listOf(listOf("仔細探求事物的道理。", "商量、考慮。"), listOf("studera, forska", "forskning"), listOf("to study, to research", "research"))

@Composable
fun ZhMeaningSample() {
    val p = PAIRS[ZhMeaning.pair]
    val langs = if (ZhMeaning.second) listOf(p.second, p.first) else listOf(p.first, p.second)
    fun choose(a: Int, b: Int) {
        val i = PAIRS.indexOfFirst { (it.first == a && it.second == b) || (it.first == b && it.second == a) }
        if (i < 0) return
        Prefs.zhMeaningPair.value = i; Prefs.zhEnglish.value = PAIRS[i].second == a
    }
    /** another language in a place; the one in the other place already: they change places */
    fun put(l: Int, place: Int) {
        if (langs[place] == l) return
        if (langs[1 - place] == l) choose(langs[1], langs[0]) else if (place == 0) choose(l, langs[1]) else choose(langs[0], l)
    }
    fun name(l: Int) = tr(listOf("中文", "瑞典文", "英文")[l])
    fun han(s: String) = if (Prefs.simplified.value) UILang.toHans(s) else s
    fun meaning(l: Int) = SAMPLE_MEANINGS[l].map { if (l == 0) han(it) else it }
    val zk = zhKey()
    val card = if (Store.lang == 1) Store.cardFor(SAMPLE) else null
    val word = remember(card, zk) { card?.let { Store.cardHan(it, -1, T.blueInk.argbInt()).annotated() } }
    val reading = remember(card, zk) { card?.let { Store.cardRom(it, 0, -1).annotated() } }
    val tw = Prefs.zhPlace.value == 0
    Column(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.6f), RoundedCornerShape(22.dp)).border(1.5.dp, T.fnEdge, RoundedCornerShape(22.dp)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                if (word != null) Txt(word, sz(46f, FontWeight.Medium), T.blueInk) else Txt(han("研究"), sz(46f, FontWeight.Medium), T.blueInk)
                if (reading != null) Txt(reading, lat(20f), T.readingInk)
                else Txt(if ((if (Store.lang == 1) Prefs.zhRom.value else Prefs.mandRom.value) == 1) (if (tw) "ㄧㄢˊ ㄐㄧㄡˋ" else "ㄧㄢˊ ㄐㄧㄡ") else (if (tw) "yánjiù" else "yánjiū"), lat(20f), T.readingInk)
            }
            Store.zh?.takeIf { it.lang == 1 }?.entry(SAMPLE)?.let { e ->
                val l = Prefs.zhList.value
                if (e.level(l) > 0) Chip(UILang.label(Lang.levelName(l, e.level(l))), T.blue, T.blueEdge, T.blueInk)
            }
        }
        Box(Modifier.fillMaxWidth().height(2.dp).background(T.fnEdge))
        // the two languages: the buttons over their columns
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Picker(name(langs[0]), Modifier.weight(1f), langs[0], ::name) { put(it, 0) }
            GlassCircle(Icons.Rounded.SwapHoriz, tr("對調"), size = 34.dp) { choose(langs[1], langs[0]) }
            Picker(name(langs[1]), Modifier.weight(1f), langs[1], ::name) { put(it, 1) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            for (l in langs) Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                for ((i, t) in meaning(l).withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    when (l) { 0 -> Chip("${i + 1}", T.olive, T.oliveEdge, T.oliveInk); 1 -> Chip("${i + 1}", SV_FILL, SV_EDGE, SV_INK); else -> Chip("${i + 1}", T.blue, T.blueEdge, T.blueInk) }
                    Txt(t, ff(FF.Subheadline), T.glyph.copy(alpha = 0.9f))
                }
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(T.fnEdge))
        // a list's row: only the first language
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Txt(tr("列表與練習"), ff(FF.Caption2), T.muted)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (word != null) Txt(word, ff(FF.Body, FontWeight.SemiBold), T.blueInk) else Txt(han("研究"), ff(FF.Body, FontWeight.SemiBold), T.blueInk)
                Txt(meaning(langs[0]).joinToString(if (langs[0] == 0) "" else "; "), ff(FF.Footnote), T.muted, maxLines = 1)
            }
        }
    }
}

@Composable
private fun Picker(text: String, modifier: Modifier, now: Int, name: (Int) -> String, pick: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        SoftButton(onClick = { open = true }, Modifier.fillMaxWidth()) {
            Txt(text, ff(FF.Subheadline, FontWeight.SemiBold), T.glyph, maxLines = 1)
            Icon(Icons.Rounded.KeyboardArrowDown, null, tint = T.muted, modifier = Modifier.size(18.dp))
        }
        DropdownMenu(open, { open = false }, containerColor = T.fn) {
            for (l in 0..2) DropdownMenuItem(text = { Text(name(l), color = if (l == now) T.greenInk else T.glyph) }, onClick = { pick(l); open = false })
        }
    }
}
