package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

// 語法點 (轉換 → 語法 → 語法點): the iPhone app's grammar points on Android and Windows. The same file shape as the
// iPhone's (each point kept as its whole JSON, so what only the iPhone has, its practice and level, goes through
// 備份與同步 untouched), the same AI explanation in boxes (概要, 白話, 結構…), with buttons that show their boxes.

/** a grammar point's pattern: its parts in order, each with its alternatives (… and letters are gaps; ／ separates
 *  alternatives): 既…又… → [[既], [又]] */
class GrammarPattern(s: String) {
    val parts: List<List<String>>

    init {
        val out = ArrayList<List<String>>()
        val cur = StringBuilder()
        fun flush() {
            val alts = cur.split('／', '/', '|', '｜').map { it.trim() }.filter { it.isNotEmpty() }
            if (alts.isNotEmpty()) out.add(alts)
            cur.setLength(0)
        }
        for (ch in s) {
            if ("…⋯*～~＋+_＿.。，, 　()（）[]【】「」".indexOf(ch) >= 0 || (ch.code < 128 && ch.isLetter()) || ch.isDigit()) flush()
            else cur.append(ch)
        }
        flush()
        parts = out
    }

    val isEmpty: Boolean get() = parts.isEmpty()

    /** where each part is (one alternative each, in order); null: not all there */
    fun match(text: String): List<IntRange>? {
        if (parts.isEmpty()) return null
        val out = ArrayList<IntRange>()
        var from = 0
        for (alts in parts) {
            var best: IntRange? = null
            for (a in alts) {
                val i = text.indexOf(a, from)
                if (i >= 0 && (best == null || i < best.first)) best = i until i + a.length
            }
            if (best == null) return null
            out.add(best)
            from = best.last + 1
        }
        return out
    }
}

/** the parts an explanation is cut into (the same as the iPhone's) */
object GrammarRubric {
    class R(val id: String, val zh: String, val en: String)
    val all = listOf(
        R("summary", "概要", "Summary"), R("plain", "白話", "In plain words"), R("form", "結構", "Form"),
        R("position", "位置", "Position"), R("meaning", "意思與語氣", "Meaning"), R("limits", "限制", "Restrictions"),
        R("contrast", "比較", "Contrast"), R("mistakes", "常見錯誤", "Mistakes"), R("examples", "例子", "Examples"),
    )
    fun title(id: String): String = all.firstOrNull { it.id == id }?.let { if (com.unoki99.fangfang.UILang.english) it.en else com.unoki99.fangfang.UILang.zh(it.zh) } ?: id

    private val words = listOf(
        "mistakes" to listOf("mistake", "error", "錯誤", "偏誤", "誤用"),
        "contrast" to listOf("differ", "similar", "contrast", "compar", "versus", " vs", "區別", "比較", "差別", "不同"),
        "limits" to listOf("restrict", "constraint", "limit", "限制", "條件"),
        "position" to listOf("position", "syntactic", "word order", "位置", "句法", "語序"),
        "plain" to listOf("plain", "equivalent", "in english", "白話", "簡單說", "對應"),
        "meaning" to listOf("semantic", "pragmatic", "meaning", "contribution", "function", "意思", "語意", "語用", "語氣", "功能"),
        "form" to listOf("form", "slot", "structure", "pattern", "結構", "形式", "句型"),
        "examples" to listOf("example", "例"),
        "summary" to listOf("summary", "overview", "概要", "總結"),
    )
    private fun of(h: String): String? { val l = h.lowercase(); return words.firstOrNull { w -> w.second.any { l.contains(it) } }?.first }

    private fun heading(line: String): String? {
        val t = line.trim()
        if (t.isEmpty() || t.length > 60 || t.endsWith(".") || t.endsWith("。")) return null
        var h = t
        if (h.endsWith(":") || h.endsWith("：")) h = h.dropLast(1)
        else {
            val letters = t.filter { it.isLetter() && it.code < 0x2E80 }
            if (letters.length < 3 || letters != letters.uppercase()) return null
        }
        return if (of(h) == null && !h.lowercase().startsWith("grammar point")) null else h
    }

    /** an explanation written in one piece (an older one) cut at its headings */
    fun split(text: String): Map<String, String> {
        val out = LinkedHashMap<String, MutableList<String>>()
        var cur = "summary"
        for (line in text.split("\n")) {
            val h = heading(line)
            if (h != null) {
                if (h.lowercase().startsWith("grammar point")) continue
                cur = of(h) ?: "summary"; continue
            }
            out.getOrPut(cur) { ArrayList() }.add(line)
        }
        val res = LinkedHashMap<String, String>()
        for ((k, ls) in out) { val t = ls.joinToString("\n").trim(); if (t.isNotEmpty()) res[k] = res[k]?.let { "$it\n\n$t" } ?: t }
        return res
    }
}

/** dates as the iPhone keeps them: seconds since 2001 */
private fun nowRef(): Double = System.currentTimeMillis() / 1000.0 - 978307200.0

/** a grammar point: its whole JSON, with what Android reads and changes */
class GrammarPoint(val o: JSONObject) {
    val id: String get() = o.optString("id")
    val lang: Int get() = o.optInt("lang", 0)
    var title: String
        get() = o.optString("title")
        set(v) { o.put("title", v) }
    var mine: String
        get() = o.optString("mine")
        set(v) { o.put("mine", v) }
    val edited: Double get() = o.optDouble("edited", o.optDouble("made", 0.0))
    val level: Int get() = o.optInt("level", 0)
    val pattern: GrammarPattern get() = GrammarPattern(title)

    fun parts(): Map<String, String> = strMap(o.optJSONObject("parts"))
    fun aiParts(): Map<String, String> = strMap(o.optJSONObject("aiParts"))
    fun own(id: String): String = if (id == "summary") mine else parts()[id] ?: ""
    fun setOwn(id: String, v: String) {
        if (id == "summary") { mine = v; return }
        val p = o.optJSONObject("parts") ?: JSONObject().also { o.put("parts", it) }
        if (v.isEmpty()) p.remove(id) else p.put(id, v)
    }
    /** the AI's explanation in boxes (an older one cut at its headings) */
    fun aiSections(): Map<String, String> = aiParts().ifEmpty { GrammarRubric.split(o.optString("aiText")) }
    val ownText: String get() = GrammarRubric.all.mapNotNull { r -> own(r.id).takeIf { it.isNotEmpty() }?.let { r.en + ": " + it } }.joinToString("\n")

    class Example(val o: JSONObject) {
        val text: String get() = o.optString("text")
        val trans: String get() = o.optString("trans")
        val entry: String get() = o.optString("entry")
        val codes: String get() = o.optString("codes")
        /** the AI looked and said it isn't this structure */
        val bad: Boolean get() = o.has("ai") && !o.optBoolean("ai", true)
    }
    fun examples(): List<Example> = arr(o.optJSONArray("examples")).map { Example(it) }
    val good: List<Example> get() = examples().filter { !it.bad }
    fun rejected(): List<String> = (0 until (o.optJSONArray("rejected")?.length() ?: 0)).map { o.getJSONArray("rejected").optString(it) }

    fun addExample(text: String, trans: String, entry: String, codes: String) {
        val a = o.optJSONArray("examples") ?: JSONArray().also { o.put("examples", it) }
        a.put(JSONObject().put("id", UUID.randomUUID().toString().uppercase()).put("text", text).put("trans", trans).put("entry", entry).put("codes", codes))
    }
    fun removeExample(text: String) {
        val a = o.optJSONArray("examples") ?: return
        val keep = JSONArray()
        for (i in 0 until a.length()) { val e = a.optJSONObject(i) ?: continue; if (e.optString("text") != text) keep.put(e) }
        o.put("examples", keep)
    }
    fun reject(text: String) {
        val a = o.optJSONArray("rejected") ?: JSONArray().also { o.put("rejected", it) }
        a.put(text)
    }

    fun copy(): GrammarPoint = GrammarPoint(JSONObject(o.toString()))

    companion object {
        fun new(title: String, lang: Int): GrammarPoint {
            val t = nowRef()
            return GrammarPoint(JSONObject().put("id", UUID.randomUUID().toString().uppercase()).put("lang", lang).put("title", title)
                .put("mine", "").put("aiText", "").put("examples", JSONArray()).put("rejected", JSONArray()).put("pending", JSONArray())
                .put("links", JSONArray()).put("level", 0).put("due", t).put("attempts", JSONArray()).put("made", t).put("edited", t))
        }
        fun strMap(j: JSONObject?): Map<String, String> {
            if (j == null) return emptyMap()
            val m = LinkedHashMap<String, String>()
            for (k in j.keys()) { val v = j.optString(k); if (v.isNotEmpty()) m[k] = v }
            return m
        }
        fun arr(a: JSONArray?): List<JSONObject> = if (a == null) emptyList() else (0 until a.length()).mapNotNull { a.optJSONObject(it) }
    }
}

/** the grammar points (grammarPoints.json, and the ones deleted), synced with 備份與同步 */
object GrammarPoints {
    val all = mutableStateListOf<GrammarPoint>()
    /** (changed: pages drawn again) */
    var version by mutableIntStateOf(0)
        private set
    private val deleted = HashMap<String, Double>()
    private var read = false

    private val dir get() = Store.app.filesDir
    private val file get() = File(dir, "grammarPoints.json")
    private val deletedFile get() = File(dir, "grammarPointsDeleted.json")

    fun load() {
        if (read) return
        read = true
        try {
            val a = JSONArray(file.readText())
            for (i in 0 until a.length()) a.optJSONObject(i)?.let { all.add(GrammarPoint(it)) }
        } catch (_: Exception) {}
        try {
            val o = JSONObject(deletedFile.readText())
            for (k in o.keys()) deleted[k] = o.optDouble(k)
        } catch (_: Exception) {}
    }

    /** another user: theirs read when next needed */
    fun reload() { all.clear(); deleted.clear(); read = false; version++ }

    private fun save() {
        version++
        val a = JSONArray(); for (p in all) a.put(p.o)
        val d = JSONObject(); for ((k, v) in deleted) d.put(k, v)
        val s1 = a.toString(); val s2 = d.toString()
        Thread { try { file.writeText(s1); deletedFile.writeText(s2) } catch (_: Exception) {} }.start()
    }

    fun of(lang: Int): List<GrammarPoint> { load(); return all.filter { it.lang == lang } }
    fun point(id: String): GrammarPoint? { load(); return all.firstOrNull { it.id == id } }

    fun add(title: String, lang: Int): GrammarPoint {
        load()
        val p = GrammarPoint.new(title.trim(), lang)
        all.add(p); save()
        return p
    }

    /** a point as changed (its date: now) */
    fun update(p: GrammarPoint) {
        val i = all.indexOfFirst { it.id == p.id }
        if (i < 0) return
        p.o.put("edited", nowRef())
        all[i] = GrammarPoint(p.o)
        save()
    }

    fun remove(id: String) {
        all.removeAll { it.id == id }
        deleted[id] = nowRef()
        save()
    }

    /** for 備份與同步: the same shape as the iPhone's */
    fun syncObject(): Map<String, Any?> {
        load()
        return mapOf("points" to all.map { toKotlin(it.o) }, "deleted" to HashMap(deleted))
    }

    /** another device's points put together with these: the newer copy of each kept (both devices' practice answers
     *  and the sentences turned down put together), the deleted ones deleted here too */
    @Suppress("UNCHECKED_CAST")
    fun merge(any: Any?) {
        val o = any as? Map<String, Any?> ?: return
        load()
        var changed = false
        for ((k, t) in (o["deleted"] as? Map<String, Any?>).orEmpty()) {
            val d = (t as? Number)?.toDouble() ?: continue
            if ((deleted[k] ?: Double.NEGATIVE_INFINITY) < d) { deleted[k] = d; changed = true }
        }
        if (all.removeAll { p -> deleted[p.id]?.let { it >= p.edited } == true }) changed = true
        for (q0 in (o["points"] as? List<Any?>).orEmpty()) {
            val m = q0 as? Map<String, Any?> ?: continue
            val q = GrammarPoint(JSONObject(m))
            if (q.id.isEmpty()) continue
            val dd = deleted[q.id]
            if (dd != null && dd >= q.edited) continue
            val i = all.indexOfFirst { it.id == q.id }
            if (i < 0) { all.add(q); changed = true; continue }
            val mine = all[i]
            val keep = if (mine.edited >= q.edited) mine.copy() else q.copy()
            // (both devices' answers, and the sentences turned down on either)
            val att = JSONArray(); val seenA = HashSet<String>()
            for (p in listOf(mine, q)) for (a in GrammarPoint.arr(p.o.optJSONArray("attempts"))) {
                val key = a.optDouble("date").toString() + "|" + a.optInt("kind") + "|" + a.optBoolean("right")
                if (seenA.add(key)) att.put(a)
            }
            keep.o.put("attempts", att)
            val rej = LinkedHashSet(mine.rejected() + q.rejected())
            keep.o.put("rejected", JSONArray(rej.toList()))
            if (keep.o.toString() != mine.o.toString()) { all[i] = keep; changed = true }
        }
        if (changed) save()
    }

    private fun toKotlin(v: Any?): Any? = when (v) {
        is JSONObject -> { val m = LinkedHashMap<String, Any?>(); for (k in v.keys()) m[k] = toKotlin(v.opt(k)); m }
        is JSONArray -> (0 until v.length()).map { toKotlin(v.opt(it)) }
        JSONObject.NULL -> null
        is Int, is Long -> v
        is Number -> v.toDouble()
        else -> v
    }
}

/** the AI: the explanation, in boxes (asked in two halves at once) */
object GrammarAI {
    /** 設定: what language the AI explains in ("": the app's own) */
    val langs = listOf("" to "跟 App 一樣", "zh" to "繁體中文", "tw" to "台語（漢字）", "en" to "English", "sv" to "Svenska", "ja" to "日本語", "yue" to "粵語（廣東話）")
    val answerLang: String get() = when (Prefs.grammarExplainLang.value) {
        "zh" -> "Traditional Chinese (繁體中文, Taiwan usage)"
        "tw" -> "Taiwanese Hokkien written in Han characters (台語漢字, as the Ministry of Education writes it)"
        "en" -> "English"; "sv" -> "Swedish"; "ja" -> "Japanese"; "yue" -> "written Cantonese (粵語)"
        else -> if (com.unoki99.fangfang.UILang.english) "English" else "Traditional Chinese (繁體中文, Taiwan usage)"
    }
    fun langName(lang: Int): String = when (lang) {
        0 -> "Taiwanese Hokkien (台語)"; 2 -> "Cantonese (粵語)"; 3 -> "Hakka (客語)"; 4 -> "Japanese"; else -> "Mandarin Chinese (華語)"
    }
    const val keepHan = "Whatever language you write in, every word, phrase, example sentence and reference in the language being learnt stays in its own characters (漢字 / kana), never romanised or translated in place of them."
    private val asks = mapOf(
        "summary" to "1–2 sentences: what the structure does.",
        "plain" to "a clear, everyday definition for someone who reads the explanation's language: what it means, said simply; the closest way(s) to say the same thing in the explanation's language (e.g. in English \"not only … but also\", \"both … and\"), and where that equivalent fits and where it doesn't; then 2 example sentences, each followed by a natural translation into the explanation's language that shows which words carry the structure's meaning.",
        "form" to "each part and what can fill each slot (which word classes, phrases or clauses).",
        "position" to "its syntactic position (where the parts and the subject go).",
        "meaning" to "what each part contributes, how the parts relate (concession, condition, sequence…), its semantic and pragmatic effect.",
        "limits" to "restrictions (aspect, negation, subjects, word order, register).",
        "contrast" to "how it differs from the closest similar structures.",
        "mistakes" to "typical learner mistakes.",
        "examples" to "3 short natural example sentences, one per line, each with the parts marked with 【】.",
    )

    suspend fun explain(p: GrammarPoint): Map<String, String> = coroutineScope {
        val a = async { runCatching { part(p, listOf("summary", "plain", "form", "position")) } }
        val b = async { runCatching { part(p, listOf("meaning", "limits", "contrast", "mistakes", "examples")) } }
        val ra = a.await(); val rb = b.await()
        val out = LinkedHashMap<String, String>()
        ra.getOrNull()?.let { out.putAll(it) }
        rb.getOrNull()?.let { for ((k, v) in it) out.putIfAbsent(k, v) }
        if (out.isEmpty()) throw (ra.exceptionOrNull() ?: rb.exceptionOrNull() ?: Exception(""))
        out
    }

    private suspend fun part(p: GrammarPoint, ids: List<String>): Map<String, String> {
        val own = p.ownText
        val shape = "{" + ids.joinToString(",") { "\"$it\":\"…\"" } + "}"
        val prompt = "You are a linguist teaching ${langName(p.lang)} grammar to an advanced learner. Explain the grammar point 「${p.title}」 in $answerLang.\n" +
            (if (own.isEmpty()) "" else "The learner's own notes (build on them, correct them if wrong): $own\n") +
            "Go into the grammar itself, not a general gloss. Write only these parts, each separately, concise but precise:\n" +
            ids.joinToString("\n") { "\"$it\": " + (asks[it] ?: "") } + "\n$keepHan\n" +
            "Plain text inside each part, no headings in them, no markdown symbols like # or *; short lists may use \"1.\" lines. Answer JSON only: $shape"
        // (busy or slow: asked once more, thinking less)
        val j = try { Gemini.ask(prompt, think = true) } catch (e: Exception) { Gemini.ask(prompt, think = false) }
        val out = LinkedHashMap<String, String>()
        for (id in ids) { val t = j.optString(id).trim(); if (t.isNotEmpty()) out[id] = t }
        if (out.isEmpty()) j.optString("text").takeIf { it.isNotBlank() }?.let { out.putAll(GrammarRubric.split(it)) }
        if (out.isEmpty()) throw Exception(tr("回應格式有誤"))
        return out
    }

    /** the dictionary's sentences with the pattern in them (shortest first) */
    suspend fun candidates(p: GrammarPoint, limit: Int = 120): List<GrammarPoint.Example> = withContext(Dispatchers.Default) {
        val pat = p.pattern
        if (pat.isEmpty) return@withContext emptyList()
        val skip = HashSet<String>(p.examples().map { it.text } + p.rejected())
        val out = ArrayList<JSONObject>()
        val seen = HashSet<String>()
        val d = Store.dict
        val z = Store.zh
        if (!Store.isZh && d != null) {
            for ((entry, senses) in d.raw.ex) for (exs in senses) for (e in exs) {
                if (e.isEmpty()) continue
                val t = e[0]
                if (t in skip || pat.match(t) == null || !seen.add(t)) continue
                out.add(JSONObject().put("text", t).put("trans", e.getOrElse(2) { "" }).put("entry", entry).put("codes", e.getOrElse(1) { "" }))
            }
        } else if (z != null) {
            for (e in z.entries) {
                for (s in e.senses) for (x in s.ex) {
                    val t = x.h
                    if (t in skip || pat.match(t) == null || !seen.add(t)) continue
                    out.add(JSONObject().put("text", t).put("trans", x.src).put("entry", e.h))
                }
                if (out.size > limit * 4) break
            }
        }
        out.sortedBy { it.optString("text").length }.take(limit).map { GrammarPoint.Example(it) }
    }
}

// MARK: - pages

/** a sentence with the pattern's parts marked (in the language's ink, the parts underlined and bold) */
fun grammarMarked(text: String, pat: GrammarPattern, ink: Color): AnnotatedString {
    val r = pat.match(text) ?: emptyList()
    return buildAnnotatedString {
        var i = 0
        for (m in r) {
            if (m.first > i) withStyle(SpanStyle(color = ink)) { append(text.substring(i, m.first)) }
            withStyle(SpanStyle(color = T.unknownInk, fontWeight = FontWeight.SemiBold, textDecoration = TextDecoration.Underline)) {
                append(text.substring(m.first, m.last + 1))
            }
            i = m.last + 1
        }
        if (i < text.length) withStyle(SpanStyle(color = ink)) { append(text.substring(i)) }
    }
}

@Composable
fun GrammarPointsPage(onBack: () -> Unit) {
    val nav = LocalNav.current
    val lang = Prefs.lang.value
    GrammarPoints.version
    val points = GrammarPoints.of(lang).sortedBy { it.title }
    var add by remember { mutableStateOf("") }
    var query by remember { mutableStateOf("") }
    Column(Modifier.fillMaxSize()) {
        var practising by remember { mutableStateOf<List<GrammarPoint>?>(null) }
        val due = points.filter { it.isDue }
        TopBar(tr("語法點"), onBack = onBack) {
            if (points.isNotEmpty()) {
                SoftButton({ practising = due.ifEmpty { points } }) { Text(if (due.isEmpty()) tr("全部練習") else tr("複習到期（{0}）", due.size)) }
                HtmlExportButton(tr("語法點")) { GrammarExport.make(points, Prefs.noteReadings.value) }
            }
        }
        practising?.let { GrammarPracticeSheet(it) { practising = null } }
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(add, { add = it }, Modifier.weight(1f), singleLine = true,
                placeholder = { Txt(tr("新的語法點，例如：既…又…"), ff(FF.Body), T.muted) })
            Spacer(Modifier.width(8.dp))
            SoftButton({
                val t = add.trim()
                if (t.isNotEmpty()) { val p = GrammarPoints.add(t, lang); add = ""; nav.push(Route.GrammarPointPage(p.id)) }
            }, enabled = add.isNotBlank()) { Txt(tr("加"), ff(FF.Body, FontWeight.SemiBold)) }
        }
        if (points.size > 6) {
            OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth().within(Desk.page).padding(horizontal = 12.dp, vertical = 6.dp), singleLine = true,
                placeholder = { Txt(tr("找語法點"), ff(FF.Body), T.muted) })
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(points.filter { query.isBlank() || it.title.contains(query.trim()) }, key = { it.id }) { p ->
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f))
                    .clickable { nav.push(Route.GrammarPointPage(p.id)) }.padding(12.dp)) {
                    Txt(p.title, sz(20f, FontWeight.SemiBold), T.glyph)
                    val s = p.own("summary").ifEmpty { p.aiSections()["summary"] ?: "" }
                    if (s.isNotEmpty()) Txt(s, ff(FF.Footnote), T.muted, maxLines = 2)
                    Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        GrammarLevelBar(p.level)
                        Txt(tr("例句 {0}", p.good.size.toString()), ff(FF.Caption2), T.muted, Modifier.weight(1f))
                        if (p.isDue) Txt(tr("待複習"), ff(FF.Caption2, FontWeight.Bold), T.unknownInk)
                    }
                }
            }
        }
    }
}

/** a grammar point: read like a dictionary entry (the explanation in boxes, with buttons that show their boxes), or
 *  written (your own boxes, the AI's, the dictionary's sentences to pick) */
@Composable
fun GrammarPointPage(id: String, onBack: () -> Unit) {
    GrammarPoints.version
    val p = GrammarPoints.point(id)
    if (p == null) { Column { TopBar(tr("語法點"), onBack = onBack); Txt(tr("此語法點已刪除"), ff(FF.Body), T.muted, Modifier.padding(16.dp)) }; return }
    var editing by remember { mutableStateOf(p.aiSections().isEmpty() && p.own("summary").isEmpty() && p.good.isEmpty()) }
    Column(Modifier.fillMaxSize()) {
        TopBar(p.title, onBack = onBack) {
            TextButton({ editing = !editing }) { Txt(if (editing) tr("完成") else tr("編輯"), ff(FF.Body, FontWeight.SemiBold), T.btnInk) }
        }
        if (editing) GrammarEditor(p) else GrammarEntry(p)
    }
}

@Composable
private fun GrammarEntry(p: GrammarPoint) {
    val z = Store.zh
    val ai = p.aiSections()
    val boxes = GrammarRubric.all.mapNotNull { r ->
        val o = p.own(r.id); val a = ai[r.id] ?: ""
        if (o.isEmpty() && a.isEmpty()) null else Triple(r.id, o, a)
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        // the title in tone colours (華語 and the others: as the dictionary colours a sentence)
        val head: AnnotatedString = if (Store.isZh && z != null)
            z.sentenceHan(z.convertPieces(p.title), Prefs.zhPlace.value, T.glyph.argbInt()).annotated()
        else AnnotatedString(p.title)
        Text(head, style = sz(34f, FontWeight.SemiBold), color = T.glyph)
        if (boxes.isNotEmpty()) GrammarBoxes(boxes)
        val good = p.good
        if (good.isNotEmpty()) {
            Txt(tr("例句"), ff(FF.Caption, FontWeight.Bold), T.muted)
            for (e in good) GrammarExampleView(p, e)
        }
        // 易混淆: what tells it apart from the ones linked to it
        val linked = p.links.mapNotNull { GrammarPoints.point(it) }
        if (linked.isNotEmpty()) {
            Txt(tr("易混淆"), ff(FF.Caption, FontWeight.Bold), T.muted)
            for (q in linked) Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.45f)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Txt(q.title, sz(18f, FontWeight.SemiBold), T.linkInk)
                p.compareWith(q.id).takeIf { it.isNotEmpty() }?.let { SelectionContainer { Txt(it, ff(FF.Subheadline), T.glyph) } }
            }
        }
    }
}

/** a sentence as the dictionary shows it (its words open their entries) */
@Composable
private fun GrammarExampleView(p: GrammarPoint, e: GrammarPoint.Example) {
    val z = Store.zh
    val d = Store.dict
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.45f)).padding(10.dp)) {
        if (Store.isZh && z != null) ZhExampleBlock(z, ZhEx(e.text, e.trans, ""))
        else if (d != null && e.codes.isNotEmpty()) ExampleBlock(d, listOf(e.text, e.codes, e.trans, ""))
        else {
            Text(grammarMarked(e.text, p.pattern, T.linkInk), style = sz(18f))
            if (e.trans.isNotEmpty()) Txt(e.trans, ff(FF.Footnote), T.muted)
        }
    }
}

/** the explanation's boxes, with a button for each at the top: the ones pressed (red) show only their boxes; none
 *  pressed: all of them */
@Composable
fun GrammarBoxes(boxes: List<Triple<String, String, String>>) {
    var shown by remember { mutableStateOf(setOf<String>()) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (boxes.size > 1) GrammarRubricButtons(boxes.map { it.first }, shown) { id ->
            shown = if (id in shown) shown - id else shown + id
        }
        for (b in boxes) {
            AnimatedVisibility(shown.isEmpty() || b.first in shown,
                enter = fadeIn(spring(stiffness = Spring.StiffnessMediumLow)) + expandVertically(spring(dampingRatio = 0.85f, stiffness = Spring.StiffnessMediumLow)),
                exit = fadeOut() + shrinkVertically()) {
                val lit = b.first in shown
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.55f))
                    .border(1.dp, if (lit) T.wrongInk.copy(alpha = 0.5f) else T.fnEdge.copy(alpha = 0.5f), RoundedCornerShape(14.dp))
                    .padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Txt(GrammarRubric.title(b.first), ff(FF.Caption, FontWeight.Bold), if (lit) T.wrongInk else T.muted)
                    SelectionContainer {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            if (b.second.isNotEmpty()) Txt(b.second, sz(17f), T.glyph)
                            if (b.third.isNotEmpty()) {
                                if (b.second.isNotEmpty()) Txt("Gemini", ff(FF.Caption2, FontWeight.Bold), T.muted)
                                Txt(b.third, sz(16f), T.glyph)
                            }
                        }
                    }
                }
            }
        }
    }
}

/** a button for each part; the ones picked light up red */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun GrammarRubricButtons(ids: List<String>, selected: Set<String>, filled: Set<String>? = null, onTap: (String) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (id in ids) {
            val on = id in selected
            val faint = filled?.let { id !in it } ?: false
            val ink by animateColorAsState(if (on) T.wrongInk else if (faint) T.muted else T.glyph, label = "rubric")
            Box(Modifier.clip(RoundedCornerShape(50)).background(if (on) T.wrongInk.copy(alpha = 0.18f) else T.fn.copy(alpha = if (faint) 0.3f else 0.6f))
                .border(if (on) 1.5.dp else 1.dp, if (on) T.wrongInk.copy(alpha = 0.85f) else T.fnEdge.copy(alpha = if (faint) 0.3f else 0.7f), RoundedCornerShape(50))
                .clickable { onTap(id) }.padding(horizontal = 12.dp, vertical = 6.dp)) {
                Txt(GrammarRubric.title(id), ff(FF.Subheadline, if (on) FontWeight.SemiBold else null), ink)
            }
        }
    }
}

@Composable
private fun GrammarEditor(p0: GrammarPoint) {
    val scope = rememberCoroutineScope()
    val nav = LocalNav.current
    var rubric by remember { mutableStateOf("summary") }
    var tick by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var cands by remember { mutableStateOf<List<GrammarPoint.Example>?>(null) }
    var askDelete by remember { mutableStateOf(false) }
    val p = remember(p0.id, tick) { GrammarPoints.point(p0.id)?.copy() ?: p0.copy() }
    fun save(q: GrammarPoint) { GrammarPoints.update(q); tick++ }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        var title by remember(p0.id) { mutableStateOf(p.title) }
        OutlinedTextField(title, { title = it; val q = p.copy(); q.title = it; save(q) }, Modifier.fillMaxWidth(), singleLine = true,
            label = { Txt(tr("語法點"), ff(FF.Caption), T.muted) }, textStyle = sz(22f, FontWeight.SemiBold))

        // your own explanation, a box at a time
        Txt(tr("自己的說明"), ff(FF.Caption, FontWeight.Bold), T.muted)
        GrammarRubricButtons(GrammarRubric.all.map { it.id }, setOf(rubric), GrammarRubric.all.map { it.id }.filter { p.own(it).isNotEmpty() }.toSet()) { rubric = it }
        var ownText by remember(p0.id, rubric) { mutableStateOf(p.own(rubric)) }
        OutlinedTextField(ownText, { ownText = it; val q = p.copy(); q.setOwn(rubric, it); save(q) }, Modifier.fillMaxWidth().heightIn(min = 90.dp),
            placeholder = { Txt(tr("寫「{0}」…", GrammarRubric.title(rubric)), ff(FF.Body), T.muted) })

        // the AI's
        val ai = p.aiSections()
        if (ai.isNotEmpty()) GrammarBoxes(GrammarRubric.all.mapNotNull { r -> ai[r.id]?.let { Triple(r.id, "", it) } })
        if (Gemini.on) {
            SoftButton({
                busy = "explain"; error = null
                scope.launch {
                    try {
                        val r = GrammarAI.explain(p)
                        GrammarPoints.point(p.id)?.copy()?.let { now ->
                            val j = JSONObject(); for ((k, v) in r) j.put(k, v)
                            now.o.put("aiParts", j); now.o.put("aiText", ""); save(now)
                        }
                    } catch (e: Exception) { error = Gemini.message(e) }
                    busy = null
                }
            }, enabled = busy == null) {
                if (busy == "explain") CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp, color = T.btnInk)
                Txt(if (ai.isEmpty()) tr("請 AI 說明") else tr("重新產生"), ff(FF.Body, FontWeight.SemiBold))
            }
        } else Txt(tr("請先開啟 AI 功能（設定 → 詞典）"), ff(FF.Footnote), T.muted)
        error?.let { Txt(it, ff(FF.Footnote), T.unknownInk) }

        // sentences: the ones kept, and the dictionary's to pick from
        Txt(tr("例句"), ff(FF.Caption, FontWeight.Bold), T.muted)
        for (e in p.examples()) Row(verticalAlignment = Alignment.CenterVertically) {
            Text(grammarMarked(e.text, p.pattern, T.linkInk), style = sz(17f), modifier = Modifier.weight(1f))
            TextButton({ val q = p.copy(); q.removeExample(e.text); save(q) }) { Txt(tr("拿掉"), ff(FF.Footnote), T.muted) }
        }
        SoftButton({
            busy = "find"
            scope.launch { cands = GrammarAI.candidates(p); busy = null }
        }, enabled = busy == null && !p.pattern.isEmpty) {
            if (busy == "find") CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp, color = T.btnInk)
            Txt(tr("從詞典找例句"), ff(FF.Body, FontWeight.SemiBold))
        }
        cands?.let { cs ->
            val left = cs.filter { c -> p.examples().none { it.text == c.text } && c.text !in p.rejected() }
            if (left.isEmpty()) Txt(tr("詞典中沒有其他例句"), ff(FF.Footnote), T.muted)
            for (c in left.take(30)) {
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.45f)).padding(10.dp)) {
                    Text(grammarMarked(c.text, p.pattern, T.linkInk), style = sz(17f))
                    if (c.trans.isNotEmpty()) Txt(c.trans, ff(FF.Footnote), T.muted)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        TextButton({ val q = p.copy(); q.addExample(c.text, c.trans, c.entry, c.codes); save(q) }) { Txt(tr("留下"), ff(FF.Body, FontWeight.SemiBold), T.greenInk) }
                        TextButton({ val q = p.copy(); q.reject(c.text); save(q) }) { Txt(tr("不要"), ff(FF.Body), T.muted) }
                    }
                }
            }
        }
        GrammarLinks(p)
        Spacer(Modifier.height(8.dp))
        TextButton({ askDelete = true }) { Txt(tr("刪掉這個語法點"), ff(FF.Body), T.unknownInk) }
        Spacer(Modifier.height(24.dp))
    }
    if (askDelete) AlertDialog(onDismissRequest = { askDelete = false },
        confirmButton = { TextButton({ askDelete = false; GrammarPoints.remove(p.id); nav.pop() }) { Txt(tr("刪掉"), ff(FF.Body), T.unknownInk) } },
        dismissButton = { TextButton({ askDelete = false }) { Txt(tr("取消"), ff(FF.Body)) } },
        title = { Txt(tr("刪掉「{0}」？", p.title), ff(FF.Headline)) })
}

// MARK: - 轉換 → 語法: the AI's check of what you wrote (華語: grammar, and words that don't suit), and the way to 語法點

private class GrammarCheck(val good: Boolean, val corrected: String, val issues: List<Issue>, val segs: List<Seg>?) {
    class Issue(val wrong: String, val right: String, val whyWrong: String, val whyRight: String, val word: Boolean)
    class Seg(val keep: String, val wrong: String, val right: String, val word: Boolean)
}

private suspend fun grammarCheck(text: String): GrammarCheck {
    val explain = GrammarAI.answerLang
    val p = """
A learner of Mandarin Chinese wrote this text. Check it in two ways: its grammar (word order, missing or extra words, particles, measure words, aspect, characters written wrong), and whether each word suits (word choice: a word used with the wrong meaning, near-synonyms mixed up such as 知道/認識, 會/能/可以, 看/見/看到; a verb that doesn't go with its object, such as 做/打/玩 or 穿/戴; a word too formal or too casual for the rest; a phrasing that isn't natural in Taiwan Mandarin).
Text: "$text"
Reply with JSON only:
{"good": true or false, "corrected": "...", "issues": [{"kind": "grammar" or "word", "wrong": "...", "right": "...", "whyWrong": "...", "whyRight": "..."}], "marked": [{"keep": "..."} or {"wrong": "...", "right": "...", "issue": 1}]}
"good": whether the text is already correct and natural.
"corrected": the whole text corrected, in the same characters (Traditional or Simplified) as the learner's, keeping what the learner meant; the same text if it's right.
"issues": each mistake, in the order it comes in the text: "kind"; "wrong", the wrong part exactly as written (empty if something is missing); "right", what it becomes in "corrected" (empty if it's taken away); "whyWrong", why the learner's version is wrong or unnatural; "whyRight", why the correction is right, with the rule, the word's meaning or how it's used. Both in $explain, one to three short sentences each. Only real mistakes. Keep each issue as small as it can be.
"marked": the learner's whole text, in order, cut into pieces: {"keep": text kept as it is} or {"wrong": the part as written (empty where something is put in), "right": what goes there, "issue": the issue's number, counting from 1}. All the "keep" and "wrong" parts together must be exactly the learner's text.
""".trim()
    val j = Gemini.ask(p, think = true)
    val issues = ArrayList<GrammarCheck.Issue>()
    val ia = j.optJSONArray("issues")
    if (ia != null) for (i in 0 until ia.length()) {
        val d = ia.optJSONObject(i) ?: continue
        val w = d.optString("wrong").trim(); val r = d.optString("right").trim()
        if (w.isEmpty() && r.isEmpty()) continue
        issues.add(GrammarCheck.Issue(w, r, d.optString("whyWrong").ifBlank { d.optString("why") }.trim(), d.optString("whyRight").trim(),
            d.optString("kind").lowercase().startsWith("word")))
    }
    val corrected = j.optString("corrected", text).trim().ifEmpty { text }
    // (the pieces: only when they add up to your text)
    var segs: List<GrammarCheck.Seg>? = null
    val ma = j.optJSONArray("marked")
    if (ma != null) {
        val out = ArrayList<GrammarCheck.Seg>()
        for (i in 0 until ma.length()) {
            val d = ma.optJSONObject(i) ?: continue
            if (d.has("keep")) out.add(GrammarCheck.Seg(d.optString("keep"), "", "", false))
            else {
                val n = d.optInt("issue", 0)
                out.add(GrammarCheck.Seg("", d.optString("wrong"), d.optString("right"), issues.getOrNull(n - 1)?.word ?: false))
            }
        }
        if (out.joinToString("") { it.keep + it.wrong } == text) segs = out
    }
    return GrammarCheck(j.optBoolean("good", issues.isEmpty()), corrected, issues, segs)
}

@Composable
fun GrammarPane() {
    val nav = LocalNav.current
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var result by remember { mutableStateOf<GrammarCheck?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var langOpen by remember { mutableStateOf(false) }
    GrammarPoints.version
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        // 語法點: the structures you're learning
        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f))
            .clickable { nav.push(Route.GrammarList) }.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Txt(tr("語法點"), ff(FF.Body, FontWeight.SemiBold), T.glyph)
            }
            Txt(GrammarPoints.of(Prefs.lang.value).size.toString(), ff(FF.Title3, FontWeight.Bold), T.purpleInk)
        }
        // 錯誤紀錄: the mistakes found before
        var history by remember { mutableStateOf(false) }
        if (history) GrammarHistorySheet { history = false }
        SoftButton({ history = true }) { Txt(tr("錯誤紀錄"), ff(FF.Body, FontWeight.SemiBold)) }
        // the AI's language
        Box {
            TextButton({ langOpen = true }) {
                Txt(tr("AI 說明用的語言：") + tr(GrammarAI.langs.firstOrNull { it.first == Prefs.grammarExplainLang.value }?.second ?: "跟 App 一樣"), ff(FF.Footnote), T.muted)
            }
            DropdownMenu(langOpen, { langOpen = false }) {
                for ((code, name) in GrammarAI.langs) DropdownMenuItem({ Txt(tr(name), ff(FF.Body)) }, { Prefs.grammarExplainLang.value = code; langOpen = false })
            }
        }
        OutlinedTextField(text, { text = it; result = null }, Modifier.fillMaxWidth().heightIn(min = 110.dp),
            placeholder = { Txt(tr("寫一段華語…"), ff(FF.Body), T.muted) }, textStyle = sz(19f))
        if (Gemini.on) {
            SoftButton({
                busy = true; error = null
                val t = text.trim()
                scope.launch {
                    try { result = grammarCheck(t).also { r -> for (i in r.issues) GrammarHistory.add(t, i.wrong, i.right, i.whyWrong, i.whyRight, i.word) } } catch (e: Exception) { error = Gemini.message(e) }
                    busy = false
                }
            }, enabled = !busy && text.isNotBlank()) {
                if (busy) CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp, color = T.btnInk)
                Txt(if (busy) tr("檢查中…") else tr("檢查"), ff(FF.Body, FontWeight.SemiBold))
            }
        } else Txt(tr("請先開啟 AI 功能（設定 → 詞典）"), ff(FF.Footnote), T.muted)
        error?.let { Txt(it, ff(FF.Footnote), T.unknownInk) }
        result?.let { r ->
            if (r.good && r.issues.isEmpty()) Txt(tr("沒有錯誤"), ff(FF.Body, FontWeight.SemiBold), T.greenInk)
            else {
                // your text with each mistake crossed out and the right wording after it (grammar: red then green;
                // a word that doesn't suit: pink then blue)
                val marked = buildAnnotatedString {
                    val segs = r.segs
                    if (segs == null) append(r.corrected)
                    else for (s in segs) {
                        if (s.keep.isNotEmpty()) withStyle(SpanStyle(color = T.glyph)) { append(s.keep) }
                        if (s.wrong.isNotEmpty()) withStyle(SpanStyle(color = if (s.word) T.purpleInk else T.wrongInk, textDecoration = TextDecoration.LineThrough)) { append(s.wrong) }
                        if (s.right.isNotEmpty()) withStyle(SpanStyle(color = if (s.word) T.linkInk else T.greenInk, fontWeight = FontWeight.SemiBold)) { append(s.right) }
                    }
                }
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.55f)).padding(14.dp)) {
                    SelectionContainer { Text(marked, style = sz(20f)) }
                    if (r.segs != null) {
                        Spacer(Modifier.height(8.dp))
                        SelectionContainer { Txt(r.corrected, sz(17f), T.muted) }
                    }
                }
                for (i in r.issues) {
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.45f)).padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(buildAnnotatedString {
                            if (i.wrong.isNotEmpty()) withStyle(SpanStyle(color = if (i.word) T.purpleInk else T.wrongInk, textDecoration = TextDecoration.LineThrough)) { append(i.wrong) }
                            append("  →  ")
                            withStyle(SpanStyle(color = if (i.word) T.linkInk else T.greenInk, fontWeight = FontWeight.SemiBold)) { append(i.right.ifEmpty { "—" }) }
                        }, style = sz(19f), color = T.muted)
                        if (i.whyWrong.isNotEmpty()) Txt(i.whyWrong, ff(FF.Footnote), T.glyph)
                        if (i.whyRight.isNotEmpty()) Txt(i.whyRight, ff(FF.Footnote), T.muted)
                    }
                }
            }
        }
        Spacer(Modifier.height(24.dp))
    }
}
