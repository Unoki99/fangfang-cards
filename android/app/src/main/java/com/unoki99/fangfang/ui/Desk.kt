package com.unoki99.fangfang.ui

import androidx.compose.foundation.interaction.HoverInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.layout.layout
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import kotlinx.coroutines.launch

// The look on Windows: the phone's sizes are made for fingers, so there everything is smaller (介面大小), pages keep a
// readable width in the middle of the window instead of filling it, and buttons and cards are plain solid colours with
// small corners, not see-through "glass". The phones, tablets and the Mac don't use any of this (Desk.on is false).

object Desk {
    /** set by the Windows program when it starts */
    var on = false
    /** 介面大小 */
    val zooms = listOf(0.68f, 0.76f, 0.84f, 0.92f, 1f, 1.12f, 1.25f)
    /** (said as it's seen: the usual size is 100%) */
    val names = zooms.map { "${Math.round(it / 0.84f * 100)}%" }
    const val USUAL = 2
    fun zoom(): Float = if (on) zooms[Prefs.deskZoom.value.coerceIn(0, zooms.size - 1)] else 1f
    fun step(by: Int) { Prefs.deskZoom.value = (Prefs.deskZoom.value + by).coerceIn(0, zooms.size - 1) }
    /** how wide a page or a list gets */
    val page = 900.dp

    fun shape(s: Shape): Shape = if (on) DeskShape(s == CircleShape || s == RoundedCornerShape(50)) else s
}

/** small corners: a button's, a card's a little bigger; a round button stays round */
private data class DeskShape(val round: Boolean) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val r: Shape = if (round && size.width <= size.height * 1.25f) CircleShape
            else if (size.height <= 60f * density.density) RoundedCornerShape(9.dp) else RoundedCornerShape(13.dp)
        return r.createOutline(size, layoutDirection, density)
    }
}

/** what's in it at most `max` wide (and `high` tall), in the middle of the room there is. Not on Windows: widthIn, as before */
fun Modifier.within(max: Dp, high: Dp = Dp.Infinity): Modifier = if (!Desk.on) widthIn(max = max) else middle(max, high)

/** (a .widthIn after a .fillMaxSize does nothing: the page is already told to fill the window) */
fun Modifier.middle(max: Dp, high: Dp = Dp.Infinity): Modifier = layout { m, c ->
    val w = if (c.hasBoundedWidth) minOf(c.maxWidth, max.roundToPx()) else c.maxWidth
    val h = if (c.hasBoundedHeight && high != Dp.Infinity) minOf(c.maxHeight, high.roundToPx()) else c.maxHeight
    val p = m.measure(c.copy(minWidth = minOf(c.minWidth, w), maxWidth = w, minHeight = minOf(c.minHeight, h), maxHeight = h))
    val width = maxOf(c.minWidth, p.width); val height = maxOf(c.minHeight, p.height)
    layout(width, height) { p.place((width - p.width) / 2, (height - p.height) / 2) }
}

/** a list's padding, more at the sides when the list is wider than a page: the rows stay in the middle, and the wheel
 *  still scrolls beside them */
private class MiddlePadding(val p: PaddingValues) : PaddingValues {
    var width = 0.dp
    private fun side() = ((width - Desk.page) / 2).coerceAtLeast(0.dp)
    override fun calculateLeftPadding(layoutDirection: LayoutDirection) = p.calculateLeftPadding(layoutDirection) + side()
    override fun calculateRightPadding(layoutDirection: LayoutDirection) = p.calculateRightPadding(layoutDirection) + side()
    override fun calculateTopPadding() = p.calculateTopPadding()
    override fun calculateBottomPadding() = p.calculateBottomPadding()
}

/** a list's modifier and padding (the width is read just before the list is measured with it) */
@Composable
fun middleList(modifier: Modifier, padding: PaddingValues): Pair<Modifier, PaddingValues> {
    if (!Desk.on) return modifier to padding
    val mid = remember(padding) { MiddlePadding(padding) }
    return modifier.layout { m, c ->
        mid.width = if (c.hasBoundedWidth) c.maxWidth.toDp() else 0.dp
        val p = m.measure(c)
        layout(p.width, p.height) { p.place(0, 0) }
    } to mid
}

/** the buttons on Windows: a little lighter under the pointer, darker while pressed */
object ButtonHover : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = ButtonHoverNode(interactionSource)
    override fun equals(other: Any?): Boolean = other === this
    override fun hashCode(): Int = 0x9d2
}

private class ButtonHoverNode(private val src: InteractionSource) : Modifier.Node(), DrawModifierNode {
    private var pressed = false
    private var over = false
    override fun onAttach() {
        coroutineScope.launch {
            src.interactions.collect { i ->
                when (i) {
                    is PressInteraction.Press -> pressed = true
                    is PressInteraction.Release, is PressInteraction.Cancel -> pressed = false
                    is HoverInteraction.Enter -> over = true
                    is HoverInteraction.Exit -> over = false
                    else -> return@collect
                }
                invalidateDraw()
            }
        }
    }
    override fun ContentDrawScope.draw() {
        drawContent()
        if (pressed) drawRect(Color.Black.copy(alpha = 0.14f)) else if (over) drawRect(Color.White.copy(alpha = 0.07f))
    }
}

/** what a button shows when it's pressed (or, on Windows, pointed at) */
val buttonTouch: IndicationNodeFactory get() = if (Desk.on) ButtonHover else PressDim
