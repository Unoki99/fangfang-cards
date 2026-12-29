package com.unoki99.fangfang.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import com.unoki99.fangfang.tr
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

// 筆記's tools, as on the iPhone / iPad: 備份 (NoteVersions.swift), 考考你 (NoteQuiz.swift), notes from files
// (NoteImport.swift), the AI's 圖解, sentences and tables (NoteBlocks.swift), 重點 (NoteMarks.swift), 匯出 (NoteExport.swift).

private fun refNow() = System.currentTimeMillis() / 1000.0 - 978307200.0
fun noteDate(ref: Double, time: Boolean = false): String =
    java.text.SimpleDateFormat(if (time) "yyyy-MM-dd HH:mm" else "yyyy-MM-dd", java.util.Locale.ROOT).format(java.util.Date(((ref + 978307200.0) * 1000).toLong()))

/** a page of its own over the note */
@Composable
fun NoteSheet(title: String, onClose: () -> Unit, actions: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().padding(12.dp).widthIn(max = 860.dp).clip(RoundedCornerShape(20.dp)).background(T.bg).border(1.dp, T.fnEdge, RoundedCornerShape(20.dp)).padding(14.dp)) {
            Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SoftButton(onClose) { Text(tr("完成")) }
                Txt(title, ff(FF.Headline), T.glyph, Modifier.weight(1f).padding(start = 6.dp), maxLines = 1)
                actions()
            }
            content()
        }
    }
}

// MARK: - 備份: copies of a note to go back to (made by hand, and by themselves before it's written in, before the AI
// changes it, before a copy is brought back). Kept on this device

object NoteVersions {
    /** why: 0 made by hand, 1 before writing, 2 before the AI, 3 before going back */
    class V(val o: JSONObject) {
        val id: String get() = o.optString("id"); val at: Double get() = o.optDouble("at"); val why: Int get() = o.optInt("why")
        val name: String get() = o.optString("name"); val note: Note get() = Note(o.getJSONObject("note"))
        val title: String get() = name.ifEmpty { when (why) { 0 -> tr("備份"); 1 -> tr("編輯之前"); 2 -> tr("AI 編輯前"); else -> tr("還原前") } }
    }
    const val AUTO = 30
    private val file get() = File(Store.app.filesDir, "noteVersions.json")
    private var all: JSONObject? = null
    var version by mutableIntStateOf(0); private set
    private fun load(): JSONObject = all ?: (try { JSONObject(file.readText()) } catch (_: Exception) { JSONObject() }).also { all = it }
    fun reload() { all = null; version++ }
    private fun save() { version++; val s = load().toString(); Thread { try { file.writeText(s) } catch (_: Exception) {} }.start() }
    fun of(id: String): List<V> = objs(load().optJSONArray(id)).map { V(it) }
    /** a copy of the note as it is now (not when nothing has changed since the last one made by itself) */
    fun keep(n: Note, why: Int, name: String = "") {
        val l = of(n.id)
        if (why != 0 && l.firstOrNull()?.note?.let { it.title == n.title && it.o.optJSONArray("blocks").toString() == n.o.optJSONArray("blocks").toString() } == true) return
        val v = V(JSONObject().put("id", newId()).put("at", refNow()).put("why", why).put("name", name).put("note", JSONObject(n.o.toString())))
        var auto = 0
        set(n.id, (listOf(v) + l).filter { it.why == 0 || ++auto <= AUTO })
    }
    private fun set(id: String, l: List<V>) { load().put(id, JSONArray().also { a -> l.forEach { a.put(it.o) } }); save() }
    fun remove(v: V, id: String) = set(id, of(id).filter { it.id != v.id })
    /** the note made as it was in a copy (the note as it is now kept first) */
    fun restore(v: V) { Notes.note(v.note.id)?.let { keep(it, 3) }; Notes.update(v.note.copy()) }
}

@Composable
fun NoteVersionsSheet(id: String, onClose: () -> Unit) {
    NoteVersions.version
    var name by remember { mutableStateOf("") }
    var open by remember { mutableStateOf<NoteVersions.V?>(null) }
    open?.let { v ->
        NoteSheet(noteDate(v.at, true), { open = null }, actions = { ProminentButton({ NoteVersions.restore(v); onClose() }) { Text(tr("還原此版本")) } }) { Box(Modifier.weight(1f)) { NoteEntry(v.note) } }
        return
    }
    NoteSheet(tr("備份"), onClose) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(name, { name = it }, Modifier.weight(1f), singleLine = true, placeholder = { Txt(tr("名稱（選填）"), ff(FF.Body), T.muted) })
            ProminentButton({ Notes.note(id)?.let { NoteVersions.keep(it, 0, name.trim()) }; name = "" }) { Text(tr("立即備份")) }
        }
        Column(Modifier.weight(1f).dragScrollY(rememberScrollState()).padding(top = 10.dp)) {
            for (v in NoteVersions.of(id)) {
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable { open = v }.padding(horizontal = 8.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(when (v.why) { 0 -> Icons.Rounded.Save; 1 -> Icons.Rounded.Edit; 2 -> Icons.Rounded.AutoFixHigh; else -> Icons.Rounded.History }, null, tint = if (v.why == 0) T.greenInk else T.muted)
                    Column(Modifier.weight(1f)) { Txt(v.title, ff(FF.Body), T.glyph); Txt(noteDate(v.at, true), ff(FF.Caption), T.muted) }
                    IconButton({ NoteVersions.remove(v, id) }) { Icon(Icons.Rounded.Close, tr("刪掉"), tint = T.muted) }
                }
                RowDivider()
            }
        }
    }
}

// MARK: - 考考你: a test on what a note says

class NoteQuestion(val part: String, val q: String, val options: List<String>, val answer: Int, val why: String)

object NoteQuiz {
    /** a note has enough written in it to be tested on */
    fun canTest(n: Note) = n.blocks().sumOf { it.plain.length + it.trans.length } >= 120
    class Part(val key: String, val title: String, val text: String)

    /** the note's parts, in order: its key (a 內容圖 part's id, or a heading's text), its title, what it says */
    fun parts(n: Note): List<Part> {
        val out = ArrayList<Part>(); val tree = n.tree.isNotEmpty()
        var key = ""; var title = n.title; var sb = StringBuilder()
        fun flush() { if (sb.isNotBlank() || key.isNotEmpty()) out.add(Part(key, title, sb.toString())) }
        for (b in n.blocks()) when {
            b.kind == 1 && !(b.key.isEmpty() && tree) -> { flush(); key = b.key.ifEmpty { b.text }; title = b.text; sb = StringBuilder() }
            b.kind == 2 -> { sb.append(b.word).append(": ").append(b.text).append('\n'); for (e in b.examples()) sb.append(e.optString("text")).append(" — ").append(e.optString("trans")).append('\n') }
            else -> { if (b.plain.isNotEmpty()) sb.append(b.plain).append('\n'); if (b.trans.isNotEmpty()) sb.append("(").append(b.trans).append(")\n") }
        }
        flush()
        return out
    }

    /** only: the parts asked about, when testing some of them */
    suspend fun make(n: Note, only: Set<String>): List<NoteQuestion> {
        val ps = parts(n).filter { only.isEmpty() || it.key in only }
        val count = (ps.size * 2).coerceIn(4, 14)
        val prompt = """Write a test of $count multiple-choice questions on these study notes, to check whether someone has learnt them.
Cover every part (the [part …] markers) — more questions for the parts with more in them. Ask about understanding: what things mean, why, how they connect, what follows; not trivia about wording. Each question has 4 choices (or 2: "True" / "False" in the notes' language), exactly one right, the wrong ones believable but clearly wrong by the notes. Put the RIGHT choice FIRST in "options" (it gets shuffled later), and copy it into "answer" too.
Write the questions in the same language as the notes.
Answer with JSON: {"questions": [{"part": "<the part's key, exactly as in its marker>", "q": "...", "options": ["<the right choice>", "<wrong>", "<wrong>", "<wrong>"], "answer": "<the right choice, word for word>", "why": "one or two sentences on why it's right"}]}
Notes titled "${n.title}":
""" + ps.joinToString("\n") { "[part ${it.key}] ${it.title}\n${it.text}" }
        val keys = ps.map { it.key }.toSet()
        val out = objs(Gemini.ask(prompt, think = true).optJSONArray("questions")).mapNotNull { o ->
            val opts = arrOf(o.optJSONArray("options")).map { it.toString() }
            val q = o.optString("q")
            if (q.isEmpty() || opts.size < 2) return@mapNotNull null
            // which is right: the answer's text when it's one of the choices, else the first choice, where it was asked for
            val a = opts.indexOfFirst { it.trim() == o.optString("answer").trim() }.coerceAtLeast(0)
            val order = opts.indices.shuffled()
            NoteQuestion(o.opt("part")?.toString()?.takeIf { it in keys } ?: ps.firstOrNull()?.key ?: "", q, order.map { opts[it] }, order.indexOf(a), o.optString("why"))
        }
        if (out.isEmpty()) throw Gemini.Failure(0, "")
        return out.take(count)
    }

    /** how well each part was known (right / asked); a part with parts under it: theirs counted in */
    fun scores(qs: List<NoteQuestion>, picked: Map<Int, Int>, tree: List<NoteTopic>): Map<String, Double> {
        val right = HashMap<String, Int>(); val asked = HashMap<String, Int>()
        qs.forEachIndexed { i, q -> asked[q.part] = (asked[q.part] ?: 0) + 1; if (picked[i] == q.answer) right[q.part] = (right[q.part] ?: 0) + 1 }
        fun sum(t: NoteTopic): Pair<Int, Int> {
            var r = right[t.id] ?: 0; var a = asked[t.id] ?: 0
            for (c in t.children) { val (x, y) = sum(c); r += x; a += y }
            if (a > 0) { right[t.id] = r; asked[t.id] = a }
            return r to a
        }
        tree.forEach { sum(it) }
        return asked.filter { it.value > 0 }.mapValues { (right[it.key] ?: 0).toDouble() / it.value }
    }
    /** the last test's result over the whole note */
    fun overall(n: Note): Double? {
        val s = n.scores
        if (n.tested <= 0 || s.isEmpty()) return null
        return n.tree.mapNotNull { s[it.id] }.ifEmpty { s.values.toList() }.average()
    }
}

@Composable
private fun ScoreRing(v: Double, size: Int, width: Int, inside: @Composable () -> Unit) {
    val track = T.fn; val c = noteScoreTint(v)
    Box(Modifier.size(size.dp), contentAlignment = Alignment.Center) {
        androidx.compose.foundation.Canvas(Modifier.fillMaxSize().padding((width / 2 + 1).dp)) {
            val st = androidx.compose.ui.graphics.drawscope.Stroke(width.dp.toPx(), cap = androidx.compose.ui.graphics.StrokeCap.Round)
            drawArc(track, 0f, 360f, false, style = st); drawArc(c, -90f, (360 * v).toFloat(), false, style = st)
        }
        inside()
    }
}

/** in a note: the test's card (the last result) */
@Composable
fun NoteQuizCard(n: Note, onStart: () -> Unit) {
    val s = NoteQuiz.overall(n); val shape = RoundedCornerShape(18.dp)
    Row(Modifier.fillMaxWidth().clip(shape).background(T.fn.copy(alpha = 0.55f)).border(1.dp, T.fnEdge.copy(alpha = 0.6f), shape).clickable(onClick = onStart).hand().padding(12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        if (s != null) ScoreRing(s, 50, 4) { Txt("${Math.round(s * 100)}", sz(15f, FontWeight.Bold), T.btnInk) }
        else Box(Modifier.size(50.dp).background(T.btn, CircleShape), contentAlignment = Alignment.Center) { Icon(Icons.Rounded.Checklist, null, tint = T.btnInk) }
        Column(Modifier.weight(1f)) {
            Txt(tr("考考你"), ff(FF.Headline), T.glyph)
            Txt(if (s != null) tr("上次 {0}%・{1}", Math.round(s * 100), noteDate(n.tested)) else tr("AI 依筆記出題"), ff(FF.Caption), T.muted)
        }
    }
}

/** the test: which parts, the questions one at a time, the result at the end */
@Composable
fun NoteQuizSheet(id: String, onClose: () -> Unit) {
    val n = Notes.note(id) ?: return onClose()
    class Choice(val key: String, val title: String, val number: String, val depth: Int, val under: Set<String>)
    val choices = remember(id) {
        val ps = NoteQuiz.parts(n); val have = ps.map { it.key }.toSet(); val tree = n.tree; val nums = noteNumbers(tree)
        if (tree.isEmpty()) ps.map { Choice(it.key, if (it.key.isEmpty()) tr("開頭") else it.title, "", 0, setOf(it.key)) }
        else ArrayList<Choice>().also { out ->
            fun walk(ts: List<NoteTopic>, d: Int) { for (t in ts) { val u = t.all.map { it.id }.filter { it in have }.toSet(); if (u.isNotEmpty()) out.add(Choice(t.id, t.title, nums[t.id] ?: "", d, u)); walk(t.children, d + 1) } }
            walk(tree, 0)
        }
    }
    val all = remember(id) { choices.flatMap { it.under }.toSet() }
    var chosen by remember { mutableStateOf(all) }
    var only by remember { mutableStateOf<Set<String>>(emptySet()) }
    /** 0 choosing, 1 loading, 2 the questions, 3 the result */
    var step by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf<String?>(null) }
    var qs by remember { mutableStateOf<List<NoteQuestion>>(emptyList()) }
    val picked = remember { mutableStateMapOf<Int, Int>() }
    var i by remember { mutableIntStateOf(0) }
    var result by remember { mutableStateOf<Map<String, Double>>(emptyMap()) }
    val scope = rememberCoroutineScope()
    fun load(parts: Set<String>) {
        only = parts; failed = null
        if (!Gemini.on) { failed = tr("請先開啟 AI 功能（設定 → 詞典）"); step = 1; return }
        step = 1; i = 0; picked.clear()
        scope.launch { try { qs = NoteQuiz.make(n, parts); step = 2 } catch (e: Throwable) { failed = Gemini.message(e) } }
    }
    fun finish() {
        val c = Notes.note(id)?.copy() ?: return
        val s = NoteQuiz.scores(qs, picked, c.tree)
        result = s
        // (a part tested again only now keeps its new score, the others theirs)
        val j = c.o.optJSONObject("scores") ?: JSONObject()
        for ((k, v) in s) j.put(k, v)
        c.o.put("scores", j).put("tested", refNow())
        Notes.update(c); step = 3
    }
    NoteSheet(tr("考考你"), onClose) {
        Column(Modifier.weight(1f).align(Alignment.CenterHorizontally).widthIn(max = 640.dp).dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            when (step) {
                0 -> {
                    val weak = n.scores.filter { it.value < 0.8 }.keys.intersect(all)
                    Txt(tr("選擇範圍"), ff(FF.Title3, FontWeight.Bold), T.glyph)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SoftButton({ chosen = all }) { Text(tr("全選")) }; SoftButton({ chosen = emptySet() }) { Text(tr("全不選")) }
                        if (weak.isNotEmpty()) SoftButton({ chosen = weak }) { Text(tr("不熟的")) }
                    }
                    for (c in choices) {
                        val on = chosen.containsAll(c.under); val some = !on && c.under.any { it in chosen }
                        val tint = if (c.number.isEmpty()) T.blueInk else noteTint(c.number); val s = RoundedCornerShape(12.dp)
                        Row(Modifier.fillMaxWidth().clip(s).background(if (on) tint.copy(alpha = 0.12f) else T.fn.copy(alpha = 0.55f)).border(1.dp, if (on) tint.copy(alpha = 0.5f) else T.fnEdge.copy(alpha = 0.5f), s)
                            .clickable { chosen = if (on) chosen - c.under else chosen + c.under }.padding(start = (12 + c.depth * 22).dp, end = 12.dp, top = 9.dp, bottom = 9.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Icon(if (on) Icons.Rounded.CheckCircle else if (some) Icons.Rounded.RemoveCircle else Icons.Rounded.RadioButtonUnchecked, null, tint = if (on || some) tint else T.muted)
                            if (c.number.isNotEmpty()) Txt(c.number, sz(14f, FontWeight.Bold), tint)
                            Txt(c.title, ff(if (c.depth == 0) FF.Body else FF.Subheadline), T.glyph, Modifier.weight(1f))
                            n.scores[c.key]?.let { Txt("${Math.round(it * 100)}%", ff(FF.Caption, FontWeight.Bold), noteScoreTint(it)) }
                        }
                    }
                    ProminentButton({ load(if (chosen == all) emptySet() else chosen) }, Modifier.fillMaxWidth(), enabled = chosen.isNotEmpty()) { Text(if (chosen.isEmpty()) tr("請選擇部分") else if (chosen == all) tr("考全部") else tr("開始測驗")) }
                }
                1 -> Column(Modifier.fillMaxWidth().padding(top = 60.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    val f = failed
                    if (f == null) { CircularProgressIndicator(color = T.btnInk); Txt(tr("出題中…"), ff(FF.Headline), T.glyph) }
                    else { Txt(f, ff(FF.Subheadline).copy(textAlign = TextAlign.Center), T.muted); SoftButton({ load(only) }) { Text(tr("再試一次")) } }
                }
                2 -> qs.getOrNull(i)?.let { q ->
                    val mine = picked[i]; val nums = noteNumbers(n.tree); val tint = nums[q.part]?.let { noteTint(it) } ?: T.blueInk
                    Row { Txt(tr("第 {0}／{1} 題", i + 1, qs.size), ff(FF.Caption, FontWeight.SemiBold), T.muted, Modifier.weight(1f)); Txt(tr("答對 {0}", qs.indices.count { picked[it] == qs[it].answer }), ff(FF.Caption, FontWeight.SemiBold), T.greenInk) }
                    Box(Modifier.fillMaxWidth().height(6.dp).background(T.fn, CircleShape)) { Box(Modifier.fillMaxWidth((i + if (mine == null) 0 else 1).toFloat() / qs.size).fillMaxHeight().background(T.btnEdge, CircleShape)) }
                    (n.tree.flatMap { it.all }.firstOrNull { it.id == q.part }?.title ?: q.part).takeIf { it.isNotEmpty() }?.let { Txt(it, ff(FF.Caption, FontWeight.Bold), tint, Modifier.background(tint.copy(alpha = 0.15f), CircleShape).padding(horizontal = 9.dp, vertical = 4.dp)) }
                    Txt(q.q, sz(21f, FontWeight.SemiBold), T.glyph)
                    q.options.forEachIndexed { o, t ->
                        Row(Modifier.fillMaxWidth().answerOption(mine != null, mine != null && o == q.answer, mine == o && o != q.answer) { picked[i] = o }.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Txt("ABCDEF"[minOf(o, 5)].toString(), sz(14f, FontWeight.Bold), T.muted); Txt(t, ff(FF.Body), T.glyph, Modifier.weight(1f))
                        }
                    }
                    if (mine != null) {
                        val c = AnswerShine.colour(mine == q.answer)
                        ShineBox(c) { Txt(if (mine == q.answer) tr("答對了") else tr("不對"), ff(FF.Headline), c); if (q.why.isNotEmpty()) Txt(q.why, ff(FF.Subheadline), T.glyph) }
                        ProminentButton({ if (i + 1 < qs.size) i++ else finish() }, Modifier.fillMaxWidth()) { Text(if (i + 1 < qs.size) tr("下一題") else tr("看結果")) }
                    }
                }
                else -> {
                    val right = qs.indices.count { picked[it] == qs[it].answer }; val frac = right.toDouble() / maxOf(1, qs.size)
                    Box(Modifier.fillMaxWidth().padding(top = 8.dp), contentAlignment = Alignment.Center) { ScoreRing(frac, 150, 12) { Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Txt("${Math.round(frac * 100)}%", sz(34f, FontWeight.Bold), T.glyph); Txt(tr("{0} / {1} 題", right, qs.size), ff(FF.Caption), T.muted) } } }
                    Txt(if (frac >= 0.8) tr("記得很清楚！") else if (frac >= 0.5) tr("請複習紅色與黃色部分") else tr("請重讀紅色部分"), ff(FF.Headline).copy(textAlign = TextAlign.Center), T.glyph, Modifier.fillMaxWidth())
                    val ps = NoteQuiz.parts(n).filter { it.key in result }
                    Panel { for (p in ps) { val v = result[p.key] ?: 0.0
                        Row(Modifier.padding(top = 6.dp)) { Txt(p.title, ff(FF.Subheadline, FontWeight.SemiBold), T.glyph, Modifier.weight(1f)); Txt("${Math.round(v * 100)}%", ff(FF.Subheadline, FontWeight.Bold), noteScoreTint(v)) }
                        Box(Modifier.fillMaxWidth().padding(top = 4.dp).height(6.dp).background(T.fn, CircleShape)) { Box(Modifier.fillMaxWidth(maxOf(0.02f, v.toFloat())).fillMaxHeight().background(noteScoreTint(v), CircleShape)) } } }
                    val weak = ps.filter { (result[it.key] ?: 1.0) < 0.8 }.map { it.key }.toSet()
                    if (weak.isNotEmpty()) ProminentButton({ load(weak) }, Modifier.fillMaxWidth()) { Text(tr("重考較弱的部分")) }
                    SoftButton({ step = 0 }, Modifier.fillMaxWidth()) { Text(tr("選部分再考")) }
                }
            }
        }
    }
}

// MARK: - 從檔案製作筆記: PDFs and slides to notes, by Gemini

object NoteMaker {
    /** the languages notes can be written in: what's asked of the AI, and the choice's name */
    val languages = listOf("the same language as the material" to "跟檔案一樣", "Traditional Chinese (繁體中文, as used in Taiwan)" to "繁體中文", "English" to "English", "Swedish" to "Svenska")
    /** (a request can carry about 20 MB) */
    const val LIMIT = 14_000_000

    /** a .pptx's words: each slide's text (and its speaker notes), in order */
    fun slides(d: ByteArray): String {
        val fs = HashMap<String, String>()
        java.util.zip.ZipInputStream(d.inputStream()).use { z -> while (true) { val e = z.nextEntry ?: break
            if ((e.name.startsWith("ppt/slides/slide") || e.name.startsWith("ppt/notesSlides/notesSlide")) && e.name.endsWith(".xml")) fs[e.name] = xmlText(String(z.readBytes(), Charsets.UTF_8)) } }
        fun num(n: String) = n.substringAfterLast('/').filter { it.isDigit() }.toIntOrNull() ?: 0
        return fs.keys.filter { it.startsWith("ppt/slides/") }.sortedBy { num(it) }.joinToString("") { s ->
            val n = num(s); val notes = fs["ppt/notesSlides/notesSlide$n.xml"] ?: ""
            "--- Slide $n ---\n${fs[s]}\n" + if (notes.isEmpty()) "" else "(Speaker notes) $notes\n"
        }
    }
    private val run = Regex("<a:t(?: [^>]*)?>([^<]*)</a:t>")
    private fun xmlText(x: String) = x.split("</a:p>").map { p -> run.findAll(p).joinToString("") { it.groupValues[1] }.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&").trim() }
        .filter { it.isNotEmpty() }.joinToString("\n")

    /** request: what you ask for besides: worked into the notes as if the material had it */
    suspend fun make(files: List<Pair<String, ByteArray>>, language: Int, request: String): Note {
        val pdfs = ArrayList<Pair<String, ByteArray>>(); val texts = ArrayList<String>()
        for ((name, d) in files) {
            if (d.size > 4 && d[0] == '%'.code.toByte() && d[1] == 'P'.code.toByte()) pdfs.add("application/pdf" to d)
            else if (d.size > 2 && d[0] == 'P'.code.toByte() && d[1] == 'K'.code.toByte()) texts.add("=== $name (slides) ===\n" + slides(d))
            else texts.add("=== $name ===\n" + String(d, Charsets.UTF_8))
        }
        if (pdfs.sumOf { it.second.size } > LIMIT) throw IllegalArgumentException(tr("檔案太大（最多約 14 MB）"))
        if (pdfs.isEmpty() && texts.none { it.length > 40 }) throw IllegalArgumentException(tr("檔案沒有可讀的文字"))
        val ask = request.trim()
        val wish = if (ask.isEmpty()) "" else """The learner also asks for this (in their words): «$ask»
Do what it asks inside the notes themselves, as if the material had it: give it parts of the tree (or put it in the parts it belongs to), sections, points, grammar entries and links, written in the same style and depth as the rest, so nothing shows it was asked for separately. Never add it as an appendix, an extra section at the end, or a remark about the request. What the material doesn't cover, add from your own knowledge, accurately, where it fits best. If it asks for a different emphasis, depth or form, follow it throughout.
"""
        val prompt = """You are making clean study notes from the course material attached${if (texts.isEmpty()) "" else " and/or given as text below"}.
Answer with one JSON object:
{"title": "a short title for the whole material",
 "tree": [{"id": "1", "title": "...", "children": [{"id": "1.1", "title": "...", "children": []}]}],
 "links": [{"from": "1.2", "to": "3", "label": "..."}],
 "sections": [{"id": "1", "paragraphs": ["..."], "points": ["...", {"text": "...", "highlight": "yellow"}],
   "table": {"rows": [["heading", "heading"], ["...", "..."]]},
   "diagram": {"nodes": [{"id": "a", "label": "...", "detail": "..."}], "edges": [{"from": "a", "to": "b", "label": "..."}]},
   "samples": [{"text": "...**...**...", "trans": "...", "why": "..."}],
   "grammar": [{"form": "...", "use": "...", "examples": [{"text": "...", "trans": "..."}], "contrast": "...", "mistake": "..."}],
   "key": "..."}]}
tree: the material's topics and how they are grouped: 3–8 main parts, at most 3 levels deep, each important topic once. Titles short (2–6 words), clear, and alike in style; ids are their numbers ("1", "1.2", "1.2.3").
links: 0–8 important connections between parts in different branches that the tree doesn't show (label: a few words saying how they relate, e.g. "causes", "is used in", "contrasts with").
sections: one for every part of the tree, in the tree's order (a part, then the parts under it).
 paragraphs: what the part says, explained clearly in 1–3 sentences each (empty for a part that only groups others);
 points: the facts, definitions, steps, formulas (written plainly) and examples worth remembering, each short;
 grammar: when the part is about language (grammar patterns, conjunctions, particles, word order, sentence types, collocations, registers), one entry for each pattern or word it covers, and go deep even when the material only lists them — the notes must teach the grammar, not just name it:
  form: the pattern written as a structure (e.g. "虽然 A，但是 B", "只有 A 才 B");
  use: what it expresses, when and where it's used (spoken / written / formal), what it combines with, its word order and any rules (2–4 sentences);
  examples: 2–3 natural example sentences in the language studied, each with a translation into the notes' language (text: the sentence, trans: its translation);
  contrast: how it differs from the similar patterns next to it and when to choose which, with a short example of the difference ("" if nothing is like it);
  mistake: a common mistake with it and the right way ("" if none).
  Leave grammar empty for parts that aren't about language.
 key: the one thing to remember from it, in one sentence ("" if none).
 Tools, each only where it really helps understanding (most parts need none; leave them out otherwise):
  table: when the part compares things, lists forms or cases side by side, or is best summed up in a grid (first row the column headings, 2–6 columns, short cells);
  diagram: when the part is a process, a cycle, causes and effects, or parts of a whole (3–9 boxes, labels 1–5 words, arrows with a few words saying how);
  samples: 2–4 example sentences in the language studied that show the point, with the exact part that shows it wrapped in **double asterisks** (in addition to grammar examples; not for parts that aren't about language);
  a point may be an object {"text": ..., "highlight": color} to mark it with a highlighter: only the few must-know facts of the whole material, at most 1–2 per part; colours by kind: yellow the key facts and definitions, green rules and patterns, blue examples and uses, pink exceptions and common mistakes, orange dates, numbers and names, red warnings, purple terms to learn, teal links to other parts.
${wish}The notes must be complete enough to learn the material from without it, with nothing padded or repeated.
Don't mention slides, pages or the files themselves.
Write everything, titles too, in ${languages[language.coerceIn(0, languages.size - 1)].first}.
""" + texts.joinToString("\n\n")
        return build(Gemini.ask(prompt, think = true, files = pdfs))
    }

    /** the answer made into a note */
    private fun build(j: JSONObject): Note {
        val used = HashSet<String>()
        fun topic(o: JSONObject): NoteTopic? {
            var id = o.opt("id")?.toString() ?: newId()
            // (each part's id once: a second one with the same gets its own)
            if (!used.add(id)) { id += "-" + newId().take(4); used.add(id) }
            val t = o.optString("title").trim()
            return if (t.isEmpty()) null else NoteTopic(id, t, objs(o.optJSONArray("children")).mapNotNull { topic(it) })
        }
        val tree = objs(j.optJSONArray("tree")).mapNotNull { topic(it) }
        val ids = tree.flatMap { it.all }.map { it.id }.toSet()
        val secs = objs(j.optJSONArray("sections")).associateBy { it.opt("id")?.toString() ?: "" }
        val blocks = ArrayList<NoteBlock>(); val marks = ArrayList<NoteMark>()
        fun s(o: JSONObject, k: String) = o.optString(k).trim()
        fun add(t: NoteTopic, depth: Int) {
            blocks.add(NoteBlock.new(1, t.title).also { it.o.put("key", t.id).put("sense", minOf(depth, 2)) })
            val x = secs[t.id] ?: JSONObject()
            arrOf(x.optJSONArray("paragraphs")).map { it.toString().trim() }.filter { it.isNotEmpty() }.takeIf { it.isNotEmpty() }?.let { blocks.add(NoteBlock.new(0, it.joinToString("\n\n"))) }
            // (a point is words, or words the AI marked with a highlighter colour)
            val pts = arrOf(x.optJSONArray("points")).mapNotNull { p ->
                if (p is JSONObject) s(p, "text") to NoteMarkStyle.english.indexOf(p.optString("highlight").lowercase()).takeIf { it >= 0 } else p?.toString()?.trim()?.let { it to null as Int? }
            }.filter { it.first.isNotEmpty() }
            if (pts.isNotEmpty()) {
                val b = NoteBlock.new(0, pts.joinToString("\n") { "• " + it.first }); blocks.add(b)
                pts.forEachIndexed { i, p -> p.second?.let { marks.add(NoteMark(b.id, i, "• " + p.first, it)) } }
            }
            blocks += NoteAI.blocks(x)
            // each grammar pattern: its form as a small heading (no part of its own), how it's used, its sentences, how it
            // differs from the ones like it, a common mistake
            for (g in objs(x.optJSONArray("grammar"))) {
                if (s(g, "form").isEmpty()) continue
                blocks.add(NoteBlock.new(1, s(g, "form")).also { it.o.put("sense", 2) })
                if (s(g, "use").isNotEmpty()) blocks.add(NoteBlock.new(0, s(g, "use")))
                for (e in objs(g.optJSONArray("examples"))) if (s(e, "text").isNotEmpty()) blocks.add(NoteBlock.new(3, s(e, "text")).also { it.o.put("trans", s(e, "trans")) })
                val l = listOf("↔ " to s(g, "contrast"), "✗ " to s(g, "mistake")).filter { it.second.isNotEmpty() }
                if (l.isNotEmpty()) blocks.add(NoteBlock.new(0, l.joinToString("\n\n") { it.first + it.second }))
            }
            if (s(x, "key").isNotEmpty()) blocks.add(NoteBlock.new(4, s(x, "key")))
            t.children.forEach { add(it, depth + 1) }
        }
        tree.forEach { add(it, 0) }
        if (blocks.isEmpty()) throw Gemini.Failure(0, "")
        val t = refNow()
        val n = Note(JSONObject().put("id", newId()).put("lang", Prefs.lang.value).put("title", s(j, "title")).put("theme", "").put("made", t).put("edited", t).put("saves", JSONArray()))
        n.setBlocks(blocks); n.setTree(tree); n.setMarkList("marks", marks)
        n.setLinks(objs(j.optJSONArray("links")).mapNotNull { l -> val f = l.opt("from")?.toString() ?: ""; val o = l.opt("to")?.toString() ?: ""; if (f in ids && o in ids && f != o) NoteLink(f, o, s(l, "label")) else null })
        return n
    }
}

@Composable
fun NoteImportSheet(theme0: String, onClose: () -> Unit, onMade: (String) -> Unit) {
    val ctx = LocalContext.current; val scope = rememberCoroutineScope()
    val files = remember { mutableStateListOf<Pair<String, ByteArray>>() }
    var title by remember { mutableStateOf("") }; var request by remember { mutableStateOf("") }; var theme by remember { mutableStateOf(theme0) }
    var language by remember { mutableIntStateOf(0) }; var busy by remember { mutableStateOf(false) }; var error by remember { mutableStateOf<String?>(null) }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) try {
            val d = ctx.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (d != null) files.add(java.net.URLDecoder.decode(uri.toString(), "UTF-8").substringAfterLast('/').substringAfterLast(':').ifEmpty { tr("檔案") } to d)
        } catch (_: Exception) { error = tr("讀不到這個檔案。") }
    }
    NoteSheet(tr("從檔案製作筆記"), onClose, actions = {
        ProminentButton({
            busy = true; error = null
            scope.launch {
                try {
                    val n = NoteMaker.make(files.toList(), language, request)
                    if (title.isNotBlank()) n.o.put("title", title.trim()) else if (n.title.isEmpty()) n.o.put("title", files.first().first)
                    n.o.put("theme", theme); Notes.insert(n); onMade(n.id)
                } catch (e: IllegalArgumentException) { error = e.message } catch (e: Throwable) { error = Gemini.message(e) }
                busy = false
            }
        }, enabled = files.isNotEmpty() && !busy && Gemini.on) { Text(tr("製作")) }
    }) {
        Column(Modifier.weight(1f).dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            for (f in files.toList()) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Rounded.Description, null, tint = T.btnInk); Txt(f.first, ff(FF.Body), T.glyph, Modifier.weight(1f), maxLines = 1)
                IconButton({ files.remove(f) }) { Icon(Icons.Rounded.Close, tr("拿掉"), tint = T.muted) }
            }
            SoftButton({ pick.launch(arrayOf("application/pdf", "application/vnd.openxmlformats-officedocument.presentationml.presentation", "text/plain")) }) { IconLabel(Icons.Rounded.Add, tr("加入檔案")) }
            OutlinedTextField(title, { title = it }, Modifier.fillMaxWidth(), singleLine = true, label = { Text(tr("標題（留空由 AI 命名）")) })
            Txt(tr("筆記語言"), ff(FF.Caption), T.muted)
            Flow(Modifier.fillMaxWidth(), spacing = 8.dp, lineSpacing = 8.dp) { NoteMaker.languages.forEachIndexed { i, l -> NoteChip(tr(l.second), language == i) { language = i } } }
            val themes = Notes.themes(Prefs.lang.value)
            if (themes.isNotEmpty()) Flow(Modifier.fillMaxWidth(), spacing = 8.dp, lineSpacing = 8.dp) { NoteChip(tr("沒有主題"), theme.isEmpty()) { theme = "" }; for (t in themes) NoteChip(t, theme == t) { theme = t } }
            OutlinedTextField(request, { request = it }, Modifier.fillMaxWidth(), label = { Text(tr("其他要求（選填）")) })
            if (busy) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) { CircularProgressIndicator(Modifier.size(22.dp), color = T.btnInk); Txt(tr("AI 製作筆記中…"), ff(FF.Body), T.glyph) }
            if (!Gemini.on) Txt(tr("請先開啟 AI 功能（設定 → 詞典）"), ff(FF.Footnote), T.muted)
            error?.let { Txt(it, ff(FF.Footnote), T.rustInk) }
        }
    }
}

// MARK: - the AI: a 圖解, example sentences or a table for the lines picked, fitted into the note

object NoteAI {
    enum class Make { DIAGRAM, SAMPLES, TABLE; val title: String get() = when (this) { DIAGRAM -> tr("圖解"); SAMPLES -> tr("例句"); TABLE -> tr("表格") } }

    /** a table, a 圖解, example sentences with what they show highlighted, from the AI's answer */
    fun blocks(j: JSONObject): List<NoteBlock> {
        val out = ArrayList<NoteBlock>()
        NoteTable.of(j.opt("table")).takeIf { it.isNotEmpty() }?.let { r -> out.add(NoteBlock.new(5).also { it.setRows(r) }) }
        NoteDiagram.of(j.optJSONObject("diagram"))?.let { d -> out.add(NoteBlock.new(6).also { it.o.put("diagram", d.json()) }) }
        for (s in objs(j.optJSONArray("samples"))) if (s.optString("text").isNotBlank())
            out.add(NoteBlock.new(7, s.optString("text").trim()).also { it.o.put("trans", s.optString("trans").trim()).put("word", s.optString("why").trim()) })
        return out
    }

    /** what's made, put after the last block picked; that block's writing changed as little as it takes to go with it.
     *  spots: "block|line". The first new block's id */
    suspend fun make(what: Make, id: String, spots: Set<String>): String? {
        val n = Notes.note(id) ?: return null
        val bs = n.blocks()
        val pick = bs.flatMapIndexed { bi, b -> (if (b.whole) listOf(b.plain) else noteLines(b)).mapIndexedNotNull { li, s -> if (b.id + "|" + li in spots) bi to s else null } }
        val at = pick.lastOrNull()?.first ?: return null
        val here = bs[at]
        val path = n.path(at).joinToString(" > ") { it.title }
        val rewrite = here.kind == 0 || here.kind == 4
        val lang = GrammarAI.langName(n.lang)
        val ask = when (what) {
            Make.DIAGRAM -> """Make a clear diagram (圖解) that explains the lines picked: what they're about, as boxes and arrows (a process, causes and effects, parts of a whole, how forms relate…). 3–9 boxes; each box's label 1–5 words, detail optional and short; arrows go from one box to the next with a few words saying how (or no words).
"diagram": {"nodes": [{"id": "a", "label": "...", "detail": "..."}], "edges": [{"from": "a", "to": "b", "label": "..."}]}"""
            Make.SAMPLES -> """Make 3–5 natural example sentences that show what the lines picked explain, in $lang when the note is about it (otherwise in the note's language). In each sentence wrap the exact part that shows it in **double asterisks** (one or two parts, not the whole sentence). Give each a translation into the note's language, and in "why" one short sentence saying what it shows.
"samples": [{"text": "...**...**...", "trans": "...", "why": "..."}]"""
            Make.TABLE -> """Make a table that sums up or compares what the lines picked explain (forms side by side, cases, rules with examples…). The first row is the column headings; 2–6 columns; each cell short.
"table": {"rows": [["heading", "heading"], ["...", "..."]]}"""
        }
        val fit = if (!rewrite) "" else "Also give \"revised\": the paragraph the last picked line is in, changed as little as possible so it leads into what you made (it goes right after it), and doesn't repeat what that now shows. Keep its line breaks and every line you don't need to change exactly as it is. The paragraph is:\n" + here.text
        val prompt = """A learner of $lang is reading their study note "${n.title}"${if (path.isEmpty()) "" else " (under: $path)"}.
They picked these lines and want them explained better:
${pick.joinToString("\n") { "» " + it.second }}
Around them in the note:
${listOf(at - 1, at, at + 1).mapNotNull { bs.getOrNull(it)?.plain }.joinToString("\n\n")}

$ask
$fit
Write in the same language as the note (keep words of the language studied as they are). Make it look like part of the note, not like an answer: no greetings, no remarks about the request.
Answer with one JSON object."""
        val j = Gemini.ask(prompt, think = true)
        val add = blocks(j)
        if (add.isEmpty()) throw Gemini.Failure(0, "")
        // (the note as it is now: it may have changed meanwhile)
        val now = Notes.note(id)?.copy() ?: return null
        val l = now.blocks().toMutableList(); val i = l.indexOfFirst { it.id == here.id }
        if (i < 0) return null
        NoteVersions.keep(now, 2)
        val r = j.optString("revised").trim()
        if (rewrite && r.isNotEmpty() && l[i].text == here.text) l[i].o.put("text", r)
        l.addAll(i + 1, add)
        now.setBlocks(l); Notes.update(now)
        return add.first().id
    }
}

// MARK: - 重點: the lines saved, under the headings they're in

class NoteMarkGroup(val path: List<NotePathPart>, val items: List<Item>) {
    class Item(val block: NoteBlock, val line: Int, val text: String, val color: Int)
    companion object {
        fun of(n: Note): List<NoteMarkGroup> {
            val bs = n.blocks(); val colours = n.placed("marks").associate { it.spot to it.mark.color }
            val out = ArrayList<Pair<String, NoteMarkGroup>>()
            for (p in n.placed("saves")) {
                val path = n.path(p.block); val id = path.joinToString("\u0001") { it.title }
                val it = Item(bs[p.block], p.line, p.mark.text, colours[p.spot] ?: 0)
                val last = out.lastOrNull()
                if (last != null && last.first == id) out[out.size - 1] = id to NoteMarkGroup(path, last.second.items + it) else out.add(id to NoteMarkGroup(path, listOf(it)))
            }
            return out.map { it.second }
        }
    }
}

@Composable
fun NoteMarksSheet(n: Note, onClose: () -> Unit, onJump: (String) -> Unit) {
    NoteSheet(tr("重點"), onClose, actions = { NoteExportButton(n, true) }) {
        val gs = NoteMarkGroup.of(n)
        Column(Modifier.weight(1f).dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (gs.isEmpty()) Txt(tr("還沒有重點"), ff(FF.Body), T.muted)
            for (g in gs) Column(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.5f), RoundedCornerShape(16.dp)).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                g.path.forEachIndexed { i, h ->
                    val last = i == g.path.size - 1
                    Row(Modifier.padding(start = (i * 10).dp), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                        h.number?.let { Txt(it, sz(if (last) 15f else 12f, FontWeight.Bold), noteTint(it)) }
                        Txt(h.title, sz(if (last) 18f else 13f, FontWeight.SemiBold), if (last) T.glyph else T.muted)
                    }
                }
                for (it in g.items) Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).background(NoteMarkStyle.fill(it.color)).clickable { onClose(); onJump(it.block.id) }.padding(horizontal = 10.dp, vertical = 7.dp)) {
                    val ink = remember(it.text) {
                        val ws = lyricWords(it.text, "note:" + it.block.id + "|" + it.line)
                        if (ws.isEmpty()) AnnotatedString(it.text) else AnnotatedString.Builder().apply { for (w in ws) append(w.text) }.toAnnotatedString()
                    }
                    Txt(ink, sz(17f), T.glyph)
                    if (Prefs.noteReadings.value) lyricReading(it.text, "note:" + it.block.id + "|" + it.line)?.let { r -> Txt(r, lat(12f), T.readingInk) }
                    if (it.block.kind == 3 && it.block.trans.isNotEmpty()) Txt(it.block.trans, ff(FF.Footnote), T.muted)
                }
            }
        }
    }
}

// MARK: - 匯出: the note as a web page (its colours, readings, numbers and highlights), to read, print or save as a PDF
// from the browser

object NoteExport {
    private fun esc(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    fun css(c: Color): String = "rgba(%d,%d,%d,%.2f)".format(java.util.Locale.ROOT, (c.red * 255).toInt(), (c.green * 255).toInt(), (c.blue * 255).toInt(), c.alpha)
    fun html(a: AnnotatedString): String {
        val sb = StringBuilder(); val cuts = (a.spanStyles.flatMap { listOf(it.start, it.end) } + listOf(0, a.length)).filter { it in 0..a.length }.distinct().sorted()
        for ((s, e) in cuts.zipWithNext()) {
            val c = a.spanStyles.lastOrNull { it.start <= s && it.end >= e && it.item.color != Color.Unspecified }?.item?.color
            if (c != null) sb.append("<span style=\"color:").append(css(c)).append("\">").append(esc(a.text.substring(s, e))).append("</span>") else sb.append(esc(a.text.substring(s, e)))
        }
        return sb.toString()
    }
    /** a line in its tone colours, its reading under it */
    fun line(s: String, scope: String, mark: Int?, readings: Boolean): String {
        if (s.isBlank()) return "<p class=gap></p>"
        val ws = lyricWords(s, scope); val body = if (ws.isEmpty()) esc(s) else ws.joinToString("") { html(it.text) }
        val r = if (readings) lyricReading(s, scope)?.let { "<br><span class=r>" + html(it) + "</span>" } ?: "" else ""
        return "<p" + (if (mark != null) " class=m style=\"background:${css(NoteMarkStyle.fill(mark))}\"" else "") + ">" + body + r + "</p>"
    }
    fun page(title: String, sub: String, body: String): String = "<!doctype html><html><head><meta charset=utf-8><meta name=viewport content=\"width=device-width\"><title>" + esc(title) + "</title><style>" +
        "body{background:${css(T.bg)};color:${css(T.glyph)};font:17px/1.55 system-ui,'PingFang TC','Microsoft JhengHei',sans-serif;margin:0 auto;max-width:760px;padding:32px 24px;-webkit-print-color-adjust:exact;print-color-adjust:exact}" +
        "h1{font-size:30px;margin:0 0 4px}h2{font-size:23px;border-bottom:1px solid ${css(T.fnEdge)};padding-bottom:4px;margin:26px 0 8px}h3{font-size:19px;margin:18px 0 6px}h4{font-size:17px;margin:14px 0 4px}h2 p,h3 p,h4 p{display:inline}" +
        "p{margin:4px 0}.gap{height:6px}.r{font-size:.74em;color:${css(T.readingInk)}}.t{color:${css(T.muted)};font-size:.86em}.m{border-radius:5px;padding:2px 6px;margin-left:-6px}" +
        ".k{background:${css(T.olive.copy(alpha = 0.45f))};border-left:4px solid ${css(T.oliveEdge)};border-radius:10px;padding:8px 14px;margin:10px 0}.e{border-left:3px solid ${css(T.linkInk.copy(alpha = 0.5f))};padding-left:12px;margin:8px 0 8px 10px}" +
        ".w{background:${css(T.fn)};border-radius:12px;padding:10px 14px;margin:10px 0}table{border-collapse:collapse;margin:10px 0}td,th{border:1px solid ${css(T.fnEdge)};padding:6px 10px;text-align:left;vertical-align:top}th{background:${css(T.btn)};color:${css(T.btnInk)}}" +
        "ol,ul{margin:4px 0}h2,h3,h4{break-after:avoid}.k,.e,.w,tr{break-inside:avoid}</style></head><body><h1>" + title.let { esc(it) } + "</h1><p class=t>" + esc(sub) + "</p>" + body + "</body></html>"

    private fun block(b: NoteBlock, num: String?, tree: Boolean, marks: Map<String, Int>, rd: Boolean): String {
        fun l(li: Int, s: String) = line(s, "note:" + b.id + "|" + li, marks[b.id + "|" + li], rd)
        val lines = { noteLines(b).mapIndexed { i, s -> l(i, s) }.joinToString("") }
        val tr0 = if (b.trans.isEmpty()) "" else "<p class=t>" + esc(b.trans) + "</p>"
        return when (b.kind) {
            1 -> { val h = 2 + (if (tree && b.key.isEmpty()) 2 else b.sense.coerceIn(0, 2)); "<h$h>" + (num?.let { "<span style=\"color:${css(noteTint(it))}\">$it</span> " } ?: "") + lines() + "</h$h>" }
            2 -> "<div class=w><b style=\"font-size:1.3em\">" + line(b.word.ifEmpty { Dict.hanOf(b.key) }, "note:" + b.id, null, rd) + "</b>" + (if (b.pos.isEmpty()) "" else "<span class=t>${esc(b.pos)}</span> ") + esc(b.text) +
                b.examples().joinToString("") { "<div class=e>" + line(it.optString("text"), "note:x", null, rd) + "<p class=t>" + esc(it.optString("trans")) + "</p></div>" } + "</div>"
            3 -> "<div class=e>" + l(0, b.text) + tr0 + "</div>"
            4 -> "<div class=k>" + lines() + tr0 + "</div>"
            5 -> "<table>" + b.rows.mapIndexed { r, row -> "<tr>" + row.joinToString("") { if (r == 0) "<th>${esc(it)}</th>" else "<td>${esc(it)}</td>" } + "</tr>" }.joinToString("") + "</table>"
            6 -> b.diagram?.let { d -> val by = d.nodes.associateBy { it.id }
                "<div class=w>" + d.nodes.joinToString("") { "<p><b>${esc(it.label)}</b>" + (if (it.detail.isEmpty()) "" else " <span class=t>${esc(it.detail)}</span>") + "</p>" } + "<ul>" +
                    d.edges.joinToString("") { "<li>${esc(by[it.from]?.label ?: "")} → ${esc(by[it.to]?.label ?: "")}" + (if (it.label.isEmpty()) "" else " <span class=t>${esc(it.label)}</span>") + "</li>" } + "</ul></div>" } ?: ""
            7 -> "<div class=e><p>" + b.text.split("**").mapIndexed { i, p -> if (i % 2 == 1) "<b style=\"color:${css(NoteMarkStyle.base(i / 2 % 8))};background:${css(NoteMarkStyle.fill(i / 2 % 8))}\">${esc(p)}</b>" else esc(p) }.joinToString("") + "</p>" + tr0 +
                (if (b.word.isEmpty()) "" else "<p class=t>" + esc(b.word) + "</p>") + "</div>"
            else -> lines() + tr0
        }
    }
    fun make(n: Note, marksOnly: Boolean, rd: Boolean): String {
        val tree = n.tree; val nums = noteNumbers(tree); val marks = n.placed("marks").associate { it.spot to it.mark.color }; val sb = StringBuilder()
        if (marksOnly) for (g in NoteMarkGroup.of(n)) {
            g.path.forEachIndexed { i, h -> val k = minOf(2 + i, 4); sb.append("<h$k>").append(h.number?.let { "<span style=\"color:${css(noteTint(it))}\">$it</span> " } ?: "").append(esc(h.title)).append("</h$k>") }
            for (it in g.items) sb.append(if (it.block.whole || it.block.kind == 3) block(it.block, null, false, marks, rd) else line(it.text, "note:" + it.block.id + "|" + it.line, it.color, rd))
        } else {
            if (tree.isNotEmpty()) { fun walk(ts: List<NoteTopic>) { sb.append("<ul style=\"list-style:none\">"); for (t in ts) { sb.append("<li><b style=\"color:${css(noteTint(nums[t.id] ?: "1"))}\">${nums[t.id]}</b> ${esc(t.title)}"); if (t.children.isNotEmpty()) walk(t.children); sb.append("</li>") }; sb.append("</ul>") }
                sb.append("<div class=w>"); walk(tree); sb.append("</div>") }
            for (b in n.blocks()) sb.append(block(b, nums[b.key].takeIf { b.kind == 1 }, tree.isNotEmpty(), marks, rd))
        }
        return page(n.title, listOf(if (marksOnly) tr("重點") else "", n.theme, noteDate(n.edited)).filter { it.isNotEmpty() }.joinToString("・"), sb.toString())
    }
}

/** 匯出: pick where it goes; a web page that prints (or saves as PDF) from the browser */
@Composable
fun HtmlExportButton(name: String, make: () -> String) {
    val ctx = LocalContext.current; val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/html")) { uri ->
        if (uri != null) { busy = true; scope.launch {
            val h = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { try { make() } catch (_: Exception) { "" } }
            if (h.isNotEmpty()) writeTo(ctx, uri, h)
            busy = false } }
    }
    SoftButton({ save.launch(name.replace(Regex("[\\\\/:*?\"<>|]"), "_") + ".html") }, enabled = !busy) { IconLabel(Icons.Rounded.IosShare, tr("匯出")) }
}
@Composable
fun NoteExportButton(n: Note, marksOnly: Boolean = false) = HtmlExportButton(n.title + if (marksOnly) "（" + tr("重點") + "）" else "") { NoteExport.make(n, marksOnly, Prefs.noteReadings.value) }
