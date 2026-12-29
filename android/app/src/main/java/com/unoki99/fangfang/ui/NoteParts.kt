package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.engine.Simp
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

// What a note has besides its writing, as on the iPhone / iPad (Notes.swift, NoteBlocks.swift, NoteMarks.swift, the same
// file shape): the 內容圖 of a note made from files (its parts as a tree, and how they link up), lines marked with the
// 螢光筆 and saved to 重點, tables, 圖解, highlighted example sentences, and 考考你's scores.

internal fun arrOf(a: JSONArray?): List<Any?> = if (a == null) emptyList() else (0 until a.length()).map { a.opt(it) }
internal fun objs(a: JSONArray?): List<JSONObject> = arrOf(a).filterIsInstance<JSONObject>()
internal fun newId(): String = UUID.randomUUID().toString().uppercase()

/** a part of the 內容圖: its title, the parts under it (a heading of the note is the part's: its key = the part's id,
 *  its sense = how deep) */
class NoteTopic(val id: String, val title: String, val children: List<NoteTopic>) {
    val all: List<NoteTopic> get() = listOf(this) + children.flatMap { it.all }
    fun json(): JSONObject = JSONObject().put("id", id).put("title", title).put("children", JSONArray().also { a -> children.forEach { a.put(it.json()) } })
    companion object { fun of(o: JSONObject): NoteTopic = NoteTopic(o.optString("id"), o.optString("title"), objs(o.optJSONArray("children")).map { of(it) }) }
}
class NoteLink(val from: String, val to: String, val label: String) {
    fun json(): JSONObject = JSONObject().put("from", from).put("to", to).put("label", label)
}
/** a line marked: the block it's in, which line of it, its words (so it's found again when lines before it change);
 *  color: the highlighter's (0 yellow) */
data class NoteMark(val block: String, val line: Int, val text: String, val color: Int = 0) {
    fun json(): JSONObject = JSONObject().put("block", block).put("line", line).put("text", text).also { if (color != 0) it.put("color", color) }
    companion object { fun of(o: JSONObject) = NoteMark(o.optString("block"), o.optInt("line"), o.optString("text"), o.optInt("color", 0)) }
}
class PlacedMark(val mark: NoteMark, val block: Int, val line: Int) { val spot get() = mark.block + "|" + line }

/** a 圖解: boxes and arrows between them */
class NoteDiagram(val nodes: List<Node>, val edges: List<NoteLink>) {
    class Node(val id: String, val label: String, val detail: String)
    /** what it says, in words: each box, then each arrow */
    val plain: String get() {
        val by = nodes.associate { it.id to it.label }
        return (nodes.map { it.label + if (it.detail.isEmpty()) "" else "（${it.detail}）" } +
            edges.mapNotNull { e -> val a = by[e.from]; val b = by[e.to]; if (a == null || b == null) null else "$a → $b" + if (e.label.isEmpty()) "" else "（${e.label}）" }).joinToString("\n")
    }
    /** the boxes in rows: each as low as the longest way to it from a box nothing points to (arrows going back up, in a
     *  cycle, left out of it) */
    val layers: List<List<Node>> get() {
        val ids = nodes.map { it.id }.toSet()
        val into = HashMap<String, ArrayList<String>>()
        for (e in edges) if (e.from != e.to && e.from in ids && e.to in ids) into.getOrPut(e.to) { ArrayList() }.add(e.from)
        val depth = HashMap<String, Int>(); val visiting = HashSet<String>()
        fun d(id: String): Int {
            depth[id]?.let { return it }
            if (!visiting.add(id)) return 0
            val x = (into[id] ?: emptyList()).maxOfOrNull { d(it) + 1 } ?: 0
            visiting.remove(id); depth[id] = x
            return x
        }
        return nodes.groupBy { d(it.id) }.toSortedMap().values.toList()
    }
    fun json(): JSONObject = JSONObject().put("nodes", JSONArray().also { a -> nodes.forEach { a.put(JSONObject().put("id", it.id).put("label", it.label).put("detail", it.detail)) } })
        .put("edges", JSONArray().also { a -> edges.forEach { a.put(it.json()) } })
    companion object {
        /** (null: not two boxes in it) */
        fun of(o: JSONObject?): NoteDiagram? {
            if (o == null) return null
            val seen = HashSet<String>()
            val ns = objs(o.optJSONArray("nodes")).mapNotNull { n ->
                val id = n.opt("id")?.toString() ?: ""; val l = n.optString("label").trim()
                if (id.isEmpty() || l.isEmpty() || !seen.add(id)) null else Node(id, l, n.optString("detail").trim())
            }
            val es = objs(o.optJSONArray("edges")).mapNotNull { e ->
                val f = e.opt("from")?.toString() ?: ""; val t = e.opt("to")?.toString() ?: ""
                if (f !in seen || t !in seen || f == t) null else NoteLink(f, t, e.optString("label").trim())
            }
            return if (ns.size >= 2) NoteDiagram(ns, es) else null
        }
    }
}

// MARK: a block

/** (5 table, 6 圖解, 7 an example sentence with what it shows highlighted, **…** in its text) */
val NoteBlock.rows: List<List<String>> get() = arrOf(o.optJSONArray("rows")).map { r -> arrOf(r as? JSONArray).map { it?.toString() ?: "" } }
fun NoteBlock.setRows(rs: List<List<String>>) { o.put("rows", JSONArray().also { a -> rs.forEach { r -> a.put(JSONArray().also { x -> r.forEach { c -> x.put(c) } }) } }) }
val NoteBlock.diagram: NoteDiagram? get() = NoteDiagram.of(o.optJSONObject("diagram"))
/** what it says, as plain text (考考你, search) */
val NoteBlock.plain: String get() = when (kind) {
    5 -> rows.joinToString("\n") { it.joinToString(" | ") }
    6 -> diagram?.plain ?: ""
    7 -> text.replace("**", "") + if (word.isEmpty()) "" else "\n" + word
    else -> text
}
val NoteBlock.whole: Boolean get() = kind in 5..7
/** what a mark on it keeps as its words */
val NoteBlock.markText: String get() = if (kind == 7) text else plain

object NoteTable {
    /** the AI's rows made even (every row as long as the longest; empty cells "") */
    fun of(any: Any?): List<List<String>> {
        val a = (any as? JSONObject)?.optJSONArray("rows") ?: any as? JSONArray ?: return emptyList()
        val rows = arrOf(a).filterIsInstance<JSONArray>().map { r -> arrOf(r).map { (it?.toString() ?: "").trim() } }.filter { it.isNotEmpty() }
        val w = rows.maxOfOrNull { it.size } ?: 0
        return if (rows.size < 2) emptyList() else rows.map { it + List(w - it.size) { "" } }
    }
}

// MARK: a note

val Note.tree: List<NoteTopic> get() = objs(o.optJSONArray("tree")).map { NoteTopic.of(it) }
fun Note.setTree(t: List<NoteTopic>) { if (t.isEmpty()) o.remove("tree") else o.put("tree", JSONArray().also { a -> t.forEach { a.put(it.json()) } }) }
val Note.links: List<NoteLink> get() = objs(o.optJSONArray("links")).map { NoteLink(it.optString("from"), it.optString("to"), it.optString("label")) }
fun Note.setLinks(l: List<NoteLink>) { if (l.isEmpty()) o.remove("links") else o.put("links", JSONArray().also { a -> l.forEach { a.put(it.json()) } }) }
val Note.scores: Map<String, Double> get() = o.optJSONObject("scores")?.let { j -> j.keys().asSequence().associateWith { j.optDouble(it) } } ?: emptyMap()
/** when 考考你 was last done (0: never) */
val Note.tested: Double get() = o.optDouble("tested", 0.0).let { if (it.isNaN()) 0.0 else it }

fun Note.markList(name: String): List<NoteMark> {
    // (a note from before 重點 and the 螢光筆 were apart: what was marked was saved too)
    if (name == "saves" && !o.has("saves")) return markList("marks").map { it.copy(color = 0) }
    return objs(o.optJSONArray(name)).map { NoteMark.of(it) }
}
fun Note.setMarkList(name: String, l: List<NoteMark>) { if (l.isEmpty() && name != "saves") o.remove(name) else o.put(name, JSONArray().also { a -> l.forEach { a.put(it.json()) } }) }
fun noteLines(b: NoteBlock): List<String> = b.text.split("\n")

/** the marks of a list that are still there, where each is now, in the note's order */
fun Note.placed(name: String): List<PlacedMark> {
    val bs = blocks(); val at = HashMap<String, Int>(); bs.forEachIndexed { i, b -> at.putIfAbsent(b.id.uppercase(), i) }
    return markList(name).mapNotNull { m ->
        val bi = at[m.block.uppercase()] ?: return@mapNotNull null
        val ls = noteLines(bs[bi])
        val mm = m.copy(block = bs[bi].id)
        if (ls.getOrNull(m.line) == m.text) PlacedMark(mm, bi, m.line)
        else if (bs[bi].plain == m.text) PlacedMark(mm, bi, 0)
        else ls.indexOf(m.text).takeIf { it >= 0 }?.let { PlacedMark(mm, bi, it) }
    }.sortedWith(compareBy({ it.block }, { it.line }))
}

private fun Note.take(name: String, off: String, m: PlacedMark) {
    val l = markList(name); val same = l.firstOrNull { it.block.equals(m.mark.block, true) && it.text == m.mark.text && it.color == m.mark.color } ?: return
    setMarkList(name, l - same)
    setMarkList(off, (markList(off) + same).distinct())
}
private fun Note.put(name: String, off: String, m: NoteMark) { setMarkList(name, markList(name) + m); setMarkList(off, markList(off) - m) }

/** the 螢光筆: a line coloured and saved to 重點 (again with the same colour: both taken off; another colour: coloured
 *  anew, still saved) */
fun Note.pen(block: String, line: Int, text: String, color: Int) {
    val mark = placed("marks").firstOrNull { it.mark.block == block && it.line == line }
    val save = placed("saves").firstOrNull { it.mark.block == block && it.line == line }
    if (!o.has("saves")) setMarkList("saves", markList("saves"))
    if (mark != null && mark.mark.color == color && save != null) { take("marks", "unmarked", mark); take("saves", "unsaved", save) }
    else {
        if (mark?.mark?.color != color) { if (mark != null) take("marks", "unmarked", mark); put("marks", "unmarked", NoteMark(block, line, text, color)) }
        if (save == null) put("saves", "unsaved", NoteMark(block, line, text))
    }
}
/** a line saved to 重點, or not any more */
fun Note.toggleSave(block: String, line: Int, text: String) {
    if (!o.has("saves")) setMarkList("saves", markList("saves"))
    val save = placed("saves").firstOrNull { it.mark.block == block && it.line == line }
    if (save != null) take("saves", "unsaved", save) else put("saves", "unsaved", NoteMark(block, line, text))
}

/** another device's older copy: marks only it has, on lines still there, stay too; and its 內容圖 when this one lost it */
fun Note.keepFrom(old: Note) {
    val ids = blocks().map { it.id.uppercase() }.toSet()
    for ((name, off) in listOf("marks" to "unmarked", "saves" to "unsaved")) {
        val have = markList(name); val gone = (markList(off) + old.markList(off)).toSet()
        setMarkList(name, have + old.markList(name).filter { it !in have && it !in gone && it.block.uppercase() in ids })
        setMarkList(off, gone.filter { it !in markList(name) })
    }
    if (tree.isEmpty() && old.tree.isNotEmpty()) { setTree(old.tree); setLinks(old.links) }
    if (scores.isEmpty() && old.scores.isNotEmpty()) { o.put("scores", old.o.optJSONObject("scores")); o.put("tested", old.o.opt("tested")) }
}

/** the headings a block is under, outermost first (a 內容圖 part's number with it) */
class NotePathPart(val title: String, val number: String?, val level: Int)
fun Note.path(before: Int): List<NotePathPart> {
    val t = tree; val nums = noteNumbers(t)
    val out = ArrayList<NotePathPart>()
    for (b in blocks().take(before)) if (b.kind == 1) {
        val level = if (t.isEmpty()) 0 else b.sense.coerceIn(0, 2) + if (b.key.isEmpty()) 1 else 0
        out.removeAll { it.level >= level }
        out.add(NotePathPart(b.text, if (b.key.isEmpty()) null else nums[b.key], level))
    }
    return out
}

/** the 內容圖 made again from the headings that are its parts (written in, renamed, moved, a level changed); its links
 *  between parts that are gone, let go */
fun Note.rebuildTree() {
    val bs = blocks(); val seen = HashSet<String>()
    // (two headings with the same key, one copied from the other: the second gets its own)
    for (b in bs) if (b.kind == 1 && b.key.isNotEmpty() && !seen.add(b.key)) { b.o.put("key", newPartKey()); seen.add(b.key) }
    setBlocks(bs)
    class It(val id: String, val title: String, val level: Int)
    val items = bs.filter { it.kind == 1 && it.key.isNotEmpty() }.map { It(it.key, noteLines(it).firstOrNull { l -> l.isNotBlank() }?.trim() ?: "", it.sense.coerceIn(0, 2)) }
    var i = 0
    fun build(level: Int): List<NoteTopic> {
        val out = ArrayList<NoteTopic>()
        // (a part deeper than the one before it can be, with nothing above it: taken as this level)
        while (i < items.size && items[i].level >= level && (items[i].level == level || out.isEmpty())) {
            val x = items[i++]
            out.add(NoteTopic(x.id, x.title, if (level < 2) build(level + 1) else emptyList()))
        }
        return out
    }
    val t = ArrayList<NoteTopic>()
    while (i < items.size) t += build(0)
    setTree(t)
    val ids = t.flatMap { it.all }.map { it.id }.toSet()
    setLinks(links.filter { it.from in ids && it.to in ids })
}
fun newPartKey(): String = "p" + UUID.randomUUID().toString().take(8)

/** each part's number by where it is ("1", "1.2", "1.2.3") */
fun noteNumbers(tree: List<NoteTopic>): Map<String, String> {
    val out = HashMap<String, String>()
    fun walk(ts: List<NoteTopic>, p: String) { ts.forEachIndexed { i, t -> val n = if (p.isEmpty()) "${i + 1}" else "$p.${i + 1}"; out[t.id] = n; walk(t.children, n) } }
    walk(tree, "")
    return out
}

// MARK: 字形: a note's characters shown in 繁體 or 簡體 (what's kept stays as written)

object NoteScript {
    val names = listOf("照寫的", "繁體", "簡體")
    fun show(s: String): String = when (Prefs.noteScript.value) { 1 -> trad(s); 2 -> Simp.convert(trad(s)); else -> s }
    private fun trad(s: String): String { val sb = StringBuilder(); s.codePoints().forEach { sb.appendCodePoint(Simp.reverse(it) ?: it) }; return sb.toString() }
}

// MARK: 排順序: everything picked after 1 is moved right under 1, in that order

/** a line of a paragraph, or a whole block (line -1) */
class NoteOrderPiece(val id: String, val block: Int, val line: Int, val text: String)
object NoteOrder {
    fun pieces(n: Note): List<NoteOrderPiece> = n.blocks().flatMapIndexed { bi, b ->
        if ((b.kind == 0 || b.kind == 4) && b.text.contains("\n")) noteLines(b).mapIndexed { li, s -> NoteOrderPiece(b.id + "|" + li, bi, li, s) }
        else listOf(NoteOrderPiece(b.id + "|-1", bi, -1, if (b.kind == 2) b.word + "：" + b.text else b.plain))
    }
    /** the pieces picked moved under the first one; paragraphs whose lines end up side by side put together again. The
     *  螢光筆's marks go with their lines */
    fun apply(n: Note, order: List<String>) {
        if (order.size < 2) return
        val ps = pieces(n); val by = ps.associateBy { it.id }; val old = n.blocks()
        val anchor = by[order[0]] ?: return
        val moving = order.drop(1).mapNotNull { by[it] }; val ids = moving.map { it.id }.toSet()
        val seq = ArrayList<Pair<NoteOrderPiece, Int>>()
        for (p in ps) if (p.id !in ids) {
            seq.add(p to p.block)
            if (p.id == anchor.id) for (m in moving) seq.add(m to if (anchor.line >= 0 && m.line >= 0 && old[m.block].kind == old[anchor.block].kind) anchor.block else m.block)
        }
        val marks = n.placed("marks"); val saves = n.placed("saves")
        val out = ArrayList<NoteBlock>(); val used = HashSet<Int>()
        /** where each piece went: its old place → (the block's id, its line) */
        val went = HashMap<Pair<Int, Int>, Pair<String, Int>>()
        var i = 0
        while (i < seq.size) {
            val (p, g) = seq[i]
            var j = i + 1
            if (p.line >= 0) while (j < seq.size && seq[j].first.line >= 0 && seq[j].second == g) j++
            val b = NoteBlock(JSONObject(old[g].o.toString()))
            if (p.line >= 0) b.o.put("text", seq.subList(i, j).joinToString("\n") { it.first.text })
            // (the first time a block is made: its own id, so what points to it stays; again: one of its own)
            if (!used.add(g)) { b.o.put("id", newId()); if (p.line >= 0) b.o.put("trans", "") }
            if (p.line >= 0) for (k in i until j) went[seq[k].first.block to seq[k].first.line] = b.id to (k - i)
            else for (l in noteLines(old[p.block]).indices) went[p.block to l] = b.id to l
            out.add(b)
            i = j
        }
        n.setBlocks(out)
        n.setMarkList("marks", marks.mapNotNull { m -> went[m.block to m.line]?.let { m.mark.copy(block = it.first, line = it.second) } })
        n.setMarkList("saves", saves.mapNotNull { m -> went[m.block to m.line]?.let { m.mark.copy(block = it.first, line = it.second) } })
        if (n.tree.isNotEmpty()) n.rebuildTree()
    }
}

fun noteKindName(k: Int): String = when (k) { 1 -> tr("標題"); 4 -> tr("重點框"); 2 -> tr("意思"); 3, 7 -> tr("例句"); 5 -> tr("表格"); 6 -> tr("圖解"); else -> "" }
