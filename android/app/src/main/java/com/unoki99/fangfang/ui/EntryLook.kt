package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import com.unoki99.fangfang.tr
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// MARK: - the top of an entry
//
// The word, its reading, the play button, its tags (two rows high, right of the play button) and how common it is, on
// one line when there's room; else the reading under the word, then the tags beside the play button on a line of theirs.

@Composable
fun EntryHeader(key: String, head: @Composable () -> Unit, reading: @Composable () -> Unit, play: @Composable () -> Unit, tags: @Composable () -> Unit) {
    val rank = remember(key, Store.zh) { Store.freqRank(key) }
    Layout(content = {
        Box(Modifier.layoutId("head")) { head() }
        Box(Modifier.layoutId("reading")) { reading() }
        Box(Modifier.layoutId("play")) { play() }
        Box(Modifier.layoutId("badge")) { if (rank != Int.MAX_VALUE) FrequencyBadge(rank) }
        tags()
    }, modifier = Modifier.fillMaxWidth()) { ms, c ->
        val gap = 12.dp.roundToPx(); val line = 4.dp.roundToPx()
        val room = c.maxWidth
        val loose = Constraints(maxWidth = room)
        fun of(id: String) = ms.first { it.layoutId == id }
        val badge = of("badge").measure(loose)
        val beside = if (badge.width > 0) badge.width + gap else 0
        val play1 = of("play").measure(loose)
        val head1 = of("head").measure(Constraints(maxWidth = maxOf(0, room - beside)))
        val read = of("reading").measure(loose)
        val chips = ms.filter { val i = it.layoutId; i != "head" && i != "reading" && i != "play" && i != "badge" }.map { it.measure(loose) }

        class At(val p: Placeable, val x: Int, val y: Int)
        class Block(val items: List<At>, val w: Int, val h: Int)
        /** the tags in columns, rows high; past the room: another band of them */
        fun grid(rows: Int, wide: Int): Block {
            val out = ArrayList<At>(); var x = 0; var top = 0; var band = 0; var right = 0
            for (col in chips.chunked(rows)) {
                val w = col.maxOf { it.width }
                if (x > 0 && x + w > wide) { top += band + line; x = 0; band = 0 }
                var y = top
                for (p in col) { out.add(At(p, x, y)); y += p.height + line }
                band = maxOf(band, y - line - top); right = maxOf(right, x + w); x += w + line
            }
            return Block(out, right, top + band)
        }
        val out = ArrayList<At>()
        /** things side by side, centred on their line; its height */
        fun row(y: Int, xs: List<Any>): Int {
            val h = xs.maxOfOrNull { if (it is Placeable) it.height else (it as Block).h } ?: 0
            var x = 0
            for (o in xs) {
                if (o is Placeable) { if (o.width > 0) { out.add(At(o, x, y + (h - o.height) / 2)); x += o.width + gap } }
                else if (o is Block && o.w > 0) { for (a in o.items) out.add(At(a.p, x + a.x, y + (h - o.h) / 2 + a.y)); x += o.w + gap }
            }
            return h
        }
        fun wide(vararg ws: Int) = ws.filter { it > 0 }.let { l -> l.sum() + gap * maxOf(0, l.size - 1) }
        val two = grid(2, Int.MAX_VALUE); val three = grid(3, Int.MAX_VALUE)
        var high: Int
        fun withBadge(xs: List<Any>): Int {
            val h = row(0, xs)
            if (badge.width > 0) out.add(At(badge, room - badge.width, maxOf(0, (h - badge.height) / 2)))
            return maxOf(h, badge.height)
        }
        val under = listOf(two, three).firstOrNull { wide(head1.width, play1.width, it.w, badge.width) <= room }
        if (wide(head1.width, read.width, play1.width, two.w, badge.width) <= room) high = withBadge(listOf(head1, read, play1, two))
        else if (under != null) {
            high = withBadge(listOf(head1, play1, under))
            if (read.width > 0) high += line + row(high + line, listOf(read))
        } else {
            high = withBadge(listOf(head1))
            val widest = chips.maxOfOrNull { it.width } ?: 0
            if (wide(read.width, play1.width, widest) <= room) {
                val left = room - wide(read.width, play1.width) - gap
                high += line + row(high + line, listOf(read, play1, grid(2, left)))
            } else {
                if (read.width > 0) high += line + row(high + line, listOf(read))
                high += line + row(high + line, listOf(play1, grid(2, room - play1.width - gap)))
            }
        }
        layout(room, high) { for (a in out) a.p.place(a.x, a.y) }
    }
}

/** how common the word is: its step and its place, with the ring */
@Composable
private fun FrequencyBadge(rank: Int) {
    val f = FrequencyRing.fill(rank)
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Column(horizontalAlignment = Alignment.End) {
            Txt(FreqLevels.name(FreqLevels.level(rank)), ff(FF.Caption, FontWeight.Bold), FrequencyRing.color(f), maxLines = 1)
            Txt(tr("第 {0} 個", rank + 1), ff(FF.Caption2), T.muted, maxLines = 1)
        }
        FrequencyRingView(rank, size = 28.dp, line = 4.5.dp)
    }
}

// MARK: - 詞典 → 一行兩個詞: the lists as boxes, two to a row (like the tiles above them)

/** the words of a list, two to a row; an odd one out at the end takes the whole row */
fun <V> LazyListScope.boxItems(id: String, list: List<V>, key: (V) -> Any, box: @Composable (V, Modifier) -> Unit) {
    items(list.chunked(2), key = { "b|$id|" + key(it[0]) }) { two ->
        Row(Modifier.fillMaxWidth().padding(vertical = 5.dp).height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            for (x in two) box(x, Modifier.weight(1f).fillMaxHeight())
        }
    }
}

/** a word's box: the word and its reading with the ring in the corner, the meaning, the marks at the bottom */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EntryBox(key: String, modifier: Modifier, word: AnnotatedString, reading: AnnotatedString, zhuyin: AnnotatedString?, meaning: String,
             marks: @Composable () -> Unit) {
    val nav = LocalNav.current
    val pick = LocalSplitPick.current
    Store.rev
    Column(modifier.heightIn(min = 100.dp).clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.7f))
        .border(1.dp, T.fnEdge, RoundedCornerShape(12.dp)).hand()
        .clickable { pick?.invoke(key) ?: nav.push(if (Lang.kind(key) == 0) Route.Entry(key) else Route.ZhEntry(key)) }.padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            FlowRow(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Txt(word, sz(20f, FontWeight.SemiBold), modifier = Modifier.align(Alignment.CenterVertically))
                Txt(reading, lat(16f), T.readingInk, Modifier.align(Alignment.CenterVertically), maxLines = 2)
                if (zhuyin != null) Txt(zhuyin, ff(FF.Footnote), T.purpleInk, Modifier.align(Alignment.CenterVertically), maxLines = 1)
            }
            FrequencyBars(key)
        }
        if (meaning.isNotEmpty()) Txt(meaning, ff(FF.Footnote), T.muted, maxLines = 2)
        Spacer(Modifier.weight(1f))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            marks()
            EntryMarks(key)
        }
    }
}

// MARK: - 有「…」的詞: an entry's words with it in them

private class RelatedWord(val key: String, val chars: List<String>, val marked: IntRange)

/** 台語: the words with this one in them, said the same way (調 tiāu: not the words where it's tiâu) */
@Composable
fun TwRelatedWords(d: Dict, key: String) {
    val rom = TwRom.lat(Prefs.rom.value); val place = Prefs.place.value
    var found by remember(key) { mutableStateOf<List<RelatedWord>?>(null) }
    LaunchedEffect(key) {
        found = withContext(Dispatchers.Default) {
            val text = Dict.hanOf(key); val han = text.cps(); val codes = Dict.codesOf(key).split(' ')
            if (han.isEmpty() || han.size != codes.size) return@withContext emptyList()
            val out = ArrayList<Pair<RelatedWord, Double>>()
            for (w in d.raw.defs.m.keys) {
                val h = Dict.hanOf(w)
                if (h.length <= text.length || !h.contains(text)) continue
                val hs = h.cps(); val cs = Dict.codesOf(w).split(' ')
                if (hs.size != cs.size) continue
                val st = (0..hs.size - han.size).firstOrNull { s -> han.indices.all { hs[s + it] == han[it] && cs[s + it] == codes[it] } } ?: continue
                out.add(RelatedWord(w, hs, st until st + han.size) to d.score(h, Dict.codesOf(w)))
            }
            // (the shorter words first, the more common first among the same length)
            out.sortedWith(compareBy<Pair<RelatedWord, Double>> { it.first.chars.size }.thenByDescending { it.second }.thenBy { it.first.key }).map { it.first }
        }
    }
    RelatedWordsPanel(Dict.hanOf(key), found) { w ->
        val shown = d.codesFor(w.key, place).split(' ')
        w.chars.indices.map { i -> if (shown.size == w.chars.size) d.codes(shown[i], rom, place) else "" }
    }
}

/** 華語, 粵語, 客語: the dictionary's words with this one in them */
@Composable
fun ZhRelatedWords(z: ZhDict, e: ZhEntry) {
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value
    var found by remember(e.k) { mutableStateOf<List<RelatedWord>?>(null) }
    LaunchedEffect(e.k) {
        found = withContext(Dispatchers.Default) {
            val seen = hashSetOf(e.h); val n = e.h.cpCount
            // (the dictionary's order: the more common first)
            z.entries.filter { it.h.length > e.h.length && it.h.contains(e.h) && seen.add(it.h) }.map { x ->
                val at = x.h.substring(0, x.h.indexOf(e.h)).cpCount
                RelatedWord(x.k, Simp.show(x.h).cps(), at until at + n)
            }.sortedBy { it.chars.size }
        }
    }
    RelatedWordsPanel(Simp.show(e.h), found) { w ->
        val syl = z.entry(w.key)?.syl(place) ?: emptyList()
        var n = 0
        // (each 漢字 takes the next syllable; "-": 兒 sharing the one before)
        w.chars.map { c -> if (Zhuyin.isHan(c.firstCp()) && n < syl.size) { val s = syl[n++]; if (s == "-") "" else z.reading(listOf(s), rom).plain() } else "" }
    }
}

private val KNOWN = Color(0xFF6EAAFF)
private val LEARNING = Color(0xFFFFA94D)

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RelatedWordsPanel(head: String, found: List<RelatedWord>?, readings: (RelatedWord) -> List<String>) {
    val nav = LocalNav.current
    val compareOpen = LocalCompareOpen.current
    /** 0 全部, 1 還不熟悉的, 2 熟悉的 */
    var filter by remember(head) { mutableIntStateOf(0) }
    var shown by remember(head, filter) { mutableIntStateOf(40) }
    Store.rev
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(T.fn.copy(alpha = 0.45f)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(tr("有「{0}」的詞", head), ff(FF.Headline), T.glyph)
            if (found != null) Txt("${found.size}", ff(FF.Subheadline, FontWeight.SemiBold), T.muted)
        }
        if (found == null) { Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.greenInk) }; return@Column }
        if (found.isEmpty()) return@Column
        val st = found.associate { it.key to Store.wordStatus(it.key) }
        val known = st.values.count { it == 1 }; val learning = st.values.count { it == 2 }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for ((c, t) in listOf(KNOWN to tr("熟悉 {0}", known), LEARNING to tr("不熟 {0}", learning), T.muted to tr("還沒看 {0}", st.size - known - learning)))
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    Box(Modifier.size(8.dp).background(c, CircleShape)); Txt(t, ff(FF.Caption), T.muted)
                }
        }
        Segmented(listOf(0 to tr("全部"), 1 to tr("還不熟悉的"), 2 to tr("熟悉的")), filter, { filter = it })
        val list = found.filter { filter == 0 || (st[it.key] == 1) == (filter == 2) }
        for ((n, ws) in list.take(shown).groupBy { it.chars.size }) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Txt(when (n) { 2 -> tr("兩個字"); 3 -> tr("三個字"); 4 -> tr("四個字"); else -> tr("{0} 個字", n) }, ff(FF.Caption, FontWeight.Bold), T.muted)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                for (w in ws) key(w.key) {
                    val ink = when (st[w.key]) { 1 -> KNOWN; 2 -> LEARNING; else -> T.glyph }
                    val rs = readings(w)
                    FlowRow(Modifier.clip(RoundedCornerShape(10.dp)).background(T.fn.copy(alpha = 0.8f)).border(1.dp, T.fnEdge, RoundedCornerShape(10.dp)).hand()
                        .clickable { compareOpen?.invoke(w.key) ?: nav.push(if (Lang.kind(w.key) == 0) Route.Entry(w.key) else Route.ZhEntry(w.key)) }.padding(6.dp)) {
                        for ((i, c) in w.chars.withIndex()) Column(Modifier.widthIn(min = 40.dp)
                            .background(if (i in w.marked) ink.copy(alpha = 0.18f) else Color.Transparent).padding(horizontal = 3.dp, vertical = 2.dp),
                            horizontalAlignment = Alignment.CenterHorizontally) {
                            Txt(rs.getOrElse(i) { "" }, lat(11f), T.muted, maxLines = 1)
                            Txt(c, sz(22f, FontWeight.SemiBold), ink)
                        }
                    }
                }
            }
        }
        if (list.size > shown) SoftButton(onClick = { shown += 40 }) { Txt(tr("再顯示 {0} 個（共 {1} 個）", minOf(40, list.size - shown), list.size), ff(FF.Subheadline), T.glyph) }
    }
}
