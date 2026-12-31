package com.unoki99.fangfang.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.engine.TwEnglish
import kotlinx.coroutines.delay

// An entry's meanings lit together (as MeaningLinks.swift). With the pointer on a meaning at the top of an entry (華語,
// English, Swedish), the same meaning in the other column and its box below, with its sentences, light up; on a box, its
// meanings at the top do. A tap on a meaning's number goes to its box; on a source's name at the bottom, to the meanings
// at the top, and the ones from that source light up.

/** which meanings are pointed at (one for each entry shown) */
class SenseLight {
    var on by mutableStateOf<Set<Int>>(emptySet())
    /** (a tap: the box to go to, and a number that changes with each tap) */
    var goTo by mutableStateOf<Pair<Int, Int>?>(null)
    /** (a source's name tapped: its meanings lit, by their letters: z 華語, v Swedish, c h w English) */
    var sources by mutableStateOf<Set<Char>>(emptySet())
    var goTop by mutableIntStateOf(0)
    var tap by mutableIntStateOf(0)
    fun go(ns: List<Int>) { on = ns.toSet(); sources = emptySet(); tap++; goTo = ns.min() to tap }
    fun go(s: Set<Char>) { on = emptySet(); sources = s; tap++; goTop = tap }
}
/** (in an entry; null on the cards: nothing lights up there) */
val LocalSenseLight = compositionLocalOf<SenseLight?> { null }

/** the entry whose meanings light up together */
@Composable
fun SenseLights(key: Any, content: @Composable () -> Unit) {
    val light = remember(key) { SenseLight() }
    LaunchedEffect(light.tap) { if (light.tap > 0) { delay(if (light.sources.isEmpty()) 1800 else 2600); light.on = emptySet(); light.sources = emptySet() } }
    CompositionLocalProvider(LocalSenseLight provides light, content = content)
}

/** a meaning at the top (ns: the numbers of its boxes), lit in its number's colour; from: where it's from (its source
 *  tapped lights it) */
@Composable
fun Modifier.senseLit(ns: List<Int>, color: Color, from: Char? = null): Modifier {
    val light = LocalSenseLight.current ?: return this
    if (ns.isEmpty() && from == null) return this
    val src = remember { MutableInteractionSource() }
    val here by src.collectIsHoveredAsState()
    val set = remember(ns) { ns.toSet() }
    LaunchedEffect(here) { if (set.isNotEmpty()) { if (here) light.on = set else if (light.on == set) light.on = emptySet() } }
    val hot = light.on.any { it in set } || (from != null && from in light.sources)
    val shape = RoundedCornerShape(8.dp)
    val c by animateColorAsState(if (hot) color else color.copy(alpha = 0f), tween(200))
    return this.hoverable(src).background(c.copy(alpha = c.alpha * 0.32f), shape).border(1.5.dp, c.copy(alpha = c.alpha * 0.9f), shape).padding(horizontal = 4.dp, vertical = 2.dp)
}

/** a meaning's box, lit in the theme's own colour; a tap on its number at the top comes to it */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun Modifier.senseBox(n: Int): Modifier {
    val light = LocalSenseLight.current ?: return this
    val src = remember { MutableInteractionSource() }
    val here by src.collectIsHoveredAsState()
    // (only once the pointer rests on it: scrolling, every box passing under it lit up and the page lagged)
    LaunchedEffect(here) { if (here) { delay(90); light.on = setOf(n) } else if (light.on == setOf(n)) light.on = emptySet() }
    val bring = remember { BringIntoViewRequester() }
    val goal = light.goTo
    LaunchedEffect(goal) { if (goal != null && goal.first == n) bring.bringIntoView() }
    val shape = RoundedCornerShape(14.dp)
    val color = T.themeLight
    val c by animateColorAsState(if (n in light.on) color else color.copy(alpha = 0f), tween(200))
    return this.bringIntoViewRequester(bring).hoverable(src)
        .then(if (n in light.on) Modifier.background(T.fn, shape) else Modifier)
        .background(c.copy(alpha = c.alpha * 0.16f), shape).border(1.5.dp, c.copy(alpha = c.alpha * 0.9f), shape)
}

/** a meaning's number: a tap goes to its box */
@Composable
fun Modifier.senseTap(ns: List<Int>): Modifier {
    val light = LocalSenseLight.current ?: return this
    return if (ns.isEmpty()) this else this.clip(RoundedCornerShape(8.dp)).clickable { light.go(ns) }.hand()
}

/** the meanings at the top: where a tap on a source's name goes */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun Modifier.sourcesGoHere(): Modifier {
    val light = LocalSenseLight.current ?: return this
    val bring = remember { BringIntoViewRequester() }
    LaunchedEffect(light.goTop) { if (light.goTop > 0) { delay(60); bring.bringIntoView() } }
    return this.bringIntoViewRequester(bring)
}

/** Wiktionary blue, CC-CEDICT green, translated for this app (AI) purple. (Yellow is the 華語 meanings'.) */
fun sourceColors(c: Char): Triple<Color, Color, Color> = when (c) {
    'c' -> Triple(T.green, T.greenEdge, T.greenInk); 'h' -> Triple(T.own, T.ownEdge, T.ownInk); else -> Triple(T.blue, T.blueEdge, T.blueInk)
}

class EntrySource(val name: String, val from: Set<Char>, val edge: Color, val ink: Color) {
    companion object {
        /** (the dictionary's own meanings, the yellow numbers) */
        fun own(name: String) = EntrySource(name, setOf('z'), T.oliveEdge, T.oliveInk)
        fun english(name: String, c: Char = 'w') = sourceColors(c).let { EntrySource(name, setOf(c), it.second, it.third) }
        fun swedish(name: String) = EntrySource(name, setOf('v'), T.svEdge, T.svInk)
        fun of(key: String): List<EntrySource> {
            val l = TwEnglish.from(key)
            return listOfNotNull(own(com.unoki99.fangfang.tr("教育部《臺灣台語常用詞辭典》（CC BY-ND 3.0 TW）")),
                if ('h' in l) english(com.unoki99.fangfang.tr("方方詞卡照華語解釋翻譯（AI）"), 'h') else null,
                if ('c' in l) english("CC-CEDICT（CC BY-SA 4.0）", 'c') else null,
                if ('w' in l) english(com.unoki99.fangfang.tr("維基詞典（CC BY-SA 4.0）"), 'w') else null)
        }
    }
}

/** where an entry is from, at its very bottom: each source's name in its numbers' colour; a tap goes up to its meanings */
@Composable
fun EntrySources(list: List<EntrySource>, note: String = "") {
    val light = LocalSenseLight.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Flow(Modifier.fillMaxWidth(), spacing = 6.dp, lineSpacing = 6.dp) {
            val shape = RoundedCornerShape(12.dp)
            for (s in list) Txt(s.name, ff(FF.Caption2, FontWeight.SemiBold), s.ink,
                if (light != null && s.from.isNotEmpty()) Modifier.clip(shape).glass(shape).border(1.5.dp, s.edge, shape).clickable { light.go(s.from) }.hand().padding(horizontal = 10.dp, vertical = 6.dp)
                else Modifier.padding(vertical = 6.dp))
        }
        if (note.isNotEmpty()) Txt(note, ff(FF.Caption2), T.muted)
    }
}
