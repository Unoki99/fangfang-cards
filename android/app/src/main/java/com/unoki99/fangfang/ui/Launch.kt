package com.unoki99.fangfang.ui

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import kotlinx.coroutines.delay

// MARK: - 打開的時候: the app's icon, its tone marks lighting up one after another as the app gets ready (the same as
// the iPhone's Launch.swift)
//
// Over everything while the app opens (nothing else shows until it's ready): the theme's background, and the icon's 方
// with the eight tone marks around it, grey at first. Each lights up in its colour as the app gets further (what you
// know read, the dictionary opening); when the dictionary can be used the last ones light, 方 glows once, and it all
// fades away as the app fades in under it.

/** the icon's eight marks, clockwise from the top: where (in a 1024 icon), how long (0: a dot), turned, which colour */
private class LaunchMark(val x: Float, val y: Float, val len: Float, val angle: Float, val color: Long)
private val launchMarks = listOf(
    LaunchMark(512f, 166f, 125f, 0f, 0xfffd6969), LaunchMark(755f, 268f, 130f, -31f, 0xffc29afe),
    LaunchMark(856f, 512f, 0f, 0f, 0xff6da8fc), LaunchMark(755f, 755f, 0f, 0f, 0xfffba74c),
    LaunchMark(511f, 856f, 130f, 31f, 0xff6fdb7e), LaunchMark(267f, 755f, 130f, 90f, 0xff4ed7c3),
    LaunchMark(166f, 512f, 126f, 90f, 0xfffedf65), LaunchMark(268f, 268f, 125f, 0f, 0xfffe8bc5),
)

/** the app, under the loading screen while it opens (once): nothing of it shows, or takes a click, until it's ready */
@Composable
fun LaunchCover(content: @Composable () -> Unit) {
    var showing by remember { mutableStateOf(true) }
    var revealed by remember { mutableStateOf(false) }
    var timedOut by remember { mutableStateOf(false) }
    // (never longer than this, whatever happens: 15 s to be called ready, 20 s at the most)
    LaunchedEffect(Unit) { delay(15_000); timedOut = true; delay(5_000); revealed = true; showing = false }
    // ready: what you know read, and the language's dictionary open (or not there / failed); the first time, before a
    // language is picked, as soon as what's kept is read; a problem reading it: at once, to show it
    val ready = when {
        Store.loadError != null -> true
        !Store.loaded -> timedOut
        !Prefs.pickedLanguage.value && Store.seenCount == 0 -> true
        else -> (if (Store.isZh) Store.zh != null || Store.zhError != null else Store.dict != null || Store.dictError != null) || timedOut
    }
    val progress = when {
        ready -> 1f
        Store.loaded -> 0.45f + 0.4f * (if (Store.isZh) (if (Store.zh != null) 1f else 0f) else (if (Store.dict != null) 1f else 0f))
        else -> 0.4f * Store.loadProgress
    }
    val appAlpha by animateFloatAsState(if (revealed) 1f else 0f, tween(550), label = "app")
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().alpha(appAlpha)) { content() }
        if (showing) {
            val coverAlpha = 1f - appAlpha
            Box(Modifier.fillMaxSize().alpha(coverAlpha)
                // (no click goes through to the app under it)
                .clickable(remember { MutableInteractionSource() }, null) {}) {
                LaunchView(ready, progress, onLeave = { revealed = true }, onDone = { showing = false })
            }
        }
    }
}

@Composable
private fun LaunchView(ready: Boolean, progress: Float, onLeave: () -> Unit, onDone: () -> Unit) {
    val isReady by rememberUpdatedState(ready)
    val got by rememberUpdatedState(progress)
    var lit by remember { mutableIntStateOf(0) }
    var glow by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    // the marks light up as it gets further (and a little with the time, so it never looks stuck); ready: the rest one
    // after another, 方 glows, and it goes
    LaunchedEffect(Unit) {
        val started = System.currentTimeMillis()
        while (true) {
            val elapsed = (System.currentTimeMillis() - started) / 1000f
            val byProgress = (got * 7).toInt() + 1
            val byTime = minOf(6, (elapsed / 0.5f).toInt() + 1)
            val want = if (isReady) launchMarks.size else minOf(7, maxOf(byProgress, byTime))
            if (lit < want) { lit++; delay(if (isReady) 70 else 140); continue }
            if (isReady && lit >= launchMarks.size && elapsed > 0.6f) break
            delay(60)
        }
        glow = true
        delay(380)
        onLeave()
        leaving = true
        delay(600)
        onDone()
    }
    val glowA by animateFloatAsState(if (glow) 1f else 0f, tween(350), label = "glow")
    val leave by animateFloatAsState(if (leaving) 1f else 0f, tween(550), label = "leave")
    AppBackground {
        BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            val side = minOf(260.dp, minOf(maxWidth, maxHeight) * 0.55f)
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.size(side).scale(1f + 0.12f * leave).alpha(1f - leave)
                    .shadow(24.dp, RoundedCornerShape(side * 0.225f), clip = false)
                    .clip(RoundedCornerShape(side * 0.225f)).background(T.fn.copy(alpha = 0.92f))
                    .border(1.dp, T.fnEdge.copy(alpha = 0.7f), RoundedCornerShape(side * 0.225f)), contentAlignment = Alignment.Center) {
                    for ((i, m) in launchMarks.withIndex()) LaunchMarkView(m, i < lit, side)
                    val k = side.value / 1024f
                    Text("方", style = TextStyle(fontSize = (330 * k).sp, fontWeight = FontWeight.Medium, color = T.glyph),
                        modifier = Modifier.scale(1f + 0.06f * glowA).alpha(0.85f + 0.15f * glowA))
                }
                // (a first start, reading for a while: what it's doing, small)
                if (!Store.loaded && Store.loadStep.isNotEmpty()) {
                    Spacer(Modifier.height(18.dp))
                    Txt(Store.loadStep, ff(FF.Footnote), T.muted, Modifier.alpha(1f - leave))
                }
            }
        }
    }
}

/** one mark: grey, then lit in its colour (a little bigger, glowing) */
@Composable
private fun BoxScope.LaunchMarkView(m: LaunchMark, on: Boolean, side: androidx.compose.ui.unit.Dp) {
    val s by animateFloatAsState(if (on) 1f else 0.86f, spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMediumLow), label = "mark")
    val c = Color(m.color)
    val grey = T.glyph.copy(alpha = 0.13f)
    Canvas(Modifier.matchParentSize()) {
        val k = size.width / 1024f
        val center = Offset(m.x * k, m.y * k)
        val col = if (on) c else grey
        // (the glow: the same shape, bigger and faint, under it)
        val layers = if (on) listOf(2.2f to 0.18f, 1.5f to 0.3f, 1f to 1f) else listOf(1f to 1f)
        for ((grow, a) in layers) {
            if (m.len == 0f) {
                drawCircle(col.copy(alpha = col.alpha * a), radius = 23f * k * s * grow, center = center)
            } else {
                val w = 35f * k * s * grow; val h = m.len * k * s + (grow - 1f) * 35f * k
                rotate(m.angle, pivot = center) {
                    drawRoundRect(col.copy(alpha = col.alpha * a), topLeft = Offset(center.x - w / 2, center.y - h / 2), size = Size(w, h), cornerRadius = CornerRadius(w / 2))
                }
            }
        }
    }
}
