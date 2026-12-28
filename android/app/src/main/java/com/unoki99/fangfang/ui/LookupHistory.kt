package com.unoki99.fangfang.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.History
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.UILang
import com.unoki99.fangfang.engine.Lang
import com.unoki99.fangfang.tr
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

// MARK: - 詞典: the words looked up
//
// Every word opened (in 詞典, or tapped in a sentence) is kept, the last one first, each word once, 300 a language. On
// this device, each user's own (Profiles).

object LookupHistory {
    const val KEY = "lookupHistory"
    private const val MOST = 300
    class Item(val k: String, val at: Long)

    /** by language (Lang.kind of the word's key) */
    var items by mutableStateOf<Map<Int, List<Item>>>(emptyMap())
        private set
    private var read = false

    /** (another user: theirs) */
    fun reload() {
        read = true
        items = try {
            val o = JSONObject(Prefs.sp.getString(KEY, null) ?: "{}")
            o.keys().asSequence().toList().associate { l ->
                val a = o.getJSONArray(l)
                l.toInt() to (0 until a.length()).map { i -> val x = a.getJSONArray(i); Item(x.getString(0), x.getLong(1)) }
            }
        } catch (_: Exception) { emptyMap() }
    }
    fun of(lang: Int): List<Item> { if (!read) reload(); return items[lang] ?: emptyList() }

    fun add(k: String) {
        val lang = Lang.kind(k)
        set(lang, (listOf(Item(k, System.currentTimeMillis())) + of(lang).filter { it.k != k }).take(MOST))
    }
    fun remove(k: String) { val lang = Lang.kind(k); set(lang, of(lang).filter { it.k != k }) }
    fun clear(lang: Int) = set(lang, emptyList())

    private fun set(lang: Int, l: List<Item>) {
        items = items + (lang to l)
        val o = JSONObject()
        for ((n, xs) in items) if (xs.isNotEmpty()) { val a = JSONArray(); for (x in xs) a.put(JSONArray().put(x.k).put(x.at)); o.put("$n", a) }
        Prefs.sp.edit().putString(KEY, o.toString()).apply()
    }
}

/** a word's page: kept in the history, once each time it's opened */
@Composable
fun LookedUp(key: String) = LaunchedEffect(key) { LookupHistory.add(key) }

/** the clock at the end of the empty search box */
@Composable
fun HistoryClock(lang: Int) = IconButton(onClick = { UI.open(Sheet.History(lang)) }) {
    Icon(Icons.Rounded.History, tr("查過的詞"), tint = T.btnInk)
}

@Composable
fun HistorySheetRoot(lang: Int) {
    if (lang == 0) DictGate { d -> HistoryList(lang, { d.raw.defs.m[it] != null || d.isUser(it) }) { k -> DictRow(d, k) } }
    else ZhGate { z -> HistoryList(lang, { z.entry(it) != null }) { k -> z.entry(k)?.let { ZhWordRow(z, it) } } }
}

private fun dayStart(at: Long): Long = Calendar.getInstance().run {
    timeInMillis = at
    set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    timeInMillis
}

private fun dayName(day: Long): String {
    val today = dayStart(System.currentTimeMillis())
    if (day == today) return tr("今天")
    if (day == dayStart(today - 1)) return tr("昨天")
    return java.text.SimpleDateFormat(if (UILang.english) "EEE d MMM" else "M月d日 EEE", if (UILang.english) java.util.Locale.ENGLISH else java.util.Locale.TAIWAN).format(java.util.Date(day))
}

@Composable
private fun HistoryList(lang: Int, has: (String) -> Boolean, row: @Composable (String) -> Unit) {
    val nav = LocalNav.current
    var asking by remember { mutableStateOf(false) }
    val days = LookupHistory.of(lang).filter { has(it.k) }.groupBy { dayStart(it.at) }
    if (asking) AlertDialog(onDismissRequest = { asking = false }, containerColor = T.bg, title = { Text(tr("全部刪除"), color = T.glyph) },
        confirmButton = { TextButton(onClick = { asking = false; LookupHistory.clear(lang) }) { Text(tr("刪除"), color = T.rustInk) } },
        dismissButton = { TextButton(onClick = { asking = false }) { Text(tr("取消"), color = T.btnInk) } })
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { UI.closeSheet() }) { Text(tr("完成"), color = T.btnInk) }
            Txt(tr("查過的詞"), ff(FF.Headline), T.glyph, Modifier.weight(1f), maxLines = 1)
            if (days.isNotEmpty()) IconButton(onClick = { asking = true }) { Icon(Icons.Rounded.Delete, tr("全部刪除"), tint = T.btnInk) }
        }
        if (days.isEmpty()) Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.History, null, tint = T.muted.copy(alpha = 0.6f), modifier = Modifier.size(44.dp))
        } else LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
            for ((day, xs) in days) {
                item(key = "day$day") { SectionTitle(dayName(day)) }
                items(xs, key = { it.k }) { x ->
                    Box(Modifier.clip(RoundedCornerShape(10.dp)).padding(vertical = 1.dp)) {
                        SwipeRow(start = null, end = Pair(tr("刪除"), Color(0xFFB3261E)), onEnd = { LookupHistory.remove(x.k) },
                            onClick = { nav.push(if (lang == 0) Route.Entry(x.k) else Route.ZhEntry(x.k)) }) { row(x.k) }
                    }
                }
            }
            item { Spacer(Modifier.height(40.dp)) }
        }
    }
}
