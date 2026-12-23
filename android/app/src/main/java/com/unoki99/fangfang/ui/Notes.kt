package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

// 轉換 → 筆記: the iPhone app's notes on Android and Windows: notes with a title, gathered under themes; what's
// written in the language learnt in its tone colours (also while it's written), its words opening their entries (台語:
// a word's reading picked, kept for that place); 加意思 puts in a word's meaning and the dictionary's sentences. The
// same file shape as the iPhone's, synced with 備份與同步 (each note kept as its whole JSON).

private fun nowRef(): Double = System.currentTimeMillis() / 1000.0 - 978307200.0

/** kinds of block: 0 text, 1 heading, 2 meaning, 3 example, 4 key point (重點) */
class NoteBlock(val o: JSONObject) {
    val id: String get() = o.optString("id")
    val kind: Int get() = o.optInt("kind", 0)
    val text: String get() = o.optString("text")
    val trans: String get() = o.optString("trans")
    val key: String get() = o.optString("key")
    val word: String get() = o.optString("word")
    val sense: Int get() = o.optInt("sense", 0)
    val pos: String get() = o.optString("pos")
    val codes: String get() = o.optString("codes")
    val audio: String get() = o.optString("audio")
    val isWriting: Boolean get() = kind == 0 || kind == 1 || kind == 4
    fun examples(): List<JSONObject> = GrammarPoint.arr(o.optJSONArray("examples"))

    companion object {
        fun new(kind: Int, text: String = ""): NoteBlock =
            NoteBlock(JSONObject().put("id", UUID.randomUUID().toString().uppercase()).put("kind", kind).put("text", text))
    }
}

class Note(val o: JSONObject) {
    val id: String get() = o.optString("id")
    val lang: Int get() = o.optInt("lang", 0)
    val title: String get() = o.optString("title")
    val theme: String get() = o.optString("theme")
    val edited: Double get() = o.optDouble("edited", o.optDouble("made", 0.0))
    fun blocks(): List<NoteBlock> = GrammarPoint.arr(o.optJSONArray("blocks")).map { NoteBlock(it) }
    fun setBlocks(bs: List<NoteBlock>) { val a = JSONArray(); for (b in bs) a.put(b.o); o.put("blocks", a) }
    val snippet: String get() = blocks().firstOrNull { it.isWriting && it.text.isNotEmpty() }?.text?.replace("\n", " ") ?: ""
    val wordCount: Int get() = blocks().count { it.kind == 2 }
    fun matches(q: String): Boolean {
        if (q.isBlank()) return true
        if (title.contains(q, true) || theme.contains(q, true)) return true
        return blocks().any { b -> b.text.contains(q, true) || b.word.contains(q, true) || b.trans.contains(q, true) }
    }
    fun copy(): Note = Note(JSONObject(o.toString()))
}

object Notes {
    val all = mutableStateListOf<Note>()
    var version by mutableIntStateOf(0)
        private set
    private val deleted = HashMap<String, Double>()
    private var read = false
    private val file get() = File(Store.app.filesDir, "notes.json")
    private val deletedFile get() = File(Store.app.filesDir, "notesDeleted.json")

    fun load() {
        if (read) return
        read = true
        try { val a = JSONArray(file.readText()); for (i in 0 until a.length()) a.optJSONObject(i)?.let { all.add(Note(it)) } } catch (_: Exception) {}
        try { val o = JSONObject(deletedFile.readText()); for (k in o.keys()) deleted[k] = o.optDouble(k) } catch (_: Exception) {}
    }

    /** another user: theirs read when next needed */
    fun reload() { all.clear(); deleted.clear(); read = false; version++ }

    private fun save() {
        version++
        val a = JSONArray(); for (n in all) a.put(n.o)
        val d = JSONObject(); for ((k, v) in deleted) d.put(k, v)
        val s1 = a.toString(); val s2 = d.toString()
        Thread { try { file.writeText(s1); deletedFile.writeText(s2) } catch (_: Exception) {} }.start()
    }

    fun of(lang: Int): List<Note> { load(); return all.filter { it.lang == lang } }
    fun note(id: String): Note? { load(); return all.firstOrNull { it.id == id } }
    fun themes(lang: Int): List<String> = of(lang).map { it.theme }.filter { it.isNotEmpty() }.distinct().sorted()

    fun add(title: String, lang: Int, theme: String): Note {
        load()
        val t = nowRef()
        val n = Note(JSONObject().put("id", UUID.randomUUID().toString().uppercase()).put("lang", lang).put("title", title.trim())
            .put("theme", theme).put("blocks", JSONArray().put(NoteBlock.new(0).o)).put("made", t).put("edited", t))
        all.add(n); save()
        return n
    }

    fun update(n: Note) {
        val i = all.indexOfFirst { it.id == n.id }
        if (i < 0 || all[i].o.toString() == n.o.toString()) return
        n.o.put("edited", nowRef())
        all[i] = Note(n.o)
        save()
    }

    fun remove(id: String) { all.removeAll { it.id == id }; deleted[id] = nowRef(); save() }

    fun setTheme(id: String, theme: String) { note(id)?.copy()?.let { it.o.put("theme", theme); update(it) } }

    fun renameTheme(old: String, new: String, lang: Int) {
        for (i in all.indices) if (all[i].lang == lang && all[i].theme == old) {
            val c = all[i].copy(); c.o.put("theme", new.trim()); c.o.put("edited", nowRef()); all[i] = c
        }
        save()
    }

    fun syncObject(): Map<String, Any?> {
        load()
        return mapOf("notes" to all.map { kotlinOf(it.o) }, "deleted" to HashMap(deleted))
    }

    @Suppress("UNCHECKED_CAST")
    fun merge(any: Any?) {
        val o = any as? Map<String, Any?> ?: return
        load()
        var changed = false
        for ((k, t) in (o["deleted"] as? Map<String, Any?>).orEmpty()) {
            val d = (t as? Number)?.toDouble() ?: continue
            if ((deleted[k] ?: Double.NEGATIVE_INFINITY) < d) { deleted[k] = d; changed = true }
        }
        if (all.removeAll { n -> deleted[n.id]?.let { it >= n.edited } == true }) changed = true
        for (q0 in (o["notes"] as? List<Any?>).orEmpty()) {
            val m = q0 as? Map<String, Any?> ?: continue
            val q = Note(JSONObject(m))
            if (q.id.isEmpty()) continue
            val dd = deleted[q.id]
            if (dd != null && dd >= q.edited) continue
            val i = all.indexOfFirst { it.id == q.id }
            if (i < 0) { all.add(q); changed = true }
            else if (q.edited > all[i].edited) { all[i] = q; changed = true }
        }
        if (changed) save()
    }
}

/** a JSON object as Kotlin maps and lists (for the backup's writer) */
internal fun kotlinOf(v: Any?): Any? = when (v) {
    is JSONObject -> { val m = LinkedHashMap<String, Any?>(); for (k in v.keys()) m[k] = kotlinOf(v.opt(k)); m }
    is JSONArray -> (0 until v.length()).map { kotlinOf(v.opt(it)) }
    JSONObject.NULL -> null
    is Int, is Long -> v
    is Number -> v.toDouble()
    else -> v
}

// MARK: - the list

@Composable
fun NotesPane() {
    val nav = LocalNav.current
    val lang = Prefs.lang.value
    Notes.version
    var query by remember { mutableStateOf("") }
    var theme by remember { mutableStateOf<String?>(null) }
    var askNew by remember { mutableStateOf(false) }
    var newTitle by remember { mutableStateOf("") }
    var renaming by remember { mutableStateOf<String?>(null) }
    var renameText by remember { mutableStateOf("") }
    val themes = Notes.themes(lang)
    val shown = Notes.of(lang).filter { (theme == null || it.theme == theme) && it.matches(query.trim()) }.sortedByDescending { it.edited }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SoftButton({ newTitle = ""; askNew = true }) { Txt(tr("新筆記"), ff(FF.Body, FontWeight.SemiBold)) }
                OutlinedTextField(query, { query = it }, Modifier.weight(1f), singleLine = true, placeholder = { Txt(tr("找筆記"), ff(FF.Body), T.muted) })
            }
        }
        if (Notes.of(lang).isEmpty()) item {
            Txt(tr("寫下你學到的東西。用要學的語言寫的字會自動連到詞典：有聲調顏色，點一下就看詞典。選一個詞按「加意思」可以從詞典挑意思和例句。幾篇筆記可以放在同一個主題下。"), ff(FF.Footnote), T.muted)
        }
        if (themes.isNotEmpty()) item {
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                NoteChip(tr("全部"), theme == null) { theme = null }
                for (t in themes) NoteChip(t, theme == t) { theme = t }
            }
        }
        val groups: List<Pair<String?, List<Note>>> = if (theme != null) listOf(theme to shown)
            else themes.map { t -> t as String? to shown.filter { it.theme == t } } + listOf(null to shown.filter { it.theme.isEmpty() })
        for ((t, ns) in groups) {
            if (ns.isEmpty()) continue
            item(key = "h" + (t ?: "")) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(t ?: if (themes.isEmpty()) "" else tr("沒有主題"), ff(FF.Caption, FontWeight.Bold), T.muted, Modifier.weight(1f))
                    if (t != null) {
                        TextButton({ renameText = t; renaming = t }) { Txt(tr("改名"), ff(FF.Caption), T.muted) }
                        TextButton({ Notes.renameTheme(t, "", lang); if (theme == t) theme = null }) { Txt(tr("拆開主題（筆記留著）"), ff(FF.Caption), T.muted) }
                    }
                }
            }
            items(ns, key = { it.id }) { n ->
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f))
                    .clickable { nav.push(Route.NotePage(n.id)) }.padding(12.dp)) {
                    Txt(n.title, sz(18f, FontWeight.SemiBold), T.glyph, maxLines = 1)
                    if (n.snippet.isNotEmpty()) Txt(n.snippet, ff(FF.Footnote), T.muted, maxLines = 2)
                    if (n.wordCount > 0) Txt(tr("{0} 個詞", n.wordCount.toString()), ff(FF.Caption2), T.muted)
                }
            }
        }
    }
    if (askNew) AlertDialog(onDismissRequest = { askNew = false },
        title = { Txt(tr("新筆記"), ff(FF.Headline)) },
        text = {
            Column {
                Txt(tr("每篇筆記都要有標題。"), ff(FF.Footnote), T.muted)
                OutlinedTextField(newTitle, { newTitle = it }, singleLine = true, placeholder = { Txt(tr("標題"), ff(FF.Body), T.muted) })
            }
        },
        confirmButton = { TextButton({
            val t = newTitle.trim()
            if (t.isNotEmpty()) { askNew = false; val n = Notes.add(t, lang, theme ?: ""); nav.push(Route.NotePage(n.id)) }
        }) { Txt(tr("建立"), ff(FF.Body, FontWeight.SemiBold), T.btnInk) } },
        dismissButton = { TextButton({ askNew = false }) { Txt(tr("取消"), ff(FF.Body)) } })
    renaming?.let { old ->
        AlertDialog(onDismissRequest = { renaming = null },
            title = { Txt(tr("主題改名"), ff(FF.Headline)) },
            text = { OutlinedTextField(renameText, { renameText = it }, singleLine = true) },
            confirmButton = { TextButton({
                if (renameText.isNotBlank()) { Notes.renameTheme(old, renameText, lang); if (theme == old) theme = renameText.trim() }
                renaming = null
            }) { Txt(tr("好"), ff(FF.Body, FontWeight.SemiBold), T.btnInk) } },
            dismissButton = { TextButton({ renaming = null }) { Txt(tr("取消"), ff(FF.Body)) } })
    }
}

@Composable
private fun NoteChip(t: String, on: Boolean, onTap: () -> Unit) {
    Box(Modifier.clip(RoundedCornerShape(50)).background(if (on) T.btn.copy(alpha = 0.7f) else T.fn.copy(alpha = 0.6f))
        .border(1.dp, if (on) T.fnEdge else T.fn.copy(alpha = 0f), RoundedCornerShape(50)).clickable(onClick = onTap)
        .padding(horizontal = 12.dp, vertical = 6.dp)) {
        Txt(t, ff(FF.Subheadline, if (on) FontWeight.SemiBold else null), if (on) T.glyph else T.muted)
    }
}

// MARK: - one note

@Composable
fun NotePage(id: String, onBack: () -> Unit) {
    Notes.version
    val n = Notes.note(id)
    if (n == null) { Column { TopBar(tr("筆記"), onBack = onBack); Txt(tr("這篇筆記已經刪掉了。"), ff(FF.Body), T.muted, Modifier.padding(16.dp)) }; return }
    var editing by remember(id) { mutableStateOf(n.blocks().none { !(it.isWriting && it.text.isEmpty()) }) }
    val nav = LocalNav.current
    var askDelete by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        TopBar(if (editing) "" else n.title, onBack = onBack) {
            if (!editing) TextButton({ Prefs.noteReadings.value = !Prefs.noteReadings.value }) {
                Txt(if (Prefs.noteReadings.value) tr("藏讀音") else tr("讀音"), ff(FF.Footnote), T.btnInk)
            }
            TextButton({ editing = !editing }) { Txt(if (editing) tr("完成") else tr("編輯"), ff(FF.Body, FontWeight.SemiBold), T.btnInk) }
        }
        if (editing) NoteEditor(n) { askDelete = true } else NoteEntry(n)
    }
    if (askDelete) AlertDialog(onDismissRequest = { askDelete = false },
        title = { Txt(tr("刪掉「{0}」？", n.title), ff(FF.Headline)) },
        confirmButton = { TextButton({ askDelete = false; Notes.remove(n.id); nav.pop() }) { Txt(tr("刪掉"), ff(FF.Body), T.unknownInk) } },
        dismissButton = { TextButton({ askDelete = false }) { Txt(tr("取消"), ff(FF.Body)) } })
}

/** a note when it's done: like a dictionary entry */
@Composable
private fun NoteEntry(n: Note) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            LyricWords(n.title, 32f, T.glyph, weight = FontWeight.SemiBold, note = "note:t:" + n.id)
            if (Prefs.noteReadings.value) lyricReading(n.title, "note:t:" + n.id)?.let { Text(it, style = lat(16f), color = T.readingInk) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (n.theme.isNotEmpty()) Chip(n.theme)
            }
        }
        for (b in n.blocks()) NoteBlockView(b)
    }
}

/** what's written, a line at a time, each with how it's read under it */
@Composable
private fun NoteLines(b: NoteBlock, size: Float, weight: FontWeight? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        b.text.split("\n").forEachIndexed { li, s ->
            if (s.isBlank()) Spacer(Modifier.height((size * 0.5f).dp))
            else {
                val scope = "note:" + b.id + "|" + li
                LyricWords(s, size, T.glyph, weight = weight, note = scope)
                if (Prefs.noteReadings.value) lyricReading(s, scope)?.let { Text(it, style = lat(size * 0.72f), color = T.readingInk) }
            }
        }
        if (b.trans.isNotEmpty()) Txt(b.trans, ff(FF.Subheadline), T.muted)
    }
}

@Composable
private fun NoteBlockView(b: NoteBlock) {
    when (b.kind) {
        1 -> Column(Modifier.padding(top = 8.dp)) {
            NoteLines(b, 26f, FontWeight.SemiBold)
            Box(Modifier.fillMaxWidth().padding(top = 6.dp).height(1.dp).background(T.fnEdge))
        }
        4 -> Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.olive.copy(alpha = 0.35f))
            .border(1.dp, T.oliveEdge, RoundedCornerShape(12.dp)).padding(12.dp)) { NoteLines(b, 19f) }
        2 -> NoteMeaningView(b)
        3 -> Column {
            NoteExampleView(b.text, b.codes, b.trans, b.audio, b.key)
            if (b.word.isNotEmpty()) Txt(tr("例句，來自「{0}」", b.word), ff(FF.Caption), T.muted,
                Modifier.padding(start = 18.dp).clickable { openNoteWord(b.key) })
        }
        else -> NoteLines(b, 19f)
    }
}

private fun openNoteWord(k: String) {
    if (k.isEmpty()) return
    if (Store.isZh) UI.open(Sheet.ZhWord(k)) else UI.openWord(k)
}

@Composable
private fun NoteMeaningView(b: NoteBlock) {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.55f)).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            LyricWords(b.word.ifEmpty { Dict.hanOf(b.key) }, 26f, T.glyph, weight = FontWeight.SemiBold, note = "note:" + b.id)
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            if (b.sense > 0) Txt("${b.sense}.", ff(FF.Subheadline, FontWeight.Bold), T.muted)
            if (b.pos.isNotEmpty()) Chip(b.pos)
            Txt(b.text, ff(FF.Body), T.glyph, Modifier.weight(1f))
            TextButton({ openNoteWord(b.key) }) { Txt(tr("詞典"), ff(FF.Caption), T.btnInk) }
        }
        for (e in b.examples()) Box(Modifier.padding(start = 18.dp)) {
            NoteExampleView(e.optString("text"), e.optString("codes"), e.optString("trans"), e.optString("audio"), b.key)
        }
    }
}

/** a sentence as the dictionary shows it */
@Composable
private fun NoteExampleView(text: String, codes: String, trans: String, audio: String, key: String) {
    val z = Store.zh; val d = Store.dict
    if (Store.isZh && z != null) ZhExampleBlock(z, ZhEx(text, trans, codes))
    else if (d != null) ExampleBlock(d, listOf(text, codes, trans, audio), own = key.ifEmpty { null })
    else Txt(text, sz(18f), T.linkInk)
}

// MARK: - writing a note

/** what's written in the language learnt in its tone colours while it's written (lines read differently from what's
 *  typed are left as they are) */
private class NoteInkTransformation(val scope: String) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        val s = text.text
        val out = androidx.compose.ui.text.buildAnnotatedString {
            s.split("\n").forEachIndexed { li, line ->
                if (li > 0) append("\n")
                val ws = if (line.isBlank()) emptyList() else try { lyricWords(line, "note:$scope|$li") } catch (_: Exception) { emptyList() }
                val joined = ws.joinToString("") { it.text.text }
                if (ws.isNotEmpty() && joined == line) for (w in ws) append(w.text) else append(line)
            }
        }
        return TransformedText(if (out.text == s) out else text, OffsetMapping.Identity)
    }
}

@Composable
private fun NoteEditor(n0: Note, onDelete: () -> Unit) {
    val scope = rememberCoroutineScope()
    var tick by remember { mutableIntStateOf(0) }
    val n = remember(n0.id, tick) { Notes.note(n0.id)?.copy() ?: n0.copy() }
    var picking by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var themeOpen by remember { mutableStateOf(false) }
    var askTheme by remember { mutableStateOf(false) }
    var newTheme by remember { mutableStateOf("") }
    fun save(c: Note) { Notes.update(c); tick++ }
    fun change(f: (MutableList<NoteBlock>) -> Unit) { val c = n.copy(); val bs = c.blocks().toMutableList(); f(bs); c.setBlocks(bs); save(c) }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        var title by remember(n0.id) { mutableStateOf(n.title) }
        OutlinedTextField(title, { title = it; if (it.isNotBlank()) { val c = n.copy(); c.o.put("title", it); save(c) } }, Modifier.fillMaxWidth(),
            singleLine = true, label = { Txt(tr("標題（一定要有）"), ff(FF.Caption), T.muted) }, textStyle = sz(24f, FontWeight.SemiBold))
        Box {
            TextButton({ themeOpen = true }) { Txt(if (n.theme.isEmpty()) tr("主題：沒有") else tr("主題：") + n.theme, ff(FF.Subheadline), T.muted) }
            DropdownMenu(themeOpen, { themeOpen = false }) {
                DropdownMenuItem({ Txt(tr("沒有主題"), ff(FF.Body)) }, { themeOpen = false; val c = n.copy(); c.o.put("theme", ""); save(c) })
                for (t in Notes.themes(n.lang)) DropdownMenuItem({ Txt(t, ff(FF.Body)) }, { themeOpen = false; val c = n.copy(); c.o.put("theme", t); save(c) })
                DropdownMenuItem({ Txt(tr("新主題…"), ff(FF.Body)) }, { themeOpen = false; newTheme = ""; askTheme = true })
            }
        }
        val bs = n.blocks()
        bs.forEachIndexed { i, b -> key(b.id) {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                .background(if (b.kind == 4) T.olive.copy(alpha = 0.35f) else T.fn.copy(alpha = 0.45f)).padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)) {
                when (b.kind) {
                    0, 1, 4 -> {
                        if (b.kind != 0) Txt(if (b.kind == 1) tr("標題") else tr("重點"), ff(FF.Caption2, FontWeight.Bold), T.muted)
                        var t by remember(b.id) { mutableStateOf(b.text) }
                        val ink = remember(b.id) { NoteInkTransformation(b.id) }
                        OutlinedTextField(t, { v -> t = v; change { l -> l.indexOfFirst { it.id == b.id }.takeIf { it >= 0 }?.let { j -> l[j].o.put("text", v) } } },
                            Modifier.fillMaxWidth(), textStyle = sz(if (b.kind == 1) 22f else 18f, if (b.kind == 1) FontWeight.SemiBold else FontWeight.Normal).copy(color = T.glyph),
                            visualTransformation = ink,
                            placeholder = { Txt(if (b.kind == 1) tr("小標題") else tr("寫點什麼…"), ff(FF.Body), T.muted) })
                        if (b.trans.isNotEmpty()) Txt(b.trans, ff(FF.Subheadline), T.muted)
                    }
                    2 -> {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Txt(b.word, sz(20f, FontWeight.SemiBold), T.glyph)
                            Txt((if (b.sense > 0) "${b.sense}. " else "") + b.text, ff(FF.Subheadline), T.glyph, Modifier.weight(1f), maxLines = 2)
                        }
                        if (b.examples().isNotEmpty()) Txt(tr("例句 {0}", b.examples().size.toString()), ff(FF.Caption), T.muted)
                    }
                    else -> {
                        Txt(b.text, sz(17f), T.linkInk, maxLines = 2)
                        if (b.trans.isNotEmpty()) Txt(b.trans, ff(FF.Caption), T.muted, maxLines = 1)
                    }
                }
                // the block's tools
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    if (b.isWriting) {
                        TextButton({ picking = b.id }) { Txt(tr("加意思"), ff(FF.Footnote, FontWeight.SemiBold), T.btnInk) }
                        TextButton({ change { l -> l[i].o.put("kind", if (b.kind == 1) 0 else 1) } }) { Txt(tr("標題"), ff(FF.Footnote), if (b.kind == 1) T.btnInk else T.muted) }
                        TextButton({ change { l -> l[i].o.put("kind", if (b.kind == 4) 0 else 4) } }) { Txt(tr("重點"), ff(FF.Footnote), if (b.kind == 4) T.btnInk else T.muted) }
                        if (Gemini.on) TextButton({
                            busy = b.id; error = null
                            scope.launch {
                                try {
                                    val p = "Translate this note written by a learner of ${GrammarAI.langName(n.lang)} into ${GrammarAI.answerLang}. Parts already in that language stay as they are. Translate naturally and faithfully; keep line breaks. Answer JSON only: {\"text\":\"…\"}\nText: ${b.text}"
                                    val j = Gemini.ask(p, think = false)
                                    val tt = j.optString("text").trim()
                                    change { l -> l.firstOrNull { it.id == b.id }?.o?.put("trans", tt) }
                                } catch (e: Exception) { error = Gemini.message(e) }
                                busy = null
                            }
                        }, enabled = busy == null) { Txt(if (busy == b.id) tr("翻譯中…") else tr("翻譯"), ff(FF.Footnote), T.muted) }
                    }
                    if (i > 0) TextButton({ change { l -> val x = l.removeAt(i); l.add(i - 1, x) } }) { Txt("↑", ff(FF.Body), T.muted) }
                    if (i < bs.size - 1) TextButton({ change { l -> val x = l.removeAt(i); l.add(i + 1, x) } }) { Txt("↓", ff(FF.Body), T.muted) }
                    TextButton({ change { l -> l.removeAt(i) } }) { Txt(tr("刪掉"), ff(FF.Footnote), T.unknownInk) }
                }
            }
        } }
        error?.let { Txt(it, ff(FF.Footnote), T.unknownInk) }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SoftButton({ change { l -> l.add(NoteBlock.new(0)) } }) { Txt(tr("新的一段"), ff(FF.Body, FontWeight.SemiBold)) }
        }
        Txt(tr("在一段下面按「加意思」，從詞典挑一個意思和例句。"), ff(FF.Footnote), T.muted)
        TextButton(onDelete) { Txt(tr("刪掉這篇筆記"), ff(FF.Body), T.unknownInk) }
        Spacer(Modifier.height(24.dp))
    }
    picking?.let { bid ->
        val block = n.blocks().firstOrNull { it.id == bid }
        NoteMeaningPicker(block, { picking = null }) { add ->
            picking = null
            change { l ->
                val at = l.indexOfFirst { it.id == bid }.let { if (it < 0) l.size else it + 1 }
                l.addAll(at, add)
                if (at + add.size >= l.size) l.add(NoteBlock.new(0))
            }
        }
    }
    if (askTheme) AlertDialog(onDismissRequest = { askTheme = false },
        title = { Txt(tr("新主題"), ff(FF.Headline)) },
        text = { OutlinedTextField(newTheme, { newTheme = it }, singleLine = true) },
        confirmButton = { TextButton({ askTheme = false; if (newTheme.isNotBlank()) { val c = n.copy(); c.o.put("theme", newTheme.trim()); save(c) } }) { Txt(tr("好"), ff(FF.Body, FontWeight.SemiBold), T.btnInk) } },
        dismissButton = { TextButton({ askTheme = false }) { Txt(tr("取消"), ff(FF.Body)) } })
}

/** 加意思: a word's meanings in the dictionary (and their sentences) to pick */
@Composable
private fun NoteMeaningPicker(block: NoteBlock?, onClose: () -> Unit, onAdd: (List<NoteBlock>) -> Unit) {
    // the paragraph's words, to pick from
    val cands = remember(block?.id) {
        val out = LinkedHashMap<String, String>()
        block?.text?.split("\n")?.forEachIndexed { li, s ->
            if (s.isNotBlank()) for (w in lyricWords(s, "note:" + block.id + "|" + li)) {
                val k = w.key ?: continue
                val t = w.text.text.trim()
                if (t.isNotEmpty()) out.putIfAbsent(k, t)
            }
        }
        out
    }
    var query by remember { mutableStateOf(if (cands.size == 1) cands.values.first() else "") }
    val senses = remember { mutableStateMapOf<String, Boolean>() }
    val exs = remember { mutableStateMapOf<String, Boolean>() }
    class Sense(val n: Int, val pos: String, val text: String, val ex: List<List<String>>)
    class Hit(val key: String, val word: String, val senses: List<Sense>)
    val hits = remember(query) {
        val q = query.trim()
        val out = ArrayList<Hit>()
        if (q.isNotEmpty()) {
            val pinned = cands.entries.firstOrNull { it.value == q }?.key
            val z = Store.zh; val d = Store.dict
            if (Store.isZh && z != null) {
                val es = (z.byHan[q] ?: emptyList<Int>()).take(8).map { z.entries[it] }.toMutableList()
                if (pinned != null) z.entry(pinned)?.let { e -> es.removeAll { it.k == pinned }; es.add(0, e) }
                for (e in es) out.add(Hit(e.k, e.h, e.senses.map { s -> Sense(s.n, s.pos, s.text, s.ex.map { listOf(it.h, it.code, it.src, "") }) }))
            } else if (d != null) {
                val keys = (d.hanMap[q] ?: emptyList<String>()).map { q + "\t" + it }.filter { d.baseKeys.contains(it) || d.isUser(it) }.toMutableList()
                if (pinned != null) { keys.remove(pinned); keys.add(0, pinned) }
                for (k in keys) out.add(Hit(k, Dict.hanOf(k), d.senses(k).map { s -> Sense(s.n, s.pos, s.text, s.ex) }))
            }
        }
        out
    }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxWidth(0.94f).fillMaxHeight(0.9f).clip(RoundedCornerShape(18.dp)).background(T.bg).padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("加意思"), ff(FF.Headline), T.glyph, Modifier.weight(1f))
                TextButton(onClose) { Txt(tr("取消"), ff(FF.Body)) }
                TextButton({
                    val add = ArrayList<NoteBlock>()
                    for (h in hits) for (s in h.senses) {
                        val sk = h.key + "|" + s.n
                        val picked = s.ex.indices.filter { exs["$sk|$it"] == true }.map { s.ex[it] }
                        if (senses[sk] == true) {
                            val b = NoteBlock.new(2, s.text)
                            b.o.put("key", h.key).put("word", h.word).put("sense", s.n).put("pos", s.pos)
                            val a = JSONArray()
                            for (e in picked) a.put(JSONObject().put("id", UUID.randomUUID().toString().uppercase()).put("text", e.getOrElse(0) { "" })
                                .put("codes", e.getOrElse(1) { "" }).put("trans", e.getOrElse(2) { "" }).put("audio", e.getOrElse(3) { "" }))
                            b.o.put("examples", a)
                            add.add(b)
                        } else for (e in picked) {
                            val b = NoteBlock.new(3, e.getOrElse(0) { "" })
                            b.o.put("key", h.key).put("word", h.word).put("codes", e.getOrElse(1) { "" }).put("trans", e.getOrElse(2) { "" }).put("audio", e.getOrElse(3) { "" })
                            add.add(b)
                        }
                    }
                    onAdd(add)
                }, enabled = senses.values.any { it } || exs.values.any { it }) { Txt(tr("加入"), ff(FF.Body, FontWeight.SemiBold), T.btnInk) }
            }
            OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), singleLine = true, placeholder = { Txt(tr("詞"), ff(FF.Body), T.muted) })
            if (cands.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (t in cands.values.distinct()) NoteChip(t, query == t) { query = t }
            }
            Txt(tr("點一個意思選它；它下面的例句也可以選。也可以只選例句。"), ff(FF.Caption), T.muted)
            LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                if (hits.isEmpty() && query.isNotBlank()) item { Txt(tr("詞典裡沒有這個詞。"), ff(FF.Body), T.muted) }
                for (h in hits) {
                    item(key = "w" + h.key) { Txt(h.word, sz(22f, FontWeight.SemiBold), T.glyph, Modifier.padding(top = 8.dp)) }
                    items(h.senses, key = { h.key + "|" + it.n }) { s ->
                        val sk = h.key + "|" + s.n
                        Column {
                            Row(Modifier.fillMaxWidth().clickable { senses[sk] = senses[sk] != true }.padding(vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Txt(if (senses[sk] == true) "●" else "○", ff(FF.Body), if (senses[sk] == true) T.greenInk else T.muted)
                                Txt("${s.n}.", ff(FF.Subheadline, FontWeight.Bold), T.muted)
                                if (s.pos.isNotEmpty()) Chip(s.pos)
                                Txt(s.text, ff(FF.Body), T.glyph, Modifier.weight(1f))
                            }
                            s.ex.forEachIndexed { i, e ->
                                val ek = "$sk|$i"
                                Row(Modifier.fillMaxWidth().clickable { exs[ek] = exs[ek] != true }.padding(start = 26.dp, top = 2.dp, bottom = 2.dp),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Txt(if (exs[ek] == true) "■" else "□", ff(FF.Body), if (exs[ek] == true) T.greenInk else T.muted)
                                    Column(Modifier.weight(1f)) {
                                        Txt(e.getOrElse(0) { "" }, sz(17f), T.linkInk)
                                        val tr0 = e.getOrElse(2) { "" }
                                        if (tr0.isNotEmpty()) Txt(tr0, ff(FF.Caption), T.muted)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
