package com.unoki99.fangfang.ui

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
// only: what's 熟悉 and 不熟 stays as it is. The same as the iPhone app's.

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

    fun count(id: String): Int { load(); return lists[id]?.size ?: 0 }
    val total: Int get() { load(); return lists.values.sumOf { it.size } }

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

    fun clear(id: String) { load(); lists.remove(id); save() }
    fun clearAll() { load(); lists.clear(); save() }
}

/** a video's words: tap one to mark it 熟悉 (tapped again: 不熟); 沒標的加到不熟 puts the ones not marked into 不熟 */
@Composable
fun VideoWordsPage(id: String, name: String, onBack: () -> Unit) {
    val nav = LocalNav.current
    VideoWords.load()
    val all = VideoWords.lists[id] ?: emptyList()
    /** marked here while their language isn't the one open (they go in when it is): shown as marked meanwhile */
    val local = remember { mutableStateMapOf<String, Int>() }
    var show by remember { mutableIntStateOf(0) }
    var askRest by remember { mutableStateOf(false) }
    var askClear by remember { mutableStateOf(false) }
    fun status(k: String): Int = local[k] ?: Store.progress.status[k] ?: 0
    fun mark(ks: List<String>, st: Int) {
        for (k in ks) local[k] = st
        BrowserImport.queue(ks.map { listOf(it, if (st == 1) "k" else "u") })
    }
    val shown = all.filter { w -> val s = status(w[0]); when (show) { 0 -> s != 1; 1 -> s == 0; 2 -> s == 2; 3 -> s == 1; else -> true } }
    val unmarked = all.count { status(it[0]) == 0 }
    Column(Modifier.fillMaxSize()) {
        TopBar(name, onBack = onBack) {
            TextButton({ askClear = true }) { Txt(tr("清掉"), ff(FF.Footnote), T.unknownInk) }
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            item {
                Row(Modifier.fillMaxWidth()) {
                    for ((n, label, c) in listOf(Triple(unmarked, tr("沒標"), T.muted), Triple(all.count { status(it[0]) == 2 }, tr("不熟"), T.unknownInk),
                        Triple(all.count { status(it[0]) == 1 }, tr("熟悉"), T.greenInk))) {
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                            Txt("$n", ff(FF.Title3, FontWeight.Bold), c)
                            Txt(label, ff(FF.Caption), T.muted)
                        }
                    }
                }
            }
            item {
                Segmented(listOf(0 to tr("還不熟悉的"), 1 to tr("沒標"), 2 to tr("不熟"), 3 to tr("熟悉"), 4 to tr("全部")), show, { show = it })
            }
            item { Txt(tr("點一個詞：熟悉（再點一下：不熟）。看完了按「沒標的加到不熟」。"), ff(FF.Caption), T.muted) }
            if (shown.isEmpty()) item { Txt(tr("這裡沒有詞。"), ff(FF.Body), T.muted) }
            items(shown, key = { it[0] }) { w ->
                val k = w[0]
                val s = status(k)
                val badge by animateColorAsState(when (s) { 1 -> T.greenInk; 2 -> T.unknownInk; else -> T.muted }, label = "badge")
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
                    Txt(when (s) { 1 -> tr("熟悉"); 2 -> tr("不熟"); else -> tr("沒標") }, ff(FF.Caption, FontWeight.SemiBold), badge)
                }
            }
            if (unmarked > 0) item {
                SoftButton({ askRest = true }) { Txt(tr("沒標的加到不熟（{0}）", unmarked.toString()), ff(FF.Body, FontWeight.SemiBold), T.unknownInk) }
            }
        }
    }
    if (askRest) AlertDialog(onDismissRequest = { askRest = false },
        title = { Txt(tr("沒標的 {0} 個詞加到不熟？", unmarked.toString()), ff(FF.Headline)) },
        confirmButton = { TextButton({ askRest = false; mark(all.map { it[0] }.filter { status(it) == 0 }, 2) }) { Txt(tr("加到不熟"), ff(FF.Body, FontWeight.SemiBold), T.unknownInk) } },
        dismissButton = { TextButton({ askRest = false }) { Txt(tr("取消"), ff(FF.Body)) } })
    if (askClear) AlertDialog(onDismissRequest = { askClear = false },
        title = { Txt(tr("清掉這個影片的詞清單？"), ff(FF.Headline)) },
        text = { Txt(tr("只清掉清單。詞是熟悉還是不熟，都不會改。"), ff(FF.Body), T.muted) },
        confirmButton = { TextButton({ askClear = false; VideoWords.clear(id); nav.pop() }) { Txt(tr("清掉"), ff(FF.Body), T.unknownInk) } },
        dismissButton = { TextButton({ askClear = false }) { Txt(tr("取消"), ff(FF.Body)) } })
}
