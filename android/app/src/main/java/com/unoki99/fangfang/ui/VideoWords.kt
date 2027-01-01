package com.unoki99.fangfang.ui

import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.Icons
import com.unoki99.fangfang.tr
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.BrowserImport
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

// 我的進度 → a video → its words: the words of a video's subtitles you didn't know when you watched it (不熟, or never
// marked), as the add-on sends them with 傳到 App, each with the line it was in. Kept in a file of their own
// (videoWords.json): not in your progress, not in 備份與同步, read only when they're looked at. 清掉 empties the lists
// only: what's 認識 and 不熟 stays as it is. The same as the iPhone app's.

object VideoWords {
    /** video id → its words, [key, the subtitle line] */
    val lists = mutableStateMapOf<String, List<List<String>>>()
    private var read = false
    private val file get() = File(Store.app.filesDir, "videoWords.json")

    fun load() {
        if (read) return
        read = true
        try {
            val o = JSONObject(file.readText())
            for (id in o.keys()) {
                val a = o.optJSONArray(id) ?: continue
                lists[id] = (0 until a.length()).mapNotNull { i -> a.optJSONArray(i)?.let { w -> listOf(w.optString(0), w.optString(1)) } }
            }
        } catch (_: Exception) {}
    }

    /** another user: theirs read when next needed */
    fun reload() { lists.clear(); read = false }

    private fun save() {
        val o = JSONObject()
        for ((id, ws) in lists) { val a = JSONArray(); for (w in ws) a.put(JSONArray(w)); o.put(id, a) }
        val s = o.toString()
        Thread { try { file.writeText(s) } catch (_: Exception) {} }.start()
    }

    /** a video's words: the ones sent, then the ones you picked from it (影片詞組) that aren't among them */
    fun words(id: String): List<List<String>> {
        load()
        val sent = lists[id] ?: emptyList(); val have = sent.map { it[0] }.toSet(); val p = id + "\u0001"
        return sent + Store.progress.groupWords.entries.filter { it.value > 0 && it.key.startsWith(p) }.sortedBy { it.value }.map { it.key.substring(p.length) }
            .filter { it !in have }.map { listOf(it, Store.progress.found[it]?.lastOrNull() ?: "") }
    }
    fun count(id: String): Int { load(); return lists[id]?.size ?: 0 }
    val total: Int get() { load(); return lists.values.sumOf { it.size } }

    /** from the add-on, which sends its newest videos' lists every time: not the ones cleared here since the video was watched */
    fun addSent(incoming: Map<String, Any?>, seen: Map<String, List<Double>>) { val g = gone; add(incoming.filterKeys { (g[it] ?: 0.0) <= (seen[it]?.getOrNull(1) ?: 0.0) }) }
    /** a video's words as sent: the ones it already has kept, the new ones after them */
    fun add(incoming: Map<String, Any?>) {
        load()
        for ((id, v) in incoming) {
            val have = (lists[id] ?: emptyList()).toMutableList()
            val seen = have.map { it[0] }.toHashSet()
            for (w in (v as? List<*>).orEmpty()) {
                val l = (w as? List<*>)?.map { it as? String ?: "" } ?: continue
                if (l.isEmpty() || l[0].isEmpty() || !seen.add(l[0])) continue
                have.add(listOf(l[0], l.getOrElse(1) { "" }.take(120)))
            }
            lists[id] = have
        }
        save()
    }

    fun clear(id: String) { load(); lists.remove(id); gone = gone + (id to System.currentTimeMillis() / 1000.0); save() }
    fun clearAll() { load(); val t = System.currentTimeMillis() / 1000.0; gone = gone + lists.keys.associateWith { t }; lists.clear(); save() }

    /** the lists cleared, and when: so they don't come back from another device */
    private var gone: Map<String, Double>
        get() = try { JSONObject(com.unoki99.fangfang.Prefs.videoWordsCleared.value.ifEmpty { "{}" }).let { o -> o.keys().asSequence().associateWith { o.optDouble(it, 0.0) } } } catch (_: Exception) { emptyMap() }
        set(v) { com.unoki99.fangfang.Prefs.videoWordsCleared.value = JSONObject().also { o -> for ((k, t) in v) o.put(k, t) }.toString() }

    /** for 備份與同步: the newest 40 videos' lists, and the ones cleared (the same shape as the iPhone's) */
    fun syncObject(seen: Map<String, List<Double>>): Map<String, Any?> {
        load()
        return mapOf("lists" to lists.keys.sortedByDescending { seen[it]?.getOrNull(1) ?: 0.0 }.take(40).associateWith { lists[it] ?: emptyList() }, "cleared" to gone)
    }

    /** another device's: the lists cleared since the video was last watched stay away */
    fun merge(o0: Any?, theirs0: Any?, mine: Map<String, List<Double>>) {
        val o = o0 as? Map<*, *> ?: return
        load()
        val theirs = theirs0 as? Map<*, *>
        fun at(id: String) = maxOf(((theirs?.get(id) as? List<*>)?.getOrNull(1) as? Number)?.toDouble() ?: 0.0, mine[id]?.getOrNull(1) ?: 0.0)
        val g = HashMap(gone)
        for ((id, t) in o["cleared"] as? Map<*, *> ?: emptyMap<String, Any?>()) { val v = (t as? Number)?.toDouble() ?: continue; if (v > (g[id.toString()] ?: 0.0)) g[id.toString()] = v }
        if (g != gone) gone = g
        val drop = lists.keys.filter { (g[it] ?: 0.0) > at(it) }
        for (id in drop) lists.remove(id)
        // (only what isn't here yet: the same lists come with every sync)
        val new = HashMap<String, Any?>()
        for ((k, ws) in o["lists"] as? Map<*, *> ?: emptyMap<String, Any?>()) {
            val id = k.toString()
            if ((g[id] ?: 0.0) > at(id)) continue
            val have = (lists[id] ?: emptyList()).map { it.firstOrNull() }.toHashSet()
            if ((ws as? List<*>).orEmpty().any { ((it as? List<*>)?.firstOrNull() as? String) !in have }) new[id] = ws
        }
        if (new.isNotEmpty()) add(new) else if (drop.isNotEmpty()) save()
    }
}

/** a video's words: tap one to mark it 認識 (tapped again: 不熟); 沒標的加到不熟 puts the ones not marked into 不熟 */
@Composable
fun VideoWordsPage(id: String, name: String, onBack: () -> Unit) {
    val nav = LocalNav.current
    VideoWords.load()
    val all = VideoWords.words(id)
    /** marked here while their language isn't the one open (they go in when it is): shown as marked meanwhile */
    val local = remember { mutableStateMapOf<String, Int>() }
    var show by remember { mutableIntStateOf(0) }
    var askRest by remember { mutableStateOf(false) }
    var askClear by remember { mutableStateOf(false) }
    fun status(k: String): Int = local[k] ?: Store.progress.status[k] ?: 0
    fun mark(ks: List<String>, st: Int) {
        for (k in ks) local[k] = st
        BrowserImport.queue(ks.map { listOf(it, if (st == 1) "k" else if (st == WordMark.FAMILIAR) "f" else "u") })
    }
    val shown = all.filter { w -> val s = status(w[0]); when (show) { 0 -> !WordMark.knows(s); 1 -> s == 0; 2 -> s == 2; 3 -> s == 1; 5 -> s == WordMark.FAMILIAR; else -> true } }
    val unmarked = all.count { status(it[0]) == 0 }
    Column(Modifier.fillMaxSize()) {
        TopBar(name, onBack = onBack) {
            TextButton({ askClear = true }) { Txt(tr("清掉"), ff(FF.Footnote), T.unknownInk) }
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            item {
                Row(Modifier.fillMaxWidth()) {
                    for ((n, label, c) in listOf(Triple(unmarked, tr("沒標"), T.muted), Triple(all.count { status(it[0]) == 2 }, tr("不熟"), T.unknownInk),
                        Triple(all.count { status(it[0]) == WordMark.FAMILIAR }, tr("熟悉"), T.familiarInk), Triple(all.count { status(it[0]) == 1 }, tr("認識"), T.knownInk))) {
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                            Txt("$n", ff(FF.Title3, FontWeight.Bold), c)
                            Txt(label, ff(FF.Caption), T.muted)
                        }
                    }
                }
            }
            item {
                Segmented(listOf(0 to tr("未認識"), 1 to tr("沒標"), 2 to tr("不熟"), 5 to tr("熟悉"), 3 to tr("認識"), 4 to tr("全部")), show, { show = it })
            }
            item { HelpNote(tr("點一個詞：認識（再點一下：不熟）。看完了按「沒標的加到不熟」。")) }
            if (shown.isEmpty()) item { Txt(tr("這裡沒有詞。"), ff(FF.Body), T.muted) }
            items(shown, key = { it[0] }) { w ->
                val k = w[0]
                val s = status(k)
                val badge by animateColorAsState(T.markInk(s) ?: T.muted, label = "badge")
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(T.fn.copy(alpha = 0.5f))
                    .clickable { mark(listOf(k), if (s == 1) 2 else 1) }.padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Txt(Lang.charOf(k) ?: k.substringBefore("\t"), sz(22f, FontWeight.SemiBold), T.glyph)
                            Txt(k.substringAfter("\t", ""), lat(15f), T.readingInk)
                        }
                        if (w[1].isNotEmpty()) Txt(w[1], ff(FF.Footnote), T.muted, maxLines = 2)
                    }
                    if (Lang.kind(k) == Store.lang) TextButton({ if (Store.isZh) UI.open(Sheet.ZhWord(k)) else UI.openWord(k) }) {
                        Txt(tr("詞典"), ff(FF.Caption), T.btnInk)
                    }
                    IconButton({ mark(listOf(k), if (s == WordMark.FAMILIAR) 2 else WordMark.FAMILIAR) }, Modifier.size(34.dp)) {
                        Icon(if (s == WordMark.FAMILIAR) Icons.Rounded.Visibility else Icons.Outlined.Visibility, tr("熟悉"), tint = if (s == WordMark.FAMILIAR) T.familiarInk else T.muted, modifier = Modifier.size(20.dp))
                    }
                    Txt(when (s) { 1 -> tr("認識"); WordMark.FAMILIAR -> tr("熟悉"); 2 -> tr("不熟"); else -> tr("沒標") }, ff(FF.Caption, FontWeight.SemiBold), badge)
                }
            }
            if (unmarked > 0) item {
                SoftButton({ askRest = true }) { Txt(tr("其餘加入不熟（{0}）", unmarked.toString()), ff(FF.Body, FontWeight.SemiBold), T.unknownInk) }
            }
        }
    }
    if (askRest) AlertDialog(onDismissRequest = { askRest = false },
        title = { Txt(tr("將其餘 {0} 個詞加入不熟？", unmarked.toString()), ff(FF.Headline)) },
        confirmButton = { TextButton({ askRest = false; mark(all.map { it[0] }.filter { status(it) == 0 }, 2) }) { Txt(tr("加入不熟"), ff(FF.Body, FontWeight.SemiBold), T.unknownInk) } },
        dismissButton = { TextButton({ askRest = false }) { Txt(tr("取消"), ff(FF.Body)) } })
    if (askClear) AlertDialog(onDismissRequest = { askClear = false },
        title = { Txt(tr("清除此影片的詞清單？"), ff(FF.Headline)) },
        text = { Txt(tr("不影響認識與不熟"), ff(FF.Body), T.muted) },
        confirmButton = { TextButton({ askClear = false; VideoWords.clear(id); nav.pop() }) { Txt(tr("清掉"), ff(FF.Body), T.unknownInk) } },
        dismissButton = { TextButton({ askClear = false }) { Txt(tr("取消"), ff(FF.Body)) } })
}
