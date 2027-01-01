package com.unoki99.fangfang.ui

import com.unoki99.fangfang.svList
import com.unoki99.fangfang.foreign
import com.unoki99.fangfang.ZhMeaning
import androidx.compose.ui.zIndex
import com.unoki99.fangfang.tr
import com.unoki99.fangfang.UILang
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.automirrored.rounded.List
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import kotlin.math.*

// MARK: - 華語: 詞典 and 轉換

/** (the word list of 四川話's own words, opened as a 詞類 page) */
internal const val SICHUAN_WORDS = "\u0001四川話"

private val ZH_PLACE_FILL = Color(0xFF4C3A5B)
private val ZH_PLACE_EDGE = Color(0xFF7B3C9B)

@Composable
internal fun zhKey(): List<Any> = listOf(Prefs.zhRom.value, Prefs.zhPlace.value, Prefs.toneSys.value, Prefs.toneGlow.value, Prefs.theme.value)

/** 詞典 in 華語 mode: 查詞 / 收藏 */
@Composable
fun ZhDictionaryTab() {
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("詞典"))
        ZhGate { z ->
            var tab by Prefs.zhDictTab
            Column(Modifier.fillMaxSize()) {
                Segmented(listOf(0 to tr("查詞"), 1 to tr("收藏"), 2 to tr("自訂")), tab, { tab = it }, Modifier.padding(horizontal = 12.dp, vertical = 4.dp))
                Box(Modifier.weight(1f)) { if (tab == 1) ZhSavedPane(z) else if (tab == 2) ZhOwnPane(z) else ZhLookupPane(z) }
            }
        }
    }
}

// MARK: 查詞

@Composable
private fun ZhLookupPane(z: ZhDict) {
    // a tablet (or a big phone on its side): the list on the left, the word tapped on the right
    BoxWithConstraints(Modifier.fillMaxSize()) {
        if (!splitWide(maxWidth, maxHeight)) ZhLookupList(z)
        else {
            var picked by remember(z) { mutableStateOf<String?>(null) }
            Row(Modifier.fillMaxSize()) {
                // (over the line and the right side: a card swiped in the list goes over them)
                Box(Modifier.weight(0.42f).fillMaxHeight().zIndex(1f)) {
                    CompositionLocalProvider(LocalSplitPick provides { k: String -> picked = k }) { ZhLookupList(z) }
                }
                VerticalDivider(color = T.fnEdge)
                Box(Modifier.weight(0.58f).fillMaxHeight()) {
                    val e = picked?.let { z.entry(it) }
                    if (e == null) Txt(tr("選擇左側的詞"), ff(FF.Body), T.muted, Modifier.align(Alignment.Center).padding(24.dp))
                    else key(e.k) {
                        Column(Modifier.fillMaxSize().entryKeys(e.k).dragScrollY(rememberScrollState()).padding(16.dp)) {
                            ZhEntryBody(z, e)
                            Spacer(Modifier.height(40.dp))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ZhLookupList(z: ZhDict) {
    // (the same search text as the 台語 dictionary's: a word looked up stays when the language is switched)
    var query by Prefs.lookupQuery
    val place = Prefs.zhPlace.value
    // (a new dictionary (華語 ↔ 粵語): nothing kept from the other one, such as results pointing into it)
    var found by remember(z) { mutableStateOf(ZhDict.Found()) }
    /** what `found` was searched for ("找不到" only once the search for what's typed has finished) */
    var searched by remember(z) { mutableStateOf<String?>(null) }
    /** a term Gemini knows, being added to 自訂 */
    var addTerm by remember { mutableStateOf<Gemini.Term?>(null) }
    addTerm?.let { t -> AddZhOwnDialog(z, t.h, t.pinyin, t.meaning) { addTerm = null } }
    /** a word Gemini gave, being saved as your own (its meaning: what was searched) */
    var addOwn by remember { mutableStateOf<Pair<String, String>?>(null) }
    addOwn?.let { (w, m) -> AddZhOwnDialog(z, w, "", m) { addOwn = null } }
    // make the English search's text ahead of the first English search
    LaunchedEffect(z) { withContext(Dispatchers.Default) { z.warmEnglish() } }
    LaunchedEffect(query, place, z) {
        delay(200)
        val q = query
        found = withContext(Dispatchers.Default) { z.search(q, place) }
        searched = q
        if (q.isNotEmpty()) HomeWord.searched()
    }
    val f = found
    HomeCardHost(query.isEmpty()) { tilesAt ->
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
        item {
            val nav = LocalNav.current
            SearchField(query, { query = it }, if (z.isEn) tr("英文、中文或瑞典文") else if (z.isSv) tr("瑞典文、英文或中文") else if (z.isJa) tr("日語、羅馬字或英文") else if (z.isHak) tr("客語、華語、英文或聲調") else if (z.isYue) tr("粵語、粵拼、英文或聲調") else tr("漢字、拼音、注音、英文或聲調，例如：吃飯、人*、chifan、eat、1-4"), whenEmpty = { HistoryClock(z.lang) })
            Spacer(Modifier.height(8.dp))
            // 日語: 助詞 and 實驗室 (no 部首查字: the radicals are the 華語 data's)
            // the order of every language: 部首查字, 依詞類列出, 單詞比較, the language's own, 依常用度列出
            // (日語: no 部首查字, the radicals are the 華語 data's)
            val tiles = buildList<@Composable (Modifier) -> Unit> {
                if (!z.isJa && !z.isSv) add { m -> TileButton(Icons.Rounded.GridView, tr("部首查字"), m) { nav.push(Route.Radicals(true)) } }
                add { m -> TileButton(Icons.AutoMirrored.Rounded.List, tr("依詞類列出"), m) { nav.push(Route.ZhClasses) } }
                add { m -> TileButton(Icons.Rounded.VerticalSplit, tr("單詞比較"), m) { nav.push(Route.ZhCompare) } }
                if (z.isJa) {
                    add { m -> TileButton(Icons.Rounded.Hub, tr("助詞"), m) { nav.push(Route.JaParticles) } }
                    add { m -> TileButton(Icons.Rounded.Tune, tr("實驗室"), m) { nav.push(Route.JaLab(null)) } }
                }
                add { m -> TileButton(Icons.Rounded.BarChart, tr("依常用度列出"), m, ring = true) { nav.push(Route.FreqBands(true)) } }
                // 四川話's own words (耍朋友, 日白 …), when 讀音 is 四川話
                if (z.lang == 1 && place == 2 && z.sichuanWords.isNotEmpty())
                    add { m -> TileButton(Icons.Rounded.Landscape, tr("四川話的詞"), m) { nav.push(Route.ZhClass(SICHUAN_WORDS)) } }
                // (the computer: 螢幕讀字, the words on the screen read and shown to click)
                DesktopHooks.screenRead?.let { go -> add { m -> TileButton(Icons.Rounded.CenterFocusWeak, tr("螢幕讀字"), m) { go() } } }
            }
            Box(tilesAt) { TileGrid(tiles.size) { i, m -> tiles[i](m) } }
        }
        if (query.isEmpty()) {
        } else if (f.empty && searched == query) {
            item { Txt(tr("找不到「{0}」", query), ff(FF.Body), T.muted, Modifier.padding(8.dp)) }
        }
        // 瑞典語: a word the dictionary doesn't have, worked out; words found through a 華語 word's English
        f.svEst?.let { est -> if (est.parts.size > 1 || est.steps.isNotEmpty()) item { Box(Modifier.padding(8.dp)) { SvEstimateBlock(z, est) } } }
        zhItems(z, tr("聲調「{0}」（{1}）", f.toneLabel, if (f.tones.size >= 500) "500+" else f.tones.size.toString()), f.tones)
        zhItems(z, if (z.isYue) tr("華語「{0}」的粵語講法", query) else tr("華語「{0}」的四川話講法", query), f.mandarin)
        if (f.englishFirst) zhItems(z, tr("英文「{0}」", query), f.english, english = true, query = query)
        zhItems(z, "「$query」", f.words)
        interleaveItem(query, f.interleave)
        for ((i, w) in f.parts.withIndex()) if (f.partWords[i].isEmpty()) noSuchWord(w) else zhItems(z, "「$w」", f.partWords[i])
        zhItems(z, tr("開頭是「{0}」", query), f.starts)
        if (!f.englishFirst) zhItems(z, tr("英文「{0}」", query), f.english, english = true, query = query)
        zhItems(z, tr("裡面有「{0}」", query), f.contains)
        if (z.isEn && f.svVia.isNotEmpty()) zhItems(z, tr("瑞典文「{0}」", query), f.svVia)
        else if (f.svVia.isNotEmpty()) {
            item { Txt(tr("這些詞是照「{0}」在 CC-CEDICT 裡的英文意思（{1}），再用英文找瑞典文，不一定是同一個意思。", query, f.svViaEnglish), ff(FF.Caption), T.muted, Modifier.padding(8.dp)) }
            zhItems(z, tr("由英文推測：「{0}」", query), f.svVia)
        }
        zhItems(z, tr("解釋裡有「{0}」", query), f.defs)
        // (nothing found, or 瑞典語 / 英語 nothing as it was searched, or searched in Chinese (the meanings found that
        // way are rough): what Gemini thinks was meant, when it's on), after
        // everything the dictionary (and your own words) found
        if (query.isNotEmpty() && searched == query && Gemini.on &&
            (f.empty || f.onlyOwn || (z.isSv && (f.weak || query.codePoints().anyMatch { Zhuyin.isHan(it) })))) item {
            GeminiSuggestions(query, z.lang, { query = it }, if (z.lang == 1) { t -> addTerm = t } else null,
                has = { w -> z.has(w) }, addOwn = { w -> addOwn = w to query },
                found = { w -> z.wordIndices(w).filter { it < z.entries.size } }, row = { i -> ZhListRow(z, i) })
        }
        item { Spacer(Modifier.height(40.dp)) }
    }
    }
}

/** 華語 words in a list (swipe right = 加到不熟, left = 收藏) */
internal fun LazyListScope.zhItems(z: ZhDict, title: String, list: List<Int>, english: Boolean = false, query: String? = null, limit: Int = 0) {
    if (list.isEmpty()) return
    item { SectionTitle(title) }
    val shown = list.take(if (limit > 0) limit else if (english) 250 else 500).filter { it < z.entries.size }
    if (Prefs.entryBoxes.value) boxItems("z|$title", shown, { it }) { i, m -> ZhBox(z, z.entries[i], m, english, query) }
    else items(shown, key = { "z|$title|$it" }) { i -> ZhListRow(z, i, english, query) }
}

/** a word as a box (設定 → 詞典 → 一行顯示兩個詞) */
@Composable
private fun ZhBox(z: ZhDict, e: ZhEntry, modifier: Modifier, english: Boolean, query: String?) {
    val zk = zhKey()
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value; val list = Prefs.listNow
    val en = e.enList
    val meaning = when {
        english && query != null -> EnglishMatch.first(if (z.isYue) EnglishMatch.unique(e.senses.map { it.text } + en) else en, query).take(3).joinToString("; ")
        z.isSv -> z.svGloss(e)
        english && en.isNotEmpty() -> en.take(3).joinToString("; ")
        ZhMeaning.main && en.isNotEmpty() -> e.foreign.take(3).joinToString("; ")
        else -> e.shownSenses.firstOrNull()?.s?.text ?: en.take(3).joinToString("; ")
    }
    EntryBox(e.k, modifier, remember(e.k, zk) { z.headText(e, e.syl(place), T.glyph.argbInt()).annotated() },
        remember(e.k, zk) { z.reading(e.syl(place), rom).annotated() }, null, meaning) {
        if (e.level(list) > 0) Txt(UILang.label(Lang.levelName(list, e.level(list))), ff(FF.Caption2, FontWeight.Bold), T.greenInk)
        if (e.spec != 0) ZhSpecChip(e.spec)
        if (e.own) OwnChip()
        if (z.lang == 1 && place == 2) sichuanKind(e)?.let { SichuanChip(it, small = true) }
    }
}

/** the short meanings, numbered as the ones below, beside the English (英語: its Swedish a third column) */
@Composable
private fun ZhOverview(z: ZhDict, e: ZhEntry, shown: List<ShownSense>) {
    // (日語: the meanings are English already)
    if (z.isJa) return
    val nav = LocalNav.current
    val lines = if (z.isEn && EngineSettings.enShowZh) e.enZhLines else emptyList()
    var zhShort = when {
        z.isEn -> lines.mapIndexed { i, x -> (i + 1) to x.second }
        z.isSv -> e.svZh.mapIndexed { i, t -> (i + 1) to t }
        z.isYue -> emptyList()
        else -> shown.mapNotNull { x -> shortMeaning(x.s.text).takeIf { it.isNotEmpty() }?.let { x.no to it } }
    }
    // (瑞典語, 只有中文: no English. 華語: the two languages 設定 says; no Swedish for the word: its English)
    val pair = if (z.lang == 1) ZhMeaning.pair else 0
    val swedish = if (pair != 0) e.svList else emptyList()
    val ens = if ((z.isSv && e.svHideEnglish) || (pair == 1 && swedish.isNotEmpty())) emptyList() else e.enList
    val svs = if (z.isEn) e.enSv else swedish
    if (pair == 2 && (ens.isNotEmpty() || svs.isNotEmpty())) zhShort = emptyList()
    var links by remember(e.k) { mutableStateOf(MeaningLinks.Links()) }
    LaunchedEffect(e.k, zhShort.size, ens.size, svs.size, Store.zh) {
        links = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { MeaningLinks.of(z, e, zhShort, lines.map { it.first }, ens, svs) }
    }
    MeaningsOverview(zhShort, if (z.isSv) (if (e.svZhGuessed) tr("中（推測）") else tr("中")) else if (z.isHak) tr("客") else tr("華"),
        ens, sv = svs, svLabel = if (z.lang == 1 && ZhSwedish.guessed(e.k)) tr("瑞（推測）") else tr("瑞"), links = links,
        svFirst = z.lang == 1 && ZhMeaning.swedish, zhLast = z.lang == 1 && pair != 2 && ZhMeaning.second, zhPos = lines.map { it.first },
        more = if (z.isSv && !z.isEn && Prefs.svMeanings.value != 2) e.svZhMore else emptyList(),
        me = e.h, find = if (z.isSv) null else ({ z.seeKey(it) }), open = { nav.push(Route.ZhEntry(it)) })
}

/** a word in a list, as zhItems shows it: tap to open, swipe to 不熟 / 收藏 */
@Composable
fun ZhListRow(z: ZhDict, i: Int, english: Boolean = false, query: String? = null) {
    val nav = LocalNav.current
    val pick = LocalSplitPick.current
    val e = z.entries[i]
    Store.rev
    Box(Modifier.clip(RoundedCornerShape(10.dp)).padding(vertical = 1.dp)) {
        SwipeRow(
            start = if (Store.cardStatus(e.k) != 1) Pair(if (Store.cardStatus(e.k) == 2) tr("移回新詞") else tr("加入不熟"), T.rustEdge) else null,
            end = Pair(if (Store.isSaved(e.k)) tr("取消收藏") else tr("收藏"), T.oliveEdge),
            onStart = { Store.toggleUnknown(e.k) }, onEnd = { Store.toggleSaved(e.k) },
            onClick = { pick?.invoke(e.k) ?: nav.push(Route.ZhEntry(e.k)) },
        ) { ZhWordRow(z, e, english, query = query) }
    }
}

/** a word in a list: 漢字, reading, first meaning */
@Composable
fun ZhWordRow(z: ZhDict, e: ZhEntry, english: Boolean = false, meanings: Int = 1, query: String? = null) {
    val zk = zhKey()
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value; val list = Prefs.listNow
    Store.rev
    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Txt(remember(e.k, zk) { z.headText(e, e.syl(place), T.glyph.argbInt()).annotated() }, sz(20f, FontWeight.SemiBold))
            Txt(remember(e.k, zk) { z.reading(e.syl(place), rom).annotated() }, lat(16f), T.readingInk, Modifier.weight(1f, fill = false), maxLines = 1)
            if (e.spec != 0) ZhSpecChip(e.spec)
            if (e.own) OwnChip()
            if (z.lang == 1 && place == 2) sichuanKind(e)?.let { SichuanChip(it, small = true) }
            if (e.level(list) > 0) Txt(UILang.label(Lang.levelName(list, e.level(list))), ff(FF.Caption2, FontWeight.Bold), T.greenInk)
            Spacer(Modifier.weight(0.01f))
            EntryMarks(e.k)
            FrequencyBars(e.k)
        }
        // found by its English meaning, or 設定 → 主要解釋: English
        val en = if (e.en != null) e.enList.take(3).joinToString("; ") else null
        if (meanings > 1) {
            // 1–2 meanings, one a line (手寫練習's words)
            val useEn = ((english || ZhMeaning.main) && en != null) || e.senses.isEmpty()
            val ms = if (useEn) (if (english) e.enList else e.foreign).take(meanings) else e.shownSenses.take(meanings).map { it.s.text }
            for ((i, m) in ms.withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                if (ms.size > 1) Txt("${i + 1}.", ff(FF.Caption, FontWeight.Bold), T.muted)
                Txt(m, ff(FF.Footnote), T.muted, maxLines = 2)
            }
        } else if (english && query != null) {
            // found by its English: the English (the meanings with the word first), then the 中文 meaning
            // (粵語: Wiktionary's meanings are English already)
            val ens = EnglishMatch.first(if (z.isYue) EnglishMatch.unique(e.senses.map { it.text } + e.enList) else e.enList, query)
            if (ens.isNotEmpty()) Txt(ens.take(3).joinToString("; "), ff(FF.Footnote), T.glyph.copy(alpha = 0.85f), maxLines = 2)
            if (!z.isYue && !ZhMeaning.main) e.shownSenses.firstOrNull()?.s?.let { Txt(it.text, ff(FF.Footnote), T.muted, maxLines = 1) }
        } else if (z.isSv) {
            // (瑞典語: the meaning in the language 設定 says; both: 中文 · English)
            // (your own word: its meaning once, not as both 中文 and English)
            val enFirst = (e.enList.firstOrNull() ?: e.senses.firstOrNull()?.text)?.takeIf { it != e.svZh.firstOrNull() }
            val m = when {
                z.isEn -> listOfNotNull(e.svZh.firstOrNull(), e.enSv.takeIf { it.isNotEmpty() }?.take(3)?.joinToString("、"),
                    if (EngineSettings.enShowEn || (e.svZh.isEmpty() && e.enSv.isEmpty())) enFirst else null).joinToString(" · ")
                Prefs.svMeanings.value == 0 -> listOfNotNull(e.svZh.firstOrNull(), enFirst).joinToString(" · ")
                else -> z.svGloss(e)
            }
            if (m.isNotEmpty()) Txt(m, ff(FF.Footnote), T.muted, maxLines = 2)
        } else {
            val m = if (english && en != null) en else if (ZhMeaning.main && en != null) e.foreign.take(3).joinToString("; ") else e.shownSenses.firstOrNull()?.s?.text ?: en
            if (m != null) Txt(m, ff(FF.Footnote), T.muted, maxLines = 2)
        }
    }
}

@Composable
fun ZhSpecChip(spec: Int) = Chip(if (spec == 1) tr("臺灣用語") else if (spec == Sichuan.spec) tr("四川話") else tr("大陸用語"), ZH_PLACE_FILL, ZH_PLACE_EDGE, T.purpleInk)

/** 四川話: a word without a 四川話 reading (orange: the 普通話 one is shown), with one guessed from its characters
 *  (pink), or with one predicted from the sound changes (yellow); Wiktionary's: nothing (null) */
fun sichuanKind(e: ZhEntry): Int? = if (e.sc == null) 0 else if (e.scKind == 0) null else e.scKind
private fun sichuanColours(kind: Int): Triple<Color, Color, Color> = when (kind) {
    1 -> Triple(Color(0xFF5A2346), Color(ToneColors.pink), Color(0xFFFFC9E4))
    2 -> Triple(Color(0xFF57501A), Color(ToneColors.yellow), Color(0xFFFFF1A8))
    else -> Triple(Color(0xFF5C3F1A), Color(ToneColors.orange), Color(0xFFFFD29A))
}
@Composable
fun SichuanChip(kind: Int, small: Boolean = false) {
    val c = sichuanColours(kind)
    val k = kind.coerceIn(0, 2)
    Chip(if (small) listOf(tr("普通話"), tr("推算"), tr("預測"))[k] else listOf(tr("普通話"), tr("四川話（推算）"), tr("四川話（預測）"))[k],
        c.first, c.second, c.third)
}
@Composable
fun SichuanNote(kind: Int) {
    val c = sichuanColours(kind)
    Txt(listOf(tr("無四川話讀音，顯示普通話"),
        tr("四川話讀音是推算的：照每個字在其他詞裡的四川話讀音拼起來，可能不對。"),
        tr("四川話讀音是預測的：有的字沒有任何四川話讀音的資料，照普通話和四川話一般的語音對應（聲母、韻母、聲調，入聲字照粵語判斷）推出來的，常常會錯。"))[kind.coerceIn(0, 2)],
        ff(FF.Footnote), c.third,
        Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(c.first.copy(alpha = 0.9f))
            .border(1.5.dp, c.second, RoundedCornerShape(10.dp)).padding(horizontal = 10.dp, vertical = 7.dp))
}

// MARK: one entry

@Composable
fun ZhEntryPage(z: ZhDict, key: String, onBack: () -> Unit) {
    Column(Modifier.fillMaxSize().entryKeys(key)) {
        TopBar(z.entry(key)?.h ?: "", onBack, settings = false)
        Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(16.dp)) {
            val e = z.entry(key)
            if (e != null) ZhEntryBody(z, e) else Txt(tr("查無此詞"), ff(FF.Body), T.muted)
            Spacer(Modifier.height(40.dp))
        }
    }
}

/** a 華語 entry in the sheet from the bottom */
@Composable
fun ZhEntrySheetRoot(z: ZhDict, key: String) {
    Column(Modifier.fillMaxSize().entryKeys(key)) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { UI.closeSheet() }) { Text(tr("完成"), color = T.btnInk) }
            Spacer(Modifier.weight(1f))
            BarButtons(settings = false)
        }
        Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(horizontal = 16.dp)) {
            val e = z.entry(key)
            if (e != null) ZhEntryBody(z, e) else Txt(tr("查無此詞"), ff(FF.Body), T.muted)
            Spacer(Modifier.height(60.dp))
        }
    }
}

/** for each character of the headword: the single-character entry read the way this word reads it */
private fun zhCharKeys(z: ZhDict, e: ZhEntry, syl: List<String>): List<String?> {
    val out = ArrayList<String?>()
    var n = 0
    for (ch in e.h.cps()) {
        if (!Zhuyin.isHan(ch.firstCp())) { out.add(null); continue }
        val i = n; n++
        if (i >= syl.size || syl[i] == "-") { out.add(null); continue }
        val s = syl[i]
        val hit = (z.byHan[ch] ?: emptyList<Int>()).map { z.entries[it] }
            .firstOrNull { it.h == ch && it.k != e.k && (it.tw.firstOrNull() == s || it.lu?.firstOrNull() == s || (i < e.tw.size && it.tw.firstOrNull() == e.tw[i])) }
        out.add(hit?.k)
    }
    return out
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ZhEntryBody(z: ZhDict, e: ZhEntry) = CompositionLocalProvider(LocalDefWords provides true) { SenseLights(e.k) { ZhEntryIn(z, e) } }

/** where the entry's meanings are from, each in its numbers' colour */
private fun zhSources(z: ZhDict, e: ZhEntry): List<EntrySource> {
    val folkets = "Folkets lexikon（KTH，CC BY-SA 2.5）"
    if (z.isEn) return listOfNotNull(EntrySource("ECDICT（MIT）", setOf('w', 'z'), T.blueEdge, T.blueInk), if (e.enSv.isEmpty()) null else EntrySource.swedish(folkets))
    if (z.isSv) return listOfNotNull(if (e.svHideEnglish) EntrySource(folkets, emptySet(), T.fnEdge, T.muted) else EntrySource.english(folkets),
        if (e.svZh.isEmpty()) null else EntrySource.own(tr("中文意思：維基詞典（CC BY-SA）")))
    if (z.isJa) return listOf(EntrySource.english("JMdict（EDRDG，CC BY-SA 4.0）"))
    if (z.isYue) return listOf(EntrySource.english(tr("CC-Canto、CC-CEDICT、維基詞典（CC BY-SA）")))
    val pair = if (z.lang == 1) ZhMeaning.pair else 0
    val sv = if (pair != 0) e.svList else emptyList()
    val own = z.lang == 1 && ZhEnglishMore.own(e)
    return listOfNotNull(if (e.extra || pair == 2) null else EntrySource.own(if (z.isHak) tr("教育部《臺灣客語辭典》（CC BY-ND 3.0 TW）") else if (e.moe) tr("教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW）") else tr("中華文化總會《兩岸常用詞典》（CC BY-NC-ND）")),
        if (e.enList.isEmpty() || (pair == 1 && sv.isNotEmpty())) null else if (own) EntrySource.english(tr("方方詞卡寫的英文（AI）")) else EntrySource.english("CC-CEDICT（CC BY-SA 4.0）"),
        if (sv.isEmpty()) null else EntrySource.swedish(if (own) tr("瑞典文：翻譯自方方詞卡的英文（AI）") else tr("瑞典文：翻譯自 CC-CEDICT（CC BY-SA 4.0）")))
}
/** the rest of what it's made with */
private fun zhSourceNote(z: ZhDict, e: ZhEntry): String =
    if (z.isEn) tr("美式讀音：CMUdict（BSD）；例句：Folkets lexikon；正體字：CC-CEDICT（CC BY-SA）。")
    else if (z.isSv) tr("常用詞：FrequencyWords（CC BY-SA 4.0）。詞的組成依規則推算，可能有誤。")
    else if (z.isJa) tr("活用表依規則產生。")
    else if (z.isHak) tr("英文是華語寫法相同的詞的。注音依拼音照規則轉寫；例句的讀音依詞典的詞推算，可能有誤。")
    else if (z.isYue) tr("讀音：rime-cantonese（CC BY）、開放粵語字典（CC BY）。耶魯拼音依粵拼照規則轉寫；例句的讀音依維基詞典。")
    else tr("拼音依注音照規則轉寫；例句的讀音依詞典的詞推算，可能有誤。") + (if (e.pos.isNotEmpty()) tr("部分詞類為推測") else "")

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ZhEntryIn(z: ZhDict, e: ZhEntry) {
    val nav = LocalNav.current
    val zk = zhKey()
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value
    val syl = remember(e.k, place) { if (z.isSv) z.svSyl(e) else e.syl(place) }
    Store.rev
    LookedUp(e.k)
    // (華語 with Swedish: a word without any written yet gets it from AI, once)
    val pair = if (z.lang == 1) ZhMeaning.pair else 0
    if (pair != 0) LaunchedEffect(e.k, pair) { ZhMeaning.make(e) }
    val noZh = pair == 2 && e.enList.isNotEmpty()
    // (the meanings, each with its word class; two pages: 解釋 and 組成・相關詞)
    val shown = remember(e) { ZhPos.shown(z, e) }
    val paged = zhComponentsShown(z, e)
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            EntryHeader(e.k, head = {
                // tap a character to see it on its own (the entry with the same reading)
                val h = remember(e.k, zk) { z.headText(e, syl, T.glyph.argbInt()).annotated() }
                // (瑞典語: the word in its morphemes' colours; its parts are below)
                if (z.isSv) Txt(h, lat(34f).copy(fontWeight = FontWeight.SemiBold))
                else TappableHeadword(h, remember(e.k, place) { zhCharKeys(z, e, syl) }, size = if (e.h.cpCount > 6) 30f else 44f) { k -> nav.push(Route.ZhEntry(k)) }
            }, reading = {
                val r = remember(e.k, zk) { z.reading(syl, rom).annotated() }
                if (r.text.isNotEmpty()) Txt(r, lat(22f), T.readingInk)
            }, play = { PlayButton(e.audio ?: ("tts:" + e.h)) }) {
                // the tags, always in the same order of colours: blue (levels), green (where it's said), 詞類 (tap one for
                // the words of that class), grey (簡化字)
                if (z.isEn) {
                    // 英語: how common, Collins, the first exam list it's on, Oxford 3000
                    if (e.hsk > 0) Chip(UILang.label(Lang.yueLevelName(e.hsk)), T.blue, T.blueEdge, T.blueInk)
                    if (e.tocfl > 0) Chip(Lang.levelName(1, e.tocfl), T.blue, T.blueEdge, T.blueInk)
                    if (e.exam > 0) Chip(UILang.label(Lang.levelName(2, e.exam)), T.blue, T.blueEdge, T.blueInk)
                    if (e.oxford) Chip("Oxford 3000", T.blue, T.blueEdge, T.blueInk)
                } else if (z.lang != 1) { if (e.hsk > 0) Chip(UILang.label(Lang.yueLevelName(e.hsk)), T.blue, T.blueEdge, T.blueInk) }
                else {
                    if (e.hsk > 0) Chip(Lang.hskName(e.hsk), T.blue, T.blueEdge, T.blueInk)
                    if (e.tocfl > 0) Chip(UILang.label(Lang.levelName(1, e.tocfl)), T.blue, T.blueEdge, T.blueInk)
                }
                if (e.spec != 0) ZhSpecChip(e.spec)
                if (e.own) OwnChip()
                for (p in ZhPos.tags(z, e, shown)) Box(Modifier.clip(RoundedCornerShape(8.dp)).hand().clickable { nav.push(Route.ZhClass(p)) }) { Chip(p) }
                val a = e.alt
                if (a != null && a != e.h) Chip(tr("簡") + "　" + a, T.fn, T.fnEdge, T.muted)
            }
            // 瑞典語: its forms right under the word
            if (z.isSv) SvWordForms(z, e)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val on = Store.isSaved(e.k)
                CapsuleButton(if (on) tr("已收藏") else tr("收藏"), if (on) Icons.Rounded.Bookmark else Icons.Rounded.BookmarkBorder, on,
                    T.saveFill, T.saveEdge, T.saveInk) { Store.toggleSaved(e.k) }
                MarkButtons(e.k)
            }
            // the other reading system, small (瑞典語: none)
            if (!z.isSv) Txt(remember(e.k, zk) { z.reading(syl, if (rom == 0) 1 else 0).annotated() }, ff(FF.Subheadline), T.purpleInk)
            // 客語: how the other accents say it
            if (z.isHak) HakAccentRows(z, e, rom)
            // 臺灣, 大陸 (and 四川話) say it differently
            val otherReadings = remember(e.k, place) {
                listOfNotNull(0 to e.tw, e.lu?.let { 1 to it }, e.sc?.let { 2 to it })
                    .filter { it.first != place && it.second != syl }.distinctBy { it.second }
            }
            for ((i, other) in otherReadings) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Chip(tr(listOf("臺灣", "大陸", "四川話")[i]), ZH_PLACE_FILL, ZH_PLACE_EDGE, T.purpleInk)
                    Txt(z.reading(other, rom).annotated(), lat(17f), T.readingInk)
                    Txt(z.reading(other, if (rom == 0) 1 else 0).annotated(), ff(FF.Footnote), T.purpleInk)
                }
            }
            if (z.lang == 1 && place == 2) sichuanKind(e)?.let { SichuanNote(it) }
            if (!z.isJa && !z.isSv) InputCodesRow(e.h)
            // the English meanings, one per line (日語: the meanings are English already)
            // (華語 / 客語: its own meanings, short and numbered as the meanings below, beside the English)
            // (with two pages: on the first one, 解釋)
            if (!paged) ZhOverview(z, e, shown)
            // 華語: a character of the word that has several readings (多音字): each reading and what it means
            if (z.lang == 1 && e.h.cps().size >= 2) {
                val multi = remember(e.k) { z.multiReadings(e) }
                if (multi.isNotEmpty()) MultiReadingBox(z, multi)
            }
            // 瑞典語: its Chinese meanings, its parts (tap one), its forms
            if (z.isSv) SvWordExtras(z, e)
            // 粵語: the 華語 word(s) with the same meaning
            if (e.eq.isNotEmpty() && !z.isSv) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Chip(if (z.isJa) tr("也寫") else tr("華"), T.blue, T.blueEdge, T.blueInk)
                Txt(e.eq.joinToString("、"), ff(FF.Body), T.glyph)
            }
            // (the word itself is a grammar point you don't know yet)
            if (LocalCourseMarks.current && z.lang == Store.lang) CourseMarkTags(CourseMarks.ofWord(e.h, e.tw))
        }
        // the meanings and their sentences on one page, the parts of each character (字的組成) on the other
        // (swipe, or tap the tabs), as the 台語 dictionary's 各地讀音
        if (paged) SwipePages(listOf(tr("解釋"), tr("組成・相關詞")), "entry.page") { page ->
            if (page == 0) ZhMeaningsPage(z, e, shown, true) else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                ZhComponentsPage(z, e.h)
                // (the words with this one in them, to learn more around it)
                ZhRelatedWords(z, e)
            }
        }
        else ZhMeaningsPage(z, e, shown, false)
        // 日語: the kanji of the word, and its 活用
        if (z.isJa) JaWordExtras(z, e)
        FoundSentences(e.k)
        // a single character: 說文解字 (when installed)
        if (e.h.cpCount == 1 && !z.isJa && !z.isSv) ShuowenBlock(e.h)
        if (e.extra) Txt(tr("這個詞表裡的詞《兩岸常用詞典》裡沒有：讀音用 CC-CEDICT 的（有臺灣讀音的話用臺灣的），沒有的話照組成它的詞推算；意思用 CC-CEDICT 的英文解釋。"),
            ff(FF.Caption), T.muted)
        if (e.moe) Txt(tr("這個詞《兩岸常用詞典》裡沒有：讀音和解釋來自教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW）。"),
            ff(FF.Caption), T.muted)
        // 《重編國語辭典修訂本》 always at the very bottom. A single character: its meanings in 教育部《重編國語辭典修訂本》 too (the reading this entry has)
        val ci = if (e.h.cpCount == 1 && !z.isHak && !z.isJa && !z.isSv && !noZh) z.charIndex[e.h] else null
        val reading = ci?.let { z.chars[it].readings.firstOrNull { r -> r.zy == e.tw.firstOrNull() } }
        if (reading != null) {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.4f)).padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Txt(if (z.isYue) tr("開放粵語字典") else tr("《重編國語辭典修訂本》"), ff(FF.Caption, FontWeight.Bold), T.muted)
                for ((n, d) in reading.defs.withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Txt("${n + 1}.", ff(FF.Subheadline, FontWeight.Bold), T.muted)
                    if (d.first.isNotEmpty()) Chip(d.first, T.fn, T.fnEdge, T.muted)
                    SeeText(d.second, ff(FF.Body), T.glyph, Modifier.weight(1f), me = e.h, find = { z.seeKey(it) }, open = { nav.push(Route.ZhEntry(it)) })
                }
            }
        }
        if (reading != null) Txt(if (z.isYue) tr("資料：開放詞典《開放粵語字典》（CC BY 3.0）。") else tr("資料：教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW），g0v 萌典整理。只收字的解釋和用例，引用的古書省略。"), ff(FF.Caption2), T.muted)
        // (the dictionary's source: the very bottom)
        EntrySources(zhSources(z, e), zhSourceNote(z, e))
    }
}

/** an example sentence: 漢字 (tap a word to see it in the dictionary; the whole word is the button), reading, where it's from; ▶ reads it aloud */
@Composable
fun ZhExampleBlock(z: ZhDict, ex: ZhEx) {
    if (z.isSv) { SvExampleBlock(z, ex); return }
    // 日語: the sentence in its script colours and its English (Tatoeba's, through JMdict)
    if (z.isJa) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ExampleButtons(z, ex)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Store.rev
                val marks = if (LocalCourseMarks.current && z.lang == Store.lang) CourseMarks.unknown(ex) else emptyList()
                Txt(CourseMarks.marked(JaInk.word(ex.h).annotated(), 0, CourseMarks.places(ex, marks)), ff(FF.Body))
                TranslationLine(ex.h)
                if (ex.src.isNotEmpty()) Txt(ex.src, ff(FF.Subheadline), T.muted)
                CourseMarkTags(marks)
            }
        }
        return
    }
    val zk = zhKey()
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value
    val gap = Prefs.wordGap.value
    // (客語: no reading word by word in the sentence: the dictionary's words, as in 轉換)
    val ps = remember(ex, zk) { if (ex.code.isEmpty()) z.convertPieces(ex.h) else ZhDict.pieces(ex) }
    // (the course's structures in it you don't know yet: underlined, and named under the sentence)
    Store.rev
    val marks = if (LocalCourseMarks.current && z.lang == Store.lang) CourseMarks.unknown(ex) else emptyList()
    val texts = remember(ex, zk, marks) {
        val a = ps.map { z.sentenceHan(listOf(it), place, T.linkInk.argbInt()).annotated() }
        if (marks.isEmpty() || a.joinToString("") { it.text } != ex.h) a
        else { val places = CourseMarks.places(ex, marks); var from = 0; a.map { t -> CourseMarks.marked(t, from, places).also { from += t.length } } }
    }
    val targets = remember(ex, place) { ps.map { p -> if (p.tw != null) z.entryFor(p)?.k else null } }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        ExampleButtons(z, ex)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            // the same as the 台語 sentences: each word its own taller box (a bigger place to tap), a little apart
            TapWords(
                count = ps.size, lineSpacing = (-4).dp,
                isTappable = { i -> targets.getOrNull(i) != null },
                onTap = { i -> targets.getOrNull(i)?.let { UI.open(Sheet.ZhWord(it)) } },
            ) { i, hot ->
                Text(texts[i], style = ff(FF.Body), modifier = Modifier.swell(hot).padding(horizontal = if (gap) 2.5.dp else 0.dp, vertical = 7.dp))
            }
            Txt(remember(ex, zk) { z.sentence(ps, rom, place).annotated() }, lat(15f), T.readingInk)
            TranslationLine(ex.h)
            // (a quotation: the book it's from, after a dash)
            if (ex.src.isNotEmpty()) Txt((if (ex.isQuote) "—— " else "") + ex.src, ff(FF.Caption), T.muted)
            CourseMarkTags(marks)
        }
    }
}

/** ▶ reads an example aloud; 譯 (AI 查詞 on) translates it, under the sentence */
@Composable
fun ExampleButtons(z: ZhDict, ex: ZhEx) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PlayButton("tts:" + ex.h, 28.dp)
        TranslateButton(ex.h, z.lang)
    }
}

// MARK: 收藏

@Composable
private fun ZhSavedPane(z: ZhDict) {
    val nav = LocalNav.current
    val ctx = LocalContext.current
    val zk = zhKey()
    val keys = Store.savedKeys
    val senses = Store.savedSenses
    var pending by remember { mutableStateOf("") }
    val saveCsv = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri -> writeTo(ctx, uri, pending) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
        if (keys.isEmpty() && senses.isEmpty()) item {
            Txt(tr("還沒有收藏"), ff(FF.Footnote), T.muted, Modifier.padding(8.dp))
        } else item {
            SoftButton(onClick = { pending = Store.zhSavedCSV(z); saveCsv.launch("方方-華語收藏.csv") }) {
                IconLabel(Icons.Rounded.IosShare, tr("匯出 CSV"), ff(FF.Subheadline), T.oliveInk)
            }
            HelpNote(tr("詞、拼音（聲調用數字，音節中間空一格）、意思（有英文的話用英文）、例句（例句中間空一行）。"))
        }
        if (keys.isNotEmpty()) item { SectionTitle(tr("{0} 個詞（往左滑刪除）", keys.size)) }
        items(keys, key = { "zs|$it" }) { k ->
            val e = z.entry(k)
            if (e != null) {
                SwipeRow(start = null, end = Pair(tr("刪除"), Color(0xFFB3261E)), onEnd = { Store.toggleSaved(k) }, onClick = { nav.push(Route.ZhEntry(k)) }) {
                    ZhWordRow(z, e)
                }
                RowDivider()
            }
        }
        if (senses.isNotEmpty()) item { SectionTitle(tr("{0} 個意思", senses.size)) }
        items(senses, key = { "zm|" + it.id }) { s ->
            val e = z.entry(s.key)
            if (e != null && s.sense < e.senses.size) {
                val m = e.senses[s.sense]
                SwipeRow(start = null, end = Pair(tr("刪除"), Color(0xFFB3261E)), onEnd = { Store.unsave(s) }, onClick = { nav.push(Route.ZhEntry(s.key)) }) {
                    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Txt(remember(e.k, zk) { z.hanText(e.h, e.syl(Prefs.zhPlace.value), T.glyph.argbInt()).annotated() }, sz(20f, FontWeight.SemiBold))
                            Txt(remember(e.k, zk) { z.reading(e.syl(Prefs.zhPlace.value), Prefs.zhRom.value).annotated() }, lat(16f), T.readingInk, Modifier.weight(1f), maxLines = 1)
                            CopyIconButton {
                                SenseCopy.zhText(z, s.key, s.sense, Prefs.zhRom.value, Prefs.zhPlace.value, Prefs.zhCopyTpl.value, Prefs.zhCopyEx.value, Prefs.zhCopySep.value)
                            }
                            Icon(Icons.Rounded.Bookmark, null, tint = T.blueInk, modifier = Modifier.size(14.dp))
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Txt("${m.n}.", ff(FF.Footnote, FontWeight.Bold), T.muted)
                            Txt(m.text, ff(FF.Footnote), T.glyph, maxLines = 3)
                        }
                    }
                }
                RowDivider()
            }
        }
        item { Spacer(Modifier.height(40.dp)) }
    }
}

// MARK: - 轉換 (華語)

/** 華語 text → 拼音 / 注音, in tone colours; the readings are the dictionary's (most common reading of each word) */
@Composable
fun ZhConvertPane(z: ZhDict) {
    val ctx = LocalContext.current
    val focus = LocalFocusManager.current
    var text by Prefs.zhConvText
    val zk = zhKey()
    val place = Prefs.zhPlace.value
    var pieces by remember { mutableStateOf<List<ZhPiece>>(emptyList()) }
    var copied by remember { mutableIntStateOf(-1) }
    var copySheet by remember { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied >= 0) { delay(1200); copied = -1 } }
    LaunchedEffect(text) {
        delay(150)
        val t = text
        // line by line, so line breaks stay
        pieces = withContext(Dispatchers.Default) {
            val out = ArrayList<ZhPiece>()
            for ((i, line) in t.split("\n").withIndex()) {
                if (i > 0) out.add(ZhPiece(listOf("\n"), null, null))
                out.addAll(z.convertPieces(line))
            }
            out
        }
    }
    fun plain(i: Int): String = when (i) {
        0 -> text
        1 -> z.sentence(pieces, 0, place, colours = 0).plain()
        else -> z.sentence(pieces, 1, place, colours = 0).plain()
    }
    if (copySheet) CopyOptionsSheet(listOf(plain(0), plain(1), plain(2)), listOf(tr("漢字"), tr("拼音"), tr("注音"))) { copySheet = false }
    Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.fillMaxWidth().surface()) {
            TextField(text, { text = it }, Modifier.fillMaxWidth().heightIn(min = 110.dp, max = 220.dp),
                placeholder = { Text(tr("輸入或貼上華語…"), color = T.muted) },
                textStyle = TextStyle(fontSize = 18.sp, color = T.glyph),
                colors = TextFieldDefaults.colors(focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
                    focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent, cursorColor = T.greenInk))
            if (text.isNotEmpty()) IconButton(onClick = { text = "" }, Modifier.align(Alignment.BottomEnd)) { Icon(Icons.Rounded.Cancel, tr("清除"), tint = T.muted) }
        }
        if (pieces.isNotEmpty()) {
            for ((i, title) in listOf(0 to tr("漢字"), 1 to tr("拼音"), 2 to tr("注音"))) {
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.55f)).padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Txt(title, ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.weight(1f))
                        if (i == 0) PlayButton("tts:$text", 28.dp)
                        IconButton(onClick = { copyToClipboard(ctx, plain(i)); copied = i }) {
                            Icon(if (copied == i) Icons.Rounded.Check else Icons.Rounded.ContentCopy, tr("複製"), tint = T.muted, modifier = Modifier.size(18.dp))
                        }
                    }
                    if (i == 0) {
                        // the 漢字: each word can be tapped to see it (it swells while pressed; hold and slide to open the word under the finger)
                        class W(val text: androidx.compose.ui.text.AnnotatedString, val key: String?, val newLine: Boolean)
                        val words = remember(pieces, zk) {
                            val out = ArrayList<W>(); var nl = false
                            for (p in pieces) {
                                if (p.text == listOf("\n")) { nl = true; continue }
                                out.add(W(z.sentenceHan(listOf(p), place, T.glyph.argbInt()).annotated(), if (p.tw != null) z.entryFor(p)?.k else null, nl))
                                nl = false
                            }
                            out
                        }
                        TapWords(count = words.size, isTappable = { j -> words.getOrNull(j)?.key != null },
                            newLine = { j -> words.getOrNull(j)?.newLine == true },
                            onTap = { j -> words.getOrNull(j)?.key?.let { focus.clearFocus(); UI.open(Sheet.ZhWord(it)) } }) { j, hot ->
                            Text(words[j].text, style = ff(FF.Title3), modifier = Modifier.swell(hot).padding(vertical = 3.dp))
                        }
                    } else {
                        val a = remember(pieces, zk, i) { (if (i == 1) z.sentence(pieces, 0, place) else z.sentence(pieces, 1, place)).annotated() }
                        Txt(a, if (i == 1) lat(17f) else ff(FF.Body), if (i == 1) T.readingInk else T.purpleInk)
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                SoftButton(onClick = { focus.clearFocus(); copyToClipboard(ctx, listOf(plain(0), plain(1), plain(2)).joinToString("\n")); copied = 9 }, Modifier.weight(1f)) {
                    IconLabel(if (copied == 9) Icons.Rounded.Check else Icons.Rounded.ContentCopy, if (copied == 9) tr("已複製") else tr("全部複製"), ff(FF.Subheadline))
                }
                SoftButton(onClick = { focus.clearFocus(); copySheet = true }, Modifier.weight(1f)) { IconLabel(Icons.Rounded.Tune, tr("選擇複製…"), ff(FF.Subheadline)) }
            }
            HelpNote(tr("讀音照詞典裡最常見的唸法，一字多音的地方可能會錯。上面可以切換臺灣／大陸讀音。"))
        }
        Spacer(Modifier.height(40.dp))
    }
}

// MARK: - HSK / TOCFL progress

/** the colour of a word list level: red, orange, yellow, green, green-blue, blue, purple, pink */
fun levelColor(level0: Int): Color {
    // character cards (100 + level): the colour of the same level; 台語 常用 groups: the colours in turn
    val level = if (Lang.isFreqTopic(level0)) (level0 % Lang.freqWordBase) % 8 + 1
        else if (level0 > Lang.charTopicBase) level0 - Lang.charTopicBase else level0
    val colors = listOf(0xFF5C5C, 0xFF9A3C, 0xFFD84A, 0x6FDC7F, 0x3FD6C6, 0x4F8DFF, 0xA66BFF, 0xFF7AC6)
    return hex(colors[(level - 1).coerceIn(0, colors.size - 1)].toLong())
}

/** One glass tube with the potions: 認識 from the left in the level's colour and 熟悉 after it, 不熟 from the right in a pale one; the glass between is what hasn't been seen yet */
@Composable
/** tint: one colour for the bar (a level's colour): 認識 in it, 不熟 in a pale version of it; null = blue, yellow and orange
 *  (known: the 熟悉 ones too; familiar: how much of it those are), the same as the iPhone / iPad */
fun SplitPotionBar(known: Double, unknown: Double, tint: Color?, height: Dp = 24.dp, label: String = tr("進度"), modifier: Modifier = Modifier, familiar: Double = 0.0) {
    val k = remember { Animatable(0f) }
    val u = remember { Animatable(0f) }
    val fa = remember { Animatable(0f) }
    LaunchedEffect(familiar) { fa.animateTo(familiar.toFloat(), spring(dampingRatio = 0.62f, stiffness = 60f)) }
    LaunchedEffect(known) { k.animateTo(known.toFloat(), spring(dampingRatio = 0.62f, stiffness = 60f)) }
    LaunchedEffect(unknown) { u.animateTo(unknown.toFloat(), spring(dampingRatio = 0.62f, stiffness = 60f)) }
    var time by remember { mutableFloatStateOf(0f) }
    val moving = Prefs.themeMotion.value
    LaunchedEffect(moving) {
        if (!moving) return@LaunchedEffect
        val start = withFrameNanos { it }
        while (isActive) withFrameNanos { time = (it - start) / 1e9f }
    }
    Canvas(modifier.fillMaxWidth().padding(vertical = 5.dp).height(height)
        .semantics { contentDescription = label + " " + tr("認識 {0}%，熟悉 {1}%，不熟 {2}%", ((known - familiar) * 100).roundToInt(), (familiar * 100).roundToInt(), (unknown * 100).roundToInt()) }) {
        val w = size.width; val h = size.height
        val tube = Path().apply { addRoundRect(RoundRect(0f, 0f, w, h, CornerRadius(h / 2, h / 2))) }
        val both = k.value.coerceIn(0f, 1.05f); val kv = (k.value - fa.value).coerceIn(0f, 1.05f); val uv = u.value.coerceIn(0f, 1.05f)
        val kEdge = if (kv > 0.001f) max(w * min(kv, 1f), 8f) else 0f
        // (熟悉 is behind 認識, so it shows after it)
        val fEdge = if (fa.value > 0.001f) max(w * min(both, 1f), kEdge + 6f) else 0f
        val uEdge = if (uv > 0.001f) max(w * min(uv, 1f), 8f) else 0f
        clipPath(tube) {
            drawRect(Color.Black.copy(alpha = 0.35f))
            val kTint = tint ?: T.progressBlue
            if (tint != null) side(fEdge, true, Brush.horizontalGradient(listOf(tint.copy(alpha = 0.6f), tint.copy(alpha = 0.52f)), 0f, w), 0.8f, time)
            else side(fEdge, true, Brush.horizontalGradient(listOf(Color(0xFFF0B429), T.progressYellow), 0f, w), 0.8f, time)
            // (熟悉 isn't seen through the colour over it)
            if (fEdge > 0f) side(kEdge, true, Brush.horizontalGradient(listOf(Color.Black.copy(alpha = 0.45f), Color.Black.copy(alpha = 0.3f)), 0f, w), 0f, time)
            side(kEdge, true, Brush.horizontalGradient(listOf(kTint.copy(alpha = 0.7f), kTint), 0f, w), 0f, time)
            if (tint != null) side(uEdge, false, Brush.horizontalGradient(listOf(tint.copy(alpha = 0.22f), tint.copy(alpha = 0.35f)), 0f, w), 1.7f, time)
            else side(uEdge, false, Brush.horizontalGradient(listOf(Color(0xFFFFA94D).copy(alpha = 0.75f), Color(0xFFFFA94D)), 0f, w), 1.7f, time)
        }
        drawPath(tube, Color.White.copy(alpha = 0.28f), style = Stroke(1.5f * density))
        drawRoundRect(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.35f), Color.Transparent), startY = 3f, endY = 3f + 6 * density),
            Offset(10 * density, 3 * density), Size(w - 20 * density, 6 * density), CornerRadius(3 * density))
    }
}

private fun DrawScope.side(edge: Float, fromLeft: Boolean, brush: Brush, seed: Float, t: Float) {
    if (edge <= 0f) return
    val w = size.width; val h = size.height
    val p = Path()
    val amp = if (edge >= w - 1) 0f else 2.5f * density
    val x0 = if (fromLeft) 0f else w
    p.moveTo(x0, 0f)
    var y = 0f
    while (y <= h) {
        val wob = sin(y / h * PI * 2 + t * 3.2 + seed).toFloat() * amp + sin(y / h * PI * 5 - t * 4.7 + seed).toFloat() * amp * 0.35f
        p.lineTo(if (fromLeft) edge + wob else w - edge - wob, y)
        y += 2f
    }
    p.lineTo(x0, h); p.close()
    drawPath(p, brush)
    clipPath(p) {
        drawRect(Color.White.copy(alpha = 0.16f), Offset.Zero, Size(w, h * 0.32f))
        drawRect(Color.Black.copy(alpha = 0.14f), Offset(0f, h * 0.72f), Size(w, h * 0.28f))
        for (i in 0 until 12) {
            val s = i + seed * 10.0
            fun frac(v: Double) = v - floor(v)
            val fx = frac(sin(s * 12.9898) * 43758.5453)
            val fs = frac(sin(s * 78.233) * 12345.678)
            val phase = frac(t * (0.18 + fs * 0.35) + fx * 3.1)
            val off = 5 + fx * max(edge - 10.0, 1.0)
            val bx = ((if (fromLeft) off else w - off) + sin(t * 2 + s) * 1.5).toFloat()
            val by = (h * (1.05 - phase * 1.1)).toFloat()
            val r = ((0.9 + fs * 1.6) * density / 2).toFloat()
            drawCircle(Color.White.copy(alpha = (0.6 * sin(phase * PI)).toFloat().coerceIn(0f, 1f)), r, Offset(bx, by), style = Stroke(0.8f * density))
        }
    }
}

/** 認識 → HSK / TOCFL 進度: for each level of the word list, how much of it you know and don't know yet */
@Composable
fun HSKProgressList() {
    val nav = LocalNav.current
    Store.rev
    fun pct(v: Double) = "${(v * 100).roundToInt()}%"
    val zh = Store.isZh
    // 台語: 常用詞 and 常用字, 500 a group
    // (台語: the characters first, then the words)
    val list = if (zh) Store.topics else Store.freqTopics.filter { it.id >= Lang.freqCharBase } + Store.freqTopics.filter { it.id < Lang.freqCharBase }
    val all = Store.allTopicProgress()
    val firstChar = Store.topics.firstOrNull { it.id > Lang.charTopicBase }?.id
    // 選擇: several levels picked (a tap picks instead of opening), then all their words marked 認識 at once
    var picking by remember { mutableStateOf(false) }
    val picked = remember { mutableStateListOf<Int>() }
    var confirming by remember { mutableStateOf(false) }
    var doneNote by remember { mutableStateOf<String?>(null) }
    // (the words of the levels picked that aren't 認識 yet)
    val toMark = if (picked.isEmpty()) emptyList() else picked.sorted().flatMap { Store.levelCards(it) }.filter { !WordMark.knows(Store.status(it)) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(if (!picking) "" else if (picked.isEmpty()) tr("選擇等級") else tr("已選 {0} 級（{1} 詞）", picked.size, toMark.size),
                        ff(FF.Subheadline), T.glyph, Modifier.weight(1f))
                    SoftButton({ picking = !picking; picked.clear(); confirming = false; doneNote = null }) { Text(if (picking) tr("取消") else tr("選擇")) }
                }
                if (picking) {
                    if (confirming) {
                        Txt(tr("將 {0} 個詞標為認識？", toMark.size), ff(FF.Subheadline), T.glyph)
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            SoftButton({ confirming = false }) { Text(tr("取消")) }
                            ProminentButton({
                                val n = toMark.size
                                Store.markAll(toMark, true)
                                doneNote = tr("已標記 {0} 個詞", n)
                                picking = false; picked.clear(); confirming = false
                            }, tint = T.greenEdge) { Text(tr("標為認識")) }
                        }
                    } else ProminentButton({ confirming = true }, Modifier.fillMaxWidth().heightIn(min = 36.dp), tint = T.greenEdge, enabled = toMark.isNotEmpty()) {
                        Text(if (picked.isEmpty()) tr("選擇等級") else tr("標為認識（{0} 級・{1} 詞）", picked.size, toMark.size))
                    }
                }
                doneNote?.let { Txt(it, ff(FF.Caption), T.greenInk) }
            }
        }
        item { KnownTotalCard { nav.push(Route.VocabInsight) } }
        // 華語: the word list switched right here too (HSK 3.0 ⇄ TOCFL), not only in 新詞
        if (Store.lang == 1 || Store.isEn) item { Segmented(Lang.listNames.mapIndexed { i, n -> i to n }, Prefs.listNow, { Store.setZhList(it) }) }
        // (認識的漢字: not for 瑞典語 / 英語, which have no 漢字)
        if (zh && !Store.isSv) item { CharMeter { nav.push(Route.ZhChars) } }
        items(list, key = { "h|" + it.id }) { t ->
            if (zh && t.id == firstChar) Txt(tr("漢字卡"), ff(FF.Headline), T.muted, Modifier.padding(top = 6.dp, bottom = 8.dp))
            if (!zh && (t.id == Lang.freqWordBase || t.id == Lang.freqCharBase))
                Txt(if (t.id == Lang.freqWordBase) tr("常用詞") else tr("常用字"), ff(FF.Headline), T.muted, Modifier.padding(top = 6.dp, bottom = 8.dp))
            val p = all[t.id] ?: MarkCount()
            val isChar = (t.id > Lang.charTopicBase && t.id < Lang.freqWordBase) || t.id >= Lang.freqCharBase
            val on = picking && t.id in picked
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(T.fn.copy(alpha = 0.55f))
                .border(2.dp, if (on) levelColor(t.id) else Color.Transparent, RoundedCornerShape(16.dp))
                .clickable { if (picking) { if (t.id in picked) picked.remove(t.id) else picked.add(t.id); confirming = false } else nav.push(Route.ZhLevel(t.id)) }
                .padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (picking) Box(Modifier.size(18.dp).clip(CircleShape).background(if (on) levelColor(t.id) else Color.Transparent)
                        .border(2.dp, if (on) levelColor(t.id) else T.muted, CircleShape), contentAlignment = Alignment.Center) {
                        if (on) Txt("✓", ff(FF.Caption2, FontWeight.Bold), T.fn)
                    }
                    else Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted, modifier = Modifier.size(16.dp))
                    Txt(t.name, ff(FF.Headline), T.glyph)
                    Txt("${p.total} ${if (isChar) tr("字") else tr("詞")}", ff(FF.Caption), T.muted, Modifier.weight(1f))
                    Txt(tr("懂 {0}%", (p.k * 100).roundToInt()), ff(FF.Subheadline, FontWeight.SemiBold), levelColor(t.id))
                    Txt(tr("不熟 {0}", pct(p.u)), ff(FF.Subheadline, FontWeight.SemiBold), levelColor(t.id).copy(alpha = 0.6f))
                }
                SplitPotionBar(p.k, p.u, levelColor(t.id), label = t.name, familiar = p.f)
                MarkLegend(p, levelColor(t.id))
            }
        }
        item {
            if (zh) HelpNote(tr("每個等級一個顏色：從左邊來的濃色 = 認識（往右滑或練習學會的詞），從右邊來的淡色 = 不熟，中間空的 = 還沒看過。點一個等級可以看全部的詞，或一次把整個等級標成認識；點「認識的漢字」可以看每個字。漢字卡在「新詞」右上角的選單選。在「新詞」右上角可以換詞表（HSK／TOCFL）和選等級。詞表：{0}。", if (Prefs.listNow == 1) "TOCFL 華語八千詞（2023）" else "HSK 3.0（2021）"))
            else HelpNote(tr("台語的詞照常用的程度分組，每組 {0} 個：最常用的在「常用詞 1–{1}」。單一個字的另外分在「常用字」。在「新詞」右上角可以選一組來滑。點一組可以看全部的詞，或一次把整組標成認識。", Lang.freqSize, Lang.freqSize))
        }
    }
}

@Composable
fun ZhProgressPage(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("學習進度"), onBack, settings = false)
        HSKProgressList()
    }
}

/** a level of HSK / TOCFL: every word, and checking them off */
/** a level's characters as a grid (like 認識的漢字): tap one to open it, hold to make it 認識 / 不熟 */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun CharLevelGrid(cards: List<com.unoki99.fangfang.engine.Card>) {
    val haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
    FlowRow(Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (c in cards) {
            val st = Store.status(c)
            val k = st == 1; val ink = T.progressInk(st)
            Box(Modifier.size(46.dp).clip(RoundedCornerShape(10.dp))
                .background(ink?.copy(alpha = 0.28f) ?: T.fn.copy(alpha = 0.7f))
                .border(1.dp, ink ?: T.fnEdge, RoundedCornerShape(10.dp))
                .combinedClickable(onLongClick = {
                    haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.LongPress)
                    Store.mark(c, !k, false)
                }) { UI.open(Sheet.CardSheet(c)) }, contentAlignment = Alignment.Center) {
                Txt(c.h, sz(24f), ink ?: T.glyph)
            }
        }
    }
}

@Composable
fun LevelWordsPage(level: Int, onBack: () -> Unit) {
    Store.rev
    val name = (Store.topics + Store.freqTopics).firstOrNull { it.id == level }?.name ?: UILang.label(Lang.levelName(Prefs.listNow, level))
    var filter by remember { mutableIntStateOf(0) }       // 0 all, 1 not seen, 2 認識, 3 不熟, 4 熟悉
    var confirm by remember { mutableStateOf<Int?>(null) } // 1 = all to 認識, 2 = the unseen ones to 認識, 3 = all back to 新詞
    var menu by remember { mutableStateOf(false) }
    val all = remember(level, Store.listVersion) { Store.levelCards(level) }
    val shown = all.filter { c ->
        when (filter) {
            1 -> (Store.status(c) ?: 0) == 0
            2 -> Store.status(c) == 1
            3 -> Store.status(c) == 2
            4 -> Store.status(c) == WordMark.FAMILIAR
            else -> true
        }
    }
    Column(Modifier.fillMaxSize()) {
        TopBar(name, onBack, settings = false) {
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.Checklist, tr("整個等級"), tint = T.glyph) }
                DropdownMenu(menu, { menu = false }, containerColor = T.fn) {
                    DropdownMenuItem(text = { Text(tr("全部標為認識"), color = T.glyph) }, leadingIcon = { Icon(Icons.Rounded.CheckCircle, null, tint = T.greenInk) },
                        onClick = { confirm = 1; menu = false })
                    DropdownMenuItem(text = { Text(tr("未看的標為認識"), color = T.glyph) }, leadingIcon = { Icon(Icons.Rounded.CheckCircleOutline, null, tint = T.greenInk) },
                        onClick = { confirm = 2; menu = false })
                    DropdownMenuItem(text = { Text(tr("全部移回新詞"), color = T.rustInk) }, leadingIcon = { Icon(Icons.AutoMirrored.Rounded.Undo, null, tint = T.rustInk) },
                        onClick = { confirm = 3; menu = false })
                }
            }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
            item {
                val p = Store.hskProgress(level)
                SplitPotionBar(p.k, p.u, levelColor(level), label = name, familiar = p.f)
                MarkLegend(p, levelColor(level))
                Segmented(listOf(0 to tr("全部"), 1 to tr("沒看過"), 2 to tr("認識"), 4 to tr("熟悉"), 3 to tr("不熟")), filter, { filter = it }, Modifier.padding(vertical = 6.dp))
                SectionTitle(tr("{0} 個詞", shown.size))
            }
            // (a level of characters: the characters as a grid, like 認識的漢字; hold one to make it 認識 / 不熟)
            if ((level > Lang.charTopicBase && level < Lang.freqWordBase) || level >= Lang.freqCharBase) item { CharLevelGrid(shown) }
            else items(shown, key = { "l|" + it.k }) { c ->
                SwipeRow(start = Pair(tr("認識"), T.greenEdge), end = Pair(tr("不熟"), T.rustEdge),
                    onStart = { Store.mark(c, true, false) }, onEnd = { Store.mark(c, false, false) }, onClick = { UI.open(Sheet.CardSheet(c)) }) {
                    Row(Modifier.padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        MarkIcon(Store.status(c), 20.dp, empty = true)
                        Box(Modifier.weight(1f)) { WordRow(c) }
                    }
                }
                RowDivider()
            }
            item { Spacer(Modifier.height(40.dp)) }
        }
    }
    confirm?.let { cf ->
        AlertDialog(onDismissRequest = { confirm = null }, containerColor = T.fn,
            title = { Txt(when (cf) { 1 -> tr("將 {0} 全部標為認識？", name); 2 -> tr("將 {0} 未看的詞標為認識？", name); else -> tr("將 {0} 全部移回新詞？", name) }, ff(FF.Headline)) },
            confirmButton = {
                TextButton(onClick = {
                    when (cf) {
                        1 -> Store.markAll(all, true)
                        2 -> Store.markAll(all.filter { (Store.status(it) ?: 0) == 0 }, true)
                        else -> Store.markAll(all, false)
                    }
                    confirm = null
                }) { Text(if (cf == 3) tr("移回新詞") else tr("標為認識"), color = if (cf == 3) T.rustInk else T.greenInk) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(tr("取消"), color = T.muted) } })
    }
}

/** 近 / 反: the words, each opens its entry */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ZhLinks(z: ZhDict, name: String, es: List<ZhEntry>, fill: Color, edge: Color, ink: Color) {
    if (es.isEmpty()) return
    val nav = LocalNav.current
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Chip(name, fill, edge, ink)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            for (e in es) Row(Modifier.clip(CircleShape).background(fill.copy(alpha = 0.5f)).clickable { nav.push(Route.ZhEntry(e.k)) }
                .padding(horizontal = 8.dp, vertical = 3.dp), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(e.h, ff(FF.Subheadline), T.glyph)
                Txt(z.readingPlain(e.syl(place), rom), lat(13f), ink)
            }
        }
    }
}

/** 客語: the word in each of the six accents (the one chosen marked); an accent that says it with another word shows
 *  that word */
@Composable
private fun HakAccentRows(z: ZhDict, e: ZhEntry, rom: Int) {
    val acc = e.acc ?: return
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        for ((a, name) in Lang.hakAccents.withIndex()) {
            val mine = a == z.accent
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Chip(tr(name), if (mine) T.hakFill else T.fn, if (mine) T.hakEdge else T.fnEdge, if (mine) T.hakInk else T.muted)
                val syl = acc.getOrNull(a)
                val other = e.otherWords[a]
                if (syl != null) Txt(z.reading(syl, rom).annotated(), lat(15f), T.readingInk)
                else if (other != null) Txt(tr("說「{0}」", other), ff(FF.Subheadline), T.glyph)
                else Txt(tr("（沒有收）"), ff(FF.Subheadline), T.muted)
            }
        }
    }
}


/** 多音字: a red box with each reading of the word's characters that are read more than one way, and their meanings
 *  (in the language chosen for meanings); the reading this word uses in bold */
@Composable
private fun MultiReadingBox(z: ZhDict, items: List<ZhDict.MultiReading>) {
    val nav = LocalNav.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.rust.copy(alpha = 0.35f))
        .border(1.5.dp, T.rustEdge, RoundedCornerShape(14.dp)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Chip(tr("多音字"), T.rust, T.rustEdge, T.rustInk)
        for (it in items) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Txt(it.ch, ff(FF.Title, FontWeight.SemiBold), T.glyph)
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                for (r in it.readings) {
                    val on = r.tw.firstOrNull() == it.used
                    Row(Modifier.clip(RoundedCornerShape(8.dp)).clickable { nav.push(Route.ZhEntry(r.k)) }.padding(2.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Txt(z.reading(r.tw, Prefs.zhRom.value).annotated(), lat(if (on) 17f else 15f).copy(fontWeight = if (on) FontWeight.Bold else FontWeight.Normal),
                            if (on) T.greenInk else T.greenInk.copy(alpha = 0.75f))
                        Txt(multiMeaning(r), ff(FF.Subheadline), if (on) T.glyph else T.glyph.copy(alpha = 0.8f), Modifier.weight(1f, fill = false))
                        if (on) Txt(tr("這個詞"), ff(FF.Caption2, FontWeight.SemiBold), T.rustInk)
                    }
                }
            }
        }
    }
}

/** a reading's meanings, short: English when 主要解釋 is English, else its first Chinese ones */
private fun multiMeaning(r: ZhEntry): String {
    if (ZhMeaning.main && r.enList.isNotEmpty()) return r.foreign.take(3).joinToString("; ")
    val zh = r.senses.take(2).mapNotNull { s -> shortMeaning(s.text).takeIf { it.isNotEmpty() } }
    return if (zh.isEmpty()) r.enList.take(3).joinToString("; ") else zh.joinToString("；")
}

/** 解釋: the other readings, each meaning with its sentences, 近義 / 反義 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ZhMeaningsPage(z: ZhDict, e: ZhEntry, shown: List<ShownSense>, overview: Boolean) {
    val nav = LocalNav.current
    val place = Prefs.zhPlace.value; val rom = Prefs.zhRom.value
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (overview) ZhOverview(z, e, shown)
        // the same 漢字 read another way
        val others = remember(e.k) { z.others(e) }
        if (others.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Chip(tr("又讀"), T.fn, T.fnEdge, T.muted)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                for (o in others) Txt(z.reading(o.syl(place), rom).annotated(), lat(15f), T.readingInk,
                    Modifier.clip(CircleShape).background(T.fn.copy(alpha = 0.8f)).clickable { nav.push(Route.ZhEntry(o.k)) }.padding(horizontal = 8.dp, vertical = 3.dp))
            }
        }
        // (華語 in Swedish and English: the 中文 meanings left out, only those with sentences kept)
        val noZh = z.lang == 1 && ZhMeaning.pair == 2 && e.enList.isNotEmpty()
        for (x0 in shown) {
            val s = x0.s
            if (noZh && s.ex.isEmpty()) continue
            Column(Modifier.fillMaxWidth().senseBox(x0.no).clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.55f)).padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)) {
                // (瑞典語, 只有中文: the English meaning left out, its sentences kept)
                if (!(z.isSv && (z.isEn || Prefs.svMeanings.value == 1) && e.svHideEnglish) && !noZh) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Txt("${x0.no}.", ff(FF.Subheadline, FontWeight.Bold), T.muted)
                    // (its word class, as the 台語 dictionary's meanings show theirs)
                    if (s.pos.isNotEmpty()) Chip(s.pos, fill = T.fn, edge = T.fnEdge, ink = T.muted)
                    SeeText(s.text, ff(FF.Body), T.glyph, Modifier.weight(1f), me = e.h, find = if (z.isSv) null else ({ z.seeKey(it) }), open = { nav.push(Route.ZhEntry(it)) })
                    CopyIconButton {
                        SenseCopy.zhText(z, e.k, s.n - 1, Prefs.zhRom.value, Prefs.zhPlace.value, Prefs.zhCopyTpl.value, Prefs.zhCopyEx.value, Prefs.zhCopySep.value)
                    }
                    SenseSaveButton(SavedSense(e.k, s.n - 1))
                }
                // 華語: the example sentences, then the quotations from old books in a place of their own under them
                val mandarin = !(z.isYue || z.isHak || z.isJa || z.isSv || z.isEn)
                for (x in s.ex) if (!mandarin || !x.isQuote) Box(Modifier.padding(start = 18.dp)) { ZhExampleBlock(z, x) }
                val quotes = if (mandarin) s.ex.filter { it.isQuote } else emptyList()
                if (quotes.isNotEmpty()) Row(Modifier.padding(start = 18.dp).fillMaxWidth().height(IntrinsicSize.Min)
                    .clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.6f))) {
                    Box(Modifier.padding(vertical = 12.dp).width(3.dp).fillMaxHeight().clip(RoundedCornerShape(1.5.dp)).background(T.muted.copy(alpha = 0.4f)))
                    Column(Modifier.weight(1f).padding(start = 11.dp, end = 10.dp, top = 10.dp, bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(Icons.Rounded.FormatQuote, null, tint = T.muted, modifier = Modifier.size(16.dp))
                            Txt(tr("引文"), ff(FF.Caption, FontWeight.Bold), T.muted)
                        }
                        for (x in quotes) ZhExampleBlock(z, x)
                    }
                }
            }
        }
        // 近義詞 / 反義詞 (《重編國語辭典修訂本》), the ones this dictionary has
        // (each reading its own 近／反: a word written the same with two readings no longer shows the same ones twice)
        val lk = remember(e.k) { z.links(e) }
        val syn = remember(e.k) { lk.first.mapNotNull { z.usualEntry(it) } }
        val ant = remember(e.k) { lk.second.mapNotNull { z.usualEntry(it) } }
        if (syn.isNotEmpty() || ant.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            ZhLinks(z, tr("近"), syn, T.blue, T.blueEdge, T.blueInk)
            ZhLinks(z, tr("反"), ant, T.rust, T.rustEdge, T.rustInk)
        }
    }
}
