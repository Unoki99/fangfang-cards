package com.unoki99.fangfang.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.withStyle
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.R
import com.unoki99.fangfang.engine.EngineSettings
import com.unoki99.fangfang.engine.Styled

/** 主題: 方方之夜 is the original look; 女巫小屋 a candle-lit witch's cottage; 星空 deep space; 苔蘚小窩 goblincore. */
enum class AppTheme(val raw: String, val title: String) {
    NIGHT("night", "方方之夜"), WITCH("witch", "女巫小屋"), SPACE("space", "星空"), GOBLIN("goblin", "苔蘚小窩"), WINTER("winter", "雪夜"), SAKURA("sakura", "夜櫻"), MOMIJI("momiji", "紅葉狩");

    val fontFamily: FontFamily get() = when (this) { WITCH -> FontFamily.Serif; else -> FontFamily.Default }

    companion object {
        fun of(s: String) = entries.firstOrNull { it.raw == s } ?: NIGHT
        val current: AppTheme get() = of(Prefs.theme.value)
    }
}

class Palette(
    val bg: Long, val key: Long, val keyEdge: Long, val fn: Long, val fnEdge: Long, val glyph: Long, val muted: Long,
    val blue: Long, val blueEdge: Long, val blueInk: Long, val green: Long, val greenEdge: Long, val greenInk: Long,
    val purpleInk: Long, val olive: Long, val oliveEdge: Long, val oliveInk: Long, val rust: Long, val rustEdge: Long,
    val rustInk: Long, val pink: Long, val guessInk: Long, val swapInk: Long, val pinkEdge: Long, val pinkInk: Long,
    val ownInk: Long, val own: Long, val ownEdge: Long,
)

private object P {
    val night = Palette(0x1c1c1e, 0x4a4a4c, 0x6d6d70, 0x2b2b2d, 0x4b4b4e, 0xf2f2f2, 0xa3a3a8, 0x34405e, 0x3d4f9c, 0xc8cfff, 0x44503a, 0x4f6c32, 0xd4efc0, 0xe3c6f7, 0x5a5238, 0x8c7a38, 0xf1e3ae, 0x5b4136, 0x8b4a2d, 0xf3c9b2, 0x5e3a4f, 0xff7a6e, 0xff9fd2, 0xa04a78, 0xf8cbe2, 0xc39bff, 0x4c3a5b, 0x7b3c9b)
    val witch = Palette(0x1b1611, 0x4a3b2c, 0x7d6242, 0x2a221b, 0x5a4630, 0xf4ead5, 0xb5a88d, 0x2e3550, 0x56609a, 0xdcd6ff, 0x3b4a31, 0x6e823d, 0xe0ecc2, 0xe9cff1, 0x5e4a2a, 0xab853c, 0xf7dfab, 0x5f3a29, 0xa0532f, 0xf6c8a6, 0x5a3442, 0xff7a6e, 0xff9fd2, 0x9e4f6e, 0xf7cee0, 0xcfa8ff, 0x4b3557, 0x8150a3)
    val space = Palette(0x0b0e1a, 0x262e4a, 0x46578a, 0x161b2e, 0x2f3a5e, 0xeef1ff, 0x9aa3c7, 0x1f2d5c, 0x3b5bd6, 0xc6d4ff, 0x1d4446, 0x2f8f86, 0xc4f5ec, 0xe2ccff, 0x4f4220, 0xc9a43a, 0xffe9a8, 0x56283a, 0xb0446a, 0xffc2d4, 0x4a2858, 0xff7a6e, 0xff9fd2, 0xa14fc2, 0xf3cdfc, 0xc8b4ff, 0x372d66, 0x7a5cff)
    val winter = Palette(0x10161f, 0x2e3b4d, 0x5b7290, 0x1a2330, 0x354659, 0xeef5ff, 0x9fb0c4, 0x24395a, 0x4f7fc0, 0xcfe2ff, 0x1f3b3a, 0x3f8a83, 0xc9f1ea, 0xdcd2fa, 0x3d4656, 0x8fa6c4, 0xe6eefb, 0x4a2f3a, 0x9a5a6e, 0xf6cdd8, 0x40304f, 0xff7a6e, 0xff9fd2, 0x8b5a9e, 0xf0d6f7, 0xc6b4ff, 0x35304f, 0x6f5fb0)
    val goblin = Palette(0x17170f, 0x3d3a24, 0x6e683a, 0x25261a, 0x4d4a2c, 0xeee8d2, 0xaaa58a, 0x2c3a3a, 0x4f7470, 0xcfe3dc, 0x34431f, 0x6b8a2e, 0xdcedb4, 0xdcc7e6, 0x4f4520, 0x9c8a34, 0xf0e2a2, 0x523222, 0x9a5a2c, 0xf1caa6, 0x4d3038, 0xff7a6e, 0xff9fd2, 0x8e5464, 0xf0cfd6, 0xc9b0e0, 0x3e3348, 0x75568a)
    val sakura = Palette(0x1d1418, 0x4c3440, 0x8e5d73, 0x2a1c22, 0x5b3a49, 0xfdeff4, 0xc7a9b6, 0x353a5e, 0x5a66a8, 0xd2d6ff, 0x37473a, 0x6a8a62, 0xd6ecd0, 0xeacdf5, 0x584a33, 0xa88a52, 0xf6e3b5, 0x5e3240, 0xb85878, 0xffc8d8, 0x6a3550, 0xff7a6e, 0xff9fd2, 0xe07aa6, 0xffd3e6, 0xd6b0ff, 0x4a3358, 0x8b5fb0)
    val momiji = Palette(0x1c130f, 0x4c2f22, 0x9a4f2c, 0x2a1b14, 0x5e3524, 0xf9ece2, 0xc6a898, 0x2f3550, 0x56619a, 0xd4d8ff, 0x3d4529, 0x7f8a3a, 0xe4ecc0, 0xe9cfe6, 0x5e4520, 0xc9922e, 0xfde3a6, 0x632a1c, 0xd2552b, 0xffc6a8, 0x5c2e34, 0xff7a6e, 0xff9fd2, 0xb5545f, 0xf9cdd2, 0xd0b0ef, 0x45304f, 0x86579f)
    val now: Palette
        get() = when (AppTheme.current) { AppTheme.NIGHT -> night; AppTheme.WITCH -> witch; AppTheme.SPACE -> space; AppTheme.GOBLIN -> goblin; AppTheme.WINTER -> winter; AppTheme.SAKURA -> sakura; AppTheme.MOMIJI -> momiji }
}

fun hex(v: Long): Color = Color(0xFF000000 or v)

/** the chosen theme's own colours (for 按鈕與標示的顏色: what 還原 goes back to) */
object ThemePalette { val now: Palette get() = P.now }

/** 設定 → 顏色與外觀 → 按鈕與標示的顏色: the colours chosen, over the theme's own (a family's fill .f, edge .e, letters .i) */
object CustomColors {
    private var raw = "\u0000"
    private var parsed: Map<String, Long> = emptyMap()
    /** (read through the setting, so everything drawn with it is drawn again when it changes) */
    val map: Map<String, Long> get() {
        val r = Prefs.customColors.value
        if (r != raw) {
            raw = r
            parsed = try {
                val o = org.json.JSONObject(r.ifEmpty { "{}" })
                o.keys().asSequence().mapNotNull { k -> o.optString(k).toLongOrNull(16)?.let { k to it } }.toMap()
            } catch (_: Exception) { emptyMap() }
        }
        return parsed
    }
    fun c(slot: String, def: Long): Color = hex(map[slot] ?: def)
    fun save(m: Map<String, Long>) {
        val o = org.json.JSONObject(); for ((k, v) in m.toSortedMap()) o.put(k, "%06x".format(v))
        Prefs.customColors.value = if (m.isEmpty()) "" else o.toString()
    }
    fun mix(a: Long, b: Long, t: Double): Long {
        fun ch(v: Long, s: Int) = ((v shr s) and 0xff).toDouble()
        fun m(s: Int) = Math.round(ch(a, s) * (1 - t) + ch(b, s) * t)
        return (m(16) shl 16) or (m(8) shl 8) or m(0)
    }
    /** one colour → the set: a dark fill of it, it as the edge, light letters of it */
    fun set(edge: Long) = Triple(mix(edge, 0x000000, 0.62), edge, mix(edge, 0xffffff, 0.66))
}
fun Color.argbInt(): Int = android.graphics.Color.argb((alpha * 255).toInt(), (red * 255).toInt(), (green * 255).toInt(), (blue * 255).toInt())

/** The app's colours (方方之夜 = the same as the 方方 website and Safari extension), in the chosen theme. */
object T {
    val bg get() = CustomColors.c("bg.f", P.now.bg)
    val key get() = CustomColors.c("key.f", P.now.key)
    val keyEdge get() = CustomColors.c("key.e", P.now.keyEdge)
    val fn get() = CustomColors.c("fn.f", P.now.fn)
    val fnEdge get() = CustomColors.c("fn.e", P.now.fnEdge)
    val glyph get() = CustomColors.c("glyph.f", P.now.glyph)
    val muted get() = CustomColors.c("muted.f", P.now.muted)
    val blue get() = CustomColors.c("blue.f", P.now.blue)
    val blueEdge get() = CustomColors.c("blue.e", P.now.blueEdge)
    val blueInk get() = CustomColors.c("blue.i", P.now.blueInk)
    val green get() = CustomColors.c("green.f", P.now.green)
    val greenEdge get() = CustomColors.c("green.e", P.now.greenEdge)
    val greenInk get() = CustomColors.c("green.i", P.now.greenInk)
    val purpleInk get() = hex(P.now.purpleInk)
    /** the theme's own light (a meaning's box, lit under the pointer): moonlight, a candle, a nebula, moss, ice, petals,
     *  maple leaves */
    val themeLight: Color get() = when (AppTheme.current) {
        AppTheme.NIGHT -> hex(0xAAB6F2); AppTheme.WITCH -> hex(0xF0A848); AppTheme.SPACE -> hex(0x8F7DFF); AppTheme.GOBLIN -> hex(0xA6C64E)
        AppTheme.WINTER -> hex(0x8FD3FF); AppTheme.SAKURA -> hex(0xFF9CCB); AppTheme.MOMIJI -> hex(0xFF7D3F)
    }
    /** the borders' colour as light, bright enough to read words in (borders without a hue of their own: the theme's light) */
    val edgeLight: Color get() {
        val c = fnEdge; val hi = maxOf(c.red, c.green, c.blue); val lo = minOf(c.red, c.green, c.blue); val d = hi - lo
        val s = if (hi <= 0f) 0f else d / hi
        if (s < 0.15f) return themeLight
        val h = when (hi) { c.red -> (c.green - c.blue) / d; c.green -> 2 + (c.blue - c.red) / d; else -> 4 + (c.red - c.green) / d } * 60
        return Color.hsv((h + 360) % 360, minOf(s, 0.6f), 0.94f)
    }
    /** buttons in the language's colour: 台語 green, 華語 blue, 粵語 yellow, 客語 red, 日語 pink */
    val btn get() = when (com.unoki99.fangfang.Store.lang) { 6 -> enFill; 5 -> svFill; 4 -> jaFill; 3 -> hakFill; 2 -> yueFill; 1 -> zhFill; else -> twFill }
    val btnEdge get() = when (com.unoki99.fangfang.Store.lang) { 6 -> enEdge; 5 -> svEdge; 4 -> jaEdge; 3 -> hakEdge; 2 -> yueEdge; 1 -> zhEdge; else -> twEdge }
    val btnInk get() = when (com.unoki99.fangfang.Store.lang) { 6 -> enInk; 5 -> svInk; 4 -> jaInk; 3 -> hakInk; 2 -> yueInk; 1 -> zhInk; else -> twInk }
    /** 台語's green (the same in every theme, unless chosen in 按鈕與標示的顏色) */
    val twFill get() = CustomColors.c("tw.f", 0x1D4630); val twEdge get() = CustomColors.c("tw.e", 0x3FAE66); val twInk get() = CustomColors.c("tw.i", 0xB6F0C8)
    /** 客語's red */
    val hakFill get() = CustomColors.c("hak.f", 0x5A1E2A); val hakEdge get() = CustomColors.c("hak.e", 0xD8434F); val hakInk get() = CustomColors.c("hak.i", 0xFFB3B8)
    /** 日語's pink */
    val jaFill get() = CustomColors.c("ja.f", 0x5A2346); val jaEdge get() = CustomColors.c("ja.e", 0xFF8CC6); val jaInk get() = CustomColors.c("ja.i", 0xFFC9E4)
    /** 瑞典語's teal */
    val svFill get() = CustomColors.c("sv.f", 0x124A46); val svEdge get() = CustomColors.c("sv.e", 0x2EC4B6); val svInk get() = CustomColors.c("sv.i", 0x9FF3E8)
    /** 英語's orange */
    val enFill get() = CustomColors.c("en.f", 0x5A3214); val enEdge get() = CustomColors.c("en.e", 0xF08A3C); val enInk get() = CustomColors.c("en.i", 0xFFD2A8)
    /** 華語's buttons: the theme's blue, unless chosen */
    val zhFill get() = CustomColors.c("zh.f", P.now.blue); val zhEdge get() = CustomColors.c("zh.e", P.now.blueEdge); val zhInk get() = CustomColors.c("zh.i", P.now.blueInk)
    /** 粵語's buttons: the theme's yellow, unless chosen */
    val yueFill get() = CustomColors.c("yue.f", P.now.olive); val yueEdge get() = CustomColors.c("yue.e", P.now.oliveEdge); val yueInk get() = CustomColors.c("yue.i", P.now.oliveInk)
    val olive get() = CustomColors.c("olive.f", P.now.olive)
    val oliveEdge get() = CustomColors.c("olive.e", P.now.oliveEdge)
    val oliveInk get() = CustomColors.c("olive.i", P.now.oliveInk)
    val rust get() = CustomColors.c("rust.f", P.now.rust)
    val rustEdge get() = CustomColors.c("rust.e", P.now.rustEdge)
    val rustInk get() = CustomColors.c("rust.i", P.now.rustInk)
    val pink get() = CustomColors.c("pink.f", P.now.pink)
    val guessInk get() = hex(P.now.guessInk)
    val swapInk get() = hex(P.now.swapInk)
    val pinkEdge get() = CustomColors.c("pink.e", P.now.pinkEdge)
    val pinkInk get() = CustomColors.c("pink.i", P.now.pinkInk)
    val ownInk get() = CustomColors.c("own.i", P.now.ownInk)
    val own get() = CustomColors.c("own.f", P.now.own)
    val ownEdge get() = CustomColors.c("own.e", P.now.ownEdge)
    // (single things, each chosen on its own in 按鈕與標示的顏色; unless chosen, the colour of their kind)
    private fun role(id: String, part: String, base: Color): Color = CustomColors.map["$id.$part"]?.let { hex(it) } ?: base
    /** 認識: the button, the stamp and the glow when swiping, its label */
    val knownFill get() = role("known", "f", green); val knownEdge get() = role("known", "e", greenEdge); val knownInk get() = role("known", "i", greenInk)
    /** 熟悉: the button, the stamp and the glow when swiping down, its label */
    val familiarFill get() = role("familiar", "f", olive); val familiarEdge get() = role("familiar", "e", oliveEdge); val familiarInk get() = role("familiar", "i", oliveInk)
    /** a word by its mark (WordMark): green 認識, yellow 熟悉, red 不熟; null: not seen */
    fun markInk(s: Int?): Color? = when (s) { 1 -> knownInk; 3 -> familiarInk; 2 -> unknownInk; else -> null }
    fun markEdge(s: Int?): Color? = when (s) { 1 -> knownEdge; 3 -> familiarEdge; 2 -> unknownEdge; else -> null }
    /** how much is known, in bars, grids and lists: 認識 blue, 熟悉 yellow, 不熟 orange */
    val progressBlue = Color(0xFF6EAAFF); val progressYellow = Color(0xFFFFE066); val progressOrange = Color(0xFFFFA94D)
    fun progressInk(s: Int?): Color? = when (s) { 1 -> progressBlue; 3 -> progressYellow; 2 -> progressOrange; else -> null }
    /** 不熟: the button, the stamp and the glow when swiping, its label */
    val unknownFill get() = role("unknown", "f", rust); val unknownEdge get() = role("unknown", "e", rustEdge); val unknownInk get() = role("unknown", "i", rustInk)
    /** 答對: the right answer in a quiz, "答對了" */
    val correctFill get() = role("correct", "f", green); val correctEdge get() = role("correct", "e", greenEdge); val correctInk get() = role("correct", "i", greenInk)
    /** 答錯: the wrong answer picked, "答錯了" */
    val wrongFill get() = role("wrong", "f", rust); val wrongEdge get() = role("wrong", "e", rustEdge); val wrongInk get() = role("wrong", "i", rustInk)
    /** 學會了: a round done, words learned */
    val doneInk get() = role("done", "i", greenInk)
    /** 收藏: the save button once saved */
    val saveFill get() = role("save", "f", olive); val saveEdge get() = role("save", "e", oliveEdge); val saveInk get() = role("save", "i", oliveInk)
    /** 譯: the translate button of example sentences, and the translation */
    val transFill get() = role("trans", "f", olive); val transEdge get() = role("trans", "e", oliveEdge); val transInk get() = role("trans", "i", oliveInk)
    /** readings (皓羅, 拼音…) under the words */
    val readingInk get() = role("reading", "i", greenInk)
    /** the words of a sentence that can be tapped */
    val linkInk get() = role("link", "i", blueInk)

    // (台語's places: its green, as on iOS)
    val placeFill = Color(0xFF1D4630)
    val placeEdge = Color(0xFF3FAE66)

    /** 皓羅 / 台羅 / 白話字 text (DejaVu Sans subset, so the tone marks sit right) */
    val lat = FontFamily(Font(R.font.haolo))

    fun syncEngine() {
        EngineSettings.guessInk = guessInk.argbInt()
        EngineSettings.swapInk = swapInk.argbInt()
    }
}

val ROM_NAMES = listOf("皓羅", "台羅", "白話字", "方音")

/** 台語's spelling 3: 方音 only (the reading line is 方音, and no 方音 line under it) */
object TwRom {
    val hongimOnly: Boolean get() = Prefs.rom.value == 3
    /** the 方音 line under a 羅馬字 reading: not when 方音 is the reading itself */
    val line: Boolean get() = Prefs.rom.value != 3
    /** the spelling of the main reading line */
    fun lat(rom: Int): Int = if (rom == 3) 3 else rom.coerceIn(0, 2)
    /** one of a word's ready-made readings (皓羅, 台羅, 白話字), or its 方音 */
    fun of(r: List<String>, z: String, rom: Int): String =
        if (rom == 3) com.unoki99.fangfang.engine.EngineSettings.hongim(z) else r[rom.coerceIn(0, r.size - 1)]
}

/** the 10 places of the MOE dictionary's 語音差異, in the data's order (腔口 index = position) */
val PLACE_NAMES = listOf("鹿港偏泉腔", "三峽偏泉腔", "臺北偏泉腔", "宜蘭偏漳腔", "臺南混合腔",
    "高雄混合腔", "金門偏泉腔", "馬公偏泉腔", "新竹偏泉腔", "臺中偏漳腔")

object TextSize {
    val names = listOf("100%", "110%", "120%", "135%", "160%", "190%")
    val factors = listOf(1f, 1.1f, 1.2f, 1.35f, 1.6f, 1.9f)
    fun factor(level: Int) = factors[level.coerceIn(0, factors.size - 1)]
}

/** Styled text (from the engine) as text for the screen; coloured pieces glow a little when 聲調顏色 is on */
fun Styled.annotated(base: Color? = null, glow: Boolean = Prefs.toneSys.value != 0 && Prefs.toneGlow.value): AnnotatedString =
    buildAnnotatedString {
        for (s in this@annotated) {
            val c = s.c?.let { Color(it) }
            if (c != null) {
                withStyle(SpanStyle(color = c, shadow = if (glow) Shadow(c.copy(alpha = 0.85f), blurRadius = 12f) else null)) { append(s.t) }
            } else if (base != null) {
                withStyle(SpanStyle(color = base)) { append(s.t) }
            } else append(s.t)
        }
    }

@Composable
fun rememberAnnotated(s: Styled, base: Color? = null): AnnotatedString {
    val glow = Prefs.toneSys.value != 0 && Prefs.toneGlow.value
    return remember(s, base, glow) { s.annotated(base, glow) }
}
