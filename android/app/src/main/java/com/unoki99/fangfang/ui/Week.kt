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
import androidx.compose.material.icons.automirrored.rounded.List
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.Prefs

// MARK: - 今天要學的詞: picked by the app out of 練習範圍, so many a day or without end (as on the iPhone: WeekViews.swift)

/** the panel at the top of 不熟 */
@Composable
fun TodayPanel() {
    Store.rev
    var daily by Prefs.dailyNew
    var listing by remember { mutableStateOf(false) }
    var choosing by remember { mutableStateOf(false) }
    // (a new day, another 練習範圍, language or number)
    LaunchedEffect(daily, Store.lang, Store.practiceTopic, Store.practiceGroup, Store.cards.size) {
        if (daily == 0) { PracticeSave.clear("today", Store.isZh); PracticeSave.clear("todayWrite", Store.isZh) }
        while (true) { Store.refreshToday(); kotlinx.coroutines.delay(60_000) }
    }
    val words = if (daily > 0) Store.todayCards else emptyList()
    val known = words.count { Store.status(it) == 1 }
    val round = Store.todayRound()
    ShineCard(glow = T.blueInk) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Icon(Icons.Rounded.CalendarMonth, null, tint = T.glyph, modifier = Modifier.size(20.dp))
                    Txt(tr("今天要學的詞"), ff(FF.Headline), T.glyph)
                }
                Txt(if (daily > 0) (if (words.isNotEmpty() && known == words.size) tr("今日完成！") else tr("學會 {0}／{1} 個", known, words.size))
                    else tr("今日學會 {0} 個", PracticeNumbers.learnedToday()), ff(FF.Caption), T.muted)
            }
            // how many new words a day
            Box {
                SoftButton({ choosing = true }) {
                    Text(if (daily > 0) tr("每天 {0} 個", daily) else tr("不限"))
                    Icon(Icons.Rounded.UnfoldMore, tr("每日新詞數"), modifier = Modifier.size(16.dp))
                }
                DropdownMenu(choosing, { choosing = false }, containerColor = T.fn) {
                    for (n in Store.dailyChoices + 0) DropdownMenuItem(text = { Text(if (n > 0) tr("每天 {0} 個", n) else tr("不限"), color = T.glyph) },
                        leadingIcon = { if (n == daily) Icon(Icons.Rounded.Check, null, tint = T.greenInk) else Spacer(Modifier.size(24.dp)) },
                        onClick = { daily = n; choosing = false })
                }
            }
        }
        if (daily > 0 && words.isNotEmpty()) PotionBar(known.toDouble() / words.size, 14.dp, showMarks = false, label = tr("已學會"), palette = PotionPalette.BLUE)
        Row(Modifier.fillMaxWidth()) {
            RoundLabelButton(tr("看詞"), Icons.AutoMirrored.Rounded.List, T.blueInk, Modifier.weight(1f), enabled = words.isNotEmpty() || round.isNotEmpty()) { listing = true }
            RoundLabelButton(tr("練習"), Icons.Rounded.School, T.greenInk, Modifier.weight(1f), enabled = round.isNotEmpty()) { UI.practice = Practice.TODAY }
            if (Store.isSv) RoundLabelButton(tr("拼寫"), Icons.Rounded.Keyboard, T.oliveInk, Modifier.weight(1f), enabled = round.isNotEmpty()) { UI.practice = Practice.TODAY_WRITE }
            else RoundLabelButton(tr("寫字"), Icons.Rounded.Draw, T.oliveInk, Modifier.weight(1f), enabled = round.any { Store.canWrite(it.h) }) { UI.practice = Practice.TODAY_WRITE }
            // (造句, corrected by Gemini: only with it turned on)
            if (Gemini.on) RoundLabelButton(tr("造句"), Icons.Rounded.EditNote, T.pinkInk, Modifier.weight(1f), enabled = round.isNotEmpty()) { UI.practice = Practice.USAGE }
        }
    }
    if (listing) TodayList { listing = false }
}

/** 看詞: today's words (不限: the next round's); right: 熟悉, left: another one instead */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TodayList(onDone: () -> Unit) {
    Store.rev
    val daily = Prefs.dailyNew.value; val goal = Prefs.goal.value
    val words = if (daily > 0) Store.todayCards else Store.todayRound()
    ModalBottomSheet(onDismissRequest = onDone, containerColor = T.bg, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().fillMaxHeight(0.92f)) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("今天要學的詞"), ff(FF.Headline), T.glyph, Modifier.weight(1f))
                TextButton(onClick = onDone) { Text(tr("完成"), color = T.btnInk) }
            }
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
                items(words, key = { "t|" + it.k }) { c ->
                    val known = Store.status(c) == 1
                    SwipeRow(start = if (known) null else Pair(tr("熟悉"), T.greenEdge), end = if (daily > 0 && !known) Pair(tr("換一個"), T.oliveEdge) else null,
                        onStart = { Store.mark(c, true, false) }, onEnd = { Store.swapToday(c.k) }, onClick = { UI.open(Sheet.CardSheet(c)) }) {
                        Row(Modifier.padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(if (known) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked, null, tint = if (known) T.greenInk else T.muted)
                            Box(Modifier.weight(1f)) { WordRow(c, if (known) null else Store.streak(c), goal) }
                        }
                    }
                    RowDivider()
                }
            }
        }
    }
}
