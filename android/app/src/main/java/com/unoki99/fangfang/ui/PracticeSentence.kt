package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*

// What the practices share: the example sentences they show (tap a word to open its entry, in every language) and
// the colours of an answer (as PracticeSentence.swift and StudyView.swift on the iPhone / iPad).

/** a word's entry, from the bottom, whatever language it is */
fun openPracticeWord(k: String) { if (Lang.kind(k) == 0) UI.openWord(k) else UI.open(Sheet.ZhWord(k)) }

/** 答對 our shining green, 答錯 our shining red (unless chosen in 按鈕與標籤顏色) */
object AnswerShine {
    fun colour(ok: Boolean): Color =
        CustomColors.map[if (ok) "correct.e" else "wrong.e"]?.let { hex(it) } ?: if (ok) Color(0xFF6FDC7F) else Color(0xFFFF6B6B)
}

/** a box that shines in a colour */
@Composable
fun ShineBox(colour: Color, modifier: Modifier = Modifier, radius: Dp = 22.dp, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(radius)
    Column(modifier.fillMaxWidth().shadow(12.dp, shape, ambientColor = colour, spotColor = colour).background(T.fn, shape)
        .background(colour.copy(alpha = 0.2f), shape).border(1.5.dp, colour.copy(alpha = 0.9f), shape).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp), content = content)
}

/** a choice of a question: shining green when it's the right one, red when it's the one picked and wrong */
@Composable
fun Modifier.answerOption(done: Boolean, good: Boolean, bad: Boolean, onClick: () -> Unit): Modifier {
    val shape = RoundedCornerShape(18.dp)
    val lit = good || bad
    val c = if (lit) AnswerShine.colour(good) else T.btnInk
    return this.alpha(if (done && !lit) 0.5f else 1f)
        .then(if (lit) Modifier.shadow(10.dp, shape, ambientColor = c, spotColor = c) else Modifier)
        .clip(shape).background(T.fn).background(c.copy(alpha = if (lit) 0.22f else 0.1f))
        .border(1.5.dp, c.copy(alpha = if (lit) 0.9f else 0.4f), shape)
        .clickable(enabled = !done, onClick = onClick)
}

/** an example sentence of a card, the same as in the dictionary's entries: its words (tap one), its reading, what it
 *  means, ▶. own: the word the sentence is shown for, when it's another entry's sentence */
@Composable
fun PracticeExample(card: Card, x: Example, own: String? = null) {
    val z = Store.zh; val d = Store.dict
    if (card.isZh && z != null) {
        val ex = remember(x) { ZhEx(x.h, x.z, x.w ?: "") }
        if (z.isSv) SvExampleBlock(z, ex, onWord = ::openPracticeWord) else ZhExampleBlock(z, ex)
        return
    }
    val e = if (d != null) Store.dictExample(d, card, x) else null
    if (d != null && e != null) { ExampleBlock(d, e, own = own ?: card.k) { openPracticeWord(it) }; return }
    // (台語, a sentence you saved the word from: read the way 轉換 reads it)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        if (x.n.isNotEmpty()) PlayButton(Audio.examplePath(x.n), 28.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            val tk = textKey()
            val ws = remember(x.h, tk, d) { lyricWords(x.h, "practice") }
            TapWords(ws.size, lineSpacing = (-4).dp, isTappable = { ws[it].key != null }, onTap = { i -> ws[i].key?.let { openPracticeWord(it) } }) { i, hot ->
                Txt(ws[i].text, ff(FF.Body), T.glyph, Modifier.swell(hot).padding(horizontal = 2.dp, vertical = 7.dp))
            }
            if (x.z.isNotEmpty()) Txt(x.z, ff(FF.Footnote), T.muted)
        }
    }
}

private class BlankPiece(val text: AnnotatedString, val key: String?)

/** 例句填空: the sentence with its word left out; the other words open their entries */
@Composable
fun PracticeBlank(card: Card, x: Example) {
    val z = Store.zh; val d = Store.dict
    val tk = textKey()
    val spaced = card.isZh && Store.isSv
    val ps = remember(card.k, x, tk, z, d) { blankPieces(card, x, z, d, spaced) }
    TapWords(ps.size, isTappable = { ps[it].key != null }, onTap = { i -> ps[i].key?.let { openPracticeWord(it) } }) { i, hot ->
        Txt(ps[i].text, ff(FF.Title3), T.blueInk, Modifier.swell(hot).padding(horizontal = if (spaced) 3.dp else 0.dp, vertical = 5.dp))
    }
}

private fun blankPieces(card: Card, x: Example, z: ZhDict?, d: Dict?, spaced: Boolean): List<BlankPiece> {
    val shown = x.bh ?: x.h
    val gap = BlankPiece(AnnotatedString("＿＿"), null)
    fun plain(s: String, k: String? = null) = BlankPiece(AnnotatedString(s), k)
    if (spaced && z != null) return SvDrill.tokens(shown).map { t -> plain(t.whole, if (t.whole.contains("＿") || t.core.isEmpty()) null else z.svKey(t.core)) }
    if (card.isZh && z != null) {
        var ps = x.w?.let { ZhDict.pieces(x.h, it) } ?: Store.examplePieces(z, card, x.h)
        if (ps.none { it.text.joinToString("") == card.h }) ps = Store.examplePieces(z, card, x.h)
        if (ps.none { it.text.joinToString("") == card.h }) return listOf(plain(shown))
        return ps.map { p ->
            if (p.text.joinToString("") == card.h) gap
            else BlankPiece(z.sentenceHan(listOf(p), Prefs.zhPlace.value, T.blueInk.argbInt()).annotated(), if (p.tw != null) z.entryFor(p)?.k else null)
        }
    }
    if (d == null) return listOf(plain(shown))
    val e = Store.dictExample(d, card, x)
    if (e != null && e.size > 1) {
        val ws = d.exampleWords(e[0], e[1])
        if (ws.any { it.first == card.h }) return ws.map { if (it.first == card.h) gap else plain(it.first, it.second) }
    }
    // (the word isn't a piece of its own: what's before and after it, each read by itself)
    val out = ArrayList<BlankPiece>()
    for ((n, part) in shown.split("＿＿").withIndex()) {
        if (n > 0) out.add(gap)
        if (part.isNotEmpty()) for (w in lyricWords(part, "practice")) out.add(BlankPiece(w.text, w.key))
    }
    return out
}

/** the sentences a word has: the question's own first, then the one you saved the word from, then the dictionary's
 *  (one of each meaning first), else other words' sentences that use it. At most four */
fun practiceExamples(c: Card, first: Example?): List<Pair<Card, Example>> {
    val xs = ArrayList<Example>()
    first?.let { xs.add(it) }
    Store.foundSentences(c.k).lastOrNull { c.h.isNotEmpty() && it.contains(c.h) }?.let { s -> xs.add(Example(h = s, r = listOf(s, s, s), z = Store.foundTranslation(s), n = "")) }
    xs += c.d.mapNotNull { it.x.firstOrNull() }
    xs += c.d.flatMap { it.x.drop(1) }
    val own = xs.filter { it.h.isNotEmpty() }.distinctBy { sentenceKey(it.h) }.take(4).map { c to it }
    if (own.isNotEmpty() || c.h.length < 2 || Store.isSv || Store.isEn) return own
    val hits = ArrayList<Pair<Card, Example>>()
    for (card in Store.cards) {
        for (d in card.d) for (x in d.x) if (x.h.contains(c.h)) hits.add(card to x)
        if (hits.size >= 24) break
    }
    // (the word itself, not the end of one word and the beginning of the next)
    val z = Store.zh; val d = Store.dict
    return hits.distinctBy { sentenceKey(it.second.h) }.filter { (card, x) ->
        if (c.isZh && z != null) z.convertPieces(x.h).any { it.text.joinToString("") == c.h }
        else { val e = if (d != null) Store.dictExample(d, card, x) else null; e != null && e.size > 1 && d!!.exampleWords(e[0], e[1]).any { it.second == c.k } }
    }.sortedBy { it.second.h.length }.take(3)
}

/** (the same sentence under two meanings can end in 。 under one and ！ under the other: only its words count) */
private fun sentenceKey(h: String): String = h.lowercase().filter { it.isLetterOrDigit() || it.isSurrogate() }.ifEmpty { h }

/** the sentences under an answer, one under the other */
@Composable
fun PracticeSentences(xs: List<Pair<Card, Example>>, of: Card) {
    if (xs.isEmpty()) return
    Panel {
        for ((i, s) in xs.withIndex()) {
            if (i > 0) { Spacer(Modifier.height(8.dp)); RowDivider(); Spacer(Modifier.height(8.dp)) }
            PracticeExample(s.first, s.second, own = of.k)
        }
    }
}
