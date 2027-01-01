package com.unoki99.fangfang.ui

import androidx.compose.material.icons.rounded.Visibility
import com.unoki99.fangfang.tr
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.pointer.pointerHoverIcon
import com.unoki99.fangfang.Player
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store

// MARK: text styles (sizes as on the iPhone app; they follow the phone's font size and 設定 → 文字大小)

enum class FF(val size: Float, val weight: FontWeight = FontWeight.Normal) {
    Body(17f), Callout(16f), Subheadline(15f), Footnote(13f), Caption(12f), Caption2(11f),
    Headline(17f, FontWeight.SemiBold), Title3(20f), Title2(22f), Title(28f), LargeTitle(34f)
}

/** (Windows: everything is smaller there, so the smallest letters are a little bigger to begin with) */
private fun seen(size: Float): Float = if (!Desk.on || size >= 15f) size else if (size >= 13f) maxOf(size, 14f) else if (size >= 12f) 13.5f else 13f
fun ff(style: FF, weight: FontWeight? = null): TextStyle = TextStyle(fontSize = seen(style.size).sp, fontWeight = weight ?: style.weight)
fun sz(size: Float, weight: FontWeight = FontWeight.Normal): TextStyle = TextStyle(fontSize = (if (Desk.on) maxOf(size, 12.5f) else size).sp, fontWeight = weight)
fun lat(size: Float): TextStyle = TextStyle(fontSize = size.sp, fontFamily = T.lat)

@Composable
fun Txt(text: String, style: TextStyle, color: Color = T.glyph, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) {
    if (com.unoki99.fangfang.Prefs.dictFont.value > 0 && style.fontFamily == null && text.any { it.code >= 0x3000 })
        Txt(AnnotatedString(text), style, color, modifier, maxLines)
    else Text(text, style = style, color = color, modifier = modifier, maxLines = maxLines, overflow = overflowFor(maxLines))
}

/** (no limit on the lines: drawn without being cut at the text's edges, so the tone colours' glow isn't cut off
 *  above and below; a limit: … at the end) */
fun overflowFor(maxLines: Int): TextOverflow = if (maxLines == Int.MAX_VALUE) TextOverflow.Visible else TextOverflow.Ellipsis

@Composable
fun Txt(text: AnnotatedString, style: TextStyle, color: Color = T.glyph, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) {
    Text(kaiRuns(text, style), style = style, color = color, modifier = modifier, maxLines = maxLines, overflow = overflowFor(maxLines))
}

/** (kept for the pages that used it: the font now applies everywhere) */
@Composable
fun EntryFont(content: @Composable () -> Unit) = content()

/** 字體 (設定 → 顏色與外觀) = a handwriting font: the 漢字 and kana in it; English and the readings stay as they are
 *  (text with its own font, like 皓羅's, keeps it) */
@Composable
internal fun kaiRuns(text: AnnotatedString, style: TextStyle): AnnotatedString {
    val f = com.unoki99.fangfang.Prefs.dictFont.value
    if (f <= 0 || style.fontFamily != null) return text
    val s = text.text
    if (s.none { it.code >= 0x3000 }) return text
    val fam = Kai.familyOf(f - 1)
    val b = AnnotatedString.Builder(text)
    var i = 0
    while (i < s.length) {
        if (!cjk(s.codePointAt(i))) { i += Character.charCount(s.codePointAt(i)); continue }
        val start = i
        while (i < s.length && cjk(s.codePointAt(i))) i += Character.charCount(s.codePointAt(i))
        b.addStyle(androidx.compose.ui.text.SpanStyle(fontFamily = fam), start, i)
    }
    return b.toAnnotatedString()
}

/** 漢字, kana and the CJK punctuation */
private fun cjk(cp: Int) = cp in 0x3000..0x30FF || cp in 0x31F0..0x31FF || cp in 0x3400..0x4DBF || cp in 0x4E00..0x9FFF ||
    cp in 0xF900..0xFAFF || cp in 0xFF01..0xFF60 || cp in 0x20000..0x3134F

// MARK: little labels

@Composable
fun Chip(text: String, fill: Color = T.olive, edge: Color = T.oliveEdge, ink: Color = T.oliveInk, modifier: Modifier = Modifier) {
    Text(text, style = ff(FF.Caption, FontWeight.Bold), color = ink,
        modifier = modifier.background(fill.copy(alpha = 0.85f), RoundedCornerShape(8.dp)).border(1.dp, edge.copy(alpha = 0.8f), RoundedCornerShape(8.dp))
            .padding(horizontal = 6.dp, vertical = 2.dp))
}

@Composable
fun RegChip(reg: String) {
    when (reg) {
        "白" -> Chip(tr("白"), T.green, T.greenEdge, T.greenInk)
        "文" -> Chip(tr("文"), T.blue, T.blueEdge, T.blueInk)
        "俗" -> Chip(tr("俗"), T.rust, T.rustEdge, T.rustInk)
    }
}

@Composable
fun OwnChip() = Chip(tr("自訂"), T.own, T.ownEdge, T.ownInk)

/** whether the word is saved, and 不熟 / 認識 (a list's row, a box) */
@Composable
fun EntryMarks(key: String) {
    if (Store.isSaved(key)) Icon(Icons.Rounded.Bookmark, null, tint = T.oliveInk, modifier = Modifier.size(14.dp))
    MarkIcon(Store.wordStatus(key), 14.dp)
}

/** a word's mark at the end of its row: 認識, 熟悉, 不熟 (empty: the circle of a word not seen yet too) */
@Composable
fun MarkIcon(mark: Int?, size: androidx.compose.ui.unit.Dp = 18.dp, empty: Boolean = false) {
    when (mark) {
        1 -> Icon(Icons.Rounded.CheckCircle, tr("認識"), tint = T.knownInk, modifier = Modifier.size(size))
        3 -> Icon(Icons.Rounded.Visibility, tr("熟悉"), tint = T.familiarInk, modifier = Modifier.size(size))
        2 -> Icon(Icons.Rounded.Star, tr("不熟"), tint = T.unknownInk, modifier = Modifier.size(size))
        else -> if (empty) Icon(Icons.Rounded.RadioButtonUnchecked, null, tint = T.muted, modifier = Modifier.size(size))
    }
}

/** under a bar: how many 認識, 熟悉, 不熟 and not seen, each with its colour in the bar (tint: a level's own colour) */
@Composable
fun MarkLegend(c: com.unoki99.fangfang.engine.MarkCount, tint: Color? = null, new: Boolean = true) {
    @Composable fun dot(color: Color?, t: String) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        Box(Modifier.size(7.dp).background(color ?: Color.Transparent, CircleShape).border(1.dp, if (color == null) T.muted.copy(alpha = 0.6f) else Color.Transparent, CircleShape))
        Txt(t, ff(FF.Caption), T.muted)
    }
    Flow(spacing = 12.dp, lineSpacing = 2.dp) {
        dot(tint ?: T.progressBlue, tr("認識 {0}", c.active))
        dot(tint?.copy(alpha = 0.56f) ?: T.progressYellow, tr("熟悉 {0}", c.familiar))
        dot(tint?.copy(alpha = 0.28f) ?: T.progressOrange, tr("不熟 {0}", c.unknown))
        if (new) dot(null, tr("未看 {0}", c.new))
    }
}

@Composable
fun PlaceChip(text: String) = Chip(text, T.placeFill, T.placeEdge, T.twInk)

@Composable
fun NumBadge(n: Int) {
    Box(Modifier.size(20.dp).background(T.fn, CircleShape).border(1.5.dp, T.oliveEdge, CircleShape), contentAlignment = Alignment.Center) {
        Text("$n", style = ff(FF.Caption2, FontWeight.ExtraBold), color = T.oliveInk)
    }
}

@Composable
fun Panel(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().glass(RoundedCornerShape(24.dp), strong = true).padding(16.dp), content = content)
}

/** a surface in the app's plain style */
fun Modifier.surface(shape: Shape = RoundedCornerShape(18.dp), fill: Color = T.fn, edge: Color = T.fnEdge, width: Dp = 2.dp) =
    if (Desk.on) Desk.shape(shape).let { this.background(fill, it).border(minOf(width, 1.dp), edge, it) } else this.background(fill, shape).border(width, edge, shape)

// MARK: buttons

/** a glass button (as on the iPhone: Liquid Glass), round-ended */
@Composable
fun SoftButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, content: @Composable RowScope.() -> Unit) {
    GlassButton(onClick, modifier, null, enabled, T.glyph, content)
}

/** a glass button in a colour (the language's, unless one is given) */
@Composable
fun ProminentButton(onClick: () -> Unit, modifier: Modifier = Modifier, tint: Color = T.btnEdge, enabled: Boolean = true,
                    content: @Composable RowScope.() -> Unit) {
    GlassButton(onClick, modifier, tint, enabled, Color.White, content)
}

@Composable
private fun GlassButton(onClick: () -> Unit, modifier: Modifier, tint: Color?, enabled: Boolean, ink: Color, content: @Composable RowScope.() -> Unit) {
    val src = remember { MutableInteractionSource() }
    Row(
        modifier.heightIn(min = if (Desk.on) 36.dp else 40.dp).pressShrink(src).glass(RoundedCornerShape(50), tint, strong = tint != null)
            .graphicsLayer { alpha = if (enabled) 1f else 0.45f }
            .clickable(src, buttonTouch, enabled = enabled, role = androidx.compose.ui.semantics.Role.Button, onClick = onClick).hand()
            .padding(horizontal = if (Desk.on) 16.dp else 18.dp, vertical = if (Desk.on) 7.dp else 9.dp),
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
    ) {
        CompositionLocalProvider(LocalContentColor provides ink) {
            ProvideTextStyle(ff(FF.Subheadline, FontWeight.SemiBold).copy(color = ink)) { content() }
        }
    }
}

@Composable
fun IconLabel(icon: ImageVector, text: String, style: TextStyle = ff(FF.Headline), color: Color = Color.Unspecified) {
    Icon(icon, null, modifier = Modifier.size(20.dp), tint = if (color == Color.Unspecified) LocalContentColor.current else color)
    Spacer(Modifier.width(8.dp))
    Text(text, style = style, color = if (color == Color.Unspecified) LocalContentColor.current else color)
}

/** a capsule with an icon and text, e.g. 收藏 */
@Composable
fun CapsuleButton(text: String, icon: ImageVector?, on: Boolean, fill: Color, edge: Color, ink: Color, onClick: () -> Unit) {
    Row(
        Modifier.glass(CircleShape, if (on) edge else null, strong = on)
            .hand().clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) { Icon(icon, null, tint = if (on) ink else T.glyph, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(5.dp)) }
        Text(text, style = ff(FF.Subheadline, FontWeight.SemiBold), color = if (on) ink else T.glyph)
    }
}

/** Round ▶ in the 方方 style; turns red briefly if the recording can't be found. */
@Composable
fun PlayButton(path: String, size: Dp = 34.dp) {
    // (客語: no device voice reads it; only a word's own recording)
    if (path.isEmpty() || (com.unoki99.fangfang.engine.Lang.isHak && path.startsWith("tts:"))) return
    val on = Player.playing == path
    val bad = Player.failed == path
    val fill = if (bad) T.rust else if (on) T.btnEdge else T.btn.copy(alpha = 0.6f)
    val edge = if (bad) T.rustEdge else T.btnEdge
    Box(
        Modifier.size(size).glass(CircleShape, if (bad) T.rustEdge else if (on) T.btnEdge else T.btn, strong = on || bad)
            .border(1.5.dp, edge.copy(alpha = 0.7f), CircleShape).hand().clickable { Player.play(path) },
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Rounded.PlayArrow, tr("播放"), tint = T.glyph, modifier = Modifier.size(size * 0.55f))
    }
}

// MARK: swelling (a word grows a little while pressed, or under the finger while sliding over words)

@Composable
fun Modifier.swell(big: Boolean): Modifier {
    // 設定 → 指到的字放大: off = words don't swell
    val on = Prefs.swellAnim.value
    val target = if (big && on) 1.16f else 1f
    val s by animateFloatAsState(target, spring(dampingRatio = 0.8f, stiffness = 900f), label = "swell")
    return this.zIndex(if (big) 1f else 0f).graphicsLayer { scaleX = s; scaleY = s }
}

/** a tappable piece of text that swells while pressed */
@Composable
fun SwellText(text: AnnotatedString, style: TextStyle, color: Color, hot: Boolean = false, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    Text(text, style = style, color = color,
        modifier = modifier.swell(pressed || hot).clickable(interactionSource = src, indication = null, onClick = onClick))
}

// MARK: the top bar: page title, back, and the spelling / 腔口 / 聲調 buttons

@Composable
fun RomButton() {
    var rom by Prefs.rom
    var zhRom by Prefs.zhRom
    val zh = com.unoki99.fangfang.Store.isZh
    // 華語: 拼音 ⇄ 注音; 台語: 皓羅 → 台羅 → 白話字 → 方音
    Text(tr(if (zh) com.unoki99.fangfang.engine.Lang.romNames.let { n -> n[zhRom.coerceIn(0, n.size - 1)] } else ROM_NAMES[TwRom.lat(rom)]),
        style = ff(FF.Subheadline, FontWeight.Bold), color = T.btnInk,
        modifier = Modifier.clip(CircleShape).background(T.btn.copy(alpha = 0.75f)).border(1.dp, T.btnEdge.copy(alpha = 0.8f), CircleShape)
            .clickable {
                // (英語: 英式＋美式 → 美式 → 英式 → 不顯示; the cards are made again with it)
                if (com.unoki99.fangfang.Store.isEn) {
                    zhRom = (zhRom + 1) % 4; Prefs.enRom.value = zhRom; com.unoki99.fangfang.engine.EngineSettings.enRom = zhRom
                    com.unoki99.fangfang.Store.simplifiedChanged()
                } else if (zh) zhRom = (zhRom + 1) % 2 else rom = (rom + 1) % 4 }.padding(horizontal = 10.dp, vertical = 4.dp))
}

/** 台語 / 華語, and where it's said: always the coloured capsule (台語 green, 華語 blue), so you see which dictionary you're in */
@Composable
fun PlaceMenu() {
    var place by Prefs.place
    var zhPlace by Prefs.zhPlace
    val store = com.unoki99.fangfang.Store
    val zh = store.isZh
    var open by remember { mutableStateOf(false) }
    val yue = store.isYue
    val hak = store.isHak
    val ja = store.isJa
    val sv = store.isSv
    val en = store.isEn
    var accent by Prefs.hakAccent
    val fill = if (en) EN_FILL else if (sv) SV_FILL else if (ja) T.jaFill else if (hak) T.hakFill else if (yue) Color(0xFF5A4A14) else if (zh) Color(0xFF1F3D6B) else T.twFill
    val edge = if (en) EN_EDGE else if (sv) SV_EDGE else if (ja) T.jaEdge else if (hak) T.hakEdge else if (yue) Color(0xFFC9A227) else if (zh) Color(0xFF4F7DFF) else T.twEdge
    val ink = if (en) EN_INK else if (sv) SV_INK else if (ja) T.jaInk else if (hak) T.hakInk else if (yue) Color(0xFFFFE58A) else if (zh) Color(0xFF9AD0FF) else T.twInk
    val hakNames = com.unoki99.fangfang.engine.Lang.hakAccents
    val name = if (en) "英語" else if (sv) "瑞典語" else if (ja) "日語" else if (hak) "客・" + hakNames[accent.coerceIn(0, hakNames.size - 1)] else if (yue) "粵語" else if (zh) "華・" + com.unoki99.fangfang.engine.Lang.placeNames.getOrElse(zhPlace) { "臺灣" }
        else "台・" + (if (place in PLACE_NAMES.indices) PLACE_NAMES[place].take(2) else "通行")
    Box {
        Row(Modifier.clip(CircleShape).background(fill.copy(alpha = 0.8f)).border(1.dp, edge.copy(alpha = 0.85f), CircleShape).clickable { open = true }
            .padding(horizontal = 10.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            if (store.switching) { CircularProgressIndicator(Modifier.size(12.dp), color = ink, strokeWidth = 2.dp); Spacer(Modifier.width(4.dp)) }
            Text(name, style = ff(FF.Subheadline, FontWeight.Bold), color = ink)
            Icon(Icons.Rounded.KeyboardArrowDown, null, tint = ink, modifier = Modifier.size(14.dp))
        }
        DropdownMenu(open, { open = false }, containerColor = T.fn) {
            @Composable fun item(text: String, on: Boolean, onClick: () -> Unit) =
                DropdownMenuItem(text = { Text(text, color = T.glyph) },
                    leadingIcon = { if (on) Icon(Icons.Rounded.Check, null, tint = T.greenInk) else Spacer(Modifier.size(24.dp)) },
                    onClick = onClick)
            Text(tr("語言"), style = ff(FF.Caption, FontWeight.Bold), color = T.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
            item(tr("台語"), store.lang == 0) { store.setLanguage(0); open = false }
            item(tr("華語"), store.lang == 1) { store.setLanguage(1); open = false }
            item(tr("粵語"), store.lang == 2) { store.setLanguage(2); open = false }
            item(tr("客語"), store.lang == 3) { store.setLanguage(3); open = false }
            item(tr("日語"), store.lang == 4) { store.setLanguage(4); open = false }
            // (瑞典語: the computer version only)
            if (com.unoki99.fangfang.engine.Lang.count > 5) item(tr("瑞典語"), store.lang == 5) { store.setLanguage(5); open = false }
            if (com.unoki99.fangfang.engine.Lang.count > 6) item(tr("英語"), store.lang == 6) { store.setLanguage(6); open = false }
            if (yue || ja || sv) {
                // (粵語: one reading)
            } else if (hak) {
                HorizontalDivider(color = T.fnEdge)
                Text(tr("客語腔"), style = ff(FF.Caption, FontWeight.Bold), color = T.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                hakNames.forEachIndexed { i, p -> item(tr(p), accent == i) {
                    if (accent != i) { accent = i; store.hakAccentChanged() }; open = false } }
            } else if (zh) {
                HorizontalDivider(color = T.fnEdge)
                Text(tr("華語讀音"), style = ff(FF.Caption, FontWeight.Bold), color = T.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                com.unoki99.fangfang.engine.Lang.placeNames.forEachIndexed { i, p -> item(tr(p), zhPlace == i) { zhPlace = i; open = false } }
            } else {
                HorizontalDivider(color = T.fnEdge)
                Text(tr("台語腔口"), style = ff(FF.Caption, FontWeight.Bold), color = T.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
                item(tr("通行"), place < 0) { place = -1; open = false }
                PLACE_NAMES.forEachIndexed { i, p -> item(tr(p), place == i) { place = i; open = false } }
            }
        }
    }
}

@Composable
fun ToneMenu() {
    var system by Prefs.toneSys
    var marks by Prefs.toneMarks
    var glow by Prefs.toneGlow
    var open by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.06f)).clickable { open = true }
            .padding(horizontal = 9.dp, vertical = 7.dp), horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
            if (system == 0) Text(if (com.unoki99.fangfang.Store.isJa || com.unoki99.fangfang.Store.isSv) tr("色") else tr("調"), style = ff(FF.Subheadline, FontWeight.Bold), color = T.muted)
            else if (com.unoki99.fangfang.Store.isSv) {
                // 瑞典語: root, second root, prefix, suffix, linking letter, ending
                Prefs.svColors.forEach { it.value }
                for (i in 0 until 6) Box(Modifier.size(5.dp).background(Color(com.unoki99.fangfang.engine.SvColors.color(i)), CircleShape))
            } else if (com.unoki99.fangfang.Store.isJa) {
                // 日語: kanji, hiragana, katakana, particles, suffixes
                Prefs.jaColors.forEach { it.value }
                for (i in 0 until 5) Box(Modifier.size(5.dp).background(Color(com.unoki99.fangfang.engine.JaColors.color(i)), CircleShape))
            } else if (com.unoki99.fangfang.Store.isHak) for (t in com.unoki99.fangfang.engine.ToneColors.hakTones) {
                Box(Modifier.size(5.dp).background(Color(com.unoki99.fangfang.engine.ToneColors.hakColor(t)), CircleShape))
            } else if (com.unoki99.fangfang.Store.isYue) for (t in 1..6) {
                Box(Modifier.size(5.dp).background(Color(com.unoki99.fangfang.engine.ToneColors.yueColor(t)), CircleShape))
            } else if (com.unoki99.fangfang.Store.isZh) for (t in 1..4) {
                Box(Modifier.size(5.dp).background(Color(com.unoki99.fangfang.engine.ToneColors.zhColor(t)), CircleShape))
            } else for (t in if (system == 5) listOf(1, 2, 3, 5, 6, 7) else listOf(1, 2, 3, 4, 5, 6, 7, 8)) {
                Box(Modifier.size(5.dp).background(Color(com.unoki99.fangfang.engine.ToneColors.color(t, system) ?: 0xFF888888.toInt()), CircleShape))
            }
        }
        DropdownMenu(open, { open = false }, containerColor = T.fn) {
            val choices = if (com.unoki99.fangfang.Store.isSv) listOf(0 to tr("詞素顏色關"), 7 to tr("詞素顏色開"))
                else if (com.unoki99.fangfang.Store.isJa) listOf(0 to tr("文字顏色關"), 7 to tr("文字顏色開"))
                // (七聲 / 五聲 is 台語's: the other languages on / off)
                else if (com.unoki99.fangfang.Store.lang != 0) listOf(0 to tr("關"), 7 to tr("開"))
                else listOf(0 to tr("關"), 7 to tr("七聲（1 2 3 4 5 7 8）"), 5 to tr("五聲（1=8、3=4）"))
            for ((v, name) in choices) {
                DropdownMenuItem(text = { Text(name, color = if (system == v) T.greenInk else T.glyph) },
                    leadingIcon = { if (system == v) Icon(Icons.Rounded.Check, null, tint = T.greenInk) }, onClick = { system = v; open = false })
            }
            if (system != 0) {
                HorizontalDivider(color = T.fnEdge)
                DropdownMenuItem(text = { Text(tr("調號標變調"), color = T.glyph) },
                    leadingIcon = { Checkbox(marks, null) }, onClick = { marks = !marks })
                DropdownMenuItem(text = { Text(tr("聲調光暈"), color = T.glyph) },
                    leadingIcon = { Checkbox(glow, null) }, onClick = { glow = !glow })
            }
        }
    }
}

/** the spelling / 腔口 / 聲調 buttons, 電台 and 設定: together on one glass capsule, as on the iPhone */
@Composable
fun BarButtons(settings: Boolean = true) {
    Row(Modifier.glass(CircleShape).padding(horizontal = 6.dp, vertical = 3.dp), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        RomButton(); PlaceMenu(); ToneMenu()
        if (settings) RadioBarButton()
        if (settings) IconButton(onClick = { UI.settingsOpen = true }, modifier = Modifier.size(36.dp)) { Icon(Icons.Rounded.Settings, tr("設定"), tint = T.glyph) }
    }
}

/** a page's top bar: back (or close), title, the page's own buttons, then the spelling / 腔口 / 聲調 buttons */
@Composable
fun TopBar(title: String, onBack: (() -> Unit)? = null, close: Boolean = false, settings: Boolean = true,
           extra: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().statusBarsPadding().height(56.dp).padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (onBack != null) {
            GlassCircle(if (close) Icons.Rounded.Close else Icons.Rounded.ArrowBackIosNew, if (close) tr("結束") else tr("返回"), onClick = onBack)
            // (使用者: their circle at the top left of every page with ⚙︎, beside the back button)
            if (settings) ProfileBarButton()
        } else {
            // (the main pages: 我的進度 at the top left, as on the iPhone / iPad: the user's circle, in their colour)
            ProfileBarButton()
        }
        Text(title, style = ff(FF.Headline, FontWeight.Bold), color = T.glyph, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(start = 4.dp))
        extra()
        BarButtons(settings)
    }
}

/** a section title in a list */
@Composable
fun SectionTitle(text: String) {
    Text(text, style = ff(FF.Footnote, FontWeight.SemiBold), color = T.muted, modifier = Modifier.padding(start = 4.dp, top = 14.dp, bottom = 6.dp))
}

/** rows of a list on a dark panel */
@Composable
fun ListCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().glass(RoundedCornerShape(20.dp), strong = true), content = content)
}

@Composable
fun RowDivider() = HorizontalDivider(color = Color.White.copy(alpha = 0.08f), thickness = 0.5.dp, modifier = Modifier.padding(start = 16.dp))

/** a search field in the app's style */
@Composable
fun SearchField(value: String, onChange: (String) -> Unit, hint: String, modifier: Modifier = Modifier, fontSize: TextUnit = 18.sp, family: FontFamily? = null,
                onSubmit: (() -> Unit)? = null, whenEmpty: (@Composable () -> Unit)? = null) {
    val focus = remember { androidx.compose.ui.focus.FocusRequester() }
    // (with a keyboard: ⌘F / Ctrl+F puts the cursor in the search field on screen)
    DisposableEffect(focus) { SearchFocus.add(focus); onDispose { SearchFocus.remove(focus) } }
    // (Windows: one line as low as its buttons, not the phone's tall one)
    if (Desk.on) {
        val shape = RoundedCornerShape(9.dp)
        androidx.compose.foundation.text.BasicTextField(value, onChange, modifier.fillMaxWidth().focusRequester(focus), singleLine = true,
            keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = if (onSubmit != null) androidx.compose.ui.text.input.ImeAction.Search else androidx.compose.ui.text.input.ImeAction.Default),
            keyboardActions = androidx.compose.foundation.text.KeyboardActions(onSearch = { onSubmit?.invoke() }, onDone = { onSubmit?.invoke() }),
            textStyle = TextStyle(fontSize = fontSize, color = T.glyph, fontFamily = family), cursorBrush = androidx.compose.ui.graphics.SolidColor(T.btnInk),
            decorationBox = { inner ->
                Row(Modifier.fillMaxWidth().heightIn(min = 42.dp).clip(shape).background(T.fn).border(1.dp, T.fnEdge, shape).padding(start = 12.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                    Icon(Icons.Rounded.Search, null, tint = T.muted, modifier = Modifier.size(20.dp))
                    Box(Modifier.weight(1f).padding(vertical = 6.dp), contentAlignment = Alignment.CenterStart) {
                        if (value.isEmpty()) Text(hint, color = T.muted, style = TextStyle(fontSize = 15.sp), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        inner()
                    }
                    if (value.isEmpty()) whenEmpty?.invoke() else ClearIcon(value, onChange, focus)
                }
            })
        return
    }
    TextField(
        value, onChange, modifier = modifier.fillMaxWidth().border(1.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(50)).focusRequester(focus), singleLine = true,
        // (Enter searches, where there's a button to search with)
        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = if (onSubmit != null) androidx.compose.ui.text.input.ImeAction.Search else androidx.compose.ui.text.input.ImeAction.Default),
        keyboardActions = androidx.compose.foundation.text.KeyboardActions(onSearch = { onSubmit?.invoke() }, onDone = { onSubmit?.invoke() }),
        placeholder = { Text(hint, color = T.muted, style = TextStyle(fontSize = 15.sp)) },
        textStyle = TextStyle(fontSize = fontSize, color = T.glyph, fontFamily = family),
        leadingIcon = { Icon(Icons.Rounded.Search, null, tint = T.muted) },
        trailingIcon = { if (value.isEmpty()) whenEmpty?.invoke() else ClearIcon(value, onChange, focus) },
        shape = RoundedCornerShape(50),
        colors = TextFieldDefaults.colors(focusedContainerColor = T.fn.copy(alpha = 0.78f), unfocusedContainerColor = T.fn.copy(alpha = 0.55f),
            focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent, cursorColor = T.btnInk),
    )
}

/** the search fields on screen, the last one shown first: ⌘F / Ctrl+F (the Windows / Mac program) goes to it */
object SearchFocus {
    private val list = ArrayList<FocusRequester>()
    fun add(f: FocusRequester) { synchronized(list) { list.remove(f); list.add(f) } }
    fun remove(f: FocusRequester) { synchronized(list) { list.remove(f) } }
    /** true: a search field got the cursor */
    fun focus(): Boolean {
        val l = synchronized(list) { list.toList() }
        for (f in l.asReversed()) if (try { f.requestFocus(); true } catch (_: Exception) { false }) return true
        return false
    }
}

/** with a mouse: the hand over something to click */
fun Modifier.hand(): Modifier = this.pointerHoverIcon(androidx.compose.ui.input.pointer.PointerIcon.Hand)

/** the ⓧ at the end of a text field while it has text: empties it and puts the cursor back in it */
@Composable
fun ClearIcon(value: String, onChange: (String) -> Unit, focus: FocusRequester) {
    if (value.isNotEmpty()) IconButton(onClick = { onChange(""); try { focus.requestFocus() } catch (_: Exception) {} }) {
        Icon(Icons.Rounded.Cancel, tr("清除"), tint = T.muted)
    }
}
