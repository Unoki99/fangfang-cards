package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.Prefs

// MARK: - 本週學習: pick words from 不熟 for the week, practise them, and take a test at the end

/** the panel at the top of 不熟 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WeekPanel() {
    Store.rev
    var picking by remember { mutableStateOf(false) }
    val words = Store.weekCards
    val left = Store.weekDaysLeft
    // (the week's words aren't all listed here: 改詞 shows them)
    val known = words.count { Store.status(it) == 1 }
    ShineCard(glow = if (words.isNotEmpty() && left == 0) T.rustInk else T.blueInk) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(40.dp).shadow(10.dp, CircleShape, ambientColor = T.blueInk, spotColor = T.blueInk).background(T.blueInk.copy(alpha = 0.16f), CircleShape),
                contentAlignment = Alignment.Center) { Icon(Icons.Rounded.CalendarMonth, null, tint = T.blueInk, modifier = Modifier.size(20.dp)) }
            Column(Modifier.weight(1f)) {
                Txt(tr("本週學習"), ff(FF.Headline), T.glyph)
                if (words.isNotEmpty()) Txt(tr("{0} 個詞・已經學會 {1} 個", words.size, known), ff(FF.Caption), T.muted)
            }
            if (words.isNotEmpty()) {
                val ink = if (left == 0) T.rustInk else T.blueInk
                Txt(if (left == 0) tr("該考試了！") else tr("還有 {0} 天", left), ff(FF.Caption, FontWeight.Bold), ink,
                    Modifier.clip(CircleShape).background(ink.copy(alpha = 0.15f)).padding(horizontal = 10.dp, vertical = 4.dp))
            }
        }
        if (words.isNotEmpty()) PotionBar(known.toDouble() / maxOf(1, words.size), 14.dp, showMarks = false, label = tr("已經學會"), palette = PotionPalette.BLUE)
        Row(Modifier.fillMaxWidth()) {
            RoundLabelButton(if (words.isEmpty()) tr("選詞") else tr("改詞"), Icons.Rounded.Checklist, T.blueInk, Modifier.weight(1f)) { picking = true }
            RoundLabelButton(tr("練習"), Icons.Rounded.School, T.greenInk, Modifier.weight(1f), enabled = words.isNotEmpty()) { UI.practice = Practice.WEEK }
            RoundLabelButton(tr("寫字"), Icons.Rounded.Draw, T.oliveInk, Modifier.weight(1f), enabled = words.any { Store.canWrite(it.h) }) { UI.practice = Practice.WEEK_WRITE }
            RoundLabelButton(tr("期末測驗"), Icons.Rounded.WorkspacePremium, T.rustInk, Modifier.weight(1f), enabled = words.isNotEmpty()) { UI.practice = Practice.WEEK_TEST }
            // (造句, corrected by Gemini: only with it turned on)
            if (Gemini.on) RoundLabelButton(tr("造句"), Icons.Rounded.EditNote, T.pinkInk, Modifier.weight(1f), enabled = words.isNotEmpty()) { UI.practice = Practice.USAGE }
        }
    }
    if (picking) WeekPicker { picking = false }
}

/** choosing this week's words from 不熟 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WeekPicker(onDone: () -> Unit) {
    Store.rev
    var query by remember { mutableStateOf("") }
    /** the level / group to pick from (-1 = all of 不熟), so the week can follow the levels in order */
    var topic by Prefs.weekPickTopic
    val topics = Store.practiceTopics.filter { t -> Store.unknownCards.any { Store.inTopic(it, t.id) } }
    val unknown = if (topic < 0 || topics.none { it.id == topic }) Store.unknownCards else Store.unknownCards.filter { Store.inTopic(it, topic) }
    // words already in the week that aren't in 不熟 any more (learned) are shown too
    val extra = Store.weekCards.filter { Store.status(it) != 2 }
    val list = (extra + unknown).filter { query.isEmpty() || it.h.contains(query) || it.firstMeaning.contains(query) }
    val n = Store.weekCards.size
    ModalBottomSheet(onDismissRequest = onDone, containerColor = T.bg, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().fillMaxHeight(0.92f)) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("本週要學的詞"), ff(FF.Headline), T.glyph, Modifier.weight(1f))
                TextButton(onClick = onDone) { Text(tr("完成"), color = T.btnInk) }
            }
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
                item {
                    if (topics.isNotEmpty()) {
                        ListCard {
                            MenuRow(tr("從哪裡選"), if (topics.any { it.id == topic }) topics.first { it.id == topic }.name else tr("全部不熟的詞"),
                                listOf(-1 to tr("全部不熟的詞")) + topics.map { it.id to it.name }) { topic = it }
                        }
                        Txt(tr("選一個等級或一組詞，照順序一級一級學。"), ff(FF.Footnote), T.muted, Modifier.padding(6.dp))
                    }
                    SearchField(query, { query = it }, tr("漢字或意思"))
                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        for (k in listOf(10, 20)) SoftButton(onClick = {
                            val pick = unknown.filter { !Store.isInWeek(it.k) }.shuffled().take(maxOf(0, k - n)).map { it.k }
                            Store.setWeek(pick, true)
                        }) { Text(tr("隨機選 {0} 個", k)) }
                        Spacer(Modifier.weight(1f))
                        if (n > 0) SoftButton(onClick = { Store.setWeek(Store.weekCards.map { it.k }, false) }) { Text(tr("全部取消"), color = T.rustInk) }
                    }
                    Txt(tr("已選 {0} 個。建議一週 10–20 個詞。", n), ff(FF.Footnote), T.muted, Modifier.padding(6.dp))
                    SectionTitle(tr("不熟的詞（{0}）", unknown.size))
                }
                items(list, key = { "w|" + it.k }) { c ->
                    val on = Store.isInWeek(c.k)
                    Row(Modifier.fillMaxWidth().background(T.fn.copy(alpha = 0.7f)).clickable { Store.toggleWeek(c.k) }.padding(start = 12.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Icon(if (on) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked, null, tint = if (on) T.greenInk else T.muted)
                        Box(Modifier.weight(1f)) { WordRow(c) }
                    }
                    RowDivider()
                }
            }
        }
    }
}
