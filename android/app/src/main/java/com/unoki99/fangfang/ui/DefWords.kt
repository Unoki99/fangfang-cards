package com.unoki99.fangfang.ui

import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.DataFiles
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import com.unoki99.fangfang.tr

// The words of the explanations, in every dictionary (as the iPhone app's DefWords.swift): a 華語 word opens its 華語
// entry, an English one its 英語 entry, a Swedish one its 瑞典語 entry, in a sheet, whatever language the dictionary is
// on. That language's dictionary is read the first time one of its words is tapped.

object DefWords {
    /** an explanation in pieces: each its text, and the language it opens in (0: not a word) */
    class Piece(val text: String, val lang: Int)
    private const val INNER = "'’-"
    private val cache = object : LinkedHashMap<String, List<Piece>>(256, 0.75f, true) {
        override fun removeEldestEntry(e: MutableMap.MutableEntry<String, List<Piece>>?) = size > 1500
    }

    private fun mandarin(): ZhDict? = Store.zh?.takeIf { it.lang == 1 } ?: LyricDicts.held(1)

    fun pieces(s: String, latin: Int): List<Piece> {
        val z = mandarin()
        val key = (if (z == null) "0" else "1") + latin + s
        synchronized(cache) { cache[key] }?.let { return it }
        val out = ArrayList<Piece>(); val plain = StringBuilder()
        fun flush() { if (plain.isNotEmpty()) { out.add(Piece(plain.toString(), 0)); plain.setLength(0) } }
        fun latinAt(i: Int) = i < s.length && s[i].code < 0x250 && s[i].isLetter()
        var i = 0
        while (i < s.length) {
            val n = Character.charCount(s.codePointAt(i))
            var j = i
            if (Zhuyin.isHan(s.codePointAt(i))) {
                while (j < s.length && Zhuyin.isHan(s.codePointAt(j))) j += Character.charCount(s.codePointAt(j))
                flush()
                val run = s.substring(i, j)
                // (no 華語 dictionary read yet: the run as one word, cut up when it's tapped)
                if (z == null) out.add(Piece(run, 1))
                else for (p in z.convertPieces(run)) out.add(Piece(p.text.joinToString(""), if (p.tw == null) 0 else 1))
            } else if (latinAt(i)) {
                // (don't, well-known: one word)
                while (j < s.length) {
                    if (latinAt(j)) j++ else if (s[j] in INNER && latinAt(j + 1)) j++ else break
                }
                val w = s.substring(i, j)
                // (English: plain letters only, so 拼音 with its marks isn't taken for it; CC-CEDICT's tai2 neither)
                val word = (latin == 5 || w.all { it.code < 128 || it == '’' || it == 'é' }) && !(j < s.length && s[j].isDigit())
                if (word) { flush(); out.add(Piece(w, latin)) } else plain.append(w)
            } else { plain.append(s, i, i + n); j = i + n }
            i = j
        }
        flush()
        synchronized(cache) { cache[key] = out }
        return out
    }

    private val files = listOf("cards", "zh", "yue", "hak", "ja", "sv", "en")
    fun installed(lang: Int): Boolean = Store.zh?.lang == lang || DataFiles.has(files[lang])

    /** the word's entry: itself, the word it's a form of (graduated → graduate), or the first word in it */
    fun key(word: String, d: ZhDict): String? {
        if (d.lang == 1) return d.seeKey(word) ?: d.convertPieces(word).firstNotNullOfOrNull { d.entryFor(it)?.k }
        val t = word.replace('’', '\'').lowercase()
        val tries = ArrayList<String>().apply { add(t); if (t.endsWith("'s")) add(t.dropLast(2)); addAll(t.split("-").filter { it.length > 1 }) }
        for (w in tries) d.svIndices(w).minOrNull()?.let { return d.entries[it].k }
        return null
    }
}

/** (in an entry: the explanations' words can be tapped; on the cards they can't, a tap turns the card) */
val LocalDefWords = staticCompositionLocalOf { false }

/** an explanation whose words can be tapped. me: the word of this entry (not a link to itself); find: a word named in
 *  【】 or 「」 in the entry's own dictionary (its key, null: not there), open: opens it */
@Composable
fun SeeText(text: String, style: TextStyle, color: Color = T.glyph, modifier: Modifier = Modifier, me: String = "", latin: Int = 6,
            find: ((String) -> String?)? = null, open: (String) -> Unit = {}, maxLines: Int = Int.MAX_VALUE) {
    if (!LocalDefWords.current) { Txt(text, style, color, modifier, maxLines); return }
    class Link(val from: Int, val to: Int, val go: () -> Unit)
    val link = T.linkInk
    val zrev = Store.zh
    val (shown, links) = remember(text, me, latin, zrev, link) {
        val b = AnnotatedString.Builder(); val ls = ArrayList<Link>()
        fun plain(t: String) {
            for (p in DefWords.pieces(t, latin)) {
                val at = b.length
                b.append(p.text)
                if (p.lang != 0 && p.text != me) ls.add(Link(at, b.length) { UI.open(Sheet.DefWord(p.text, p.lang)) })
            }
        }
        var i = 0; val part = StringBuilder()
        while (i < text.length) {
            val c = text[i]; part.append(c); i++
            val close = if (c == '【') '】' else if (c == '「') '」' else continue
            val end = text.indexOf(close, i)
            if (end <= i || end - i > 12) continue
            val word = text.substring(i, end)
            val k = (if (word == me) null else find?.invoke(word)) ?: continue
            plain(part.toString()); part.setLength(0)
            val at = b.length
            b.pushStyle(SpanStyle(color = link)); b.append(word); b.pop()
            ls.add(Link(at, b.length) { open(k) })
            i = end
        }
        plain(part.toString())
        b.toAnnotatedString() to ls
    }
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val m = if (links.isEmpty()) modifier else modifier.hand().pointerInput(links) {
        detectTapGestures { p ->
            val l = layout ?: return@detectTapGestures
            val o = l.getOffsetForPosition(p)
            // (the place between two letters nearest to the tap: the letter on either side of it that was tapped)
            val at = listOf(o, o - 1).firstOrNull { it in 0 until shown.length && l.getBoundingBox(it).inflate(3f).contains(p) } ?: return@detectTapGestures
            links.firstOrNull { at >= it.from && at < it.to }?.go?.invoke()
        }
    }
    Text(kaiRuns(shown, style), style = style, color = color, modifier = m, maxLines = maxLines, overflow = overflowFor(maxLines),
        onTextLayout = { layout = it })
}

/** a word of an explanation: its entry in its own language's dictionary */
@Composable
fun DefWordSheetRoot(word: String, lang: Int) {
    LyricPicks.version
    val d = remember(lang, LyricPicks.version, Store.zh) { LyricDicts.get(lang) }
    val k = remember(d, word) { d?.let { DefWords.key(word, it) } }
    if (d != null && k != null) { ZhEntrySheetRoot(d, k); return }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp)) { TextButton(onClick = { UI.closeSheet() }) { Text(tr("完成"), color = T.btnInk) } }
        Box(Modifier.fillMaxWidth().weight(1f).padding(24.dp), contentAlignment = Alignment.Center) {
            when {
                d != null -> Txt(tr("找不到「{0}」。", word), ff(FF.Body), T.muted)
                !DefWords.installed(lang) -> Txt(tr("還沒有{0}詞典：到「設定 → 詞典資料」安裝。", tr(Lang.names[lang])), ff(FF.Body), T.muted)
                else -> CircularProgressIndicator(color = T.greenInk)
            }
        }
    }
}
