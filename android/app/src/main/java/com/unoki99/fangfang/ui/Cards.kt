package com.unoki99.fangfang.ui

import com.unoki99.fangfang.foreign
import com.unoki99.fangfang.ZhMeaning
import androidx.compose.material.icons.outlined.Visibility
import com.unoki99.fangfang.tr
import androidx.compose.animation.core.Animatable
import kotlin.math.max
import androidx.compose.foundation.Canvas
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.VectorConverter
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.unoki99.fangfang.Player
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

// MARK: - 新詞

@Composable
fun NewDeckTab() {
    Store.rev
    val zh = Store.isZh
    val topicPref = if (zh) Prefs.zhTopic else Prefs.topic
    var topic by topicPref
    var menu by remember { mutableStateOf(false) }
    val queue = Store.newQueue(4, topic)
    LaunchedEffect(queue.firstOrNull()?.k) {
        // (設定 → 聲音: as many times as chosen)
        if (Prefs.autoPlay.value) queue.firstOrNull()?.audio?.let { Player.playTimes(it, Prefs.autoPlayTimes.value) }
    }
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("新詞"), extra = {
            Box {
                TextButton(onClick = { menu = true }) {
                    Icon(Icons.Rounded.Layers, null, tint = T.btnInk, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(4.dp))
                    Text((if (topic in -105..-101) FreqLevels.name(-100 - topic) else null)
                        ?: (Store.topics + Store.freqTopics).firstOrNull { it.id == topic }?.name?.take(if (zh) 12 else 10)
                        ?: (if (Store.lang == 1 || Store.isEn) Lang.listNames[Prefs.listNow.coerceIn(0, Lang.listNames.size - 1)] + "・" + tr("全部") else tr("全部")),
                        color = T.btnInk, style = ff(FF.Subheadline, FontWeight.SemiBold))
                }
                DropdownMenu(menu, { menu = false }, containerColor = T.fn) {
                    if (Store.lang == 1 || Store.isEn) {
                        Txt(tr("詞表"), ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                        Lang.listNames.forEachIndexed { i, n ->
                            DropdownMenuItem(text = { Text(n, color = if (Prefs.listNow == i) T.greenInk else T.glyph) },
                                onClick = { Store.setZhList(i); menu = false })
                        }
                        HorizontalDivider(color = T.fnEdge)
                        Txt(tr("等級"), ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                    }
                    DropdownMenuItem(text = { Text(if (Store.lang == 1) tr("全部（依等級）") else tr("全部（依常用度）"), color = if (topic == -1) T.greenInk else T.glyph) }, onClick = { topic = -1; menu = false })
                    for (t in Store.topics) {
                        if (zh && t.id == Store.topics.firstOrNull { it.id > Lang.charTopicBase }?.id) {
                            HorizontalDivider(color = T.fnEdge)
                            Txt(tr("漢字"), ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                        }
                        DropdownMenuItem(text = { Text(tr("{0}（{1}）", t.name, t.count), color = if (topic == t.id) T.greenInk else T.glyph) },
                            onClick = { topic = t.id; menu = false })
                    }
                    // 常用度: the whole dictionary's new words, in the five steps of the bars beside each word
                    HorizontalDivider(color = T.fnEdge)
                    Txt(tr("常用度（整本詞典）"), ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                    for (l in listOf(5, 4, 3, 2, 1)) DropdownMenuItem(
                        text = {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                FreqLevelBars(l, Store.lang)
                                Text(tr("{0}（{1}）", FreqLevels.name(l), FreqLevels.range(l)), color = if (topic == -100 - l) T.greenInk else T.glyph)
                            }
                        }, onClick = { topic = -100 - l; menu = false })
                    // 台語: the most common words / characters, 500 at a time
                    if (!zh) for (t in Store.freqTopics) {
                        if (t.id == Lang.freqWordBase || t.id == Lang.freqCharBase) {
                            HorizontalDivider(color = T.fnEdge)
                            Txt(if (t.id == Lang.freqWordBase) tr("常用詞（每組 {0} 個）", Lang.freqSize) else tr("常用字（每組 {0} 個）", Lang.freqSize),
                                ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                        }
                        DropdownMenuItem(text = { Text(t.name, color = if (topic == t.id) T.greenInk else T.glyph) }, onClick = { topic = t.id; menu = false })
                    }
                }
            }
        })
        BoxWithConstraints(Modifier.fillMaxSize()) {
            // a tablet, or a phone on its side (華語): the word's characters as small cards beside the big one
            val landscape = maxWidth > maxHeight
            val sides = queue.isNotEmpty() && (maxWidth >= 1100.dp || (landscape && maxWidth >= 560.dp))
            val tablet = maxWidth >= 1100.dp
            val sideW = if (maxWidth >= 1100.dp) 290.dp else ((maxWidth - 32.dp - 32.dp) * 0.27f)
            val small = maxHeight < 520.dp
            // a phone on its side: no counts, no buttons, no tab bar; just the cards
            val sideways = landscape && maxHeight < 520.dp
            var sideButtons by Prefs.sidewaysButtons
            SideEffect { UI.hideTabs = sideways }
            Row(Modifier.fillMaxSize().within(if (sides) 1260.dp else 560.dp, 800.dp).align(Alignment.TopCenter).padding(if (small) 10.dp else 16.dp),
                horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                if (sides) Column(Modifier.width(sideW).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CharSideColumn(queue.first(), 0, small, Modifier.fillMaxWidth().weight(1f))
                    // a tablet: write the whole word on the card
                    val top = queue.first()
                    if (tablet && Store.canWrite(top.h)) SoftButton(onClick = { UI.writeCard = top; UI.practice = Practice.WORD_WRITE },
                        Modifier.fillMaxWidth().heightIn(min = 44.dp)) { IconLabel(Icons.Rounded.Draw, tr("寫整個詞"), ff(FF.Subheadline)) }
                }
                // (zIndex: the big card goes over the side cards when it's swiped)
                Column(Modifier.weight(1f).fillMaxHeight().zIndex(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    if (!sideways) {
                        val lc = remember(Store.cards, Store.seenCount, Store.knownCount, Store.familiarCount, Store.unknownCount) { Store.listCounts() }
                        Txt(tr("已看 {0} / {1}　認識 {2}　熟悉 {3}　不熟 {4}", lc[0], Store.cards.size, lc[1], lc[3], lc[2]), ff(FF.Footnote), T.muted)
                        Spacer(Modifier.height(if (small) 6.dp else 12.dp))
                    }
                    if (queue.isEmpty()) {
                        Spacer(Modifier.weight(1f))
                        Txt(if (topic in -105..-101) tr("此級已看完！") else if (topic < 0) tr("全部看完！") else if (zh) tr("這個等級的詞都看過了！") else tr("此主題已看完！"), ff(FF.Title3), T.muted)
                        Spacer(Modifier.weight(1f))
                    } else Box(Modifier.weight(1f).fillMaxWidth()) {
                        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                            DeckArea(queue, onSwipe = { c, to -> Store.mark(c, to) }, undo = { Store.undo() }, down = true, buttons = !sideways || sideButtons)
                        }
                        // a phone on its side: a small button to bring the ✕ ↺ ✓ buttons out, or put them away
                        if (sideways) Box(Modifier.align(Alignment.BottomEnd).offset(x = 14.dp).size(32.dp).clip(CircleShape)
                            .background(T.bg.copy(alpha = 0.35f)).border(1.dp, T.fnEdge.copy(alpha = 0.6f), CircleShape)
                            .clickable { sideButtons = !sideButtons }, contentAlignment = Alignment.Center) {
                            Icon(if (sideButtons) Icons.Rounded.KeyboardArrowDown else Icons.Rounded.KeyboardArrowUp,
                                if (sideButtons) tr("收起按鈕") else tr("顯示按鈕"), tint = T.muted, modifier = Modifier.size(20.dp))
                        }
                    }
                }
                if (sides) CharSideColumn(queue.first(), 1, small, Modifier.width(sideW).fillMaxHeight())
            }
        }
    }
}

/** ← and → on a keyboard (the Windows program's window passes them here): the deck on screen swipes its top card,
 *  like its buttons. The deck showing last has them (a practice over 新詞: the practice's) */
object SwipeKeys {
    private val decks = mutableListOf<(Boolean) -> Unit>()
    fun add(h: (Boolean) -> Unit) { decks.add(h) }
    fun remove(h: (Boolean) -> Unit) { decks.remove(h) }
    /** ↓: 熟悉 (a deck that has it) */
    private val downs = mutableListOf<() -> Boolean>()
    fun addDown(h: () -> Boolean) { downs.add(h) }
    fun removeDown(h: () -> Boolean) { downs.remove(h) }
    fun down(): Boolean = downs.lastOrNull()?.invoke() ?: false
    /** true: a deck took it */
    fun arrow(right: Boolean): Boolean { val h = decks.lastOrNull() ?: return false; h(right); return true }
    /** ⇧: the top card's 詳細 opened, or closed when it's open; ⌫: the last card back (復原) */
    private val details = mutableListOf<() -> Unit>()
    private val undos = mutableListOf<() -> Unit>()
    fun addOthers(detail: () -> Unit, undo: (() -> Unit)?) { details.add(detail); undo?.let { undos.add(it) } }
    fun removeOthers(detail: () -> Unit, undo: (() -> Unit)?) { details.remove(detail); undo?.let { undos.remove(it) } }
    fun shift(): Boolean { if (decks.isEmpty()) return false; val h = details.lastOrNull() ?: return false; h(); return true }
    fun back(): Boolean { if (decks.isEmpty()) return false; val h = undos.lastOrNull() ?: return false; h(); return true }
    /** P: the top card's sound played */
    private val audios = mutableListOf<() -> String?>()
    fun addAudio(a: () -> String?) { audios.add(a) }
    fun removeAudio(a: () -> String?) { audios.remove(a) }
    fun play(): Boolean {
        if (decks.isEmpty()) return false
        val p = audios.lastOrNull()?.invoke() ?: return false
        com.unoki99.fangfang.Player.play(p); return true
    }
}

/** a stack plus its buttons. A swipe says what the word is marked (WordMark): right 認識, left 不熟 and, with `down`, down
 *  熟悉 */
@Composable
fun ColumnScope.DeckArea(cards: List<Card>, leftLabel: String = tr("不熟"), rightLabel: String = tr("認識"),
                         onSwipe: (Card, Int) -> Unit, down: Boolean = false, undo: (() -> Unit)? = null, buttons: Boolean = true,
                         face: (@Composable (Card) -> Unit)? = null, depth: Int = 3, keys: Boolean = true) {
    val scope = rememberCoroutineScope()
    val offset = remember { Animatable(Offset.Zero, Offset.VectorConverter) }
    val dens = LocalDensity.current.density
    var flying by remember { mutableStateOf(false) }
    // the top card drawn into a picture when it's swiped: it falls apart into little squares
    val picture = rememberGraphicsLayer()
    val bursts = remember { mutableStateListOf<CardBurst>() }
    var boxSize by remember { mutableStateOf(IntSize.Zero) }
    fun fly(c: Card, to: Int) {
        if (flying) return
        flying = true
        scope.launch {
            val at = offset.value
            val img = try { picture.toImageBitmap() } catch (_: Exception) { null }
            val b = CardBurst.make(c, img, boxSize, to, at, at.x / 18f / dens, dens)
            if (b != null) bursts.add(b)
            onSwipe(c, to)
            offset.snapTo(Offset.Zero)
            flying = false
            if (b == null) return@launch
            kotlinx.coroutines.delay((CardBurst.LIFE * 1000).toLong() + 100)
            bursts.remove(b)
        }
    }
    Box(Modifier.weight(1f).fillMaxWidth().heightIn(max = 680.dp).onSizeChanged { boxSize = it }) {
        // (詞典's card: one, none showing behind it)
        val shown = cards.take(depth)
        for (i in shown.indices.reversed()) {
            val card = shown[i]
            key(card.k) {
                val top = i == 0
                // (the next card moves up into place)
                val place by animateFloatAsState(i.toFloat(), spring(dampingRatio = 0.8f, stiffness = 500f), label = "stack")
                Box(Modifier.fillMaxSize().zIndex((10 - i).toFloat())
                    .graphicsLayer {
                        val s = 1f - place * 0.04f
                        scaleX = s; scaleY = s
                        translationY = place * 14 * density + if (top) offset.value.y else 0f
                        translationX = if (top) offset.value.x else 0f
                        rotationZ = if (top) offset.value.x / 18f / density else 0f
                    }
                    .then(if (top) Modifier.pointerInput(card.k) {
                        detectDragGestures(
                            onDragEnd = {
                                val w = offset.value.x / density; val h = offset.value.y / density
                                val low = down && h > abs(w) * 1.2f
                                if (low && h > 120) fly(card, WordMark.FAMILIAR)
                                else if (!low && abs(w) > 120) fly(card, if (w > 0) WordMark.KNOWN else WordMark.UNKNOWN) else scope.launch { offset.animateTo(Offset.Zero, androidx.compose.animation.core.spring(0.7f, 400f)) }
                            },
                            onDragCancel = { scope.launch { offset.animateTo(Offset.Zero) } },
                        ) { change, drag ->
                            change.consume()
                            scope.launch { offset.snapTo(offset.value + drag) }
                        }
                    } else Modifier)
                ) {
                    Box(if (top) Modifier.drawWithContent {
                        picture.record { this@drawWithContent.drawContent() }
                        drawLayer(picture)
                    } else Modifier) { if (face != null) face(card) else WordCard(card, top) }
                    if (top) {
                        val sw = (offset.value.x / dens / 140f).coerceIn(-1f, 1f)
                        val dy = offset.value.y / dens
                        val low = if (down && dy > abs(offset.value.x / dens) * 1.2f) dy else 0f
                        CardLight(sw, (low / 140f).coerceIn(0f, 1f))
                        Stamp(offset.value.x / dens, leftLabel, rightLabel, low)
                    }
                }
            }
        }
        if (bursts.isNotEmpty()) CardDust(bursts, Modifier.matchParentSize().zIndex(20f))
    }
    if (buttons) Spacer(Modifier.height(18.dp))
    if (buttons) cards.firstOrNull()?.let { top ->
        SwipeButtons(leftLabel, rightLabel, Store.canUndo, { fly(top, WordMark.UNKNOWN) }, { fly(top, WordMark.KNOWN) }, undo, if (down) { { fly(top, WordMark.FAMILIAR) } } else null)
    }
    // ← → on a keyboard: the top card, like the buttons (also when they're put away)
    val topNow = rememberUpdatedState(cards.firstOrNull())
    val flyNow = rememberUpdatedState<(Card, Int) -> Unit> { c, to -> fly(c, to) }
    // (詞典's card: not the arrow keys, which move in the search box there)
    if (keys) DisposableEffect(Unit) {
        val h: (Boolean) -> Unit = { right -> topNow.value?.let { flyNow.value(it, if (right) WordMark.KNOWN else WordMark.UNKNOWN) } }
        SwipeKeys.add(h)
        val low: () -> Boolean = { val c = topNow.value; if (down && c != null) { flyNow.value(c, WordMark.FAMILIAR); true } else false }
        SwipeKeys.addDown(low)
        // (⇧ 詳細 open / closed; ⌫ undo)
        val d: () -> Unit = {
            val top = topNow.value
            val open = UI.sheets.lastOrNull()
            if (open is Sheet.CardSheet) UI.closeSheet() else if (top != null) UI.open(Sheet.CardSheet(top))
        }
        val u = undo
        SwipeKeys.addOthers(d, u)
        // (P: the top card's sound)
        val a: () -> String? = { topNow.value?.audio }
        SwipeKeys.addAudio(a)
        onDispose { SwipeKeys.remove(h); SwipeKeys.removeDown(low); SwipeKeys.removeOthers(d, u); SwipeKeys.removeAudio(a) }
    }
}

@Composable
private fun BoxScope.Stamp(dx: Float, leftLabel: String, rightLabel: String, down: Float = 0f) {
    val right = dx > 0; val low = down > 0
    val amount = ((if (low) down else abs(dx)) / 110f).coerceIn(0f, 1f)
    if (amount < 0.02f) return
    Text(if (low) tr("熟悉") else if (right) rightLabel else leftLabel, style = ff(FF.Title, FontWeight.ExtraBold), color = if (low) T.familiarInk else if (right) T.knownInk else T.unknownInk,
        modifier = Modifier.align(Alignment.TopCenter).padding(top = 24.dp).graphicsLayer { alpha = amount; rotationZ = if (low) 0f else if (right) -10f else 10f }
            .background((if (low) T.familiarFill else if (right) T.knownFill else T.unknownFill).copy(alpha = 0.9f), RoundedCornerShape(12.dp))
            .border(3.dp, if (low) T.familiarEdge else if (right) T.knownEdge else T.unknownEdge, RoundedCornerShape(12.dp)).padding(horizontal = 16.dp, vertical = 6.dp))
}

/** the mark's glow from the side you swipe toward (down: 熟悉, 0 … 1) */
@Composable
private fun BoxScope.CardLight(swipe: Float, down: Float = 0f) {
    val low = down > 0
    val a = if (low) down else abs(swipe)
    if (a < 0.02f) return
    val color = if (low) T.familiarEdge else if (swipe > 0) T.knownEdge else T.unknownEdge
    Box(Modifier.matchParentSize().clip(RoundedCornerShape(28.dp)).drawWithContent {
        drawRect(if (low) Brush.verticalGradient(listOf(Color.Transparent, color.copy(alpha = 0.55f * a))) else Brush.horizontalGradient(
            if (swipe > 0) listOf(Color.Transparent, color.copy(alpha = 0.55f * a)) else listOf(color.copy(alpha = 0.55f * a), Color.Transparent)))
    }.border(3.dp, color.copy(alpha = 0.9f * a), RoundedCornerShape(28.dp)))
}

@Composable
fun SwipeButtons(leftLabel: String, rightLabel: String, canUndo: Boolean, onLeft: () -> Unit, onRight: () -> Unit, onUndo: (() -> Unit)?,
                 onDown: (() -> Unit)? = null) {
    Row(horizontalArrangement = Arrangement.spacedBy(if (onDown == null) 22.dp else 16.dp), verticalAlignment = Alignment.CenterVertically) {
        RoundAction(Icons.Rounded.Close, leftLabel, T.unknownFill, T.unknownEdge, T.unknownInk, onLeft)
        if (onUndo != null) {
            Box(Modifier.size(46.dp).clip(CircleShape).background(T.fn).border(2.dp, T.fnEdge, CircleShape).clickable(enabled = canUndo, onClick = onUndo),
                contentAlignment = Alignment.Center) {
                Icon(Icons.AutoMirrored.Rounded.Undo, tr("復原"), tint = if (canUndo) T.oliveInk else T.fnEdge)
            }
        }
        // (熟悉: as small as ↺)
        if (onDown != null) Box(Modifier.size(46.dp).clip(CircleShape).background(T.familiarFill).border(2.dp, T.familiarEdge, CircleShape).clickable(onClick = onDown),
            contentAlignment = Alignment.Center) { Icon(Icons.Outlined.Visibility, tr("熟悉"), tint = T.familiarInk) }
        RoundAction(Icons.Rounded.Check, rightLabel, T.knownFill, T.knownEdge, T.knownInk, onRight)
    }
}

@Composable
private fun RoundAction(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, fill: Color, edge: Color, ink: Color, onClick: () -> Unit) {
    Column(Modifier.size(68.dp).clip(CircleShape).background(fill).border(2.dp, edge, CircleShape).clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Icon(icon, label, tint = ink, modifier = Modifier.size(26.dp))
        Txt(label, ff(FF.Caption2, FontWeight.Bold), ink)
    }
}

/** The big swipeable card: 漢字, romanization, 方音, audio, meanings and two examples. */
@Composable
fun WordCard(card: Card, isTop: Boolean) {
    val rom = Prefs.rom.value; val place = Prefs.place.value
    val hide = Prefs.hideMeaning.value
    var revealed by remember { mutableStateOf(false) }
    val tk = textKey()
    val dict = Store.dict
    Column(Modifier.fillMaxSize().clip(RoundedCornerShape(28.dp)).background(T.fn).border(2.dp, T.keyEdge, RoundedCornerShape(28.dp))
        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { revealed = !revealed }.padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            val h = remember(card.k, tk, dict) { Store.cardHan(card, place, T.blueInk.argbInt()).annotated() }
            Txt(h, sz(if (card.h.cpCount > 3) 44f else 60f, FontWeight.Medium), T.blueInk, Modifier.weight(1f), maxLines = 1)
            CardChips(card, place)
        }
        val hideReading = Prefs.hideReading.value && !revealed
        Row(verticalAlignment = Alignment.CenterVertically) {
            // 設定 → 卡片先隱藏讀音: tap the card to see it
            if (hideReading) Txt(tr("顯示讀音"), ff(FF.Subheadline), T.muted, Modifier.weight(1f))
            else Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Txt(remember(card.k, tk, dict) { Store.cardRom(card, rom, place).annotated() }, lat(26f), T.readingInk)
                if (TwRom.line) Txt(remember(card.k, tk, dict) { Store.cardZy(card, place).annotated() }, sz(18f), T.purpleInk)
                val also = Store.alsoSaid(card, rom, place).firstOrNull()
                if (also != null) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    PlaceChip(tr("也講")); Txt(also.first, lat(15f), T.readingInk.copy(alpha = 0.85f))
                } else card.o?.firstOrNull()?.let { o ->
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Chip(o.l); Txt(TwRom.of(o.r, o.z, rom), lat(15f), T.readingInk.copy(alpha = 0.85f))
                    }
                }
            }
            card.audio?.let { PlayButton(it, 44.dp) }
        }
        Box(Modifier.fillMaxWidth().height(2.dp).background(T.fnEdge))
        if (hide && !revealed) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { Txt(tr("顯示意思"), ff(FF.Headline), T.muted) }
        } else {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                // 華語: the 詞類 (from the word lists), and the English meanings if they're the main ones
                val ze = if (card.isZh && Lang.charOf(card.k) == null) Store.zh?.entry(card.k) else null
                if (ze != null && ze.pos.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { for (p in ze.pos) Chip(p) }
                Prefs.zhEnglish.value; Prefs.zhMeaningPair.value; Prefs.twEnglish.value; Prefs.hakEnglish.value      // (drawn again when 設定 changes)
                val ens = if (Lang.charOf(card.k) == null) Store.englishMeanings(card) else null
                val exs = card.cardExamples.take(if (ens == null && Lang.kind(card.k) != 1) 2 else 1)
                // 瑞典語 / 英語: the Chinese meaning (中, or 中≈ guessed from the English) beside the English ones, as in the
                // dictionary (英語: its Swedish words a third column)
                val zhP = setOf("中", "中≈")
                val svSplit = ens == null && Store.isSv && Lang.charOf(card.k) == null && card.d.any { it.p in zhP || it.p == "瑞" }
                if (card.isZh && ZhCardMeanings(card, 4)) {}
                else if (ens != null) EnglishList(ens, max = 5, maxLines = 1, style = ff(FF.Body))
                else if (svSplit) {
                    val zhD = card.d.filter { it.p in zhP }
                    val zhItems = zhD.flatMap { d -> d.t.split("、", "；").map { it.trim() }.filter { it.isNotEmpty() } }.take(4)
                    val svItems = card.d.filter { it.p == "瑞" }.flatMap { d -> d.t.split("、").map { it.trim() }.filter { it.isNotEmpty() } }.take(4)
                    val enItems = card.d.filter { it.p !in zhP && it.p != "瑞" && it.t.isNotEmpty() }.map { it.t }.take(4)
                    MeaningsOverview(zhItems.withIndex().map { (i, t) -> Pair(i + 1, t) }, zhD.firstOrNull()?.p ?: tr("中"), enItems, sv = svItems)
                } else {
                    for ((i, d) in card.d.take(3).withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        NumBadge(i + 1)
                        if (d.p.isNotEmpty()) Chip(d.p)
                        Txt(shownDef(card.k, i, d.t), ff(FF.Body), T.glyph, maxLines = if (exs.size > 1) 2 else 3)
                    }
                    if (card.d.size > 3) Txt(tr("還有 {0} 個意思", card.d.size - 3), ff(FF.Caption), T.muted)
                }
                for ((n, x) in exs) Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        PlayButton(Audio.examplePath(x.n), 28.dp)
                        if (card.d.size > 1) NumBadge(n)
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Txt(remember(card.k, x.n, tk, dict) { Store.exampleHan(card, x, place, T.blueInk.argbInt()).annotated() }, ff(FF.Body), T.blueInk, maxLines = 2)
                        if (!hideReading) Txt(remember(card.k, x.n, tk, dict) { Store.exampleRom(card, x, rom, place).annotated() }, lat(15f), T.readingInk, maxLines = 2)
                        Txt(x.z, ff(FF.Footnote), T.muted, maxLines = 2)
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            Row(Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.08f)).border(1.dp, Color.White.copy(alpha = 0.25f), CircleShape)
                .clickable { UI.open(Sheet.CardSheet(card)) }.padding(horizontal = 12.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.MenuBook, null, tint = T.greenInk, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(5.dp))
                Txt(tr("詳細"), ff(FF.Footnote, FontWeight.SemiBold), T.greenInk)
            }
        }
    }
}

/** 白/文/俗, 替, 臺華共同, and the place when its reading is shown */
@Composable
fun CardChips(card: Card, place: Int) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        RegChip(card.g)
        if (card.s == 1) Chip(tr("替"), T.rust, T.rustEdge, T.rustInk)
        card.t?.let { Chip(it, T.fn, T.fnEdge, T.muted) }
        if (Store.cardDiffers(card, place) && place < Store.places.size && place >= 0) {
            PlaceChip(Store.places[place].take(2))
            if (Store.isGuessed(card, place)) Chip(tr("推測"), T.fn, T.fnEdge, T.muted)
        }
    }
}

/** 詳細 / a word from the lists: the dictionary entry (the card's own details until the dictionary has loaded) */
@Composable
fun CardSheetRoot(card: Card) {
    if (card.isZh) {
        // a character card: the dictionary entry of the character read that way (with its 《重編國語辭典修訂本》 meanings)
        val ch = Lang.charOf(card.k)
        ZhGate { z ->
            val k = if (ch != null) z.entryForChar(ch, card.z)?.k else card.k
            if (k != null) ZhEntrySheetRoot(z, k) else CardDetail(card)
        }
        return
    }
    LaunchedEffect(Unit) { Store.loadDict() }
    val d = Store.dict
    if (d != null && (d.raw.defs.m[card.k] != null || d.baseKeys.contains(card.k))) EntrySheetRoot(d, card.k)
    else CardDetail(card)
}

@Composable
private fun CardDetail(card: Card) {
    val rom = Prefs.rom.value; val place = Prefs.place.value
    Store.rev
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { UI.closeSheet() }) { Text(tr("完成"), color = T.btnInk) }
            Spacer(Modifier.weight(1f)); BarButtons(settings = false)
        }
        Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Panel {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(card.h, sz(44f, FontWeight.Medium), T.blueInk, Modifier.weight(1f))
                    CardChips(card, place)
                    card.audio?.let { PlayButton(it, 40.dp) }
                }
                Txt(Store.cardRom(card, rom, place).annotated(), lat(24f), T.readingInk)
                if (TwRom.line) Txt(Store.cardZy(card, place).annotated(), sz(17f), T.purpleInk)
                for (o in card.o ?: emptyList()) OtherRow(o.l, TwRom.of(o.r, o.z, rom), com.unoki99.fangfang.engine.EngineSettings.hongim(o.z))
                Txt(when (Store.status(card)) { 1 -> tr("認識"); WordMark.FAMILIAR -> tr("熟悉（連續答對 {0} 次）", Store.streak(card)); 2 -> tr("不熟（連續答對 {0} 次）", Store.streak(card)); else -> tr("未看過") }, ff(FF.Caption), T.muted)
            }
            for ((i, d) in card.d.withIndex()) Panel {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { NumBadge(i + 1); if (d.p.isNotEmpty()) Chip(d.p); Txt(shownDef(card.k, i, d.t), ff(FF.Body), T.glyph) }
                for (x in d.x) Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    PlayButton(Audio.examplePath(x.n), 28.dp)
                    Column {
                        Txt(Store.exampleHan(card, x, place, T.glyph.argbInt()).annotated(), ff(FF.Body))
                        Txt(Store.exampleRom(card, x, rom, place).annotated(), lat(15f), T.readingInk)
                        Txt(x.z, ff(FF.Footnote), T.muted)
                    }
                }
            }
            if (card.t == "臺華共同") Txt(tr("臺華共同詞，意思同華語"), ff(FF.Footnote), T.muted)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                ProminentButton(onClick = { Store.mark(card, false, false); UI.closeSheet() }, Modifier.weight(1f), T.rustEdge) { IconLabel(Icons.Rounded.Close, tr("不熟")) }
                ProminentButton(onClick = { Store.mark(card, WordMark.FAMILIAR, false); UI.closeSheet() }, Modifier.weight(1f), T.oliveEdge) { IconLabel(Icons.Outlined.Visibility, tr("熟悉")) }
                ProminentButton(onClick = { Store.mark(card, true, false); UI.closeSheet() }, Modifier.weight(1f), T.greenEdge) { IconLabel(Icons.Rounded.Check, tr("認識")) }
            }
            Spacer(Modifier.height(40.dp))
        }
    }
}

/** one row in the 不熟 / 認識 lists */
@Composable
fun WordRow(card: Card, streak: Int? = null, goal: Int = 3) {
    val rom = Prefs.rom.value; val place = Prefs.place.value
    val tk = textKey()
    val dict = Store.dict
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(card.h, ff(FF.Title3, FontWeight.Medium), T.blueInk)
                Txt(remember(card.k, tk, dict) { Store.cardRom(card, rom, place).annotated() }, lat(16f), T.readingInk, maxLines = 1)
                if (TwRom.line) Txt(remember(card.k, tk, dict) { Store.cardZy(card, place).annotated() }, ff(FF.Footnote), T.purpleInk, maxLines = 1)
            }
            Txt(Store.practiceMeaning(card).second, ff(FF.Footnote), T.muted, maxLines = 1)   // (主要解釋 = 英文: the English here too)
        }
        if (Store.status(card) == WordMark.FAMILIAR) { Chip(tr("熟悉"), T.familiarFill, T.familiarEdge, T.familiarInk); Spacer(Modifier.width(8.dp)) }
        if (streak != null) Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            for (i in 0 until goal) Box(Modifier.size(7.dp).background(if (i < streak) T.greenInk else T.fnEdge, CircleShape))
        }
    }
}

private fun matches(c: Card, q: String): Boolean {
    if (q.isEmpty()) return true
    val l = q.lowercase()
    return c.h.contains(q) || c.r.any { it.lowercase().contains(l) } || c.d.any { it.t.contains(q) }
}

// MARK: - 不熟

@Composable
fun UnknownTab() {
    Store.rev
    val goal = Prefs.goal.value
    var query by remember { mutableStateOf("") }
    // the words of the 練習範圍 (all of 不熟 when none is chosen)
    val all = Store.practiceCards
    // the words learned in practice whose review time has come (they're asked first in 開始練習 / 例句填空)
    val due = Store.dueCards
    val list = all.filter { matches(it, query) }
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("不熟"))
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(0.dp)) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    // how it's going: today, the last 7 days, where the words are; 要複習
                    PracticeStatsCard(Store.allDueCards.size, onStats = { UI.practice = Practice.STATS }) { hand -> UI.practice = if (hand) Practice.REVIEW_WRITE else Practice.REVIEW }
                    TodayPanel()
                    class PT(val title: String, val icon: androidx.compose.ui.graphics.vector.ImageVector, val enabled: Boolean, val p: Practice?, val ink: androidx.compose.ui.graphics.Color)
                    PracticeScopeMenu()
                    // 開始練習 and the handwriting ones here; every game behind one button (遊戲), chosen from a grid with
                    // what each does; 遊戲 and 怎麼練習 across the whole width
                    // 瑞典語: nothing to handwrite; spelling, the forms, and en or ett instead (開始練習 is 今天要學的詞's 練習)
                    val any = all.isNotEmpty() || due.isNotEmpty()
                    val tiles = if (Store.lang == 5) listOf(
                        PT(tr("拼寫"), Icons.Rounded.Keyboard, any, Practice.SV_SPELL, T.blueInk),
                        PT(tr("變化"), Icons.Rounded.AccountTree, true, Practice.SV_FORMS, T.oliveInk),
                        PT(tr("en 或 ett"), Icons.Rounded.SwapHoriz, all.isNotEmpty(), Practice.SV_GENDER, T.pinkInk),
                        PT(tr("語法課程"), Icons.Rounded.Map, true, null, T.greenInk),
                    ) else listOfNotNull(
                        PT(tr("開始練習"), Icons.Rounded.School, all.isNotEmpty() || due.isNotEmpty(), Practice.STUDY, T.greenInk),
                        // (瑞典語: no characters to write)
                        PT(tr("手寫練習"), Icons.Rounded.Gesture, !Store.isSv, Practice.HANDWRITING, T.blueInk),
                        PT(tr("自由寫字"), Icons.Rounded.GridOn, !Store.isSv, Practice.FREE_WRITING, T.oliveInk),
                        // (華語: 四字格 from their meaning)
                        if (Store.lang == 1) PT(tr("四字格手寫"), Icons.Rounded.GridView, Store.zh != null, Practice.IDIOM_WRITE, T.pinkInk)
                        // (台語: 數字練習 in the tile 華語 has 四字格 in: 白 / 文 and sums in spelling)
                        else if (Store.lang == 0) PT(tr("數字練習"), Icons.Rounded.Pin, Store.dict != null, Practice.NUMBERS, T.pinkInk) else null,
                        if (GrammarCourse.has(Store.lang)) PT(tr("語法課程"), Icons.Rounded.Map, true, null, T.greenInk) else null,
                    )
                    class G(val title: String, val text: String, val icon: androidx.compose.ui.graphics.vector.ImageVector, val enabled: Boolean, val p: Practice)
                    val games = if (Store.lang == 5) listOf(
                        G("en / ett", tr("落地前選 en 或 ett"), Icons.Rounded.SwapHoriz, true, Practice.SV_GENDER_GAME),
                        G(tr("拼複合詞"), tr("拼出複合詞"), Icons.Rounded.Extension, true, Practice.SV_BUILD),
                        G(tr("例句填空"), tr("選出空格的詞"), Icons.Rounded.Rule, true, Practice.BLANKS),
                        G(tr("排句子"), tr("依意思排列"), Icons.Rounded.ViewModule, all.isNotEmpty(), Practice.SCRAMBLE),
                        G(tr("翻牌配對"), tr("配對詞與意思"), Icons.Rounded.GridView, all.size > 1, Practice.MEMORY),
                        G(tr("掉下來的詞"), tr("落地前點對的答案"), Icons.Rounded.SportsEsports, all.size > 3, Practice.FALLING),
                        G(tr("滑卡練習"), tr("右滑會・左滑不會"), Icons.Rounded.Swipe, any, Practice.SWIPE),
                        G(tr("詞龍"), tr("用最後一個字母接龍"), Icons.Rounded.Link, true, Practice.DRAGON),
                        G(tr("一起玩"), tr("多人輪流答題"), Icons.Rounded.Groups, any, Practice.COOP),
                    ) else listOfNotNull(
                        G(tr("滑卡練習"), tr("右滑會・左滑不會"), Icons.Rounded.Swipe, all.isNotEmpty() || due.isNotEmpty(), Practice.SWIPE),
                        G(tr("例句填空"), tr("選出空格的詞"), Icons.Rounded.Rule, (all + due).any { Store.blanks(it).isNotEmpty() }, Practice.BLANKS),
                        G(tr("排句子"), tr("依意思排列例句"), Icons.Rounded.ViewModule, all.isNotEmpty(), Practice.SCRAMBLE),
                        G(tr("看字排讀音"), tr("依漢字排列讀音"), Icons.Rounded.MenuBook, all.isNotEmpty() && !Store.isSv, Practice.READING),
                        if (Store.isJa) G(tr("助詞練習"), tr("選出缺少的助詞"), Icons.Rounded.Extension, true, Practice.JA_PARTICLES)
                        else G(tr("聲調練習"), tr("聽音選聲調"), Icons.Rounded.GraphicEq, !Store.isHak && !Store.isSv, Practice.TONES),
                        if (Store.isJa) null else G(tr("聲調色球"), tr("聽音點聲調球"), Icons.Rounded.BubbleChart, !Store.isSv, Practice.TONE_GAME),
                        G(tr("翻牌配對"), tr("配對漢字與讀音"), Icons.Rounded.GridView, all.size > 1, Practice.MEMORY),
                        G(tr("掉下來的字"), tr("落地前點對的答案"), Icons.Rounded.SportsEsports, Store.practiceCards.size > 3, Practice.FALLING),
                        G(tr("詞龍"), if (Store.isSv) tr("接龍：用上一個詞最後一個字母開頭接下去，一直玩到你接不下去；也可以和別人一起玩。") else tr("接龍：用上一個詞最後一個字開頭接下去，一直玩到你接不下去；也可以和別人一起玩。"), Icons.Rounded.Link, true, Practice.DRAGON),
                        G(tr("一起玩"), tr("兩個人以上輪流答題（用房間代碼連線）：輪到你的時候，詞只出現在別人的畫面上，他們給你提示、看你答得對不對。"), Icons.Rounded.Groups, all.isNotEmpty() || due.isNotEmpty(), Practice.COOP),
                    )
                    var help by remember { mutableStateOf(false) }
                    var gamesOpen by remember { mutableStateOf(false) }
                    // the ways to practise, each in its own colour (two to a row; one left alone takes the whole row);
                    // 怎麼練習 the small ? beside the heading
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Txt(tr("練習"), ff(FF.Headline, FontWeight.Bold), T.glyph, Modifier.weight(1f).padding(start = 4.dp))
                        GlassCircle(Icons.Rounded.QuestionMark, tr("怎麼練習"), size = 30.dp) { help = true }
                    }
                    val all5 = tiles + PT(tr("遊戲"), Icons.Rounded.SportsEsports, true, Practice.STUDY, T.purpleInk)
                    TileRows(all5.size, 2) { i, m ->
                        val t = all5[i]
                        ShineTile(t.title, t.icon, t.ink, m, enabled = t.enabled) { if (i == all5.size - 1) gamesOpen = true else if (t.p == null) CourseUI.open(CourseUI.Page.Course()) else UI.practice = t.p }
                    }
                    if (gamesOpen) AlertDialog(onDismissRequest = { gamesOpen = false }, containerColor = T.bg,
                        confirmButton = { TextButton(onClick = { gamesOpen = false }) { Text(tr("完成"), color = T.btnInk) } },
                        title = { Txt(tr("遊戲"), ff(FF.Headline, FontWeight.SemiBold), T.glyph) },
                        text = {
                            Column(Modifier.dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                for (row in games.chunked(2)) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.height(IntrinsicSize.Max)) {
                                    for (g in row) Column(Modifier.weight(1f).fillMaxHeight()
                                        .glass(RoundedCornerShape(20.dp), if (g.enabled) T.btnEdge else null)
                                        .clickable(enabled = g.enabled) { gamesOpen = false; UI.practice = g.p }.padding(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Icon(g.icon, null, tint = if (g.enabled) T.btnInk else T.muted)
                                        Txt(g.title, ff(FF.Headline, FontWeight.SemiBold), if (g.enabled) T.glyph else T.muted)
                                        Txt(g.text, ff(FF.Caption), T.muted)
                                    }
                                    if (row.size == 1) Spacer(Modifier.weight(1f))
                                }
                            }
                        })
                    if (help) PracticeHelp(goal) { help = false }
                    SearchField(query, { query = it }, tr("搜尋"), fontSize = androidx.compose.ui.unit.TextUnit(16f, androidx.compose.ui.unit.TextUnitType.Sp))
                    if (query.isEmpty()) Column { CourseLearningSection() }
                    SectionTitle(if (Store.practiceName == tr("全部不熟的詞")) tr("不熟的詞（{0}）", Store.learnCount)
                        else tr("{0}・不熟的詞（{1}／{2}）", Store.practiceName, all.size, Store.learnCount))
                }
            }
            if (list.isEmpty()) item { Txt(if (query.isEmpty()) tr("還沒有不熟的詞") else tr("找不到。"), ff(FF.Body), T.muted, Modifier.padding(8.dp)) }
            items(list, key = { "u|" + it.k }) { c ->
                SwipeRow(start = Pair(tr("認識"), T.greenEdge), end = Pair(tr("移回新詞"), T.oliveEdge),
                    onStart = { Store.mark(c, true, false) }, onEnd = { Store.forget(c) }, onClick = { UI.open(Sheet.CardSheet(c)) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (Store.isInToday(c.k)) Icon(Icons.Rounded.CalendarMonth, tr("今天要學的詞"), tint = T.blueInk, modifier = Modifier.padding(start = 10.dp).size(16.dp))
                        Box(Modifier.weight(1f)) { WordRow(c, Store.streak(c), goal) }
                    }
                }
                RowDivider()
            }
        }
    }
}

// MARK: - 認識

/** 認識: known words (a list, or reviewed as cards: swiping left sends a word back to 不熟); 練習中: the words learned in
 *  practice that their reviews haven't made sure of yet; 學習進度 */
@Composable
fun KnownTab() {
    Store.rev
    // (the page stays when the word list (HSK ⇄ TOCFL) or the theme changes)
    var mode by rememberKept("known.tab") { 0 }
    var sub by rememberKept("known.sub") { 0 }
    var reviewKeys by remember { mutableStateOf<List<String>>(emptyList()) }
    var pos by remember { mutableIntStateOf(0) }
    var query by remember { mutableStateOf("") }
    /** 列表: 0 全部, 1 認識, 3 熟悉 */
    var which by rememberKept("known.which") { 0 }
    // (認識's words: not the ones still 練習中)
    val known = Store.knownCards.filter { !Store.isLearning(it.k) }
    fun shuffle() { reviewKeys = known.map { it.k }.shuffled(); pos = 0 }
    LaunchedEffect(Unit) { if (reviewKeys.isEmpty()) shuffle() }
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("認識"))
        val levels = if (Store.isZh) Store.topics.isNotEmpty() else Store.freqTopics.isNotEmpty()
        Segmented(listOfNotNull(0 to tr("認識"), 1 to tr("練習中"), if (levels) 2 to tr("學習進度") else null, if (GrammarCourse.has(Store.lang)) 3 to tr("語法") else null), mode, { mode = it }, Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
        if (mode == 0) Segmented(listOf(0 to tr("列表"), 1 to tr("卡片複習")), sub, { sub = it }, Modifier.align(Alignment.CenterHorizontally).widthIn(max = 420.dp).padding(horizontal = 16.dp).padding(bottom = 6.dp))
        if (mode == 3 && GrammarCourse.has(Store.lang)) CourseKnownList()
        else if (mode == 2) HSKProgressList()
        else if (mode == 1) LearningList(query) { query = it }
        else if (sub == 1) {
            val cards = ArrayList<Card>()
            if (pos < reviewKeys.size) for (k in reviewKeys.subList(pos, reviewKeys.size)) {
                val c = Store.cardFor(k)
                if (c != null && WordMark.knows(Store.status(c)) && !Store.isLearning(k)) cards.add(c)
                if (cards.size == 4) break
            }
            Column(Modifier.fillMaxSize().within(560.dp, 800.dp).align(Alignment.CenterHorizontally).padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Txt(if (known.isEmpty()) "" else "${minOf(pos, reviewKeys.size)} / ${reviewKeys.size}", ff(FF.Footnote), T.muted)
                Spacer(Modifier.height(12.dp))
                if (cards.isEmpty()) {
                    Spacer(Modifier.weight(1f))
                    Txt(if (known.isEmpty()) tr("還沒有認識的詞") else tr("複習完成！"), ff(FF.Body), T.muted)
                    if (known.isNotEmpty()) { Spacer(Modifier.height(12.dp)); ProminentButton(onClick = { shuffle() }) { Text(tr("再複習一次")) } }
                    Spacer(Modifier.weight(1f))
                } else DeckArea(cards, tr("不熟"), tr("記得"), onSwipe = { card, to ->
                    if (to == WordMark.UNKNOWN) Store.mark(card, false, false)
                    val i = reviewKeys.subList(pos, reviewKeys.size).indexOf(card.k)
                    pos = if (i >= 0) pos + i + 1 else pos + 1
                })
            }
        } else {
            val n3 = known.count { Store.status(it) == WordMark.FAMILIAR }
            val list = known.filter { (which == 0 || n3 == 0 || Store.status(it) == which) && matches(it, query) }
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
                item {
                    SearchField(query, { query = it }, tr("搜尋"))
                    if (n3 > 0) Segmented(listOf(0 to tr("全部 {0}", known.size), WordMark.KNOWN to tr("認識 {0}", known.size - n3), WordMark.FAMILIAR to tr("熟悉 {0}", n3)), which, { which = it }, Modifier.padding(top = 8.dp))
                    SectionTitle(tr("認識的詞（{0}）", list.size))
                }
                items(list, key = { "k|" + it.k }) { c ->
                    SwipeRow(start = null, end = Pair(tr("不熟"), T.rustEdge), onEnd = { Store.mark(c, false, false) }, onClick = { UI.open(Sheet.CardSheet(c)) }) {
                        WordRow(c)
                    }
                    RowDivider()
                }
            }
        }
    }
}

/** 練習中: learned in practice, still coming back for reviews; the soonest first */
@Composable
private fun LearningList(query: String, onQuery: (String) -> Unit) {
    val srs = Store.progress.srs
    val all = Store.knownCards.filter { Store.isLearning(it.k) }.sortedBy { srs[it.k]?.firstOrNull() ?: 0.0 }
    val now = System.currentTimeMillis() / 1000.0
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
        item {
            SearchField(query, onQuery, tr("搜尋"))
            SectionTitle(tr("練習中的詞（{0}）", all.size))
            if (all.isEmpty()) Txt(tr("還沒有複習中的詞"), ff(FF.Body), T.muted, Modifier.padding(8.dp))
        }
        items(all.filter { matches(it, query) }, key = { "l|" + it.k }) { c ->
            SwipeRow(start = null, end = Pair(tr("不熟"), T.rustEdge), onEnd = { Store.mark(c, false, false) }, onClick = { UI.open(Sheet.CardSheet(c)) }) {
                Row(Modifier.padding(end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) { WordRow(c) }
                    // (when it comes back for a review)
                    val days = Math.ceil(((srs[c.k]?.firstOrNull() ?: 0.0) - now) / 86_400).toInt()
                    Txt(if (days <= 0) tr("今天複習") else tr("{0} 天後複習", days), ff(FF.Caption), if (days <= 0) T.rustInk else T.muted)
                }
            }
            RowDivider()
        }
    }
}

/** one practice button in 不熟 (half the width, the soft green) */
@Composable
fun PracticeTile(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, enabled: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Row(modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).background(if (enabled) T.btn else T.fn.copy(alpha = 0.6f))
        .border(1.5.dp, if (enabled) T.btnEdge else T.fnEdge, RoundedCornerShape(12.dp)).clickable(enabled = enabled, onClick = onClick)
        .padding(horizontal = 8.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = if (enabled) T.btnInk else T.muted, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Txt(title, ff(FF.Subheadline, FontWeight.SemiBold), if (enabled) T.btnInk else T.muted, maxLines = 1)
    }
}

/** 不熟 → 怎麼練習: what each way of practising does, one box each */
@Composable
private fun PracticeHelp(goal: Int, close: () -> Unit) {
    val items = buildList {
        add(tr("今天要學的詞") to tr("App 每天幫你選的詞。"))
        add(tr("開始練習") to tr("連續答對 {0} 次即學會", goal))
        add(tr("滑卡練習") to tr("右滑會・左滑不會", goal))
        add(tr("例句填空") to tr("例句填空"))
        add(tr("寫字題") to tr("開始練習和今天要學的詞裡也有寫字題：看意思和讀音，一個字一個字把整個詞寫出來，按「對答案」以後自己說寫對了沒有。可以在「設定 → 卡片與練習」關掉。"))
        add(tr("排句子") to tr("依華語意思排列例句"))
        add(tr("看字排讀音") to tr("依漢字排列讀音"))
        add(tr("聲調練習") to tr("聽音選聲調"))
        add(tr("翻牌配對") to tr("配對漢字與讀音"))
        add(tr("聲調色球") to tr("聽音點聲調球"))
        add(tr("自由寫字") to tr("打一句話，字會出現在格子裡，可以照著寫；格子的大小用上面的滑桿調。"))
        add(tr("手寫練習") to (if (Store.isZh) tr("選要寫的字（不熟的漢字、HSK／TOCFL 的漢字等級、認識的漢字或自己打的字），") else tr("選要寫的字（不熟的詞的字、認識的詞的字或自己打的字），")) + tr("看字、讀音和意思，用手指或觸控筆在格子裡寫。「描字」會在格子裡放一個淡淡的字，藥水條顯示描得多像；點上面的字看有這個字的詞，打勾表示這個字會了。"))
        if (Store.lang == 1) add(tr("四字格手寫") to tr("看意思寫成語"))
        add(tr("練習範圍") to tr("只練一個等級（或一組）的不熟的詞或字。"))
    }
    AlertDialog(onDismissRequest = close, containerColor = T.bg,
        confirmButton = { TextButton(onClick = close) { Text(tr("完成"), color = T.btnInk) } },
        title = { Txt(tr("怎麼練習"), ff(FF.Headline, FontWeight.SemiBold), T.glyph) },
        text = {
            Column(Modifier.dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                for ((t, x) in items) Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.7f))
                    .border(1.dp, T.fnEdge, RoundedCornerShape(14.dp)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Txt(t, ff(FF.Headline, FontWeight.SemiBold), T.glyph)
                    Txt(x, ff(FF.Subheadline), T.muted)
                }
            }
        })
}

// MARK: - the characters of the word beside the card (tablet, or a phone on its side)

/** the side cards of a word's characters: the 1st, 3rd, 5th… on the left (side 0), the 2nd, 4th, 6th… on the right */
@Composable
private fun CharSideColumn(word: Card, side: Int, small: Boolean, modifier: Modifier) {
    val cards = remember(word.k, Store.rev) { sideCards(word) }
    Column(modifier.padding(top = if (small) 22.dp else 32.dp), verticalArrangement = Arrangement.spacedBy(if (small) 10.dp else 16.dp)) {
        for ((i, c) in cards.withIndex()) if (i % 2 == side) key(word.k + "|" + c.k) {
            CharSideSwipe(c, small, Modifier.fillMaxWidth().height(if (small) 140.dp else 210.dp))
        }
    }
}

/** a side card you can swipe: right = 認識, left = 不熟 (the character card); it flies off and comes back, as it's
 *  part of the word on the big card (which stays until that one is swiped) */
@Composable
private fun CharSideSwipe(card: Card, small: Boolean, modifier: Modifier) {
    val scope = rememberCoroutineScope()
    val offset = remember { Animatable(Offset.Zero, Offset.VectorConverter) }
    val shown = remember { Animatable(1f) }
    val dens = LocalDensity.current.density
    var flying by remember { mutableStateOf(false) }
    val ch = Lang.charOf(card.k) ?: card.h
    fun fly(to: Int) {
        if (flying) return
        flying = true
        scope.launch {
            offset.animateTo(if (to == WordMark.FAMILIAR) Offset(offset.value.x, 1600f) else Offset(if (to == WordMark.KNOWN) 1600f else -1600f, offset.value.y + 60f), tween(220))
            // 華語: the character card; 台語: the character's own dictionary word (read as in the big card's word)
            if (Lang.charOf(card.k) != null) Store.setCharMark(ch, to) else Store.mark(card, to, undoable = false)
            offset.snapTo(Offset.Zero); shown.snapTo(0f)
            shown.animateTo(1f, androidx.compose.animation.core.spring(0.7f, 300f))
            flying = false
        }
    }
    Box(modifier.graphicsLayer {
        translationX = offset.value.x; translationY = offset.value.y
        rotationZ = offset.value.x / 22f / density
        val k = 0.85f + 0.15f * shown.value
        scaleX = k; scaleY = k; alpha = shown.value
    }.pointerInput(card.k) {
        detectDragGestures(
            onDragEnd = {
                val w = offset.value.x / density; val h = offset.value.y / density
                val low = h > abs(w) * 1.2f
                if (low && h > 90) fly(WordMark.FAMILIAR) else if (!low && abs(w) > 90) fly(if (w > 0) WordMark.KNOWN else WordMark.UNKNOWN) else scope.launch { offset.animateTo(Offset.Zero, androidx.compose.animation.core.spring(0.7f, 400f)) }
            },
            onDragCancel = { scope.launch { offset.animateTo(Offset.Zero) } },
        ) { change, drag -> change.consume(); scope.launch { offset.snapTo(offset.value + drag) } }
    }) {
        CharSideCard(card, small)
        CardLight((offset.value.x / dens / 110f).coerceIn(-1f, 1f), if (offset.value.y > abs(offset.value.x) * 1.2f) (offset.value.y / dens / 90f).coerceIn(0f, 1f) else 0f)
        // write this character (手寫練習), then back to the cards
        Box(Modifier.align(Alignment.BottomEnd).padding(if (small) 8.dp else 12.dp).size(if (small) 32.dp else 38.dp).clip(CircleShape)
            // (quiet: see-through, in the theme's own colours)
            .background(T.bg.copy(alpha = 0.35f)).border(1.dp, T.fnEdge.copy(alpha = 0.6f), CircleShape)
            .clickable {
                handwritingGiven = if (card.isZh) emptyMap() else mapOf(card.h to card)
                UI.handwritingOnly = listOf(ch); UI.practice = Practice.HANDWRITING
            }, contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Draw, tr("寫這個字"), tint = T.muted, modifier = Modifier.size(if (small) 16.dp else 20.dp))
        }
    }
}

/** a character as a small card: the character, its reading and up to 4 meanings */
@Composable
private fun CharSideCard(card: Card, small: Boolean) {
    val rom = Prefs.rom.value; val place = Prefs.place.value
    val tk = textKey()
    val ch = Lang.charOf(card.k) ?: card.h
    val en = if (card.isZh && ZhMeaning.main) Store.zh?.entryForChar(ch, card.zs?.firstOrNull() ?: "")?.foreign?.takeIf { it.isNotEmpty() } else null
    Row(Modifier.fillMaxSize().clip(RoundedCornerShape(24.dp)).background(T.fn).border(2.dp, T.keyEdge, RoundedCornerShape(24.dp))
        .padding(if (small) 10.dp else 16.dp), horizontalArrangement = Arrangement.spacedBy(if (small) 8.dp else 14.dp)) {
        Column(Modifier.widthIn(min = if (small) 48.dp else 70.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Txt(remember(card.k, tk) { Store.cardHan(card, place, T.blueInk.argbInt()).annotated() }, sz(if (small) 38f else 56f, FontWeight.Medium), T.blueInk, maxLines = 1)
            Txt(remember(card.k, tk) { Store.cardRom(card, rom, place).annotated() }, lat(if (small) 15f else 20f), T.readingInk, maxLines = 1)
            when (Store.status(card)) {
                1 -> Chip(tr("認識"), T.knownFill, T.knownEdge, T.knownInk)
                WordMark.FAMILIAR -> Chip(tr("熟悉"), T.familiarFill, T.familiarEdge, T.familiarInk)
                2 -> Chip(tr("不熟"), T.unknownFill, T.unknownEdge, T.unknownInk)
                else -> {}
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(if (small) 3.dp else 6.dp)) {
            val n = if (small) 3 else 4
            if (en != null) for ((i, t) in en.take(n).withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                EnNum(i + 1); Txt(t, ff(if (small) FF.Footnote else FF.Subheadline), T.glyph, maxLines = 2)
            } else for ((i, d) in card.d.take(n).withIndex()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                NumBadge(i + 1); Txt(shownDef(card.k, i, d.t), ff(if (small) FF.Footnote else FF.Subheadline), T.glyph, maxLines = 2)
            }
        }
    }
}

/** the side cards of a word (2 characters or more): 華語, each character's card; 台語, each character's own word in
 *  the dictionary with the reading it has in this word (a character is often read several ways) */
private fun sideCards(word: Card): List<Card> {
    if (word.isZh) {
        // (from the key: the 正體 characters, also when 簡體 is shown)
        val chars = word.k.substringBefore('\t').codePoints().toArray().filter { Zhuyin.isHan(it) }.map { String(Character.toChars(it)) }
        if (chars.size < 2) return emptyList()
        // each character read as in this word (中 in 中獎: ㄓㄨㄥˋ and its meanings, not ㄓㄨㄥ's)
        val tw = word.zs ?: emptyList(); val lu = word.zl ?: emptyList()
        return chars.mapIndexedNotNull { n, ch ->
            val base = Store.cardFor(Lang.charKey(ch)) ?: return@mapIndexedNotNull null
            val d = Store.zh ?: return@mapIndexedNotNull base
            val i = d.charIndex[ch] ?: return@mapIndexedNotNull base
            val r = d.readingIndex(i, listOf(tw.getOrElse(n) { "" }, lu.getOrElse(n) { "" }))
            if (r == null || r == 0) base else d.charCard(i, Prefs.listNow, r)
        }
    }
    val tab = word.k.indexOf('\t')
    if (tab < 0) return emptyList()
    val han = word.k.substring(0, tab).codePoints().toArray().map { String(Character.toChars(it)) }
    val codes = word.k.substring(tab + 1).split(" ")
    if (han.size < 2 || han.size != codes.size) return emptyList()
    return han.zip(codes).mapNotNull { (h, c) ->
        val k = h + "\t" + c
        Store.cardFor(k) ?: Store.dict?.altParent?.get(k)?.takeIf { p -> p.indexOf('\t').let { it > 0 && p.codePointCount(0, it) == 1 } }?.let { Store.cardFor(it) }
    }
}

// MARK: - a swiped card falling apart

/** a card falling apart: its picture cut into little squares, each with its own way to go. 認識: they turn green
 *  and float up and away to the right; 熟悉: yellow, sinking like sand; 不熟: red, out to the left and falling. With 聲調顏色, the word's tone
 *  colours, mixed. */
class CardBurst(val start: Long, val to: Int, val w: Int, val h: Int, val offset: Offset, val angle: Float,
                val cell: Float, val cols: Int, val rows: Int, val colors: IntArray, val rnd: FloatArray, val tones: IntArray) {
    companion object {
        const val LIFE = 1.1f
        fun make(card: Card, img: ImageBitmap?, size: IntSize, to: Int, offset: Offset, angleDeg: Float, density: Float): CardBurst? {
            if (size.width <= 0 || size.height <= 0) return null
            val cell = (size.width / 42f).coerceIn(16f, 34f)
            val cols = max(1, (size.width / cell).toInt()); val rows = max(1, (size.height / cell).toInt())
            val px = IntArray(cols * rows)
            if (img != null) try {
                var bmp = img.asAndroidBitmap()
                if (bmp.config == android.graphics.Bitmap.Config.HARDWARE) bmp = bmp.copy(android.graphics.Bitmap.Config.ARGB_8888, false)
                android.graphics.Bitmap.createScaledBitmap(bmp, cols, rows, true).getPixels(px, 0, cols, 0, 0, cols, rows)
            } catch (_: Exception) {}
            val base = T.fn.toArgb()
            val r = 28f * density / cell
            for (y in 0 until rows) for (x in 0 until cols) {
                val i = y * cols + x
                // outside the rounded corners: nothing
                val fx = x + 0.5f; val fy = y + 0.5f
                val rx = minOf(fx, cols - fx); val ry = minOf(fy, rows - fy)
                val inside = !(rx < r && ry < r) || (r - rx) * (r - rx) + (r - ry) * (r - ry) <= r * r
                val p = px[i]
                val a = (p ushr 24) / 255f
                // (the card's own colour where the picture has nothing)
                val c = if (a < 0.99f) blend(p, base, a) else p
                px[i] = if (inside) (c or (0xFF shl 24)) else 0
            }
            val rnd = FloatArray(cols * rows * 4) { Math.random().toFloat() }
            // the word's characters in their tone colours (only when 聲調顏色 is on)
            val tones = if (Prefs.toneSys.value != 0) {
                Store.cardHan(card, Prefs.place.value, T.blueInk.toArgb()).flatMap { seg ->
                    val c = seg.c ?: return@flatMap emptyList<Int>()
                    List(seg.t.codePointCount(0, seg.t.length)) { c }
                }.toIntArray()
            } else IntArray(0)
            return CardBurst(android.os.SystemClock.uptimeMillis(), to, size.width, size.height, offset,
                Math.toRadians(angleDeg.toDouble()).toFloat(), cell, cols, rows, px, rnd, tones)
        }
        private fun blend(p: Int, base: Int, a: Float): Int {
            fun ch(v: Int, s: Int) = ((v shr s) and 0xFF)
            fun mix(s: Int) = (ch(p, s) + ch(base, s) * (1 - a)).toInt().coerceIn(0, 255)
            return (mix(16) shl 16) or (mix(8) shl 8) or mix(0)
        }
    }
}

/** draws the falling-apart cards (over the whole screen: nothing cuts it off) */
@Composable
private fun CardDust(bursts: List<CardBurst>, modifier: Modifier) {
    var now by remember { mutableLongStateOf(android.os.SystemClock.uptimeMillis()) }
    LaunchedEffect(Unit) { while (true) { withFrameMillis { }; now = android.os.SystemClock.uptimeMillis() } }
    val green = Color(0xFF5CDB85); val yellow = Color(0xFFFFD44D); val red = Color(0xFFFF6B66)
    Canvas(modifier) {
        for (b in bursts) {
            val t = (now - b.start) / 1000f
            if (t < 0 || t >= CardBurst.LIFE) continue
            val cx = size.width / 2 + b.offset.x; val cy = size.height / 2 + b.offset.y
            val ca = kotlin.math.cos(b.angle); val sa = kotlin.math.sin(b.angle)
            val tint = if (b.to == WordMark.KNOWN) green else if (b.to == WordMark.FAMILIAR) yellow else red
            val c = b.cell
            for (y in 0 until b.rows) for (x in 0 until b.cols) {
                val i = y * b.cols + x
                val col = b.colors[i]
                if (col == 0) continue
                val r0 = b.rnd[i * 4]; val r1 = b.rnd[i * 4 + 1]; val r2 = b.rnd[i * 4 + 2]; val r3 = b.rnd[i * 4 + 3]
                val u = (x + 0.5f) / b.cols; val v = (y + 0.5f) / b.rows
                // the side it's going to goes first, like a wind blowing it away
                val delay = (if (b.to == WordMark.FAMILIAR) 1 - v else if (b.to == WordMark.KNOWN) 1 - u else u) * 0.28f + r0 * 0.12f
                val s = t - delay
                val lx = (x + 0.5f) * c - b.w / 2f; val ly = (y + 0.5f) * c - b.h / 2f
                var px = cx + lx * ca - ly * sa; var py = cy + lx * sa + ly * ca
                var alpha = 1f; var k = 0f; var sc = 1f
                if (s > 0) {
                    k = (s / 0.22f).coerceAtMost(1f)
                    val left = (CardBurst.LIFE - delay).coerceAtLeast(0.3f)
                    alpha = (1 - s / left).coerceAtLeast(0f)
                    sc = 1 - 0.45f * s / left
                    val d = density
                    if (b.to == WordMark.FAMILIAR) {
                        px += ((r1 - 0.5f) * 120 * s + kotlin.math.sin(s * 6 + r2 * 6) * 5) * d
                        py += ((70 + r3 * 130) * s + 360 * s * s) * d
                    } else if (b.to == WordMark.KNOWN) {
                        px += ((40 + r1 * 110) * s + kotlin.math.sin(s * 7 + r2 * 6) * 6) * d
                        py -= ((60 + r3 * 120) * s + 260 * s * s) * d
                    } else {
                        px -= ((50 + r1 * 120) * s) * d
                        py += ((-40 + r3 * 60) * s + 620 * s * s) * d
                    }
                }
                val to = if (b.tones.isEmpty()) tint else Color(b.tones[minOf((r2 * b.tones.size).toInt(), b.tones.size - 1)])
                val from = Color(col)
                val rgb = Color(from.red + (to.red - from.red) * k, from.green + (to.green - from.green) * k,
                    from.blue + (to.blue - from.blue) * k, alpha)
                val wq = c * sc
                drawRect(rgb, Offset(px - wq / 2, py - wq / 2), Size(wq, wq))
            }
        }
    }
}

/** a card's meaning as shown: a local word's (家內, 看「某」…) the meaning of the usual words it points to, as in its
 *  dictionary entry (the cards' file has only the pointer) */
fun shownDef(key: String, i: Int, t: String): String {
    if (!t.contains("看「")) return t
    val d = Store.dict ?: return t
    if (d.raw.loc?.get(key) == null) return t
    val s = d.senses(key).getOrNull(i) ?: return t
    if (s.see.isEmpty()) return t
    return s.text + "（" + com.unoki99.fangfang.tr("看") + "：" + s.see.joinToString("、") { com.unoki99.fangfang.engine.Dict.hanOf(it) } + "）"
}
