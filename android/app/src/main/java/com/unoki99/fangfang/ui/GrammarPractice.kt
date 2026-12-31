package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import com.unoki99.fangfang.tr
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

// 語法點's practice, the points easily mixed up, 匯出, and the mistakes kept from the checks (as GrammarPoints.swift,
// GrammarExport.swift and ZhGrammar.swift)

private fun refNow() = System.currentTimeMillis() / 1000.0 - 978307200.0
/** days to the next practice at each level */
private val STEPS = listOf(0.0, 1.0, 2.0, 4.0, 8.0, 16.0, 35.0, 80.0)
val GrammarPoint.due: Double get() = o.optDouble("due", 0.0).let { if (it.isNaN()) 0.0 else it }
val GrammarPoint.isDue: Boolean get() = due <= refNow()
val GrammarPoint.links: List<String> get() = arrOf(o.optJSONArray("links")).map { it.toString() }
fun GrammarPoint.compareWith(id: String): String = o.optJSONObject("compare")?.let { j -> j.keys().asSequence().firstOrNull { it.equals(id, true) }?.let { j.optString(it) } } ?: ""
private fun GrammarPoint.setCompare(id: String, t: String) { val j = o.optJSONObject("compare") ?: JSONObject().also { o.put("compare", it) }; j.put(id, t) }

/** practised: up the ladder when right (due later), down when wrong (due again soon) */
private fun practised(id: String, right: Boolean, kind: Int) {
    val p = GrammarPoints.point(id)?.copy() ?: return
    val a = arrOf(p.o.optJSONArray("attempts")) + JSONObject().put("date", refNow()).put("right", right).put("kind", kind)
    p.o.put("attempts", JSONArray().also { j -> a.takeLast(200).forEach { j.put(it) } })
    val l = (p.level + if (right) 1 else -1).coerceIn(0, STEPS.size - 1)
    p.o.put("level", l).put("due", refNow() + if (right) STEPS[l] * 86400 else 600.0)
    GrammarPoints.update(p)
}
/** two points linked (both ways), to be told apart */
private fun linkPoints(a: String, b: String, on: Boolean) {
    for ((x, y) in listOf(a to b, b to a)) GrammarPoints.point(x)?.copy()?.let { p ->
        val l = p.links.filter { !it.equals(y, true) } + if (on) listOf(y) else emptyList()
        p.o.put("links", JSONArray().also { j -> l.forEach { j.put(it) } }); GrammarPoints.update(p)
    }
}

/** the ladder: how well a point is known (0 to 7) */
@Composable
fun GrammarLevelBar(level: Int) = Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
    for (i in 0 until 7) Box(Modifier.size(9.dp, 5.dp).background(if (i < level) T.knownEdge else T.fnEdge.copy(alpha = 0.5f), RoundedCornerShape(1.5.dp)))
}

/** 易混淆: the points linked to this one, and what tells them apart */
@Composable
fun GrammarLinks(p: GrammarPoint) {
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf<String?>(null) }; var error by remember { mutableStateOf<String?>(null) }; var picking by remember { mutableStateOf(false) }
    Txt(tr("易混淆"), ff(FF.Caption, FontWeight.Bold), T.muted)
    for (id in p.links) GrammarPoints.point(id)?.let { q ->
        val t = p.compareWith(q.id)
        Column(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.45f), RoundedCornerShape(12.dp)).padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(q.title, sz(17f, FontWeight.SemiBold), T.glyph, Modifier.weight(1f))
                if (busy == q.id) CircularProgressIndicator(Modifier.padding(end = 8.dp).size(16.dp), strokeWidth = 2.dp, color = T.btnInk)
                SoftButton({
                    busy = q.id; error = null
                    scope.launch {
                        try {
                            val lang = GrammarAI.answerLang
                            val r = Gemini.ask("You are a linguist teaching ${GrammarAI.langName(p.lang)} grammar. The learner confuses 「${p.title}」 and 「${q.title}」. In $lang, explain precisely what tells them apart: form, meaning, the relation between the clauses, restrictions, register, and when one can't replace the other. Give 2 minimal-pair examples (same sentence with each, and why one is odd or different). ${GrammarAI.keepHan} Plain text, short sections, no markdown symbols. Answer JSON only: {\"text\":\"…\"}.", think = true).optString("text").trim()
                            if (r.isEmpty()) throw Gemini.Failure(0, "")
                            GrammarPoints.point(p.id)?.copy()?.let { it.setCompare(q.id, r); GrammarPoints.update(it) }
                            GrammarPoints.point(q.id)?.copy()?.let { it.setCompare(p.id, r); GrammarPoints.update(it) }
                        } catch (e: Throwable) { error = Gemini.message(e) }
                        busy = null
                    }
                }, enabled = busy == null && Gemini.on) { Text(if (t.isEmpty()) tr("AI 比較") else tr("重新比較")) }
                IconButton({ linkPoints(p.id, q.id, false) }) { Icon(Icons.Rounded.LinkOff, tr("取消連結"), tint = T.muted) }
            }
            if (t.isNotEmpty()) SelectionContainer { Txt(t, sz(15f), T.glyph) }
        }
    }
    error?.let { Txt(it, ff(FF.Footnote), T.rustInk) }
    SoftButton({ picking = true }) { IconLabel(Icons.Rounded.Link, tr("連結易混淆語法")) }
    if (picking) AlertDialog(onDismissRequest = { picking = false }, containerColor = T.bg, title = { Txt(tr("連結"), ff(FF.Headline)) },
        text = {
            Column(Modifier.dragScrollY(rememberScrollState())) {
                for (q in GrammarPoints.of(p.lang).filter { it.id != p.id }.sortedBy { it.title }) {
                    val on = p.links.any { it.equals(q.id, true) }
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { linkPoints(p.id, q.id, !on) }.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Txt(q.title, ff(FF.Body), T.glyph, Modifier.weight(1f)); if (on) Icon(Icons.Rounded.Check, null, tint = T.greenInk)
                    }
                }
            }
        }, confirmButton = { TextButton({ picking = false }) { Text(tr("完成"), color = T.btnInk) } })
}

/** one point after another: fill in the structure's parts in one of its sentences, or write a sentence of your own with
 *  it for the AI to correct. ↩ answers */
@Composable
fun GrammarPracticeSheet(points: List<GrammarPoint>, onClose: () -> Unit) {
    class Round(val p: GrammarPoint, val e: GrammarPoint.Example?, val answers: List<String>)
    class Check(val right: Boolean, val corrected: String, val explain: String)
    val rounds = remember {
        points.flatMap { p ->
            val e = p.good.filter { p.pattern.match(it.text) != null }.randomOrNull()
            listOfNotNull(e?.let { Round(p, it, p.pattern.match(it.text)!!.map { r -> it.text.substring(r.first, r.last + 1) }) }, if (Gemini.on) Round(p, null, emptyList()) else null)
        }.shuffled()
    }
    var at by remember { mutableIntStateOf(0) }; var right by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    NoteSheet(tr("語法練習"), onClose, actions = { if (at < rounds.size) Txt("${at + 1}／${rounds.size}", ff(FF.Caption), T.muted) }) {
        Column(Modifier.weight(1f).align(Alignment.CenterHorizontally).widthIn(max = 720.dp).dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            val r = rounds.getOrNull(at)
            if (rounds.isEmpty()) Txt(tr("尚無練習，請先加入例句"), ff(FF.Body), T.muted)
            else if (r == null) Column(Modifier.fillMaxWidth().padding(top = 40.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Txt(tr("練習完成"), sz(24f, FontWeight.Bold), T.glyph); Txt(tr("答對 {0}／{1}", right, rounds.size), ff(FF.Title3), T.muted)
                ProminentButton(onClose) { Text(tr("完成")) }
            } else key(at) {
                Txt(r.p.title, sz(17f, FontWeight.SemiBold), T.muted)
                if (r.e != null) {
                    val inputs = remember { mutableStateListOf<String>().apply { addAll(r.answers.map { "" }) } }
                    var done by remember { mutableStateOf<Boolean?>(null) }
                    fun answer() { if (done != null) return; val ok = r.answers.indices.all { inputs[it].trim() == r.answers[it].trim() }; done = ok; if (ok) right++; practised(r.p.id, ok, 0) }
                    val shown = remember { buildAnnotatedString {
                        var i = 0; r.p.pattern.match(r.e.text)?.forEachIndexed { n, m -> append(r.e.text.substring(i, m.first)); withStyle(SpanStyle(color = T.unknownInk)) { append(" ${n + 1}" + "＿".repeat(maxOf(1, m.last + 1 - m.first)) + " ") }; i = m.last + 1 }
                        append(r.e.text.substring(i)) } }
                    Txt(if (done == null) shown else grammarMarked(r.e.text, r.p.pattern, T.glyph), sz(24f), T.glyph)
                    if (r.e.trans.isNotEmpty()) Txt(r.e.trans, ff(FF.Footnote), T.muted)
                    for (i in r.answers.indices) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Txt("${i + 1}", ff(FF.Caption, FontWeight.Bold), T.muted)
                        GameField(inputs[i], { inputs[i] = it }, tr("第 {0} 個部分", i + 1), Modifier.weight(1f), enabled = done == null) { answer() }
                        if (done != null) { val ok = inputs[i].trim() == r.answers[i].trim(); Icon(if (ok) Icons.Rounded.Check else Icons.Rounded.Close, null, tint = AnswerShine.colour(ok)) }
                    }
                    if (done == null) ProminentButton({ answer() }, Modifier.fillMaxWidth()) { Text(tr("對答案")) } else ProminentButton({ at++ }, Modifier.fillMaxWidth()) { Text(tr("下一題")) }
                } else {
                    var written by remember { mutableStateOf("") }; var check by remember { mutableStateOf<Check?>(null) }; var busy by remember { mutableStateOf(false) }; var error by remember { mutableStateOf<String?>(null) }
                    Txt(tr("用「{0}」造一個句子", r.p.title), ff(FF.Subheadline), T.muted)
                    GameField(written, { written = it }, tr("你的句子"), enabled = check == null && !busy)
                    error?.let { Txt(it, ff(FF.Footnote), T.rustInk) }
                    val c = check
                    if (c != null) {
                        val ink = AnswerShine.colour(c.right)
                        ShineBox(ink) {
                            Txt(if (c.right) tr("用得對") else tr("還要改"), ff(FF.Headline), ink)
                            if (c.corrected != written.trim()) SelectionContainer { Txt(grammarMarked(c.corrected, r.p.pattern, T.glyph), sz(20f), T.glyph) }
                            Txt(c.explain, sz(15f), T.glyph)
                        }
                        ProminentButton({ at++ }, Modifier.fillMaxWidth()) { Text(tr("下一題")) }
                    } else ProminentButton({
                        busy = true; error = null
                        scope.launch {
                            try {
                                val j = Gemini.ask("""You are a strict but kind ${GrammarAI.langName(r.p.lang)} teacher. The learner wrote a sentence to practise the grammar point 「${r.p.title}」.
Sentence: ${written.trim()}
${GrammarAI.keepHan}
Judge: does it use this grammar point (all its parts, working together as the structure), correctly and naturally? Also note other grammar mistakes.
Answer JSON only: {"uses":true,"right":true,"corrected":"the sentence corrected (same as given if nothing to change)","explain":"in ${GrammarAI.answerLang}, short: what's right or wrong about the use of the grammar point, and any other mistake"}""", hurry = true)
                                val ok = j.optBoolean("uses") && j.optBoolean("right")
                                check = Check(ok, j.optString("corrected").ifEmpty { written.trim() }, j.optString("explain"))
                                if (ok) right++
                                practised(r.p.id, ok, 1)
                            } catch (e: Throwable) { error = Gemini.message(e) }
                            busy = false
                        }
                    }, Modifier.fillMaxWidth(), enabled = !busy && written.isNotBlank()) { Text(if (busy) tr("AI 檢查中…") else tr("檢查")) }
                }
            }
        }
    }
}

/** 匯出: every point with its explanation and sentences, as a web page */
object GrammarExport {
    private fun esc(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    fun make(points: List<GrammarPoint>, rd: Boolean): String = NoteExport.page(tr("語法點"), noteDate(refNow()), points.joinToString("") { p ->
        val ai = p.aiSections()
        "<h2>" + NoteExport.line(p.title, "note:x", null, rd) + "</h2>" + GrammarRubric.all.joinToString("") { r ->
            val t = listOf(p.own(r.id), ai[r.id] ?: "").filter { it.isNotEmpty() }
            if (t.isEmpty()) "" else "<div class=w><b>" + esc(GrammarRubric.title(r.id)) + "</b>" + t.joinToString("") { x -> x.split("\n").joinToString("") { "<p>" + esc(it) + "</p>" } } + "</div>"
        } + p.good.joinToString("") { e -> "<div class=e>" + NoteExport.line(e.text, "note:x", null, rd) + (if (e.trans.isEmpty()) "" else "<p class=t>" + esc(e.trans) + "</p>") + "</div>" }
    })
}

// MARK: - 錯誤紀錄: the mistakes the checks found, grammar and word choice on two pages, newest first

object GrammarHistory {
    private var list: ArrayList<JSONObject>? = null
    var version by mutableIntStateOf(0); private set
    fun items(): ArrayList<JSONObject> = list ?: ArrayList(try { objs(JSONArray(Prefs.grammarHistory.value.ifEmpty { "[]" })) } catch (_: Exception) { emptyList() }).also { list = it }
    private fun save() { version++; Prefs.grammarHistory.value = JSONArray().also { a -> items().forEach { a.put(it) } }.toString() }
    /** (the same one in the same text again: kept once) */
    fun add(text: String, wrong: String, right: String, whyWrong: String, whyRight: String, word: Boolean) {
        val l = items()
        if (l.any { it.optString("text") == text && it.optString("wrong") == wrong && it.optString("right") == right }) return
        l.add(0, JSONObject().put("date", refNow()).put("text", text).put("wrong", wrong).put("right", right).put("whyWrong", whyWrong).put("whyRight", whyRight).put("word", word))
        while (l.size > 1000) l.removeAt(l.size - 1)
        save()
    }
    fun remove(o: JSONObject) { items().remove(o); save() }
    fun clear(word: Boolean) { items().removeAll { it.optBoolean("word") == word }; save() }
}

@Composable
fun GrammarHistorySheet(onClose: () -> Unit) {
    GrammarHistory.version
    var word by remember { mutableStateOf(false) }; var ask by remember { mutableStateOf(false) }
    val all = GrammarHistory.items(); val list = all.filter { it.optBoolean("word") == word }
    NoteSheet(tr("錯誤紀錄"), onClose, actions = { if (list.isNotEmpty()) SoftButton({ if (ask) { GrammarHistory.clear(word); ask = false } else ask = true }) { Text(if (ask) tr("確定清除") else tr("清除")) } }) {
        Segmented(listOf(false to tr("語法（{0}）", all.count { !it.optBoolean("word") }), true to tr("用詞（{0}）", all.count { it.optBoolean("word") })), word, { word = it; ask = false })
        Column(Modifier.weight(1f).dragScrollY(rememberScrollState()).padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (list.isEmpty()) Txt(if (word) tr("沒有用詞錯誤") else tr("沒有語法錯誤"), ff(FF.Subheadline), T.muted)
            for (o in list) Column(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.5f), RoundedCornerShape(14.dp)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(noteDate(o.optDouble("date")) + "・" + o.optString("text"), ff(FF.Caption), T.muted, Modifier.weight(1f), maxLines = 2)
                    IconButton({ GrammarHistory.remove(o) }, Modifier.size(28.dp)) { Icon(Icons.Rounded.Close, tr("刪掉"), tint = T.muted) }
                }
                Txt(o.optString("wrong").ifEmpty { "—" } + "  →  " + o.optString("right").ifEmpty { "—" }, sz(19f, FontWeight.SemiBold), if (word) T.linkInk else T.greenInk)
                if (o.optString("whyWrong").isNotEmpty()) Txt(o.optString("whyWrong"), ff(FF.Footnote), T.glyph)
                if (o.optString("whyRight").isNotEmpty()) Txt(o.optString("whyRight"), ff(FF.Footnote), T.muted)
            }
        }
    }
}
