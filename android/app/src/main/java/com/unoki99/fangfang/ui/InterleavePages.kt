package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.AbbWords
import com.unoki99.fangfang.engine.Dict
import com.unoki99.fangfang.engine.Interleave
import com.unoki99.fangfang.engine.ZhDict
import com.unoki99.fangfang.engine.cps
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// MARK: - 結合鑲嵌 (ABAB), 疊字 (AABB, ABB)

object InterleaveUI {
    /** each part's colour (the first word's characters, the second's, the third's) */
    fun ink(part: Int): Color = listOf(T.greenInk, T.pinkInk, T.blueInk)[part.coerceIn(0, 2)]
    fun kindName(kind: Int): String = when (kind) {
        1 -> tr("兩個詞交錯（ABAB）"); 2 -> tr("一個詞嵌兩個字（ABAC）"); else -> tr("每個字說兩次（AABB）")
    }
    /** a list's title: 結合鑲嵌 (ABAB), 疊字 (AABB), 疊字 (ABB) */
    fun title(kind: Int): String = when (kind) { 4 -> tr("疊字 ABB"); 3 -> tr("疊字 AABB"); else -> tr("結合鑲嵌") }
    /** the lists of 依詞類列出, in order */
    val lists = listOf(1, 3, 4)
}

/** an expression's characters, each in the colour of the word it comes from */
@Composable
fun InterleaveWord(word: String, split: Interleave.Split, size: Float = 34f) {
    val own = split.owners
    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        for ((i, c) in word.cps().withIndex()) Txt(c, sz(size, FontWeight.Medium), InterleaveUI.ink(own[i.coerceAtMost(3)]))
    }
}

/** the parts, each in its colour: 生活 ＋ 龍虎 */
@Composable
fun InterleaveParts(parts: List<String>, size: Float = 16f) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        for ((i, p) in parts.withIndex()) {
            if (i > 0) Txt("＋", sz(size * 0.8f), T.muted)
            Txt(p, sz(size, FontWeight.SemiBold), InterleaveUI.ink(i))
        }
    }
}

/** 查詞: an expression the dictionary doesn't have, taken apart (its parts' words are listed under it) */
fun LazyListScope.interleaveItem(word: String, split: Interleave.Split?) {
    if (split == null) return
    item { SectionTitle(tr("結合鑲嵌")) }
    item {
        ListCard {
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                InterleaveWord(word, split)
                InterleaveParts(split.parts, 19f)
                Txt(InterleaveUI.kindName(split.kind), ff(FF.Footnote), T.muted)
            }
        }
    }
}

/** the example at the top of a list */
@Composable
private fun InterleaveExplain(kind: Int) {
    val (w, s) = when (kind) {
        4 -> Pair("毛茸茸", AbbWords.split("毛茸茸"))
        3 -> Pair("迂迂曲曲", Interleave.Split(3, listOf("迂曲")))
        else -> Pair("生龍活虎", Interleave.Split(1, listOf("生活", "龍虎")))
    }
    Row(Modifier.padding(14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        InterleaveWord(w, s, 20f)
        InterleaveParts(s.parts, 14f)
    }
}

/** 依詞類列出: the three lists, after the word classes */
@Composable
fun InterleaveListLinks(zh: Boolean) {
    val nav = LocalNav.current
    ListCard(Modifier.padding(top = 12.dp)) {
        for ((i, k) in InterleaveUI.lists.withIndex()) {
            if (i > 0) RowDivider()
            Row(Modifier.fillMaxWidth().clickable { nav.push(Route.Interleave(zh, k)) }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(InterleaveUI.title(k), ff(FF.Body), T.pinkInk, Modifier.weight(1f))
            }
        }
    }
}

private fun LazyListScope.zhInterleaveRows(z: ZhDict, list: List<Interleave.ZhItem>, nav: NavStack) {
    items(list.take(1500), key = { "iv|${it.i}" }) { x ->
        val e = z.entries[x.i]
        Store.rev
        Box(Modifier.clip(RoundedCornerShape(10.dp)).padding(vertical = 1.dp)) {
            SwipeRow(
                start = if (Store.cardStatus(e.k) != 1) Pair(if (Store.cardStatus(e.k) == 2) tr("移回新詞") else tr("加到不熟"), T.rustEdge) else null,
                end = Pair(if (Store.isSaved(e.k)) tr("取消收藏") else tr("收藏"), T.oliveEdge),
                onStart = { Store.toggleUnknown(e.k) }, onEnd = { Store.toggleSaved(e.k) },
                onClick = { nav.push(Route.ZhEntry(e.k)) },
            ) {
                Column {
                    ZhWordRow(z, e)
                    Box(Modifier.padding(start = 14.dp, bottom = 8.dp)) { InterleaveParts(x.s.parts, 14f) }
                }
            }
        }
    }
}

/** 結合鑲嵌 / 疊字 (華語, 客語, 粵語) */
@Composable
fun ZhInterleavePage(z: ZhDict, kind: Int, onBack: () -> Unit) {
    val nav = LocalNav.current
    var all by remember { mutableStateOf<List<Interleave.ZhItem>?>(null) }
    var query by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { all = withContext(Dispatchers.Default) { Interleave.zhList(z) } }
    Column(Modifier.fillMaxSize()) {
        TopBar(InterleaveUI.title(kind), onBack, settings = false)
        val l = all
        if (l == null) Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.greenInk) }
        else {
            val found = l.filter { x -> x.s.kind == kind && (query.isEmpty() || z.entries[x.i].h.contains(query) || query in x.s.parts) }
            // (華語's 疊字 ABB: the old words after the ones in use now)
            val parted = kind == 4 && !z.isYue && !z.isHak && !z.isJa && !z.isSv && !z.isEn
            val (rare, list) = if (parted) found.partition { z.entries[it.i].h in AbbWords.rare } else Pair(emptyList<Interleave.ZhItem>(), found)
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
                item { ListCard { InterleaveExplain(kind) } }
                item { SearchField(query, { query = it }, tr("漢字或其中一個詞"), Modifier.padding(top = 10.dp)) }
                item { SectionTitle(tr("{0} 個詞", list.size)) }
                zhInterleaveRows(z, list, nav)
                if (rare.isNotEmpty()) {
                    item { SectionTitle(tr("少見的詞（{0}）", rare.size)) }
                    zhInterleaveRows(z, rare, nav)
                }
            }
        }
    }
}

/** 結合鑲嵌 / 疊字 (台語) */
@Composable
fun TwInterleavePage(d: Dict, kind: Int, onBack: () -> Unit) {
    val nav = LocalNav.current
    var all by remember { mutableStateOf<List<Interleave.TwItem>?>(null) }
    var query by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { all = withContext(Dispatchers.Default) { Interleave.twList(d) } }
    Column(Modifier.fillMaxSize()) {
        TopBar(InterleaveUI.title(kind), onBack, settings = false)
        val l = all
        if (l == null) Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = T.greenInk) }
        else {
            val list = l.filter { x -> x.s.kind == kind && (query.isEmpty() || x.k.substringBefore("\t").contains(query) || query in x.s.parts) }
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
                item { ListCard { InterleaveExplain(kind) } }
                item { SearchField(query, { query = it }, tr("漢字或其中一個詞"), Modifier.padding(top = 10.dp)) }
                item { SectionTitle(tr("{0} 個詞", list.size)) }
                items(list.take(1500), key = { "iv|${it.k}" }) { x ->
                    ListCard(Modifier.padding(vertical = 2.dp)) {
                        Column(Modifier.fillMaxWidth().clickable { nav.push(Route.Entry(x.k)) }) {
                            DictRow(d, x.k)
                            Box(Modifier.padding(start = 14.dp, bottom = 8.dp)) { InterleaveParts(x.s.parts, 14f) }
                        }
                    }
                }
            }
        }
    }
}

/** what only the computer version has, given by it at the start (nothing on Android) */
object DesktopHooks {
    /** 螢幕讀字: the two windows open or closed */
    var screenRead: (() -> Unit)? = null
}
