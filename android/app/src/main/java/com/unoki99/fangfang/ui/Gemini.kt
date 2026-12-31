package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.Card
import com.unoki99.fangfang.engine.Lang
import com.unoki99.fangfang.engine.Simp
import com.unoki99.fangfang.engine.Zhuyin
import com.unoki99.fangfang.engine.cps
import com.unoki99.fangfang.engine.firstCp
import com.unoki99.fangfang.engine.plain
import com.unoki99.fangfang.tr
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

// MARK: - Gemini (your own API key, 設定 → 詞典 → Gemini; the same as the iPhone app's Gemini.swift)
//
// Only used when you turn it on and give it your own key (from Google AI Studio): nothing is sent anywhere otherwise.
// 1. A dictionary search that finds nothing asks it for the words you most likely meant (Chinese words; 日語 and 瑞典語:
//    words of that language), shown as the dictionary's words. 華語: a Chinese term it knows can be added to 自訂.
// 2. 本週學習 → 造句: write a sentence with one of the week's words; it corrects how the word is used, then shows the
//    whole sentence corrected.

object Gemini {
    const val defaultModel = "gemini-3.5-flash"
    /** the models to choose from: code, name (only these two; one chosen before that isn't is the default) */
    val models = listOf("gemini-3.5-flash" to "Gemini 3.5 Flash", "gemini-2.5-flash" to "Gemini 2.5 Flash")
    val key: String get() = Prefs.geminiKey.value.trim()
    val model: String get() = Prefs.geminiModel.value.trim().let { m -> if (models.any { it.first == m }) m else defaultModel }
    /** turned on, with a key */
    val on: Boolean get() = Prefs.geminiOn.value && key.isNotEmpty()

    class Failure(val code: Int, val msg: String) : Exception(msg)

    /** the model quick questions go to (looking a word up, translating an example): Flash-Lite answers in about half
     *  the time; when the key can't use it, the model chosen in 設定 is used instead */
    const val fastModel = "gemini-3.5-flash-lite"
    @Volatile private var fastFailed = false

    /** how much the model thinks first: Gemini 2.5 by a budget (0: none, -1: as much as it needs), Gemini 3 by a level.
     *  Looking words up and translating think as little as they can (Gemini 3 thinks a while when it isn't told). */
    private fun thinking(think: Boolean, m: String): JSONObject =
        if (m.startsWith("gemini-2.")) JSONObject().put("thinkingBudget", if (think) -1 else 0)
        else JSONObject().put("thinkingLevel", if (think) "medium" else "minimal")

    /** one question; the answer is JSON (an object). think: let the model think it through (造句, grammar); fast: a quick
     *  question (Flash-Lite) */
    suspend fun ask(prompt: String, think: Boolean = false, fast: Boolean = false, files: List<Pair<String, ByteArray>> = emptyList(), hurry: Boolean = false): JSONObject {
        if (key.isEmpty()) throw Failure(-1, "")
        if (hurry) return firstOf(prompt)
        if (fast && !think && !fastFailed && model != fastModel) {
            try { return post(prompt, fastModel, false) } catch (e: Failure) {
                // (not a model this key can use: the chosen one from now on; a wrong key says so there too)
                if (e.code == 400 || e.code == 403 || e.code == 404) fastFailed = true else throw e
            }
        }
        return patiently(prompt, think, files)
    }

    /** somebody is waiting in the middle of a practice: the chosen model asked, and when it hasn't answered in four
     *  seconds (or couldn't), Flash-Lite too: whichever answers first. Neither within 20 seconds of being asked: an
     *  error. (Each on its own, not a child of this: a request on its way can't be stopped, and the slower one would
     *  have been waited for) */
    private suspend fun firstOf(prompt: String): JSONObject {
        val main = model
        val spare = if (fastFailed || main == fastModel) (if (main.startsWith("gemini-3")) "gemini-2.5-flash" else "gemini-3.5-flash") else fastModel
        val scope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.IO)
        val out = kotlinx.coroutines.channels.Channel<Triple<String, JSONObject?, Exception?>>(3)
        fun one(m: String) = scope.launch {
            val r = try { Triple(m, post(prompt, m, false, limit = 20000), null) } catch (e: Exception) { Triple(m, null, e) }
            out.trySend(r)
        }
        try {
            one(main)
            scope.launch { delay(4000); out.trySend(Triple("", null, null)) }
            var running = 1; var both = false; var last: Exception = Failure(0, "")
            while (true) {
                val (m, j, e) = out.receive()
                if (j != null) return j
                if (e != null) {
                    running--
                    val f = e as? Failure
                    // (a key that's wrong is wrong for both; what's said about the chosen model is the one shown)
                    if (m == main && f != null && (f.code == 401 || f.code == 403)) throw e
                    if (m == spare && f != null && f.code in listOf(400, 403, 404)) fastFailed = true
                    if (!both || m == main) last = e
                }
                if (!both) { both = true; running++; one(spare) } else if (running == 0) throw last
            }
        } finally { scope.cancel() }
    }

    /** Google's servers busy (503 "high demand", 500, 502, 504, an overloaded 429), the answer too slow, cut off or
     *  unreadable: asked again a moment later, then of the other model, and in the end with less thinking. A wrong key,
     *  the day's free uses gone: said at once */
    private suspend fun patiently(prompt: String, think: Boolean, files: List<Pair<String, ByteArray>>): JSONObject {
        val other = if (model.startsWith("gemini-3")) "gemini-2.5-flash" else "gemini-3.5-flash"
        val plan = mutableListOf(Triple(model, think, 0L), Triple(model, think, 2000L), Triple(other, think, 3000L))
        if (think) plan.add(Triple(other, false, 1000L))
        var last: Exception = Failure(0, "")
        var i = 0
        while (i < plan.size) {
            val (m, t, wait) = plan[i]
            if (wait > 0) kotlinx.coroutines.delay(wait)
            try { return post(prompt, m, t, files) } catch (e: Exception) {
                last = e
                val timeout = e is java.net.SocketTimeoutException
                if (timeout) {
                    if (!t) throw e
                    val j = plan.indices.firstOrNull { it > i && !plan[it].second }
                    if (j != null) i = j else { plan.add(Triple(model, false, 0L)); i = plan.size - 1 }
                    continue
                }
                val f = e as? Failure
                val busy = f != null && (f.code in listOf(0, 500, 502, 503, 504) ||
                    (f.code == 429 && f.msg.lowercase().let { it.contains("overload") || it.contains("demand") || it.contains("per minute") || it.contains("unavailable") }))
                if (!busy && e !is java.io.IOException) throw e
                if (f != null && f.code !in listOf(0, 429, 500, 502, 503, 504)) throw e
                i++
            }
        }
        throw last
    }

    private suspend fun post(prompt: String, m: String, think: Boolean, files: List<Pair<String, ByteArray>> = emptyList(), limit: Int = 0): JSONObject = withContext(Dispatchers.IO) {
        val c = URL("https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent").openConnection() as HttpURLConnection
        c.requestMethod = "POST"; c.doOutput = true; c.connectTimeout = 15000; c.readTimeout = if (limit > 0) limit else if (think) 150000 else 45000
        c.setRequestProperty("Content-Type", "application/json"); c.setRequestProperty("x-goog-api-key", key)
        val config = JSONObject().put("responseMimeType", "application/json").put("thinkingConfig", thinking(think, m))
        // (the newer models don't take a temperature any more)
        if (m == "gemini-2.5-flash" || m == "gemini-3.5-flash") config.put("temperature", 0.2)
        // (files: (their kind, what's in them), read along with the question)
        val asked = JSONArray()
        for ((mime, d) in files) asked.put(JSONObject().put("inline_data", JSONObject().put("mime_type", mime).put("data", java.util.Base64.getEncoder().encodeToString(d))))
        val body = JSONObject().put("contents", JSONArray().put(JSONObject().put("role", "user").put("parts", asked.put(JSONObject().put("text", prompt)))))
            .put("generationConfig", config.put("maxOutputTokens", if (files.isNotEmpty()) 65536 else if (think) 32768 else 8192))
        c.outputStream.use { it.write(body.toString().toByteArray()) }
        val code = c.responseCode
        if (code != 200) {
            val e = try { c.errorStream?.bufferedReader()?.use { it.readText() } } catch (_: Exception) { null }
            val msg = try { JSONObject(e ?: "").optJSONObject("error")?.optString("message") ?: "" } catch (_: Exception) { "" }
            c.disconnect(); throw Failure(code, msg)
        }
        val t = c.inputStream.bufferedReader().use { it.readText() }; c.disconnect()
        val parts = JSONObject(t).optJSONArray("candidates")?.optJSONObject(0)?.optJSONObject("content")?.optJSONArray("parts") ?: throw Failure(0, "")
        // (a thought, if one comes back, isn't the answer)
        val text = (0 until parts.length()).mapNotNull { parts.optJSONObject(it) }.filter { !it.optBoolean("thought") }
            .joinToString("") { it.optString("text") }
            .replace("```json", "").replace("```", "").trim()
        try { JSONObject(text) } catch (_: Exception) {
            val a = text.indexOf('{'); val b = text.lastIndexOf('}')
            if (a in 0 until b) try { JSONObject(text.substring(a, b + 1)) } catch (_: Exception) { throw Failure(0, "") } else throw Failure(0, "")
        }
    }

    /** the text in a picture (螢幕讀字 on the computer: a game's or a video's lines), line by line, as written */
    suspend fun readImage(png: ByteArray): List<String> = withContext(Dispatchers.IO) {
        if (key.isEmpty()) throw Failure(-1, "")
        val m = if (fastFailed) model else fastModel
        val c = URL("https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent").openConnection() as HttpURLConnection
        c.requestMethod = "POST"; c.doOutput = true; c.connectTimeout = 15000; c.readTimeout = 45000
        c.setRequestProperty("Content-Type", "application/json"); c.setRequestProperty("x-goog-api-key", key)
        val prompt = "Transcribe the Chinese (and any other) text in this screenshot exactly as written, character for character, " +
            "in the same script (traditional or simplified), top to bottom, one entry per line of text. Leave out nothing and add nothing. " +
            "Answer with JSON: {\"lines\": [\"...\"]}"
        val parts = JSONArray()
            .put(JSONObject().put("inline_data", JSONObject().put("mime_type", "image/png").put("data", java.util.Base64.getEncoder().encodeToString(png))))
            .put(JSONObject().put("text", prompt))
        val config = JSONObject().put("responseMimeType", "application/json").put("thinkingConfig", thinking(false, m)).put("maxOutputTokens", 4096)
        val body = JSONObject().put("contents", JSONArray().put(JSONObject().put("role", "user").put("parts", parts))).put("generationConfig", config)
        c.outputStream.use { it.write(body.toString().toByteArray()) }
        val code = c.responseCode
        if (code != 200) {
            val e = try { c.errorStream?.bufferedReader()?.use { it.readText() } } catch (_: Exception) { null }
            val msg = try { JSONObject(e ?: "").optJSONObject("error")?.optString("message") ?: "" } catch (_: Exception) { "" }
            c.disconnect()
            if (code == 400 || code == 403 || code == 404) fastFailed = true
            throw Failure(code, msg)
        }
        val t = c.inputStream.bufferedReader().use { it.readText() }; c.disconnect()
        val ps = JSONObject(t).optJSONArray("candidates")?.optJSONObject(0)?.optJSONObject("content")?.optJSONArray("parts") ?: return@withContext emptyList()
        val text = (0 until ps.length()).mapNotNull { ps.optJSONObject(it) }.filter { !it.optBoolean("thought") }
            .joinToString("") { it.optString("text") }.replace("```json", "").replace("```", "").trim()
        val o = try { JSONObject(text) } catch (_: Exception) { return@withContext emptyList() }
        val a = o.optJSONArray("lines") ?: return@withContext emptyList()
        (0 until a.length()).map { a.optString(it).trim() }.filter { it.isNotEmpty() }
    }

    fun message(e: Throwable): String = when {
        e is Failure && e.code == -1 -> tr("未設定 API 金鑰（設定 → 詞典 → Gemini）")
        e is Failure && (e.code == 400 || e.code == 401 || e.code == 403) -> tr("API 金鑰無效（{0}）", e.code) + if (e.msg.isEmpty()) "" else "\n" + e.msg
        e is Failure && e.code == 429 -> tr("Gemini 忙碌或免費額度已用完（429）")
        e is Failure && e.code > 0 -> tr("Gemini 沒有回應（{0}）", e.code) + if (e.msg.isEmpty()) "" else "\n" + e.msg
        e is Failure -> tr("回應格式有誤")
        else -> tr("無法連線 Gemini：") + (e.message ?: "")
    }

    private fun script() = if (Simp.on) "Simplified" else "Traditional"
    private fun target(lang: Int): Pair<String, String> = when (lang) {
        4 -> "Japanese dictionary" to "Japanese words (dictionary forms, written as a Japanese dictionary would list them)"
        5 -> "Swedish dictionary" to "Swedish words (base forms, as a Swedish dictionary would list them: no article, no \"att\"; when the search is a meaning in Chinese, English or another language, the Swedish words for it)"
        6 -> "English dictionary" to "English words (base forms, as an English dictionary would list them: no article, no \"to\"; when the search is a meaning in Chinese, Swedish or another language, the English words for it)"
        0 -> "Taiwanese Hokkien dictionary that can also be searched with Mandarin words" to "Chinese words (Mandarin as used in Taiwan, ${script()} characters)"
        2 -> "Cantonese dictionary that can also be searched with Mandarin words" to "Chinese words (${script()} characters; Cantonese words or Mandarin ones)"
        3 -> "Taiwan Hakka dictionary that can also be searched with Mandarin words" to "Chinese words (Mandarin as used in Taiwan, ${script()} characters)"
        else -> "Mandarin Chinese dictionary" to "Chinese words (${script()} characters)"
    }

    /** 瑞典語, 英語: a word as a dictionary lists it, without the article or infinitive marker Gemini sometimes puts
     *  before it ("att springa" → springa, "to run" → run, "en bil" → bil) */
    fun latinHeadword(w: String): String {
        var s = w.trim().trim('.', ',', ';', '"', '\'')
        for (pre in listOf("att ", "en ", "ett ", "to ", "a ", "an ", "the ")) if (s.length > pre.length + 1 && s.startsWith(pre, ignoreCase = true)) { s = s.drop(pre.length); break }
        return s.trim()
    }

    class Term(val h: String, val pinyin: String, val meaning: String)
    class Suggestion(val words: List<String>, val note: String, val term: Term?,
                     /** 瑞典語, 英語: a phrase searched (久別的朋友), said as a whole (long-lost friend) */
                     val phrase: String = "") {
        /** the phrase's own words worth looking up (not "a", "the", "en", "som"…, nor ones already in words) */
        val phraseWords: List<String> get() {
            val skip = setOf("a", "an", "the", "of", "to", "and", "or", "in", "on", "at", "for", "with", "by", "is", "be",
                "en", "ett", "och", "att", "som", "i", "på", "av", "för", "med", "till", "de", "det", "den", "är", "har", "man", "inte")
            val seen = words.map { it.lowercase() }.toHashSet()
            return phrase.split(' ', '-').map { it.trim { c -> !c.isLetterOrDigit() } }
                .filter { it.length > 1 && it.lowercase() !in skip && seen.add(it.lowercase()) }.take(6)
        }
    }

    suspend fun suggest(q: String, lang: Int): Suggestion {
        val (dict, words) = target(lang)
        val han = q.cps().any { Zhuyin.isHan(it.firstCp()) }
        var p = """A learner searched a $dict for "$q" and it found nothing (or only rough matches). Work out what they most likely meant: it may be misspelt, typed in a romanisation (pinyin, zhuyin, Jyutping, Tâi-lô, Hakka pinyin, rōmaji…), written in English or another language, a description, slang, a name or a new expression.
Reply with JSON only: {"words": [...], "note": "..."}
"words": up to 8 $words, the most likely first; each one a single dictionary word or set phrase, nothing else (no readings, no explanations).
"note": at most one short sentence in ${script()} Chinese on what the search most likely was."""
        if (lang == 5 || lang == 6) {
            val l = if (lang == 5) "Swedish" else "English"
            val ex = if (lang == 5) "en gammal vän man inte har träffat på länge" else "long-lost friend"
            p += """

If the search is a phrase or sentence (more than one word, e.g. "久別的朋友"), also add "phrase": the whole of it said in natural $l, short, as a learner would write it on a card (e.g. "$ex"). If it's a single word, or already $l, "phrase": ""."""
        }
        if (han && (lang == 1 || lang == 0)) p += """

If "$q" itself is a real Chinese word, expression, name or slang term, also add "term": {"pinyin": its Mandarin reading in pinyin with tone numbers, one syllable per character separated by spaces (e.g. "chi1 fan4"), "meaning": a short explanation in ${script()} Chinese}. Otherwise "term": null."""
        val j = ask(p, fast = true)
        val ws = j.optJSONArray("words")
        val list = if (ws == null) emptyList() else (0 until ws.length()).map { ws.optString(it).trim() }
            .map { if (lang == 5 || lang == 6) latinHeadword(it) else it }.filter { it.isNotEmpty() && it != q }.distinct()
        val t = j.optJSONObject("term")
        val term = t?.optString("pinyin")?.takeIf { it.isNotEmpty() }?.let { Term(q, it, t.optString("meaning")) }
        return Suggestion(list, j.optString("note"), term, if (lang == 5 || lang == 6) j.optString("phrase").trim() else "")
    }

    class Correction(val usage: String, val corrected: String, val good: Boolean)
    suspend fun correct(word: String, reading: String, meaning: String, sentence: String, lang: Int): Correction {
        val language = listOf("Taiwanese Hokkien (written in Han characters as the Taiwan Ministry of Education does)", "Mandarin Chinese",
            "Cantonese", "Taiwan Hakka", "Japanese", "Swedish", "English")[lang.coerceIn(0, 6)]
        val p = """A learner of $language wrote a sentence to practise the word "$word"${if (reading.isEmpty()) "" else " ($reading)"}${if (meaning.isEmpty()) "" else ", meaning: $meaning"}.
Sentence: "$sentence"
Reply with JSON only: {"good": true or false, "usage": "...", "corrected": "..."}
"good": whether "$word" is used correctly and naturally.
"usage": 1–3 short sentences in ${script()} Chinese, only about how "$word" is used here: is it right, and if not, how it should be used (with a better way to say that part). Don't comment on the rest of the sentence here.
"corrected": the whole sentence corrected (grammar, word choice, punctuation) in $language, as natural as possible while keeping what the learner meant; the same sentence if it's already right."""
        val j = ask(p, think = true)
        val u = j.optString("usage").ifEmpty { throw Failure(0, "") }
        return Correction(u, j.optString("corrected").ifEmpty { sentence }, j.optBoolean("good"))
    }
}

// MARK: 例句翻譯 (the yellow 譯 button beside an example sentence's ▶)

object Translate {
    /** the languages to choose from: the name told to the AI, the name shown */
    val langs = listOf(
        "English" to "English",
        "Traditional Chinese (Taiwan Mandarin)" to "繁體中文（華語）",
        "Simplified Chinese (Mandarin)" to "简体中文（普通话）",
        "Japanese" to "日本語", "Korean" to "한국어",
        "Swedish" to "Svenska", "Norwegian (Bokmål)" to "Norsk", "Danish" to "Dansk", "Finnish" to "Suomi",
        "German" to "Deutsch", "Dutch" to "Nederlands", "French" to "Français", "Spanish" to "Español",
        "Portuguese" to "Português", "Italian" to "Italiano", "Polish" to "Polski", "Czech" to "Čeština",
        "Hungarian" to "Magyar", "Greek" to "Ελληνικά", "Russian" to "Русский", "Ukrainian" to "Українська",
        "Turkish" to "Türkçe", "Arabic" to "العربية", "Hebrew" to "עברית", "Persian" to "فارسی",
        "Hindi" to "हिन्दी", "Bengali" to "বাংলা", "Thai" to "ไทย", "Vietnamese" to "Tiếng Việt",
        "Indonesian" to "Bahasa Indonesia", "Malay" to "Bahasa Melayu", "Filipino (Tagalog)" to "Filipino",
    )
    val to: String get() = Prefs.aiTransLang.value.let { l -> if (langs.any { it.first == l }) l else "English" }
    /** the dictionary's languages, as told to the AI (0 台語 … 6 英語) */
    fun sourceName(lang: Int) = listOf("Taiwanese Hokkien (written in Han characters as the Taiwan Ministry of Education does)", "Mandarin Chinese",
        "Cantonese", "Taiwan Hakka", "Japanese", "Swedish", "English")[lang.coerceIn(0, 6)]

    private fun id(s: String) = to + "\u0001" + s
    private val done = mutableStateMapOf<String, String>()
    private val busy = mutableStateMapOf<String, Boolean>()
    private val failed = mutableStateMapOf<String, String>()
    private val open = mutableStateMapOf<String, Boolean>()
    private var loaded = false
    private fun load() {
        if (loaded) return
        loaded = true
        try {
            val o = JSONObject(Prefs.aiTransCache.value.ifEmpty { "{}" })
            for (k in o.keys()) done[k] = o.optString(k)
        } catch (_: Exception) {}
    }
    private fun save() {
        if (done.size > 600) done.keys.toList().take(done.size - 400).forEach { done.remove(it) }
        val o = JSONObject(); for ((k, v) in done) o.put(k, v)
        Prefs.aiTransCache.value = o.toString()
    }

    fun isOpen(s: String) = open[id(s)] == true
    fun text(s: String): String? { load(); return done[id(s)] }
    fun isBusy(s: String) = busy[id(s)] == true
    fun failure(s: String): String? = failed[id(s)]

    suspend fun ask(s: String, lang: Int, hint: String): String {
        val p = """Translate this ${sourceName(lang)} example sentence from a dictionary into natural, everyday $to.
Sentence: "$s"${if (hint.isEmpty()) "" else "\nIts Mandarin translation, for reference: \"$hint\""}
Keep the meaning and the tone; don't explain anything, add no reading or romanisation.
Reply with JSON only: {"translation": "..."}"""
        return Gemini.ask(p, fast = true).optString("translation").trim().ifEmpty { throw Gemini.Failure(0, "") }
    }

    /** the 譯 button: show (asking the AI the first time), or hide again */
    fun toggle(s: String, lang: Int, hint: String, scope: kotlinx.coroutines.CoroutineScope) {
        load()
        val k = id(s)
        if (open[k] == true) { open.remove(k); failed.remove(k); return }
        open[k] = true; failed.remove(k)
        if (done[k] != null || busy[k] == true) return
        busy[k] = true
        scope.launch {
            try { val t = ask(s, lang, hint); done[k] = t; save() }
            catch (e: Throwable) { failed[k] = Gemini.message(e) }
            busy.remove(k)
        }
    }
}

/** the round yellow 譯 button (the ▶ button's look): the sentence translated by the AI, shown under it. Only when AI
 *  查詞 is turned on */
@Composable
fun TranslateButton(sentence: String, lang: Int, hint: String = "", size: androidx.compose.ui.unit.Dp = 28.dp) {
    if (!Gemini.on || sentence.isEmpty()) return
    val scope = rememberCoroutineScope()
    val shown = Translate.isOpen(sentence)
    val busy = Translate.isBusy(sentence)
    Box(
        Modifier.size(size).clip(androidx.compose.foundation.shape.CircleShape)
            .background(if (shown) T.transEdge else T.transFill)
            .border(2.dp, T.transEdge, androidx.compose.foundation.shape.CircleShape)
            .hand().clickable { Translate.toggle(sentence, lang, hint, scope) },
        contentAlignment = Alignment.Center,
    ) {
        if (busy && shown) CircularProgressIndicator(Modifier.size(size * 0.5f), color = T.transInk, strokeWidth = 2.dp)
        else Text("譯", color = T.transInk, fontWeight = FontWeight.Bold, fontSize = (size.value * 0.48f).sp)
    }
}

/** under the sentence: its translation (or that it's on its way, or why it couldn't be) */
@Composable
fun TranslationLine(sentence: String) {
    if (!Gemini.on || !Translate.isOpen(sentence)) return
    val t = Translate.text(sentence)
    val f = Translate.failure(sentence)
    when {
        t != null -> Txt(t, ff(FF.Subheadline), T.transInk)
        f != null -> Txt(f, ff(FF.Footnote), T.rustInk)
        Translate.isBusy(sentence) -> Txt(tr("翻譯中…"), ff(FF.Footnote), T.muted)
    }
}

/** 設定 → 詞典 → Gemini */
@Composable
fun GeminiSettings() {
    var testing by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(14.dp)) {
        Row(Modifier.fillMaxWidth().clickable { Prefs.geminiOn.value = !Prefs.geminiOn.value }, verticalAlignment = Alignment.CenterVertically) {
            Txt(tr("用 Gemini 幫忙"), ff(FF.Body), T.glyph, modifier = Modifier.weight(1f))
            Switch(Prefs.geminiOn.value, { Prefs.geminiOn.value = it }, colors = SwitchDefaults.colors(checkedTrackColor = T.btnEdge, checkedThumbColor = T.btnInk))
        }
        GameField(Prefs.geminiKey.value, { Prefs.geminiKey.value = it }, tr("API 金鑰"), style = lat(15f))
        var open by remember { mutableStateOf(false) }
        Box {
            val cur = Gemini.model
            SoftButton({ open = true }, Modifier.fillMaxWidth()) { Text(tr("模型") + "：" + (Gemini.models.firstOrNull { it.first == cur }?.second ?: cur)) }
            DropdownMenu(open, { open = false }, containerColor = T.fn) {
                for ((code, name) in Gemini.models) DropdownMenuItem(text = { Text(name, color = if (code == cur) T.greenInk else T.glyph) }, onClick = { Prefs.geminiModel.value = code; open = false })
            }
        }
        var openT by remember { mutableStateOf(false) }
        Box {
            val cur = Translate.to
            SoftButton({ openT = true }, Modifier.fillMaxWidth()) { Text(tr("例句翻成") + "：" + (Translate.langs.firstOrNull { it.first == cur }?.second ?: cur)) }
            DropdownMenu(openT, { openT = false }, containerColor = T.fn) {
                for ((code, name) in Translate.langs) DropdownMenuItem(text = { Text(name, color = if (code == cur) T.greenInk else T.glyph) }, onClick = { Prefs.aiTransLang.value = code; openT = false })
            }
        }
        SoftButton({
            testing = true; result = null
            scope.launch {
                result = try { val s = Gemini.suggest("chifan", 1); tr("可以用了。（chifan → {0}）", s.words.take(3).joinToString("、")) } catch (e: Throwable) { Gemini.message(e) }
                testing = false
            }
        }, Modifier.fillMaxWidth(), enabled = !testing && Prefs.geminiKey.value.isNotBlank()) { Text(if (testing) tr("測試中…") else tr("試試看")) }
        result?.let { Txt(it, ff(FF.Footnote), T.muted) }
        HelpNote(tr("用你自己的 Google Gemini API 金鑰（在 Google AI Studio 免費申請）。打開以後：查詞找不到的時候，會問 Gemini 你可能要找的詞，再用詞典找出來；華語可以把它認得的詞加到「自訂」；今天要學的詞多一個「造句」練習，Gemini 改你的句子；詞典的例句旁邊多一個黃色的「譯」，按了把例句翻成你選的語言。只有用到的時候才會把你查的字或寫的句子送給 Google。金鑰只存在這台裝置上。"))
    }
}

/** a search that found nothing: the words Gemini thinks were meant (when it's turned on); tapping one searches the
 *  dictionary for it. `addTerm`: 華語's add-to-自訂 */
@Composable
fun <K> GeminiSuggestions(query: String, lang: Int, search: (String) -> Unit, addTerm: ((Gemini.Term) -> Unit)? = null,
                      /** a word Gemini gave that the dictionary doesn't have (has: whether it does): saved as your own
                       *  word (自訂), its meaning what was searched */
                      has: (String) -> Boolean = { false }, addOwn: ((String) -> Unit)? = null,
                      /** the dictionary's entries for a word Gemini gave, shown as they are in the list (no need to
                       *  search it again); a word with none is a button that searches it */
                      found: (String) -> List<K> = { emptyList() }, row: (@Composable (K) -> Unit)? = null) {
    if (!Gemini.on) return
    var got by remember { mutableStateOf<Gemini.Suggestion?>(null) }
    var gotFor by remember { mutableStateOf("") }
    var failed by remember { mutableStateOf<String?>(null) }
    // (each word's entries, looked up in the background before the words are shown)
    var foundMap by remember { mutableStateOf<Map<String, List<K>>>(emptyMap()) }
    LaunchedEffect(query) {
        val q = query.trim()
        if (q.isEmpty() || gotFor == query) return@LaunchedEffect
        failed = null
        // (only once typing has stopped for a moment: a new query cancels this)
        delay(350)
        try {
            val s = Gemini.suggest(q, lang)
            // (shown right away; each word's entries come in as they're looked up)
            foundMap = emptyMap()
            got = s; gotFor = query
            if (row != null) foundMap = withContext(Dispatchers.Default) { (s.words + s.phraseWords).associateWith { runCatching { found(it).take(3) }.getOrDefault(emptyList()) } }
        } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Throwable) { failed = Gemini.message(e) }
    }
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Txt(tr("Gemini 建議"), ff(FF.Caption, FontWeight.Bold), T.muted)
        val g = got
        val f = failed
        if (f != null) Txt(f, ff(FF.Footnote), T.rustInk)
        else if (g == null || gotFor != query) Txt(tr("問 Gemini 中…"), ff(FF.Footnote), T.muted)
        else {
            if (g.note.isNotEmpty()) Txt(g.note, ff(FF.Footnote), T.muted)
            // (瑞典語, 英語: the whole phrase said in the language, to keep as your own word; its words below)
            if (g.phrase.isNotEmpty()) {
                Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Txt(g.phrase, ff(FF.Title3, FontWeight.SemiBold), T.glyph)
                        Txt(tr("整句的講法"), ff(FF.Caption), T.muted)
                    }
                    if (addOwn != null) TextButton(onClick = { addOwn(g.phrase) }) { Text(tr("＋存成自訂詞"), color = T.ownInk) }
                }
                if (row != null) for (w in g.phraseWords) foundMap[w].orEmpty().forEach { row(it) }
            }
            for (w in g.words) {
                val idx = foundMap[w].orEmpty()
                if (row != null && idx.isNotEmpty()) idx.forEach { row(it) }
                else Row(Modifier.fillMaxWidth().clickable { search(w) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Txt(w, ff(FF.Title3, FontWeight.SemiBold), T.glyph, Modifier.weight(1f))
                    if (addOwn != null && (if (row != null) idx.isEmpty() else !has(w))) TextButton(onClick = { addOwn(w) }) { Text(tr("＋存成自訂詞"), color = T.ownInk) }
                    Txt("⌕", ff(FF.Title3), T.btnInk)
                }
            }
            if (g.words.isEmpty()) Txt(tr("Gemini 沒有結果"), ff(FF.Footnote), T.muted)
            val t = g.term
            if (t != null && addTerm != null) TextButton(onClick = { addTerm(t) }) { Text(tr("把「{0}」加到自訂（{1}）", t.h, t.pinyin), color = T.ownInk) }
        }
        Txt(if (row != null) (if (addOwn == null) tr("Gemini 猜的詞，詞典有的直接列出來；沒有的，點一下再查。")
                else tr("Gemini 猜的詞，詞典有的直接列出來；沒有的，按旁邊的＋存成自訂詞（意思先填你查的「{0}」）。", query))
            else if (addOwn == null) tr("Gemini 猜的，不是詞典的內容：點一個詞，再用詞典查。")
            else tr("Gemini 猜的，不是詞典的內容：點一個詞，再用詞典查。詞典沒有的詞，按旁邊的＋存成自訂詞（意思先填你查的「{0}」）。", query), ff(FF.Caption2), T.muted)
    }
}

/** 本週學習 → 造句 */
@Composable
fun UsagePracticeScreen(words: List<Card>, onClose: () -> Unit) {
    var i by remember { mutableIntStateOf(0) }
    var sentence by remember { mutableStateOf("") }
    var result by remember { mutableStateOf<Gemini.Correction?>(null) }
    var failed by remember { mutableStateOf<String?>(null) }
    var asking by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val rom = Prefs.rom.value; val place = Prefs.place.value
    val c = if (words.isEmpty()) null else words[i % words.size]
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("造句"), onClose, close = true, settings = false) {
            TextButton(onClick = { i++; sentence = ""; result = null; failed = null }, enabled = words.size > 1) { Text(tr("換一個詞"), color = T.btnInk) }
        }
        Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(16.dp).widthIn(max = 680.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (!Gemini.on) Txt(tr("需要 Gemini 金鑰（設定 → 詞典）"), ff(FF.Body), T.muted)
            if (c != null) {
                Txt(tr("造句（{0}／{1}）", i % words.size + 1, words.size), ff(FF.Caption), T.muted)
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.7f)).padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Txt(c.h, ff(FF.LargeTitle, FontWeight.Bold), T.glyph)
                    Txt(Store.cardRom(c, rom, place).plain(), lat(18f), T.readingInk)
                    for ((n, d) in c.d.take(2).withIndex()) Txt((if (c.d.size > 1) "${n + 1}. " else "") + d.t, ff(FF.Subheadline), T.muted)
                }
                GameField(sentence, { sentence = it }, tr("你的句子"))
                ProminentButton({
                    asking = true; failed = null; result = null
                    val s = sentence.trim(); val reading = Store.cardRom(c, rom, place).plain(); val meaning = c.d.take(2).joinToString("；") { it.t }
                    scope.launch {
                        try { result = Gemini.correct(c.h, reading, meaning, s, Lang.kind(c.k)) } catch (e: Throwable) { failed = Gemini.message(e) }
                        asking = false
                    }
                }, Modifier.fillMaxWidth(), enabled = !asking && sentence.isNotBlank() && Gemini.on) { Text(if (asking) tr("批改中…") else tr("批改")) }
                failed?.let { Txt(it, ff(FF.Footnote), T.rustInk) }
                result?.let { r ->
                    Txt(if (r.good) tr("用對了") else tr("用法需修正"), ff(FF.Headline), if (r.good) T.greenInk else T.rustInk)
                    Txt(tr("這個詞的用法"), ff(FF.Caption, FontWeight.Bold), T.muted)
                    Txt(r.usage, ff(FF.Body), T.glyph)
                    Txt(tr("修正後"), ff(FF.Caption, FontWeight.Bold), T.muted)
                    Txt(r.corrected, ff(FF.Title3), T.glyph)
                    SoftButton({ i++; sentence = ""; result = null; failed = null }, Modifier.fillMaxWidth()) { Text(tr("下一個詞")) }
                }
            }
        }
    }
}
