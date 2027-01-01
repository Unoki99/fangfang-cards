package com.unoki99.fangfang

import android.content.Context
import com.unoki99.fangfang.engine.EngineFiles
import com.unoki99.fangfang.engine.cps
import org.json.JSONObject

/** The app's own language, for buttons, menus and explanations: 中文 (as the code is written) or English (from
 *  assets/ui_en.json, keyed by the Chinese text), or 中文 in 簡體 (made from the same text, character by character:
 *  install/ui_hans.txt). The dictionaries' content (meanings, examples) stays as it is. */
object UILang {
    private var ctx: Context? = null
    private var table: Map<String, String>? = null

    fun init(c: Context) {
        val a = c.applicationContext
        ctx = a
        // (the engine's text files and 簡體's characters: assets install/…)
        EngineFiles.source = { n -> try { a.assets.open("install/$n").bufferedReader().use { it.readText() } } catch (_: Exception) { null } }
    }

    /** 設定 → 介面語言 (a Compose state: the screens redraw when it changes) */
    val english: Boolean get() = Prefs.uiLanguage.value == 1

    val hans: Boolean get() = Prefs.uiLanguage.value == 2

    /** 正體 character → 簡體 (two lines of the same length) */
    private val pairs: Map<String, String> by lazy {
        val l = EngineFiles.text("ui_hans.txt")?.split("\n")?.map { it.trimEnd('\r') }?.filter { it.isNotEmpty() } ?: emptyList()
        if (l.size < 2) emptyMap() else l[0].cps().zip(l[1].cps()).toMap()
    }
    /** words that aren't one character for one (著 is 着 except in these) */
    private val words = listOf("着作" to "著作", "着名" to "著名", "着者" to "著者", "显着" to "显著", "原着" to "原著", "名着" to "名著", "土着" to "土著",
        "编着" to "编著", "译着" to "译著", "了望" to "瞭望", "干坤" to "乾坤", "计画" to "计划", "规画" to "规划", "回覆" to "回复", "答覆" to "答复")
    private val made = java.util.concurrent.ConcurrentHashMap<String, String>()
    /** the app's own 中文, in 簡體 when that's chosen. (The language's own words in an explanation, between ⟦ and ⟧, stay as they are.) */
    fun zh(s: String): String = if (hans) toHans(s) else s
    fun toHans(s: String): String = made[s] ?: run {
        var keep = false
        var out = s.cps().joinToString("") { c -> if (c == "⟦") keep = true else if (c == "⟧") keep = false; if (keep) c else pairs[c] ?: c }
        for ((a, b) in words) if (a in out) out = out.replace(a, b)
        if (made.size > 6000) made.clear()
        made[s] = out
        out
    }

    /** the English for a piece of text (with {0} {1}… where the values go), or null */
    fun english(key: String): String? {
        if (table == null) {
            table = try {
                val o = JSONObject(ctx!!.assets.open("ui_en.json").bufferedReader().use { it.readText() })
                buildMap { for (k in o.keys()) put(k, o.getString(k)) }
            } catch (_: Exception) { emptyMap() }
        }
        return table?.get(key)
    }

    /** a name the app puts together (the 新詞 groups, the HSK/TOCFL levels), in the app's language */
    fun label(s: String): String {
        if (!english) return zh(s)
        english(s)?.let { return it }
        var t = s
        for ((a, b) in parts) t = t.replace(a, b)
        return t
    }
    private val parts = listOf(
        "漢字・更多常用字" to "Characters · more common ones", "漢字・" to "Characters · ",
        "常用字 " to "Common characters ", "常用詞 " to "Common words ",
        // (TOCFL's 7 levels as 1–7, the way they're known in English)
        "準備一級" to "1", "準備二級" to "2", "入門級" to "3", "基礎級" to "4",
        "進階級" to "5", "高階級" to "6", "流利級" to "7",
    )
}

/** the app's text in the language chosen (設定 → 介面語言); {0} {1}… are the values put in; numbers get their
 *  thousands separators */
fun tr(key: String, vararg a: Any?): String {
    val en = UILang.english
    var s = (if (en) UILang.english(key) else null) ?: UILang.zh(key)
    a.forEachIndexed { i, v ->
        // (values aren't looked up: a word or character from the dictionary never turns into English by accident;
        // the app's own text is translated where it's made, tr("…"))
        val t = when (v) {
            is Int, is Long -> "%,d".format(v)
            null -> ""
            else -> v.toString()
        }
        s = s.replace("{$i}", t)
    }
    return s
}
