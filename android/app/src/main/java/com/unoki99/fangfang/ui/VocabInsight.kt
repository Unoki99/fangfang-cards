package com.unoki99.fangfang.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// How many words you know (every language), and what they're made of. As VocabInsight.swift on the iPhone / iPad.

/** every language's words, 認識 and 不熟: the character cards (漢字卡) counted as words too, but one only once: not when
 *  the same character is already one of your one-character words. `chars`: the 認識 characters counted that way */
class WordCounts(val known: IntArray, val unknown: IntArray, val chars: IntArray, val familiar: IntArray) {
    companion object {
        fun of(status: Map<String, Int>): WordCounts {
            val n = Lang.names.size
            val known = IntArray(n); val unknown = IntArray(n); val chars = IntArray(n); val familiar = IntArray(n)
            val singles = Array(n) { HashSet<String>() }
            for ((k, s) in status) if (s in 1..3 && Lang.charOf(k) == null) {
                val l = Lang.kind(k).coerceIn(0, n - 1)
                if (WordMark.knows(s)) known[l]++ else unknown[l]++
                if (s == WordMark.FAMILIAR) familiar[l]++
                val h = k.substringBefore('\t')
                if (h.codePointCount(0, h.length) == 1) singles[l].add(h)
            }
            for ((k, s) in status) if (s in 1..3) {
                val ch = Lang.charOf(k) ?: continue
                val l = Lang.kind(k).coerceIn(0, n - 1)
                if (ch in singles[l]) continue
                if (WordMark.knows(s)) { known[l]++; chars[l]++ } else unknown[l]++
                if (s == WordMark.FAMILIAR) familiar[l]++
            }
            return WordCounts(known, unknown, chars, familiar)
        }
    }
}

/** of the language shown's 認識 words, how many are on the word list chosen (HSK / TOCFL …) */
private fun knownOnList(): Int {
    val st = Store.progress.status
    val singles = HashSet<String>()
    for ((k, v) in st) if (WordMark.knows(v) && Lang.charOf(k) == null && Lang.kind(k) == Store.lang) k.substringBefore('\t').let { if (it.codePointCount(0, it.length) == 1) singles.add(it) }
    return Store.cards.count { c -> WordMark.knows(st[c.k]) && Lang.charOf(c.k).let { it == null || it !in singles } }
}

/** the 認識 words, sorted out: single characters, words made of other words you know, and words of their own */
class VocabAnalysis {
    /** parts: the words you know it's made of (empty: not made of them) */
    class Word(val key: String, val head: String, val parts: List<String>, val rank: Int?)
    class Part(val head: String, val key: String, val rank: Int?, val words: List<Word>) { val uses get() = words.size }
    var total = 0
    var single: List<Word> = emptyList(); var composed: List<Word> = emptyList(); var alone: List<Word> = emptyList()
    var parts: List<Part> = emptyList()

    companion object {
        /** rank: a word's place among the language's words, the most common 1 (null: a rare word, or not known) */
        fun make(given: List<String>, lang: Int, rank: (String) -> Int?): VocabAnalysis {
            val latin = lang == 5 || lang == 6
            fun head(k: String) = k.substringBefore('\t').let { if (latin) it.lowercase() else it }
            // (a character card whose character you know already as a one-character word: the same word, left out)
            val wordHeads = given.filter { Lang.charOf(it) == null }.mapTo(HashSet()) { head(it) }
            val keys = given.filter { k -> Lang.charOf(k)?.let { it !in wordHeads } ?: true }
            fun headOf(k: String) = Lang.charOf(k) ?: head(k)
            // the words you know, by how they're written (the more common reading's key kept for each)
            val keyOf = HashMap<String, String>(); val rankOf = HashMap<String, Int>()
            for (k in keys) {
                val h = headOf(k); val r = rank(k)
                if (r != null) rankOf[k] = r
                val ro = keyOf[h]?.let { rankOf[it] }
                if (keyOf[h] != null && ro != null && (r == null || ro <= r)) continue
                keyOf[h] = k
            }
            val a = VocabAnalysis(); a.total = keys.size
            val single = ArrayList<Word>(); val composed = ArrayList<Word>(); val alone = ArrayList<Word>()
            val uses = HashMap<String, ArrayList<Word>>()
            val maxLen = if (latin) 24 else 12
            for (k in keys) {
                val h = headOf(k)
                val cs = h.codePoints().toArray(); val n = cs.size; val r = rankOf[k]
                if (n == 1 && Zhuyin.isHan(cs[0])) { single.add(Word(k, h, emptyList(), r)); continue }
                // the fewest words you know that make it up, end to end (瑞典語: an s may join two of them, as in
                // arbetsdag); the word itself doesn't count, a part of one letter only if it's a 漢字
                val best = IntArray(n + 1) { Int.MAX_VALUE }; val prev = IntArray(n + 1) { -1 }; val joint = BooleanArray(n + 1)
                best[0] = 0
                if (n >= 2) for (i in 0 until n) {
                    if (best[i] == Int.MAX_VALUE) continue
                    for (len in 1..minOf(maxLen, n - i)) {
                        val j = i + len
                        if ((i == 0 && j == n) || (len == 1 && !Zhuyin.isHan(cs[i]))) continue
                        if (String(cs, i, len) !in keyOf) continue
                        if (best[i] + 1 < best[j]) { best[j] = best[i] + 1; prev[j] = i; joint[j] = false }
                    }
                    if (lang == 5 && i > 0 && i + 1 < n && cs[i] == 's'.code && best[i] < best[i + 1]) { best[i + 1] = best[i]; prev[i + 1] = i; joint[i + 1] = true }
                }
                if (best[n] == Int.MAX_VALUE || best[n] < 2) { alone.add(Word(k, h, emptyList(), r)); continue }
                val parts = ArrayList<String>()
                var j = n
                while (j > 0) { val i = prev[j]; if (!joint[j]) parts.add(0, String(cs, i, j - i)); j = i }
                val w = Word(k, h, parts, r)
                composed.add(w)
                for (p in parts.toSet()) uses.getOrPut(p) { ArrayList() }.add(w)
            }
            val byRank = compareBy<Word>({ it.rank ?: Int.MAX_VALUE }, { it.head })
            a.single = single.sortedWith(byRank); a.composed = composed.sortedWith(byRank); a.alone = alone.sortedWith(byRank)
            a.parts = uses.map { (p, ws) -> val k = keyOf[p] ?: p; Part(p, k, rankOf[k], ws.sortedWith(byRank)) }
                .sortedWith(compareBy({ -it.uses }, { it.rank ?: Int.MAX_VALUE }, { it.head }))
            return a
        }
    }
}

/** how common a word is, said in a few words (the place among the language's words) */
private fun commonLabel(r: Int?): String = when {
    r == null -> tr("少用"); r <= 1000 -> tr("很常用・第 {0}", r); r <= 5000 -> tr("常用・第 {0}", r); else -> tr("較少用・第 {0}", r)
}

private val composedTint = Color(0xFF6EAAFF)
private val aloneTint = Color(0xFFA66BFF)
private val singleTint = Color(0xFF3FD6C6)

@Composable
private fun Dot(c: Color, t: String) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
    Box(Modifier.size(8.dp).background(c, CircleShape)); Txt(t, ff(FF.Caption), T.muted)
}

/** 學習進度's first box: all the words you know in the language shown (the whole dictionary's, not only the word
 *  list's), the other languages' too; tap: what they're made of */
@Composable
fun KnownTotalCard(onOpen: () -> Unit) {
    val rev = Store.rev
    val lang = Store.lang; val listNow = Prefs.listNow
    var byLang by remember { mutableStateOf(IntArray(Lang.names.size)) }
    var onList by remember { mutableIntStateOf(0) }
    LaunchedEffect(rev, lang, listNow) { byLang = WordCounts.of(Store.progress.status.toMap()).known; onList = knownOnList() }
    val total = byLang.getOrElse(lang) { 0 }
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(T.fn.copy(alpha = 0.55f)).clickable(onClick = onOpen).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted, modifier = Modifier.size(16.dp))
            Txt(tr("全部認識的詞"), ff(FF.Headline), T.glyph, Modifier.weight(1f).padding(start = 6.dp))
            Txt("$total", ff(FF.Title, FontWeight.Bold), T.glyph)
        }
        // (華語 / 英語: how many of them are on the word list chosen)
        if ((lang == 1 || Store.isEn) && total > 0) {
            val off = maxOf(0, total - onList)
            Row(Modifier.fillMaxWidth().height(8.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                if (onList > 0) Box(Modifier.weight(onList.toFloat()).fillMaxHeight().background(composedTint, CircleShape))
                if (off > 0) Box(Modifier.weight(off.toFloat()).fillMaxHeight().background(aloneTint.copy(alpha = 0.8f), CircleShape))
            }
            Flow(Modifier.fillMaxWidth(), spacing = 12.dp, lineSpacing = 4.dp) {
                Dot(composedTint, tr("{0} 詞表裡 {1}", Lang.listNames[listNow.coerceIn(0, Lang.listNames.size - 1)], onList)); Dot(aloneTint, tr("詞表外 {0}", off))
            }
        }
        // every language you know words of
        val langs = byLang.indices.filter { byLang[it] > 0 }
        if (langs.size > 1) Flow(Modifier.fillMaxWidth(), spacing = 6.dp, lineSpacing = 6.dp) {
            for (l in langs) Row(Modifier.clip(CircleShape).background(if (l == lang) T.btn else T.fn.copy(alpha = 0.8f)).padding(horizontal = 9.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Txt(tr(Lang.names[l]), ff(FF.Caption, FontWeight.SemiBold), if (l == lang) T.btnInk else T.glyph)
                Txt("${byLang[l]}", ff(FF.Caption, FontWeight.Bold), if (l == lang) T.btnInk else T.glyph)
            }
        }
    }
}

/** 詞彙分析 */
@Composable
fun VocabInsightPage(onBack: () -> Unit) {
    val rev = Store.rev
    val lang = Store.lang; val han = lang != 5 && lang != 6
    var a by remember { mutableStateOf<VocabAnalysis?>(null) }
    var tab by remember { mutableIntStateOf(0) }
    var shown by remember { mutableIntStateOf(60) }
    var partsShown by remember { mutableIntStateOf(12) }
    var openPart by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(rev, lang) {
        val keys = Store.progress.status.filter { WordMark.knows(it.value) && Lang.kind(it.key) == lang }.keys.toList()
        val z = Store.zh
        a = withContext(Dispatchers.Default) {
            VocabAnalysis.make(keys, lang) { k -> if (z != null && lang != 0) z.index[k]?.takeIf { it < z.cardCount }?.plus(1) else Store.rankOf(k).takeIf { it != Int.MAX_VALUE }?.plus(1) }
        }
    }
    fun show(h: String) = if (Store.isZh) Simp.show(h) else h
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("詞彙分析"), onBack, settings = false)
        val v = a
        if (v == null) { Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.greenInk) }; return@Column }
        Column(Modifier.align(Alignment.CenterHorizontally).fillMaxSize().widthIn(max = 760.dp).dragScrollY(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            // the three kinds, in one bar
            val kinds = listOfNotNull(Triple(tr("組合詞"), v.composed, composedTint), Triple(tr("獨立的詞"), v.alone, aloneTint), if (han) Triple(tr("單字詞"), v.single, singleTint) else null)
            VocabBox {
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Txt("${v.total}", ff(FF.LargeTitle, FontWeight.Bold), T.glyph)
                    Txt(tr("個{0}詞是認識的", tr(Lang.names[lang])), ff(FF.Subheadline), T.muted, Modifier.padding(bottom = 5.dp))
                }
                if (v.total > 0) Row(Modifier.fillMaxWidth().height(14.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                    for ((i, k) in kinds.withIndex()) if (k.second.isNotEmpty()) Box(Modifier.weight(maxOf(k.second.size.toFloat(), v.total * 0.01f)).fillMaxHeight()
                        .background(k.third.copy(alpha = if (tab == i) 1f else 0.55f), RoundedCornerShape(5.dp)))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for ((i, k) in kinds.withIndex()) Column(Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = if (tab == i) 0.9f else 0.5f))
                        .border(1.5.dp, if (tab == i) k.third else Color.Transparent, RoundedCornerShape(14.dp)).clickable { tab = i; shown = 60 }.padding(10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Dot(k.third, k.first)
                        Txt("${k.second.size}", ff(FF.Title3, FontWeight.Bold), T.glyph)
                        Txt(if (v.total > 0) "${Math.round(k.second.size * 100.0 / v.total)}%" else "0%", ff(FF.Caption), k.third)
                    }
                }
            }
            // the words that make up the most others
            if (v.parts.isNotEmpty()) VocabBox {
                val top = maxOf(1, v.parts.first().uses)
                Txt(tr("常用構詞成分"), ff(FF.Headline), T.glyph)
                for (p in v.parts.take(partsShown)) key(p.head) {
                    val on = openPart == p.head
                    Row(Modifier.fillMaxWidth().clickable { openPart = if (on) null else p.head }.padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Txt(show(p.head), sz(20f, FontWeight.SemiBold), T.glyph, Modifier.widthIn(min = 44.dp))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            val w by animateFloatAsState(p.uses.toFloat() / top, tween(500))
                            Box(Modifier.fillMaxWidth(maxOf(0.02f, w)).height(6.dp).background(composedTint.copy(alpha = 0.85f), CircleShape))
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Txt(tr("用在 {0} 個詞裡", p.uses), ff(FF.Caption), T.muted)
                                Txt(commonLabel(p.rank), ff(FF.Caption, FontWeight.SemiBold), if (p.rank != null && p.rank <= 1000) T.greenInk else T.muted)
                            }
                        }
                        Icon(if (on) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown, null, tint = T.muted)
                    }
                    if (on) Flow(Modifier.fillMaxWidth(), spacing = 6.dp, lineSpacing = 6.dp) {
                        // the part itself first (its own entry), then the words made with it
                        VocabChip(p.key, show(p.head), composedTint, true)
                        for (w in p.words.take(60)) VocabChip(w.key, show(w.head), T.glyph)
                    }
                }
                if (v.parts.size > partsShown) SoftButton({ partsShown += 15 }) { Text(tr("顯示更多（{0}）", minOf(15, v.parts.size - partsShown))) }
            }
            // the words of one kind
            VocabBox {
                val list = kinds[tab.coerceIn(0, kinds.size - 1)].second
                Txt(kinds[tab.coerceIn(0, kinds.size - 1)].first, ff(FF.Headline), T.glyph)
                Txt(tr("依常用度排列"), ff(FF.Caption), T.muted)
                if (list.isEmpty()) Txt(tr("沒有。"), ff(FF.Subheadline), T.muted)
                else if (tab == 0) for (w in list.take(shown)) Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.7f)).clickable { openPracticeWord(w.key) }
                    .padding(horizontal = 10.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                    Flow(Modifier.weight(1f), spacing = 6.dp, lineSpacing = 2.dp) {
                        Txt(show(w.head), sz(18f, FontWeight.SemiBold), T.glyph)
                        for ((i, p) in w.parts.withIndex()) { Txt(if (i == 0) "=" else "+", ff(FF.Subheadline), T.muted); Txt(show(p), sz(16f), composedTint) }
                    }
                    Txt(commonLabel(w.rank), ff(FF.Caption2), T.muted, maxLines = 1)
                } else Flow(Modifier.fillMaxWidth(), spacing = 6.dp, lineSpacing = 6.dp) { for (w in list.take(shown)) VocabChip(w.key, show(w.head), if (tab == 1) aloneTint else singleTint) }
                if (list.size > shown) SoftButton({ shown += 60 }) { Text(tr("顯示更多（{0}／{1}）", minOf(60, list.size - shown), list.size)) }
            }
            Spacer(Modifier.height(30.dp))
        }
    }
}

@Composable
private fun VocabBox(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.55f), RoundedCornerShape(18.dp)).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp), content = content)

@Composable
private fun VocabChip(key: String, text: String, ink: Color, bold: Boolean = false) =
    Txt(text, ff(FF.Subheadline, if (bold) FontWeight.Bold else FontWeight.Medium), ink, Modifier.clip(CircleShape).background(T.fn.copy(alpha = 0.85f))
        .border(1.dp, if (bold) ink.copy(alpha = 0.7f) else Color.Transparent, CircleShape).clickable { openPracticeWord(key) }.padding(horizontal = 9.dp, vertical = 4.dp))
