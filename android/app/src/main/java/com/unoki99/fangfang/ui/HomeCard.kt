package com.unoki99.fangfang.ui

import com.unoki99.fangfang.ZhMeaning
import com.unoki99.fangfang.tr
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MenuBook
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.delay

/** 詞典's first page (nothing searched): a word you haven't seen yet, as a card under the tiles, swiped like 新詞's
 *  (right 認識, left 不熟). A new word after each search, and every ten minutes. Only where there's room for it: it's
 *  never bigger than the space left under the tiles. */
object HomeWord {
    /** the smallest the card is shown at (less room: no card) */
    val least: Dp = 240.dp
    /** a new word this often (milliseconds) */
    const val EVERY = 600_000L
    /** each language's words on the card, and when they were picked (kept while you're on other pages) */
    private val kept = HashMap<Int, Pair<List<String>, Long>>()
    /** the languages searched in since their card was picked: a new word the next time it's shown */
    private val searchedIn = HashSet<Int>()
    fun searched() { searchedIn.add(Store.lang) }

    /** three words (the next ones under the top card) */
    private fun topUp(ks: List<String>): List<String> {
        val out = ks.toMutableList()
        while (out.size < 3) out.add(Store.randomNewWord(out.toSet()) ?: break)
        return out
    }

    /** the words kept (still new) when they're fresh enough, else new ones */
    fun words(shown: List<String>): List<String> {
        val l = Store.lang
        val k = kept[l]
        val now = System.currentTimeMillis()
        if (k != null && l !in searchedIn && now - k.second < EVERY) {
            val next = topUp(k.first.filter { Store.isNewWord(it) })
            kept[l] = Pair(next, k.second)
            return next
        }
        searchedIn.remove(l)
        // (not the word that was on the card)
        val avoid = HashSet(shown); k?.let { avoid.addAll(it.first) }
        val next = ArrayList<String>()
        repeat(3) { Store.randomNewWord(avoid + next)?.let { next.add(it) } }
        val out = if (next.isEmpty()) topUp(emptyList()) else next
        kept[l] = Pair(out, now)
        return out
    }

    fun swiped(shown: List<String>, k: String): List<String> {
        val next = topUp(shown.filter { it != k })
        val l = Store.lang
        kept[l] = Pair(next, kept[l]?.second ?: System.currentTimeMillis())
        return next
    }
}

/** the card, in the room given (its height) */
@Composable
fun HomeWordCard(height: Dp, modifier: Modifier = Modifier) {
    var keys by remember { mutableStateOf<List<String>>(emptyList()) }
    val lang = Store.lang
    LaunchedEffect(lang) {
        keys = HomeWord.words(keys)
        // (every ten minutes while it's showing)
        while (true) { delay(30_000); keys = HomeWord.words(keys) }
    }
    Store.rev
    val cards = keys.mapNotNull { Store.cardFor(it) }
    if (cards.isEmpty()) return
    Column(modifier.height(height).fillMaxWidth()) {
        DeckArea(cards.take(1), onSwipe = { c, to ->
            Store.mark(c, to)
            keys = HomeWord.swiped(keys, c.k)
        }, buttons = false, down = true, depth = 1, keys = false, face = { c -> HomeCardFace(c, height) })
    }
}

/** a 華語 card's meanings, in the two languages chosen in 設定 (false: not a 華語 card) */
@Composable
fun ZhCardMeanings(card: Card, n: Int): Boolean {
    val c = Store.zhColumns(card) ?: return false
    MeaningsOverview(c.zh.take(n).mapIndexed { i, t -> Pair(i + 1, shownDef(card.k, i, t)) }, tr("華"), c.en.take(n), sv = c.sv.take(n), svLabel = c.svLabel,
        svFirst = ZhMeaning.swedish, zhLast = ZhMeaning.pair != 2 && ZhMeaning.second, zhPos = card.d.take(n).map { it.p })
    return true
}

/** the card's face: the word and how it's read, then its meanings, Chinese on the left and English on the right (as in
 *  the dictionary's entries) */
@Composable
fun HomeCardFace(card: Card, height: Dp) {
    val rom = Prefs.rom.value; val place = Prefs.place.value
    val tk = textKey()
    val dict = Store.dict
    val short = height < 360.dp
    val n = card.h.cpCount
    val han = (when (n) { 1 -> 96f; 2 -> 80f; 3 -> 64f; 4 -> 54f; else -> 44f }) * (if (short) 0.72f else 1f)
    // (a word only the English dictionary has: its "Chinese" meanings are that English again, shown once, on the right)
    val hasHan = card.d.any { d -> d.t.cps().any { Zhuyin.isHan(it.firstCp()) } }
    val english = (Store.allEnglish(card) ?: emptyList()).let { en -> val zh = card.d.map { it.t }.toSet(); en.filter { it !in zh } }
    val en = if (hasHan) english else english.ifEmpty { card.d.map { it.t } }
    val defs = if (hasHan) card.d.take(if (short) 2 else 4) else emptyList()
    // (its rim as the tiles' above it: the colour the theme gives them)
    Column(Modifier.fillMaxSize().clip(RoundedCornerShape(28.dp)).background(T.fn).border(1.5.dp, T.fnEdge, RoundedCornerShape(28.dp))
        .padding(if (short) 14.dp else 20.dp), verticalArrangement = Arrangement.spacedBy(if (short) 8.dp else 12.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Txt(remember(card.k, tk, dict) { Store.cardHan(card, place, T.blueInk.argbInt()).annotated() }, sz(han, FontWeight.Medium), T.blueInk, maxLines = 1)
                Txt(remember(card.k, tk, dict) { Store.cardRom(card, rom, place).annotated() }, lat(if (short) 20f else 26f), T.readingInk, maxLines = 1)
                if (!card.isZh && TwRom.line) Txt(remember(card.k, tk, dict) { Store.cardZy(card, place).annotated() }, sz(if (short) 15f else 18f), T.purpleInk, maxLines = 1)
            }
            card.audio?.let { PlayButton(it, 44.dp) }
        }
        Box(Modifier.fillMaxWidth().height(2.dp).background(T.fnEdge))
        Box(Modifier.weight(1f).fillMaxWidth().clip(RoundedCornerShape(4.dp))) {
            if (!ZhCardMeanings(card, if (short) 2 else 4)) MeaningsOverview(defs.withIndex().map { (i, d) -> Pair(i + 1, shownDef(card.k, i, d.t)) }, "華", en.take(if (short) 2 else 4))
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            CardChips(card, place)
            Spacer(Modifier.weight(1f))
            Row(Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.08f)).border(1.dp, Color.White.copy(alpha = 0.25f), CircleShape)
                .clickable { UI.open(Sheet.CardSheet(card)) }.padding(horizontal = 12.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.MenuBook, null, tint = T.greenInk, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(5.dp))
                Txt(tr("詳細"), ff(FF.Footnote, FontWeight.SemiBold), T.greenInk)
            }
        }
    }
}

/** 詞典's search page with the card over it: `content` is the page, given a modifier for its tiles (where they end
 *  on the screen); the card goes under them, as wide as the page's list, down to the bottom less a margin. Over the
 *  list, not in it: so it's never bigger than the screen, and its squares fly over the whole page */
@Composable
fun HomeCardHost(show: Boolean, content: @Composable (Modifier) -> Unit) {
    var boxTop by remember { mutableFloatStateOf(0f) }
    var tilesBottom by remember { mutableFloatStateOf(-1f) }
    val dens = LocalDensity.current
    BoxWithConstraints(Modifier.fillMaxSize().onGloballyPositioned { boxTop = it.boundsInRoot().top }) {
        content(Modifier.onGloballyPositioned { tilesBottom = it.boundsInRoot().bottom })
        if (show && tilesBottom >= 0f) {
            val top = with(dens) { (tilesBottom - boxTop).toDp() } + 14.dp
            val h = maxHeight - top - 12.dp
            if (h >= HomeWord.least) HomeWordCard(h, Modifier.offset(y = top).padding(horizontal = 12.dp))
        }
    }
}
