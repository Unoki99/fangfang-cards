package com.unoki99.fangfang.ui

import com.unoki99.fangfang.engine.WordMark
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.Lang
import java.util.Calendar
import java.util.Date

// 每天的影片 (我的進度 → 影片理解度's button): each day's videos, and how much of them you understood; each video's
// language (put right here when it was taken for another) and its words you didn't know (as VideoDaysView on the iPhone)

/** the add-on's names of the languages, with ours */
val videoLangs: List<Pair<String, String>> get() = Store.langCodes.mapIndexed { i, c -> c to Lang.all[i] } + ("other" to "其他")

private class SeenVideo(val id: String, val name: String, val url: String?, val pct: Double, val at: Double)

@Composable
fun VideoDaysPage(onClose: () -> Unit) {
    Store.rev
    VideoWords.load()
    val lang = Prefs.videoLang.value
    val days = Store.progress.seen.entries.mapNotNull { (id, v) ->
        // (懂 0 %: read before the add-on had your words, or none it knew: not counted)
        if (v.size < 2 || (v[0] <= 0 && VideoWords.lists[id].isNullOrEmpty()) || (lang.isNotEmpty() && Store.seenLang(id) != lang)) null
        else SeenVideo(id, Store.groupName(id), Store.groupURL(id), v[0] / 100, v[1])
    }.groupBy { v -> Calendar.getInstance().apply { time = Date((v.at * 1000).toLong()); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }.timeInMillis }
        .toSortedMap(compareByDescending { it })
    val open = remember { mutableStateListOf<Long>() }
    var ask by remember { mutableStateOf(false) }
    CourseFrame(tr("每天的影片"), onClose, close = false, width = 760.dp) {
        SoftBox(padding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) { VideoLangMenu() }
        SoftBox(padding = PaddingValues(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("顯示影片連結"), ff(FF.Body), T.glyph, Modifier.weight(1f))
                Switch(Prefs.videoLinks.value, { Prefs.videoLinks.value = it })
            }
        }
        // (the videos' word lists: kept apart from your progress; cleared, the words stay as they are)
        val total = VideoWords.total
        if (total > 0) SoftBox(padding = PaddingValues(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("影片詞清單：{0} 個詞", total), ff(FF.Subheadline, FontWeight.SemiBold), T.glyph, Modifier.weight(1f))
                SoftButton({ ask = true }) { Text(tr("清掉"), color = T.unknownInk) }
            }
        }
        if (days.isEmpty()) Txt(tr("還沒有影片紀錄"), ff(FF.Footnote), T.muted)
        val full = java.text.DateFormat.getDateInstance(java.text.DateFormat.FULL, if (UILang.english) java.util.Locale.UK else java.util.Locale.TAIWAN)
        for ((day, l) in days) key(day) {
            val vs = l.sortedByDescending { it.at }
            // (subtitles in another language than the video's: its words are here, but no 懂 %)
            val known = vs.map { it.pct }.filter { it > 0 }
            val avg = if (known.isEmpty()) 0.0 else known.average()
            val isOpen = day in open
            SoftBox(padding = PaddingValues(12.dp), spacing = 10.dp) {
                Row(Modifier.fillMaxWidth().clickable { if (isOpen) open.remove(day) else open.add(day) }.hand(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Txt(full.format(Date(day)), ff(FF.Subheadline, FontWeight.SemiBold), T.glyph)
                        Txt(tr("{0} 個影片", vs.size), ff(FF.Caption), T.muted)
                    }
                    if (avg > 0) Txt("${Math.round(avg * 100)}%", ff(FF.Title3, FontWeight.Bold), T.blueInk, maxLines = 1)
                    androidx.compose.material3.Icon(Icons.Rounded.KeyboardArrowDown, null, Modifier.size(20.dp).rotate(if (isOpen) 180f else 0f), T.muted)
                }
                ThinBar(avg)
                if (isOpen) for (v in vs) key(v.id) { VideoRow(v) }
            }
        }
        HelpNote(tr("懂 = 看的時候字幕裡的詞你認識多少。一個影片算在最後看它的那一天。"))
    }
    if (ask) AlertDialog(onDismissRequest = { ask = false }, containerColor = T.fn,
        title = { Txt(tr("清除所有影片詞清單？"), ff(FF.Headline)) }, text = { Txt(tr("不影響認識與不熟"), ff(FF.Body), T.muted) },
        confirmButton = { TextButton({ ask = false; VideoWords.clearAll() }) { Txt(tr("清掉"), ff(FF.Body), T.unknownInk) } },
        dismissButton = { TextButton({ ask = false }) { Txt(tr("取消"), ff(FF.Body)) } })
}

@Composable
private fun VideoRow(v: SeenVideo) {
    val nav = LocalNav.current
    val uri = LocalUriHandler.current
    var menu by remember { mutableStateOf(false) }
    Column(Modifier.padding(top = 2.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Txt(v.name, ff(FF.Footnote), T.glyph, maxLines = 2)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (v.pct > 0) {
                Box(Modifier.weight(1f, fill = false).widthIn(max = 220.dp)) { ThinBar(v.pct) }
                Txt(tr("懂") + " ${Math.round(v.pct * 100)}%", ff(FF.Caption, FontWeight.SemiBold), T.blueInk, maxLines = 1)
            }
            Spacer(Modifier.weight(0.01f))
            // (its language, put right here when it was taken for another)
            Box {
                val c = Store.seenLang(v.id)
                SoftButton({ menu = true }) { Text(videoLangs.firstOrNull { it.first == c }?.let { tr(it.second) } ?: tr("語言"), style = ff(FF.Caption, FontWeight.SemiBold)) }
                DropdownMenu(menu, { menu = false }, containerColor = T.fn) {
                    for ((code, n) in videoLangs) DropdownMenuItem(text = { Txt(tr(n), ff(FF.Body), if (code == c) T.blueInk else T.glyph) }, onClick = { Store.setSeenLang(v.id, code); menu = false })
                }
            }
            // (its words you didn't know; with none sent, the words picked from it)
            val n = VideoWords.words(v.id).count { !WordMark.knows(Store.progress.status[it[0]]) }
            SoftButton({ nav.push(Route.VideoWordsList(v.id, v.name)) }) { Text(if (n > 0) tr("生詞 {0}", n) else tr("生詞"), style = ff(FF.Caption, FontWeight.SemiBold)) }
            if (Prefs.videoLinks.value && v.url != null) GlassCircle(Icons.Rounded.OpenInNew, tr("打開影片"), size = 32.dp, iconTint = T.linkInk) { try { uri.openUri(v.url) } catch (_: Exception) {} }
        }
    }
}

@Composable
private fun ThinBar(f: Double, height: Dp = 5.dp) = Box(Modifier.fillMaxWidth().height(height).clip(CircleShape).background(T.muted.copy(alpha = 0.2f))) {
    if (f > 0) Box(Modifier.fillMaxWidth(f.coerceIn(0.0, 1.0).toFloat()).fillMaxHeight().clip(CircleShape).background(T.blueInk.copy(alpha = 0.8f)))
}
