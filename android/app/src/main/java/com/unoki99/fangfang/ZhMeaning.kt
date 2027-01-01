package com.unoki99.fangfang

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.unoki99.fangfang.engine.*
import com.unoki99.fangfang.ui.Gemini
import java.io.File

/** 華語's meanings: two of 中文, Swedish and English (設定 → 語言與讀音 → 華語), the first on the left on the cards and in the
 *  entries, and the only one in lists and practice. As ZhMeaning in the iPhone / iPad's ZhExtras.swift */
object ZhMeaning {
    /** 0 中文 and English, 1 中文 and Swedish, 2 Swedish and English */
    val pair: Int get() = Prefs.zhMeaningPair.value.coerceIn(0, 2)
    /** the second of the two comes first */
    val second: Boolean get() = Prefs.zhEnglish.value
    /** the main meaning is the Swedish one */
    val swedish: Boolean get() = if (pair == 1) second else pair == 2 && !second
    /** the main meaning isn't the 中文 one (ZhEntry.foreign gives it) */
    val main: Boolean get() = second || pair == 2
    /** the two languages, as the switches name them */
    val names: Pair<String, String> get() = when (pair) { 1 -> tr("中文") to tr("瑞典文"); 2 -> tr("瑞典文") to tr("英文"); else -> tr("中文") to tr("英文") }

    /** (changes when the AI has made a word's Swedish: the pages showing it draw again) */
    var version by mutableIntStateOf(0); private set
    private val asked = HashSet<String>()
    private val file get() = File(Store.app.filesDir, "zh-sv-ai.json")
    private var read = false
    @Suppress("UNCHECKED_CAST")
    private fun load() {
        if (read) return
        read = true
        try { if (file.exists()) ZhSwedish.made = (JReader(file.readText()).any() as? Map<String, Any?>)?.mapNotNull { (k, v) -> (v as? String)?.let { k to it } }?.toMap() ?: emptyMap() } catch (_: Exception) {}
    }

    /** a word without Swedish: asked of the AI chosen in 設定, once */
    suspend fun make(e: ZhEntry) {
        load()
        val en = e.enList
        if (!Gemini.on || en.isEmpty() || ZhSwedish.meanings(e.k).isNotEmpty() || !asked.add(e.k)) return
        val prompt = """Translate this entry of a Chinese–English dictionary into Swedish, as a Chinese–Swedish dictionary would write it: short natural Swedish equivalents, verbs in the infinitive without "att", nouns in the indefinite form without article, one string for each English sense, in the same order. Keep notes short, in parentheses. Translate only the English given; add no meanings of your own.
Word: ${e.h}
English: ${en.joinToString("; ")}
Answer with JSON only: {"sv": ["…", "…"]}"""
        val l = try { Gemini.ask(prompt, fast = true).optJSONArray("sv") } catch (x: kotlinx.coroutines.CancellationException) { asked.remove(e.k); throw x } catch (_: Exception) { null }
        if (l == null) { asked.remove(e.k); return }
        val out = (0 until l.length()).map { l.optString(it).replace(";", ",").trim() }.filter { it.isNotEmpty() }
        if (out.isEmpty()) return
        ZhSwedish.made = ZhSwedish.made + (e.k to out.joinToString("; "))
        version++
        try { Store.writeAtomic(file, JWriter.any(ZhSwedish.made)) } catch (_: Exception) {}
    }
    fun begin() = load()
}

/** 華語: its Swedish meanings (none: not written yet) */
val ZhEntry.svList: List<String> get() { ZhMeaning.version; return ZhSwedish.meanings(k) }
/** what's shown where the main meaning isn't the 中文 one: the Swedish when 設定 says so (the English when the word has no
 *  Swedish), else the English */
val ZhEntry.foreign: List<String> get() = if (ZhMeaning.swedish && Lang.kind(k) == 1) svList.ifEmpty { enList } else enList
