package com.unoki99.fangfang.ui

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SliderColors
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SwitchColors
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

// The app's look on Android and the computer, as on the iPhone / iPad (Liquid Glass): see-through surfaces with a
// light rim, capsule and round buttons, a switch and a slider like the iPhone's, a press that dims instead of
// Android's ripple. Used by Components.kt's buttons, the top bar and the tab bar.

// MARK: pressing: a light dim while held (instead of Android's ripple)

object PressDim : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = PressDimNode(interactionSource)
    override fun equals(other: Any?): Boolean = other === this
    override fun hashCode(): Int = 0x9d1
}

private class PressDimNode(private val src: InteractionSource) : Modifier.Node(), DrawModifierNode {
    private var pressed = false
    override fun onAttach() {
        coroutineScope.launch {
            src.interactions.collect { i ->
                when (i) {
                    is PressInteraction.Press -> { pressed = true; invalidateDraw() }
                    is PressInteraction.Release, is PressInteraction.Cancel -> { pressed = false; invalidateDraw() }
                }
            }
        }
    }
    override fun ContentDrawScope.draw() {
        drawContent()
        if (pressed) drawRect(Color.White.copy(alpha = 0.07f))
    }
}

/** grows a little smaller while pressed (the glass buttons) */
@Composable
fun Modifier.pressShrink(src: MutableInteractionSource): Modifier {
    val pressed by src.collectIsPressedAsState()
    val s by animateFloatAsState(if (pressed) 0.95f else 1f, spring(dampingRatio = 0.6f, stiffness = 900f), label = "press")
    return this.graphicsLayer { scaleX = s; scaleY = s }
}

// MARK: glass

/** a see-through surface with a light rim: lighter at the top, as if lit from above (tint: a coloured glass) */
fun Modifier.glass(shape: Shape, tint: Color? = null, strong: Boolean = false): Modifier {
    // (Windows: no glass; a plain solid colour with a thin edge in the same colour: cards the panel's, buttons the key's)
    if (Desk.on) {
        val s = Desk.shape(shape)
        val fill = tint?.copy(alpha = if (strong) 0.72f else 0.32f)?.compositeOver(T.bg) ?: if (strong) T.fn else T.key
        return this.clip(s).background(fill).border(1.dp, tint ?: if (strong) T.fnEdge else T.keyEdge, s)
    }
    val base = tint?.copy(alpha = if (strong) 0.62f else 0.30f) ?: T.fn.copy(alpha = if (strong) 0.78f else 0.55f)
    return this
        .clip(shape)
        .background(base)
        .background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.10f), Color.White.copy(alpha = 0.015f))))
        .border(1.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.26f), Color.White.copy(alpha = 0.05f))), shape)
}

/** a round glass button with an icon */
@Composable
fun GlassCircle(icon: ImageVector, description: String?, modifier: Modifier = Modifier, enabled: Boolean = true, tint: Color? = null,
                size: Dp = 38.dp, iconTint: Color = T.glyph, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    Box(
        modifier.size(size).pressShrink(src).glass(CircleShape, tint)
            .clickable(src, buttonTouch, enabled = enabled, role = Role.Button, onClick = onClick).hand(),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, description, tint = if (enabled) iconTint else iconTint.copy(alpha = 0.4f), modifier = Modifier.size(size * 0.5f))
    }
}

/** a capsule glass button with a word (prominent: in the language's colour) */
@Composable
fun GlassPill(text: String, modifier: Modifier = Modifier, prominent: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    Box(
        modifier.heightIn(min = if (Desk.on) 34.dp else 38.dp).pressShrink(src).glass(CircleShape, if (prominent) T.btnEdge else null, strong = prominent)
            .clickable(src, buttonTouch, enabled = enabled, role = Role.Button, onClick = onClick).hand()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Txt(text, ff(FF.Subheadline, FontWeight.SemiBold), if (prominent) Color.White else T.glyph, maxLines = 1)
    }
}

// MARK: the iPhone's switch (same name as Material's: the screens' Switch(…) is this one)

@Composable
fun Switch(
    checked: Boolean,
    onCheckedChange: ((Boolean) -> Unit)?,
    modifier: Modifier = Modifier,
    thumbContent: (@Composable () -> Unit)? = null,
    enabled: Boolean = true,
    colors: SwitchColors = SwitchDefaults.colors(),
    interactionSource: MutableInteractionSource? = null,
) {
    // (the colour a screen chose for "on", else the language's)
    val chosen = colors.checkedTrackColor
    val on = if (chosen != MaterialTheme.colorScheme.primary && chosen.alpha > 0f) chosen else T.btnEdge
    val d = Desk.on
    val x by animateDpAsState(if (checked) (if (d) 18.dp else 20.dp) else 0.dp, spring(dampingRatio = 0.7f, stiffness = 700f), label = "switch")
    val track = if (checked) on else Color.White.copy(alpha = 0.16f)
    val src = interactionSource ?: remember { MutableInteractionSource() }
    val base = modifier.size(if (d) 42.dp else 51.dp, if (d) 24.dp else 31.dp).graphicsLayer { alpha = if (enabled) 1f else 0.4f }
    Box(
        (if (onCheckedChange != null) base.toggleable(checked, src, null, enabled, Role.Switch, onCheckedChange).hand() else base)
            .clip(CircleShape).background(track).padding(2.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Box(Modifier.offset(x = x).size(if (d) 20.dp else 27.dp).shadow(3.dp, CircleShape).background(Color.White, CircleShape))
    }
}

// MARK: the iPhone's slider: a thin track, a white round thumb

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Slider(
    value: Float,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f,
    steps: Int = 0,
    onValueChangeFinished: (() -> Unit)? = null,
    colors: SliderColors = SliderDefaults.colors(),
    interactionSource: MutableInteractionSource = remember { MutableInteractionSource() },
) {
    val chosen = colors.activeTrackColor
    val on = if (chosen != MaterialTheme.colorScheme.primary && chosen.alpha > 0f) chosen else T.btnEdge
    androidx.compose.material3.Slider(
        value = value, onValueChange = onValueChange, modifier = modifier, enabled = enabled,
        onValueChangeFinished = onValueChangeFinished, colors = colors, interactionSource = interactionSource, steps = steps,
        thumb = { Box(Modifier.size(24.dp).shadow(3.dp, CircleShape).background(Color.White, CircleShape)) },
        track = { st ->
            val span = st.valueRange.endInclusive - st.valueRange.start
            val f = if (span > 0f) ((st.value - st.valueRange.start) / span).coerceIn(0f, 1f) else 0f
            Box(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.16f))) {
                Box(Modifier.fillMaxWidth(f).fillMaxHeight().background(if (enabled) on else T.muted))
            }
        },
        valueRange = valueRange,
    )
}

// MARK: the tab bar: a glass capsule floating over the page, the tab chosen in a lighter capsule

class GlassTab(val title: String, val icon: ImageVector, val on: Boolean, val onClick: () -> Unit)

@Composable
fun GlassTabBar(tabs: List<GlassTab>, modifier: Modifier = Modifier) {
    // (Windows: one low row, each tab's name beside its icon)
    if (Desk.on) {
        Row(modifier.padding(horizontal = 14.dp, vertical = 7.dp).widthIn(max = 640.dp).fillMaxWidth().glass(RoundedCornerShape(13.dp), strong = true).padding(4.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
            for (t in tabs) {
                val src = remember { MutableInteractionSource() }
                val c = if (t.on) T.btnInk else T.glyph.copy(alpha = 0.85f)
                Row(Modifier.weight(1f).clip(RoundedCornerShape(9.dp)).background(if (t.on) T.key else Color.Transparent)
                    .clickable(src, ButtonHover, role = Role.Tab, onClick = t.onClick).hand().padding(vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                    Icon(t.icon, null, tint = c, modifier = Modifier.size(19.dp))
                    Txt(t.title, ff(FF.Footnote, FontWeight.SemiBold), c, maxLines = 1)
                }
            }
        }
        return
    }
    Row(
        modifier.navigationBarsPadding().padding(horizontal = 14.dp, vertical = 8.dp).widthIn(max = 620.dp).fillMaxWidth()
            .shadow(18.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.5f), spotColor = Color.Black.copy(alpha = 0.5f))
            .glass(CircleShape, strong = true).padding(5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        for (t in tabs) {
            val src = remember { MutableInteractionSource() }
            Column(
                Modifier.weight(1f).clip(CircleShape)
                    .then(if (t.on) Modifier.background(Color.White.copy(alpha = 0.12f)) else Modifier)
                    .clickable(src, PressDim, role = Role.Tab, onClick = t.onClick).hand()
                    .padding(vertical = 6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Icon(t.icon, null, tint = if (t.on) T.btnInk else T.glyph.copy(alpha = 0.85f), modifier = Modifier.size(24.dp))
                Txt(t.title, ff(FF.Caption2, FontWeight.SemiBold), if (t.on) T.btnInk else T.glyph.copy(alpha = 0.85f), maxLines = 1)
            }
        }
    }
}

/** the glass the pages' content goes under: what LocalContentColor gives the buttons' icons and words */
@Composable
fun GlassContent(color: Color, content: @Composable () -> Unit) = CompositionLocalProvider(LocalContentColor provides color, content = content)

// MARK: tiles (as on the iPhone): an icon shining in its own colour in a little circle, the name under it

@Composable
fun ShineTile(title: String, icon: ImageVector, ink: Color, modifier: Modifier = Modifier, sub: String? = null, on: Boolean = false,
              enabled: Boolean = true, height: Dp = 96.dp, onLong: (() -> Unit)? = null, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val c = if (enabled) ink else T.muted
    // (Windows: low and wide, the icon beside the name)
    if (Desk.on) {
        Row(modifier.heightIn(min = 58.dp).pressShrink(src).glass(RoundedCornerShape(24.dp), if (on) ink else null, strong = true)
            .graphicsLayer { alpha = if (enabled) 1f else 0.5f }.tileClick(src, enabled, onLong, onClick).hand().padding(horizontal = 14.dp, vertical = 9.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(36.dp).background(c.copy(alpha = 0.18f), CircleShape).border(1.dp, c.copy(alpha = 0.45f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = c, modifier = Modifier.size(20.dp))
            }
            Column(Modifier.weight(1f)) {
                Txt(title, ff(FF.Subheadline, FontWeight.SemiBold), if (enabled) T.glyph else T.muted, maxLines = 2)
                if (sub != null) Txt(sub, ff(FF.Caption), T.muted, maxLines = 1)
            }
        }
        return
    }
    Column(
        modifier.heightIn(min = height).pressShrink(src).glass(RoundedCornerShape(24.dp), if (on) ink else null, strong = true)
            .graphicsLayer { alpha = if (enabled) 1f else 0.5f }
            .tileClick(src, enabled, onLong, onClick).hand()
            .padding(horizontal = 8.dp, vertical = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterVertically),
    ) {
        Box(Modifier.size(44.dp).shadow(10.dp, CircleShape, ambientColor = c, spotColor = c).background(c.copy(alpha = 0.18f), CircleShape)
            .border(1.dp, c.copy(alpha = 0.45f), CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = c, modifier = Modifier.size(22.dp))
        }
        Txt(title, ff(FF.Subheadline, FontWeight.SemiBold).copy(textAlign = androidx.compose.ui.text.style.TextAlign.Center), if (enabled) T.glyph else T.muted, maxLines = 2)
        if (sub != null) Txt(sub, ff(FF.Caption), T.muted, maxLines = 1)
    }
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
private fun Modifier.tileClick(src: MutableInteractionSource, enabled: Boolean, onLong: (() -> Unit)?, onClick: () -> Unit): Modifier =
    if (onLong != null) this.combinedClickable(src, buttonTouch, enabled = enabled, role = Role.Button, onLongClick = onLong, onClick = onClick)
    else this.clickable(src, buttonTouch, enabled = enabled, role = Role.Button, onClick = onClick)

/** tiles in rows of `columns`; one left alone at the end takes the whole row */
@Composable
fun TileRows(count: Int, columns: Int, spacing: Dp = 12.dp, tile: @Composable (Int, Modifier) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(spacing)) {
        var i = 0
        while (i < count) {
            val n = minOf(columns, count - i)
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(spacing)) {
                for (k in 0 until n) tile(i + k, Modifier.weight(1f).fillMaxHeight())
            }
            i += n
        }
    }
}

/** a card of a page: glass with a faintly shining rim in a colour */
@Composable
fun ShineCard(modifier: Modifier = Modifier, glow: Color = T.btnInk, content: @Composable ColumnScope.() -> Unit) {
    Column(
        if (Desk.on) modifier.fillMaxWidth().glass(RoundedCornerShape(26.dp), strong = true).border(1.dp, glow.copy(alpha = 0.45f), Desk.shape(RoundedCornerShape(26.dp))).padding(16.dp)
        else modifier.fillMaxWidth()
            .shadow(16.dp, RoundedCornerShape(26.dp), ambientColor = glow.copy(alpha = 0.35f), spotColor = glow.copy(alpha = 0.35f))
            .glass(RoundedCornerShape(26.dp), strong = true)
            .border(1.5.dp, Brush.linearGradient(listOf(glow.copy(alpha = 0.7f), glow.copy(alpha = 0.1f), glow.copy(alpha = 0.45f))), RoundedCornerShape(26.dp))
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp), content = content,
    )
}
