package com.unoki99.fangfang.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** 歌詞翻譯: the song's lines in another language, made by the AI once and kept here apart from the lyrics (their times
 *  aren't touched). Lyrics whose words change need it made again. (As LyricsEnglish in Lyrics.swift.) */
object LyricsTrans {
    const val TAIGI = "Taiwanese Hokkien"
    /** the languages to pick: 台語 first, then those of 例句翻成 */
    val langs: List<Pair<String, String>> get() = listOf(TAIGI to "台語") + Translate.langs
    val lang: String get() = Prefs.lyricsTransLang.value.let { l -> if (langs.any { it.first == l }) l else "English" }
    val langName: String get() = langs.firstOrNull { it.first == lang }?.second ?: lang

    private class Saved(val src: String, val lines: List<String>)
    private val saved = mutableStateMapOf<String, Saved>()
    private val busy = mutableStateMapOf<String, Boolean>()
    private val failed = mutableStateMapOf<String, String>()
    private var loaded = false
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private fun load() {
        if (loaded) return
        loaded = true
        try {
            (JReader(Prefs.lyricsTransLines.value.ifEmpty { "{}" }).any() as? Map<*, *>)?.forEach { (k, v) ->
                val m = v as? Map<*, *> ?: return@forEach
                if (k is String) saved[k] = Saved(m["src"] as? String ?: "", (m["lines"] as? List<*>)?.map { it as? String ?: "" } ?: emptyList())
            }
        } catch (_: Exception) {}
    }
    private fun lines(): List<String> = YtLyricsState.pick?.lines?.map { it.text.trim() }?.filter { it.isNotEmpty() } ?: emptyList()
    private fun stamp(l: List<String>) = l.joinToString("\n").hashCode().toString(36)
    private fun id(song: YtSong) = (YtLyricsState.picksKey(song) ?: "") + "|" + lang

    /** a line's words (as shown) → its translation; null: turned off, or not made yet */
    fun shown(song: YtSong?): Map<String, String>? = if (Prefs.lyricsTrans.value && song != null) made(song) else null
    fun made(song: YtSong): Map<String, String>? {
        load()
        val l = lines()
        val s = saved[id(song)] ?: return null
        if (l.isEmpty() || s.src != stamp(l)) return null
        val out = HashMap<String, String>()
        l.forEachIndexed { i, x -> s.lines.getOrNull(i)?.let { t -> out.putIfAbsent(x, t); out.putIfAbsent(LyricsScript.shown(x), t) } }
        return out
    }
    fun isBusy(song: YtSong) = busy[id(song)] == true
    fun failure(song: YtSong) = failed[id(song)]

    /** the AI translates the song's lines into the language picked, a line for each */
    fun make(song: YtSong) {
        load()
        val k = id(song); val ls = lines()
        if (ls.isEmpty() || busy[k] == true) return
        busy[k] = true; failed.remove(k)
        val target = if (lang == TAIGI) "Taiwanese Hokkien (台語), written in Han characters the way Taiwan's Ministry of Education dictionary (教育部臺灣台語常用詞辭典) writes them, with everyday spoken Taiwanese words and grammar (not Mandarin read aloud)" else lang
        val numbered = ls.mapIndexed { i, t -> "${i + 1}. $t" }.joinToString("\n")
        val p = """These are the lyrics of the song "${song.title}" by ${song.artist}, one line each, numbered. They may be in Taiwanese Hokkien (台語), Mandarin, Cantonese, Hakka, Japanese or another language, or a mix.
Translate each line into natural $target that keeps the meaning and feeling of the song (not word for word). Use the lines around it to understand a line. A line that's only sounds (la la, oh) stays as it is.
$numbered
Reply with JSON only: {"lines": ["...", "..."]}: exactly ${ls.size} strings, the translation of line 1, line 2 … in order, without the numbers."""
        scope.launch {
            try {
                val a = Gemini.ask(p).optJSONArray("lines") ?: throw Gemini.Failure(0, "")
                val got = (0 until a.length()).map { a.optString(it).trim() }
                if (got.isEmpty()) throw Gemini.Failure(0, "")
                saved[k] = Saved(stamp(ls), List(ls.size) { got.getOrElse(it) { "" } })
                while (saved.size > 200) saved.remove(saved.keys.first { it != k })
                Prefs.lyricsTransLines.value = JWriter.any(saved.mapValues { mapOf("src" to it.value.src, "lines" to it.value.lines) })
            } catch (e: Throwable) { failed[k] = Gemini.message(e) }
            busy.remove(k)
        }
    }
}

/** 譯 in the lyrics' tools: on or off, the language, made again */
@Composable
fun LyricsTransMenu(song: YtSong?) {
    if (song == null) return
    var open by remember { mutableStateOf(false) }
    val on = Prefs.lyricsTrans.value
    Box {
        TextButton(onClick = { open = true }) { Text("譯", color = if (on) T.transInk else T.muted, fontWeight = FontWeight.Bold) }
        DropdownMenu(open, { open = false }, containerColor = T.fn) {
            DropdownMenuItem(text = { Text(tr("歌詞翻譯"), color = T.glyph) }, leadingIcon = { if (on) Icon(Icons.Rounded.Check, null, tint = T.greenInk) else Spacer(Modifier.size(24.dp)) },
                onClick = { Prefs.lyricsTrans.value = !on; open = false })
            if (on && LyricsTrans.made(song) != null) DropdownMenuItem(text = { Text(tr("重新翻譯"), color = T.glyph) },
                leadingIcon = { Icon(Icons.Rounded.Refresh, null, tint = T.glyph) }, onClick = { LyricsTrans.make(song); open = false })
            HorizontalDivider(color = T.fnEdge)
            for ((code, name) in LyricsTrans.langs) DropdownMenuItem(text = { Text(name, color = if (code == LyricsTrans.lang) T.greenInk else T.glyph) },
                onClick = { Prefs.lyricsTransLang.value = code; Prefs.lyricsTrans.value = true; open = false })
        }
    }
}

/** with 歌詞翻譯 on and none made for this song yet: the button to make it */
@Composable
fun LyricsTransRow(song: YtSong?) {
    if (song == null || !Prefs.lyricsTrans.value || YtLyricsState.pick == null || LyricsTrans.made(song) != null) return
    Column(Modifier.fillMaxWidth().padding(vertical = 6.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (LyricsTrans.isBusy(song)) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CircularProgressIndicator(Modifier.size(18.dp), color = T.transInk, strokeWidth = 2.dp); Txt(tr("翻譯中…"), ff(FF.Footnote), T.muted)
        } else if (Gemini.on) ProminentButton({ LyricsTrans.make(song) }) { IconLabel(Icons.Rounded.AutoAwesome, tr("AI 翻譯成{0}", LyricsTrans.langName)) }
        else Txt(tr("請先開啟 AI 功能（設定 → 詞典）"), ff(FF.Caption), T.muted)
        LyricsTrans.failure(song)?.let { Txt(it, ff(FF.Caption), T.rustInk) }
    }
}
