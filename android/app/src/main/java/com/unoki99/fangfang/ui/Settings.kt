package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import kotlinx.coroutines.launch
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import kotlin.math.roundToInt
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.TextStyle
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.Dict
import com.unoki99.fangfang.engine.Lang
import com.unoki99.fangfang.engine.SavedSense
import com.unoki99.fangfang.engine.SenseCopy
import com.unoki99.fangfang.engine.ToneColors
import androidx.compose.foundation.border
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import java.text.DateFormat
import java.util.Date

@Composable
fun SettingsScreen() {
    val ctx = LocalContext.current
    // (the part of 設定 open stays open when a new theme draws everything again)
    var page by rememberKept<Int?>("settings.page") { null }
    BackHandler { if (page == 9) page = 3 else if (page == 10) page = 0 else if (page != null) page = null else UI.settingsOpen = false }
    var message by remember { mutableStateOf<String?>(null) }
    var confirmReset by remember { mutableStateOf(false) }
    var copyZh by remember { mutableStateOf(false) }
    var pending by remember { mutableStateOf("") }
    val saveFile = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("*/*")) { uri ->
        if (uri != null) try {
            ctx.contentResolver.openOutputStream(uri)?.use { it.write(pending.toByteArray()) }
            message = tr("已儲存。")
        } catch (e: Exception) { message = tr("匯出失敗。") }
    }
    /** importing a backup: how far it is (null = not importing) */
    var importing by remember { mutableStateOf<Float?>(null) }
    val scope = rememberCoroutineScope()
    val openFile = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val text = try { ctx.contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) } } catch (_: Exception) { null }
            if (text == null) message = tr("讀不到這個檔案。")
            else {
                importing = 0f
                scope.launch {
                    val m = Store.importBackupWithProgress(text) { importing = it }
                    kotlinx.coroutines.delay(450)       // let the potion fill up before it goes
                    importing = null
                    message = m
                }
            }
        }
    }
    val pickFolder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) message = Backup.setFolder(uri)
    }

    val titles = listOf("顏色與外觀", "語言與讀音", "卡片與練習", "詞典", "聲音", "備份與同步", "匯出與匯入", "用法及資料來源", "詞典資料").map { tr(it) }
    // (pages under a page: 9 複製意思的格式, 10 選聲調顏色, 11 日語的顏色)
    AppBackground(Modifier.background(T.bg)) {
        Column(Modifier.fillMaxSize().navigationBarsPadding().imePadding()) {
            Row(Modifier.fillMaxWidth().statusBarsPadding().height(52.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                val p = page
                if (p != null) GlassCircle(Icons.Rounded.ArrowBackIosNew, tr("返回"), Modifier.padding(start = 8.dp, end = 6.dp)) {
                    page = if (p == 9) 3 else if (p == 10 || p == 11 || p == 12) 0 else null
                } else Spacer(Modifier.width(12.dp))
                Txt(if (p == null) tr("設定") else if (p == 9) tr(if (copyZh) "複製意思的格式（華語）" else "複製意思的格式（台語）") else if (p == 10) tr("選聲調顏色") else if (p == 11) tr("日語的顏色") else if (p == 12) tr("按鈕與標示的顏色") else titles[p], ff(FF.Headline), T.glyph, Modifier.weight(1f))
                GlassPill(tr("完成"), Modifier.padding(end = 8.dp)) { UI.settingsOpen = false }
            }
            Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(16.dp).widthIn(max = 700.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)) {
                when (page) {
                    null -> SettingsGrid(titles) { page = it }
                    0 -> LookPage({ page = 11 }, { page = 12 }) { page = 10 }
                    10 -> ToneColorPickerBody()
                    12 -> ButtonColorsBody()
                    11 -> JaColorSettingsBody()
                    1 -> LanguagePage()
                    2 -> {
                        Group {
                            SwitchRow(tr("卡片先隱藏意思（點一下才顯示）"), Prefs.hideMeaning)
                            RowDivider(); SwitchRow(tr("卡片先隱藏讀音（點一下才顯示）"), Prefs.hideReading)
                            RowDivider()
                            MenuRow(tr("華語卡片的解釋"), if (Prefs.zhEnglish.value) tr("英文") else tr("華語"), listOf(false to tr("華語"), true to tr("英文"))) { Prefs.zhEnglish.value = it }
                            RowDivider()
                            Column(Modifier.padding(14.dp)) {
                                Txt(tr("手寫：筆"), ff(FF.Footnote, FontWeight.SemiBold), T.muted, Modifier.padding(bottom = 6.dp))
                                PenControls()
                            }
                            RowDivider()
                            Column(Modifier.padding(14.dp)) { InkColorControls() }
                            RowDivider()
                            MenuRow(tr("手寫：字體"), Kai.names[Kai.style], Kai.names.withIndex().map { it.index to it.value }) { Prefs.handFont.value = it }
                            RowDivider(); StepRow(tr("連續答對 {0} 次算學會", Prefs.goal.value), Prefs.goal, 1, 6, 1)
                            RowDivider(); StepRow(tr("每次練習 {0} 個詞", Prefs.sessionSize.value), Prefs.sessionSize, 5, 40, 5)
                            RowDivider(); SwitchRow(tr("寫字題"), Prefs.practiceWrite)
                        }
                        Txt(tr("開始練習和本週學習裡，看意思和讀音把整個詞寫出來，寫完自己對答案。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp, vertical = 4.dp))
                        Spacer(Modifier.height(10.dp))
                        Group { ActionRow(tr("全部重來"), danger = true) { confirmReset = true } }
                        Txt(tr("所有的「熟悉」和「不熟」都清掉，從頭開始。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                        Spacer(Modifier.height(14.dp))
                        SectionTitle(tr("一起玩"))
                        Group {
                            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                GameField(Prefs.coopName.value, { Prefs.coopName.value = it.take(24) }, tr("你的名字（別人看到的）"), style = TextStyle(fontSize = 17.sp))
                                GameField(Prefs.relayServer.value, { Prefs.relayServer.value = it.trim() }, tr("連線伺服器，例如 https://fangfang-relay.你的帳號.workers.dev"), style = TextStyle(fontSize = 15.sp))
                            }
                        }
                        Txt(tr("在不同地方的人透過網路一起玩（一起玩、詞龍）：用專案 relay 資料夾裡的說明，免費放一個自己的連線伺服器，再把網址貼在這裡。一起玩的每個人都要填同一個網址。訊息在 App 裡用房間代碼加密，伺服器只轉送、看不懂內容。"),
                            ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                    }
                    3 -> {
                        Group {
                            SwitchRow(tr("例句的詞分開一點"), Prefs.wordGap)
                            RowDivider()
                            SwitchRow(tr("一行顯示兩個詞"), Prefs.entryBoxes)
                            RowDivider()
                            Row(Modifier.fillMaxWidth().clickable { copyZh = false; page = 9 }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                                Txt(tr("複製意思的格式（台語）"), ff(FF.Body), modifier = Modifier.weight(1f))
                                Txt(copyStyleName(false), ff(FF.Body), T.muted)
                                Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted)
                            }
                            RowDivider()
                            Row(Modifier.fillMaxWidth().clickable { copyZh = true; page = 9 }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                                Txt(tr("複製意思的格式（華語）"), ff(FF.Body), modifier = Modifier.weight(1f))
                                Txt(copyStyleName(true), ff(FF.Body), T.muted)
                                Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted)
                            }
                        }
                        Txt(tr("台語和華語各有自己的複製格式。華語可以加英文解釋：{英文} 或 {英文列表}。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                        SectionTitle(tr("主要解釋：卡片和列表上的解釋"))
                        Group {
                            // (粵語's and 日語's meanings are English already)
                            for ((i, row) in listOf(Triple(tr("台語"), Prefs.twEnglish, tr("華語")), Triple(tr("華語"), Prefs.zhEnglish, tr("華語")),
                                Triple(tr("客語"), Prefs.hakEnglish, tr("華語"))).withIndex()) {
                                if (i > 0) RowDivider()
                                Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Txt(row.first, ff(FF.Body), modifier = Modifier.width(64.dp))
                                    Segmented(listOf(false to row.third, true to tr("英文")), row.second.value, { row.second.value = it }, Modifier.weight(1f))
                                }
                            }
                        }
                        Txt(tr("卡片和查詞列表上先顯示哪一種解釋。點進一個詞以後兩種都看得到。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                        SectionTitle(tr("輸入法拆碼"))
                        Group {
                            SwitchRow(tr("在詞典顯示輸入法拆碼"), Prefs.imeOn)
                            if (Prefs.imeOn.value) {
                                RowDivider(); SwitchRow(tr("倉頡"), Prefs.imeCJ)
                                RowDivider(); SwitchRow(tr("五筆（86 版）"), Prefs.imeWB)
                                if (Store.inputCodes.has(2)) { RowDivider(); SwitchRow(tr("無蝦米"), Prefs.imeLiu) }
                            }
                        }
                        Txt(if (Store.inputCodes.has(2)) tr("顯示在詞典每個詞的上面。")
                            else tr("顯示在詞典每個詞的上面。無蝦米要用自己的碼表：把 .cin 檔放到 iOS 專案的 tools 資料夾，執行 build-data.sh ime，再把 inputcodes.json 放到 app/src/main/assets。"),
                            ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                        SectionTitle("Gemini")
                        Group { GeminiSettings() }
                    }
                    4 -> {
                        Group {
                            SwitchRow(tr("新卡片自動播放發音"), Prefs.autoPlay)
                            RowDivider()
                            if (Prefs.autoPlay.value) { StepRow(tr("播放 {0} 次", Prefs.autoPlayTimes.value), Prefs.autoPlayTimes, 1, 5, 1); RowDivider() }
                            Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Rounded.VolumeMute, null, tint = T.muted)
                                Slider(Prefs.volume.value, { Prefs.volume.value = it }, Modifier.weight(1f), colors = SliderDefaults.colors(thumbColor = T.btnInk, activeTrackColor = T.btnEdge))
                                Icon(Icons.Rounded.VolumeUp, null, tint = T.muted)
                            }
                            RowDivider()
                            // 電台 音量 (the same as in the 電台 page)
                            Txt(tr("電台音量"), ff(FF.Footnote), T.muted, Modifier.padding(start = 14.dp, top = 8.dp))
                            Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Rounded.VolumeMute, null, tint = T.muted)
                                Slider(Prefs.radioVolume.value, { Prefs.radioVolume.value = it }, Modifier.weight(1f), colors = SliderDefaults.colors(thumbColor = T.btnInk, activeTrackColor = T.btnEdge))
                                Icon(Icons.Rounded.VolumeUp, null, tint = T.muted)
                                Txt("${Math.round(Prefs.radioVolume.value * 100)}%", ff(FF.Footnote), T.muted, Modifier.widthIn(min = 40.dp))
                            }
                            RowDivider()
                            var base by Prefs.audioBase
                            val fBase = remember { androidx.compose.ui.focus.FocusRequester() }
                            TextField(base, { base = it }, Modifier.fillMaxWidth().focusRequester(fBase), label = { Text(tr("音檔來源")) }, singleLine = true,
                                trailingIcon = { ClearIcon(base, { base = it }, fBase) },
                                colors = TextFieldDefaults.colors(focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent))
                            RowDivider()
                            ActionRow(tr("清除已下載的音檔")) { Player.clearCache(); message = tr("已清除。") }
                        }
                        Txt(tr("華語用手機內建的語音（設定 → 系統 → 語言 → 文字轉語音）。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                    }
                    5 -> {
                        Group {
                            val name = Backup.folderName
                            if (name != null) {
                                InfoRow(tr("資料夾"), name)
                                Prefs.lastBackup.value.toLongOrNull()?.let { RowDivider(); InfoRow(tr("上次備份"), DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(it))) }
                                RowDivider(); SwitchRow(tr("跟其他裝置同步"), Prefs.syncDevices)
                                RowDivider(); ActionRow(tr("立即備份")) { message = Backup.syncNow() }
                                RowDivider(); ActionRow(tr("換資料夾")) { pickFolder.launch(null) }
                                RowDivider(); ActionRow(tr("停止自動備份"), danger = true) { Backup.clearFolder() }
                            } else ActionRow(tr("選擇備份資料夾…")) { pickFolder.launch(null) }
                        }
                        Txt(tr("選一個資料夾（例如 Google 雲端硬碟或手機裡的資料夾），每次打開和離開 App 都會自動備份。其他裝置選同一個資料夾，進度就會互相同步（跟 iPhone／iPad 版的備份檔一樣）。每天另外存一份到「方方詞卡舊備份」，保留 14 天。"),
                            ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                    }
                    6 -> {
                        Group {
                            ActionRow(tr("匯出「不熟」CSV")) { pending = Store.csv(Store.unknownCards); saveFile.launch(tr("方方-不熟.csv")) }
                            RowDivider(); ActionRow(tr("匯出「熟悉」CSV")) { pending = Store.csv(Store.knownCards); saveFile.launch(tr("方方-熟悉.csv")) }
                            RowDivider(); ActionRow(tr("備份檔另存")) { pending = Store.backupData(); saveFile.launch(tr("方方詞卡備份.json")) }
                            RowDivider(); ActionRow(tr("匯入備份／方方收藏")) { openFile.launch(arrayOf("application/json", "text/plain", "*/*")) }
                        }
                        Txt(tr("CSV 跟方方網站的收藏格式一樣（分號分隔，九欄）。用備份可以把進度搬到另一台裝置。匯入方方網站或 Safari 擴充功能的備份，收藏的詞會加到「不熟」。"),
                            ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                        // 瀏覽器查詞 (the add-on in Firefox): the words you know, so its subtitle panel marks the new ones
                        Spacer(Modifier.height(14.dp))
                        SectionTitle(tr("瀏覽器查詞（Firefox）"))
                        val ctx = androidx.compose.ui.platform.LocalContext.current
                        Group {
                            ActionRow(tr("把認識的詞傳到瀏覽器查詞")) {
                                val pl = BrowserKnown.payload()
                                if (pl != null) { BrowserKnown.open(ctx, pl.url); message = tr("傳了認識的詞 {0} 個、不熟的詞 {1} 個。", pl.known, pl.unknown) }
                            }
                            RowDivider(); ActionRow(tr("複製認識的詞（貼到瀏覽器查詞的設定頁）")) {
                                val pl = BrowserKnown.payload()
                                if (pl != null) {
                                    val cm = ctx.getSystemService(android.content.Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                                    cm.setPrimaryClip(android.content.ClipData.newPlainText("fangfang-known", pl.text))
                                    message = tr("複製了。在瀏覽器查詞的設定頁「認識的詞」貼上。")
                                }
                            }
                            val w = remember { BrowserImport.waitingCount }
                            if (w > 0) { RowDivider(); InfoRow(tr("等其他語言的詞"), "$w") }
                        }
                        Txt(tr("在 Firefox 裝了方方詞卡 查詞以後：這裡把認識和不熟的詞傳過去，影片字幕裡沒學過的詞就會標出來；在 Firefox 按「傳到 App」，選的詞會照語言放進 App（影片的詞放進那部影片的詞組）。只有傳過去的詞會在兩邊，沒有其他同步。"),
                            ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
                    }
                    7 -> AboutPage()
                    8 -> DictDataPage()
                    9 -> SenseCopyEditor(copyZh)
                }
                Spacer(Modifier.height(60.dp))
            }
        }
    }
    importing?.let { v ->
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.45f)).clickable(enabled = true) {}, contentAlignment = Alignment.Center) {
            Column(Modifier.widthIn(max = 360.dp).padding(30.dp).clip(RoundedCornerShape(22.dp)).background(T.fn)
                .border(1.5.dp, T.fnEdge, RoundedCornerShape(22.dp)).padding(22.dp), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Txt(tr("匯入備份中…"), ff(FF.Headline), T.glyph)
                PotionBar(v.toDouble(), 28.dp, showMarks = false, label = tr("匯入進度"))
                Txt("${Math.round(v * 100)}%", lat(15f), T.muted)
                Txt(tr("資料很多的時候要等一下，請不要關掉 App。"), ff(FF.Caption), T.muted)
            }
        }
    }
    message?.let { m ->
        AlertDialog(onDismissRequest = { message = null }, containerColor = T.fn, text = { Txt(m, ff(FF.Body)) },
            confirmButton = { TextButton(onClick = { message = null }) { Text(tr("好"), color = T.btnInk) } })
    }
    if (confirmReset) AlertDialog(onDismissRequest = { confirmReset = false }, containerColor = T.fn,
        text = { Txt(tr("所有的「熟悉」和「不熟」都會清掉，從頭開始。"), ff(FF.Body)) },
        confirmButton = { TextButton(onClick = { Store.resetAll(); confirmReset = false }) { Text(tr("全部重來"), color = Color(0xFFFF6B6B)) } },
        dismissButton = { TextButton(onClick = { confirmReset = false }) { Text(tr("取消"), color = T.muted) } })
}

private fun copyStyleName(zh: Boolean = Store.isZh): String =
    if (zh) SenseCopy.styleName(true, Prefs.zhCopyTpl.value, Prefs.zhCopyEx.value, Prefs.zhCopySep.value)
    else SenseCopy.styleName(false, Prefs.copyTpl.value, Prefs.copyEx.value, Prefs.copySep.value)

/** the topics, two to a row, each with what's set in it; with tone colours on, each tile is one of the tone colours */
@Composable
private fun SettingsGrid(titles: List<String>, open: (Int) -> Unit) {
    val ts = Prefs.toneSys.value
    val tones = when (ts) { 7 -> tr("七聲"); 5 -> tr("五聲"); else -> tr("聲調顏色關") }
    val lang = if (Store.isEn) tr("英語") + "・" + tr(Lang.romNames[Prefs.zhRom.value.coerceIn(0, 3)]) + "・" + tr(Lang.listNames[Prefs.listNow.coerceIn(0, 2)])
        else if (Store.isSv) tr("瑞典語") + "・" + tr(Lang.romNames[Prefs.zhRom.value.coerceIn(0, 1)])
        else if (Store.isJa) tr("日語") + "・" + tr(Lang.romNames[Prefs.zhRom.value.coerceIn(0, 1)])
        else if (Store.isHak) tr("客語") + "・" + tr(Lang.romNames[Prefs.zhRom.value.coerceIn(0, 1)]) + "・" + tr(Lang.hakAccents[Prefs.hakAccent.value.coerceIn(0, 5)])
        else if (Store.isYue) tr("粵語") + "・" + tr(Lang.romNames[Prefs.zhRom.value.coerceIn(0, 1)])
        else if (Store.isZh) tr("華語") + "・" + tr(Lang.romNames[Prefs.zhRom.value.coerceIn(0, 1)]) + "・" + tr(Lang.placeNames.getOrElse(Prefs.zhPlace.value) { Lang.placeNames[0] }) +
        "・" + Lang.listNames[Prefs.listNow.coerceIn(0, Lang.listNames.size - 1)]
        else tr("台語") + "・" + tr(ROM_NAMES[TwRom.lat(Prefs.rom.value)]) + "・" + (if (Prefs.place.value in PLACE_NAMES.indices) tr(PLACE_NAMES[Prefs.place.value].take(2)) else tr("通行"))
    val summaries = listOf(
        tr(AppTheme.of(Prefs.theme.value).title) + "・" + tones,
        lang,
        tr("答對 {0} 次・每次 {1} 個", Prefs.goal.value, Prefs.sessionSize.value),
        tr("複製：{0}・拆碼{1}", copyStyleName(), if (Prefs.imeOn.value) tr("開") else tr("關")),
        tr("自動播放{0}・音量 {1}%", if (Prefs.autoPlay.value) tr("開") else tr("關"), Math.round(Prefs.volume.value * 100)),
        Backup.folderName ?: tr("還沒設定"),
        tr("CSV・備份檔"),
        tr("每個部分能做什麼・資料、授權"),
        tr("安裝、移除詞典"),
    )
    val icons = listOf(Icons.Rounded.Palette, Icons.Rounded.Translate, Icons.Rounded.Layers, Icons.Rounded.MenuBook,
        Icons.Rounded.VolumeUp, Icons.Rounded.Sync, Icons.Rounded.IosShare, Icons.Rounded.Info, Icons.Rounded.Download)
    // (詞典資料 comes before 匯出與匯入, as on the iPhone)
    val order = listOf(0, 1, 2, 3, 4, 5, 8, 6, 7)
    TileGrid(order.size, spacing = 12.dp) { n, m ->
        val i = order[n]
        // colours on: 詞典資料 yellow, 匯出與匯入 pink, 用法及資料來源 grey, the others the tone colours in turn
        val c = if (ts == 0) null else when (i) {
            8 -> Color(0xFFFFE066); 6 -> Color(0xFFFF8CC6); 7 -> Color(0xFFA3A3A8)
            else -> ToneColors.color(listOf(1, 2, 3, 4, 5, 6, 7, 8)[i % 8], 7)?.let { Color(it) }
        }
        // (glass, as on the iPhone; with tone colours on, the glass and the icon in the topic's colour)
        val ink = c ?: T.btnInk
        Column(m.heightIn(min = 112.dp).glass(RoundedCornerShape(24.dp), c, strong = true).clickable { open(i) }.hand().padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(40.dp).shadow(10.dp, CircleShape, ambientColor = ink, spotColor = ink).background(ink.copy(alpha = 0.18f), CircleShape)
                .border(1.dp, ink.copy(alpha = 0.45f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(icons[i], null, tint = ink, modifier = Modifier.size(21.dp))
            }
            Txt(titles[i], ff(FF.Headline), c ?: T.glyph, maxLines = 1)
            Txt(summaries[i], ff(FF.Caption), T.muted, maxLines = 2)
        }
    }
}

@Composable
private fun LookPage(openJa: () -> Unit, openButtons: () -> Unit, openColors: () -> Unit) {
    // 字體: the app's 漢字 and kana in the system font or a handwriting font
    SectionTitle(tr("字體"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Segmented(listOf(0 to tr("系統字體")) + Kai.names.mapIndexed { i, n -> i + 1 to n }, Prefs.dictFont.value, { Prefs.dictFont.value = it })
            Txt(tr("方方詞卡・漢字 かな Abc"), sz(22f))
        }
    }
    Txt(tr("整個 App 的漢字和假名用系統字體或手寫練習的字體；英文和拼音不變。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
    Txt(tr("主題動畫關掉的話，背景（螢火蟲、星星、雪）和藥水條都不會動，比較省電。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
    Group {
        var theme by Prefs.theme
        MenuRow(tr("主題"), tr(AppTheme.of(theme).title), AppTheme.entries.map { it.raw to tr(it.title) }) { theme = it }
        RowDivider(); SwitchRow(tr("主題動畫"), Prefs.themeMotion)
        RowDivider(); SwitchRow(tr("省電動畫"), Prefs.motionSaver, enabled = Prefs.themeMotion.value)
        RowDivider()
        // every button colour and colour-coded box, each shown as it looks
        Row(Modifier.fillMaxWidth().clickable { openButtons() }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(tr("按鈕與標示的顏色"), ff(FF.Body), modifier = Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                for (c in listOf(T.twEdge, T.zhEdge, T.greenEdge, T.rustEdge, T.oliveEdge, T.ownEdge))
                    Box(Modifier.size(7.dp).clip(androidx.compose.foundation.shape.CircleShape).background(c))
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted)
        }
        RowDivider()
        val iconNames = com.unoki99.fangfang.AppIcon.names
        if (com.unoki99.fangfang.AppIcon.preview(0) == null)
            MenuRow(tr("App 圖示"), tr(iconNames.getOrElse(Prefs.appIcon.value) { iconNames[0] }), iconNames.mapIndexed { i, n -> i to tr(n) }) { com.unoki99.fangfang.AppIcon.set(it) }
        else Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
            // (the icons themselves to pick from)
            Txt(tr("App 圖示"), ff(FF.Body), T.glyph)
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                iconNames.forEachIndexed { i, n ->
                    val on = Prefs.appIcon.value == i
                    Column(Modifier.width(76.dp).clip(RoundedCornerShape(12.dp)).clickable { com.unoki99.fangfang.AppIcon.set(i) }.padding(vertical = 4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        com.unoki99.fangfang.AppIcon.preview(i)?.let {
                            androidx.compose.foundation.Image(it, tr(n), Modifier.size(60.dp)
                                .border(3.dp, if (on) T.btnEdge else androidx.compose.ui.graphics.Color.Transparent, RoundedCornerShape(16.dp)).padding(5.dp))
                        }
                        Txt(tr(n), ff(FF.Caption2, if (on) FontWeight.SemiBold else FontWeight.Normal), if (on) T.glyph else T.muted)
                    }
                }
            }
        }
        RowDivider()
        // 背景照片: a photo from the computer behind everything, and how much of it shows
        if (com.unoki99.fangfang.BgPhoto.canPick) {
            val has = com.unoki99.fangfang.BgPhoto.exists.also { Prefs.bgPhotoVersion.value }
            Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Txt(tr("背景照片"), ff(FF.Body), T.glyph, Modifier.weight(1f))
                    SoftButton({ if (com.unoki99.fangfang.BgPhoto.pick()) Prefs.bgPhotoVersion.value += 1 }) { Text(if (has) tr("換一張照片") else tr("選一張照片")) }
                    if (has) SoftButton({ com.unoki99.fangfang.BgPhoto.remove(); Prefs.bgPhotoVersion.value += 1 }) { Text(tr("拿掉照片")) }
                }
                if (has) {
                    Txt(tr("照片顯示多少：{0}%", (Prefs.bgPhotoAmount.value * 100).roundToInt()), ff(FF.Subheadline), T.muted)
                    Slider(Prefs.bgPhotoAmount.value, { Prefs.bgPhotoAmount.value = it }, valueRange = 0.05f..1f,
                        colors = SliderDefaults.colors(thumbColor = T.btnInk, activeTrackColor = T.btnEdge))
                }
                Txt(tr("電腦裡的一張照片當整個 App 的背景，蓋在主題上面。顯示得少一點，字比較好讀。"), ff(FF.Footnote), T.muted)
            }
            RowDivider()
        }
        val ts = Prefs.toneSys.value
        // (七聲 / 五聲 is 台語's: the other languages on / off)
        if (com.unoki99.fangfang.Store.lang == 0)
            MenuRow(tr("聲調顏色"), when (ts) { 7 -> "七聲"; 5 -> "五聲"; else -> "關" }, listOf(0 to "關", 7 to "七聲", 5 to "五聲")) { Prefs.toneSys.value = it }
        else
            MenuRow(tr("聲調顏色"), if (ts != 0) "開" else "關", listOf(0 to "關", 7 to "開")) { Prefs.toneSys.value = it }
        if (ts != 0) {
            RowDivider(); SwitchRow(tr("聲調符號照變調寫"), Prefs.toneMarks)
            RowDivider(); SwitchRow(tr("聲調光暈"), Prefs.toneGlow)
        }
        RowDivider()
        Row(Modifier.fillMaxWidth().clickable { openColors() }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(tr("選聲調顏色"), ff(FF.Body), modifier = Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                for (t in ToneColors.twTones) Box(Modifier.size(7.dp).clip(androidx.compose.foundation.shape.CircleShape).background(Color(ToneColors.twColor(t))))
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted)
        }
        RowDivider()
        // 日語: kanji, hiragana, katakana, particles and suffixes each in a colour
        Row(Modifier.fillMaxWidth().clickable { openJa() }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(tr("日語的顏色"), ff(FF.Body), modifier = Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Prefs.jaColors.forEach { it.value }
                for (i in 0 until 5) Box(Modifier.size(7.dp).clip(androidx.compose.foundation.shape.CircleShape).background(Color(com.unoki99.fangfang.engine.JaColors.color(i))))
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = T.muted)
        }
        RowDivider(); SwitchRow(tr("指到的字放大"), Prefs.swellAnim)
        RowDivider()
        Column(Modifier.padding(14.dp)) {
            // (while the slider moves only the sample grows; the whole app follows when it's let go)
            var draft by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf<Float?>(null) }
            val lvl = draft?.let { Math.round(it) } ?: Prefs.textSize.value
            Row { Txt(tr("文字大小"), ff(FF.Body), modifier = Modifier.weight(1f)); Txt(TextSize.names[lvl.coerceIn(0, TextSize.names.size - 1)], ff(FF.Body), T.muted) }
            Slider(draft ?: lvl.toFloat(), { draft = it }, valueRange = 0f..(TextSize.names.size - 1).toFloat(),
                onValueChangeFinished = { draft?.let { Prefs.textSize.value = Math.round(it) }; draft = null },
                steps = TextSize.names.size - 2, colors = SliderDefaults.colors(thumbColor = T.btnInk, activeTrackColor = T.btnEdge))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.size(96.dp).clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.7f)).border(1.dp, T.fnEdge, RoundedCornerShape(14.dp)),
                    contentAlignment = Alignment.Center) {
                    androidx.compose.material3.Text("字", color = T.glyph, fontSize = androidx.compose.ui.unit.TextUnit(22f * TextSize.factor(lvl), androidx.compose.ui.unit.TextUnitType.Sp))
                }
                Column(Modifier.weight(1f)) {
                    Txt(tr("拖的時候這裡先變大；放開以後整個 App 才跟著變。"), ff(FF.Footnote), T.muted)
                    // (the Windows / Mac program: the keys for it)
                    if (PointerUI.mouse) Txt(tr("鍵盤：Ctrl＋、Ctrl－、Ctrl＋0（Mac：⌘＋、⌘－、⌘0）"), ff(FF.Footnote), T.muted)
                }
            }
            Txt(tr("也會跟著手機的字型大小。"), ff(FF.Footnote), T.muted)
        }
    }
    SectionTitle(tr("小工具"))
    Group {
        Column(Modifier.padding(14.dp)) {
            val bg = Prefs.widgetBG.value
            Row {
                Txt(tr("背景"), ff(FF.Body), modifier = Modifier.weight(1f))
                Txt(if (bg < 0.05f) tr("透明") else if (bg > 0.95f) tr("不透明") else "${Math.round(bg * 100)}%", ff(FF.Body), T.muted)
            }
            Slider(bg, { Prefs.widgetBG.value = (Math.round(it * 20) / 20f) }, onValueChangeFinished = { WidgetBridge.writeState() },
                colors = SliderDefaults.colors(thumbColor = T.btnInk, activeTrackColor = T.btnEdge))
            Txt(tr("越往左越透明，看得到桌布。字會加一點陰影，比較好讀。在桌面長按 → 小工具 → 方方詞卡，可以加「分類詞卡」。"), ff(FF.Footnote), T.muted)
        }
    }
}

@Composable
private fun LanguagePage() {
    Group {
        Column(Modifier.padding(14.dp)) {
            Txt(tr("要學的語言"), ff(FF.Body))
            Spacer(Modifier.height(6.dp))
            Segmented(listOf(0 to tr("台語"), 1 to tr("華語"), 2 to tr("粵語"), 3 to tr("客語"), 4 to tr("日語")), Store.lang, { Store.setLanguage(it) })
        }
        RowDivider()
        Column(Modifier.padding(14.dp)) {
            Txt(tr("介面語言"), ff(FF.Body))
            Spacer(Modifier.height(6.dp))
            Segmented(listOf(0 to "中文", 1 to "English"), Prefs.uiLanguage.value, { Prefs.uiLanguage.value = it })
            Spacer(Modifier.height(6.dp))
            Txt(tr("按鈕、選單和說明的語言。詞典的內容（意思、例句）不會變。"), ff(FF.Footnote), T.muted)
        }
    }
    SectionTitle(tr("台語"))
    Group {
        Column(Modifier.padding(14.dp)) {
            Txt(tr("羅馬字"), ff(FF.Body))
            Spacer(Modifier.height(6.dp))
            Segmented(listOf(0 to tr("皓羅"), 1 to tr("台羅"), 2 to tr("白話字"), 3 to tr("方音")), Prefs.rom.value, { Prefs.rom.value = it })
        }
        RowDivider()
        val place = Prefs.place.value
        MenuRow(tr("腔口"), if (place in PLACE_NAMES.indices) tr(PLACE_NAMES[place]) else tr("通行"), listOf(-1 to tr("通行")) + PLACE_NAMES.mapIndexed { i, p -> i to tr(p) }) {
            Prefs.place.value = it
        }
        RowDivider(); SwitchRow(tr("方音標第一聲（ˉ）"), Prefs.hongimTone1)
        // (only when the mark is left out: a space in its place)
        RowDivider(); SwitchRow(tr("第一聲的地方空一格"), Prefs.hongimTone1Space, enabled = !Prefs.hongimTone1.value)
        RowDivider(); SwitchRow(tr("方音每個音節中間空一格"), Prefs.hongimSpaceAll)
        // (˙ㄐㄧㆵ̇˙ㄍㄨㄚˋ or ˙ㄐㄧㆵ˙ㄍㄨㄚ)
        RowDivider(); SwitchRow(tr("方音輕聲保留原本的調號"), Prefs.hongimLightKeep)
    }
    SectionTitle(tr("字形"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Segmented(listOf(false to tr("正體字"), true to tr("簡體字")), Prefs.simplified.value, {
                Prefs.simplified.value = it; Store.simplifiedChanged()
            })
            Txt(tr("華語和粵語的卡片、詞典和例句用哪一種字寫。台語一直用正體字；手寫練習也是正體字。"), ff(FF.Footnote), T.muted)
        }
    }
    // (each of 華語 and 粵語 has its own spelling; Prefs.zhRom is the one of the language shown)
    SectionTitle(tr("華語"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Txt(tr("拼寫"), ff(FF.Body))
            Segmented(listOf(0 to tr("拼音"), 1 to tr("注音")), if (Store.lang == 1) Prefs.zhRom.value else Prefs.mandRom.value,
                { if (Store.lang == 1) Prefs.zhRom.value = it else Prefs.mandRom.value = it })
            Txt(tr("讀音"), ff(FF.Body))
            // (四川話: when its data is there, the computer version)
            val places = Lang.placeNames.takeIf { it.size >= 2 && !Lang.isJa && !Lang.isYue && !Lang.isHak } ?: listOf("臺灣", "大陸")
            Segmented(places.mapIndexed { i, n -> i to tr(n) }, Prefs.zhPlace.value.coerceIn(0, places.size - 1), { Prefs.zhPlace.value = it })
            Txt(tr("詞表"), ff(FF.Body))
            Segmented(listOf(0 to "HSK", 1 to "TOCFL"), Prefs.zhList.value, { if (Store.lang == 1) Store.setZhList(it) else Prefs.zhList.value = it })
        }
    }
    SectionTitle(tr("粵語"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Txt(tr("拼寫"), ff(FF.Body))
            Segmented(listOf(0 to tr("粵拼"), 1 to tr("耶魯")), if (Store.lang == 2) Prefs.zhRom.value else Prefs.yueRom.value,
                { if (Store.lang == 2) Prefs.zhRom.value = it else Prefs.yueRom.value = it })
            Txt(tr("粵拼（香港語言學學會）或耶魯拼音。詞是照常用的程度分組，每組 500 個。"), ff(FF.Footnote), T.muted)
        }
    }
    SectionTitle(tr("客語"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Txt(tr("拼寫"), ff(FF.Body))
            Segmented(listOf(0 to tr("拼音"), 1 to tr("注音")), if (Store.lang == 3) Prefs.zhRom.value else Prefs.hakRom.value,
                { if (Store.lang == 3) Prefs.zhRom.value = it else Prefs.hakRom.value = it })
        }
        RowDivider()
        val acc = Prefs.hakAccent.value.coerceIn(0, 5)
        MenuRow(tr("腔"), tr(Lang.hakAccents[acc]), Lang.hakAccents.mapIndexed { i, n -> i to tr(n) }) {
            if (it != Prefs.hakAccent.value) { Prefs.hakAccent.value = it; Store.hakAccentChanged() }
        }
        Txt(tr("臺灣客家語拼音（聲調記號照各腔），或客語注音。換腔的時候詞典會重新讀一次。詞是照在辭典例句裡出現的次數分組，每組 500 個。"),
            ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 14.dp, vertical = 8.dp))
    }
    SectionTitle(tr("日語"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Txt(tr("拼寫"), ff(FF.Body))
            Segmented(listOf(0 to tr("羅馬字"), 1 to tr("假名")), if (Store.lang == 4) Prefs.zhRom.value else Prefs.jaRom.value,
                { if (Store.lang == 4) Prefs.zhRom.value = it else Prefs.jaRom.value = it })
            Txt(tr("讀音用羅馬字（平文式）或假名寫。詞是照常用的程度分組，每組 500 個。"), ff(FF.Footnote), T.muted)
        }
    }
    // 瑞典語 (the computer version only)
    if (Lang.count > 5) {
        SectionTitle(tr("瑞典語"))
        Group {
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt(tr("詞素"), ff(FF.Body))
                Segmented(listOf(0 to tr("詞素"), 1 to tr("不顯示")), if (Store.lang == 5) Prefs.zhRom.value else Prefs.svRom.value,
                    { if (Store.lang == 5) Prefs.zhRom.value = it else Prefs.svRom.value = it })
            }
            RowDivider()
            // 瑞典語的意思: Chinese, English or both
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt(tr("意思"), ff(FF.Body))
                Segmented(listOf(0 to tr("中文和英文"), 1 to tr("中文"), 2 to tr("英文")), Prefs.svMeanings.value, { Prefs.svMeanings.value = it })
            }
            RowDivider()
            SwitchRow(tr("顯示由英文推測的中文"), Prefs.svGuessZh)
            Txt(tr("詞下面用連字號分開詞素（be-tal-a），每個部分一種顏色。詞是照字幕裡出現的次數分組，每組 500 個（FrequencyWords）。由英文推測的中文是照 CC-CEDICT 裡英文解釋相同的華語詞，標「由英文推測」，不一定準。顏色在「設定 → 顏色與外觀 → 選聲調顏色」選瑞典語。"),
                ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 14.dp, vertical = 8.dp))
        }
        SectionTitle(tr("英語"))
        Group {
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt(tr("讀音"), ff(FF.Body))
                Segmented(listOf(0 to tr("英式＋美式"), 1 to tr("美式"), 2 to tr("英式"), 3 to tr("不顯示")), if (Store.lang == 6) Prefs.zhRom.value else Prefs.enRom.value,
                    { Prefs.enRom.value = it; if (Store.lang == 6) Prefs.zhRom.value = it; com.unoki99.fangfang.engine.EngineSettings.enRom = it; Store.simplifiedChanged() })
            }
            RowDivider()
            // 英語的解釋: any of English, Chinese and Swedish (at least one)
            val one = listOf(Prefs.enShowEn.value, Prefs.enShowZh.value, Prefs.enShowSv.value).count { it } <= 1
            // (the cards' backs show the meanings turned on: made again when they change)
            var shownOnce by remember { mutableStateOf(false) }
            LaunchedEffect(Prefs.enShowEn.value, Prefs.enShowZh.value, Prefs.enShowSv.value) {
                if (shownOnce && Store.isEn) Store.simplifiedChanged(); shownOnce = true
            }
            SwitchRow(tr("英文解釋"), Prefs.enShowEn, enabled = !(one && Prefs.enShowEn.value))
            SwitchRow(tr("中文解釋"), Prefs.enShowZh, enabled = !(one && Prefs.enShowZh.value))
            SwitchRow(tr("瑞典文"), Prefs.enShowSv, enabled = !(one && Prefs.enShowSv.value))
            if (Store.isEn) {
                RowDivider()
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Txt(tr("詞表"), ff(FF.Body))
                    Segmented(Lang.listNames.mapIndexed { i, n -> i to tr(n) }, Prefs.listNow, { Store.setZhList(it) })
                }
            }
            Txt(tr("讀音用 IPA：英式的來自 ECDICT，美式的來自 CMUdict。解釋可以顯示英文、中文（ECDICT，轉成正體字）和瑞典文（Folkets lexikon 反查），至少選一種；卡片和詞典都照這裡。詞表：常用度（照美國當代英語語料庫的詞頻，每組 500 個）、Collins 星級（五星最常用）或考試詞表（中考、高考、CET-4、CET-6、考研、TOEFL／IELTS、GRE，照最早出現的那一個）。"),
                ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 14.dp, vertical = 8.dp))
        }
    }
}

@Composable
private fun AboutPage() {
    // what each part of the app can do (Usage.kt), then where the data comes from
    UsageSections()
    SectionTitle(tr("資料來源"))
    Group {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Credit(tr("詞條、讀音、釋義、例句、音檔、近反義詞、異用字、腔口差異、各地講法、分類、華語對照詞"), "教育部《臺灣台語常用詞辭典》（創用CC 姓名標示-禁止改作 3.0 臺灣）。釋義、例句原文照錄，音檔未經修改；讀音依規則由台羅轉成皓羅、方音、白話字。")
            Credit(tr("推算的內容"), "辭典沒寫的腔口讀音和例句的腔口讀音是本 App 依規則推算的，不是教育部的資料，用紅色和「推測」標示。")
            Credit(tr("華語詞典"), "中華文化總會《兩岸常用詞典》（創用CC 姓名標示-非商業性-禁止改作）。拼音依注音照規則轉寫；例句的讀音依詞典的詞推算。")
            Credit(tr("英文解釋、補充讀音"), "CC-CEDICT（創用CC 姓名標示-相同方式分享 4.0）")
            Credit(tr("華語詞表"), "HSK 3.0（2021，ivankra/hsk30，MIT）、TOCFL 華語八千詞（2023，ivankra/tocfl）")
            Credit(tr("漢字卡、近義詞、反義詞"), "教育部《重編國語辭典修訂本》（創用CC 姓名標示-禁止改作 3.0 臺灣），g0v 萌典整理。解釋和用例照錄。")
            Credit(tr("部首組合"), "字的組成：cjkvi-ids（CHISE IDS，GPLv2）")
            Credit(tr("詞條、粵拼、英文解釋"), "CC-Canto（Pleco，CC BY-SA 3.0）、CC-CEDICT（CC BY-SA 4.0）")
            Credit(tr("意思、例句、華語對照、錄音"), "維基詞典（Wiktionary，經 kaikki.org wiktextract 整理，CC BY-SA 4.0）；錄音來自 Wikimedia Commons")
            Credit(tr("讀音、詞頻"), "rime-cantonese（CC BY 4.0／ODbL）")
            Credit(tr("漢字卡的字義"), "開放詞典《開放粵語字典》（kfcd/yyzd，CC BY 3.0）")
            Credit(tr("複習的間隔"), "照 SM-2 的方法自己寫的：Algorithm SM-2, (C) Copyright SuperMemo World, 1991. www.supermemo.com")
            Credit(tr("客語：詞條、六腔讀音、意思、例句"), "教育部《臺灣客語辭典》（創用CC 姓名標示-禁止改作 3.0 臺灣）。資料在自己的電腦上下載、整理，不另外散布。")
            Credit(tr("客語：英文解釋"), "CC-CEDICT（CC BY-SA 4.0）：華語寫法相同的詞的英文解釋，客語的意思可能不完全一樣")
            Credit(tr("客語：注音"), "照臺灣客家語拼音方案由拼音轉寫")
            Credit(tr("日語：詞條、讀音、英文解釋"), "JMdict（EDRDG，創用CC 姓名標示-相同方式分享 4.0）。在這台裝置上從 EDRDG 下載、整理。活用表、實驗室和英文大意依規則產生。")
            Credit(tr("日語：漢字卡"), "KANJIDIC2（EDRDG，創用CC 姓名標示-相同方式分享 4.0）")
            Credit(tr("日語：助詞的說明和例句"), "方方詞卡自己寫的")
            Credit(tr("台語：英文解釋"), "照每個解釋的華語翻譯：一部分是方方詞卡用 AI（Claude）翻譯的，其他用 CC-CEDICT（CC BY-SA 4.0）推測；沒有華語解釋的詞用維基詞典（Wiktionary，經 kaikki.org wiktextract 整理，CC BY-SA 4.0）。每個詞最下面寫著是哪一種。另外存，不改辭典的內容。")
            Credit(tr("手寫練習的字體"), "文楷：霞鶩文楷 TC（Copyright 2022-2024 LXGW、2020 The Klee Project Authors）；芫荽：Iansui（Copyright 2025 The Iansui Project Authors）。都是 SIL Open Font License 1.1。")
            Credit(tr("輸入法拆碼"), "Rime 倉頡、五筆（rime-cangjie、rime-wubi）")
            Credit(tr("音節編碼"), "YuRen-tw《rime-taigi-tps》的拼音系統（經作者同意使用）")
            Credit(tr("轉換的朗讀"), TaigiSpeech.credit)
            Credit(tr("皓羅拼寫系統"), "Unoki99")
            Credit(tr("自補詞條"), "Unoki99 自行補充，非教育部辭典內容")
            Credit(tr("皓羅字型"), "DejaVu Sans（自由授權字型）")
            Credit(tr("方音"), "臺灣方音符號")
            Credit(tr("詞頻"), "依教育部辭典例句出現次數排序，Rime《八股文》（LGPL-3.0）輔助")
            Txt(tr("本 App 與教育部無關，不是官方產品。"), ff(FF.Footnote), T.muted)
        }
    }
}

/** 設定 → 詞典 → 複製意思的格式 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SenseCopyEditor(zh: Boolean = false) {
    var tpl by if (zh) Prefs.zhCopyTpl else Prefs.copyTpl
    var ex by if (zh) Prefs.zhCopyEx else Prefs.copyEx
    var sep by if (zh) Prefs.zhCopySep else Prefs.copySep
    val rom = Prefs.rom.value; val place = Prefs.place.value
    LaunchedEffect(Unit) { if (zh) Store.preloadZh() else Store.loadDict() }
    SectionTitle(tr("樣式"))
    Group {
        for ((i, p) in (if (zh) SenseCopy.zhPresets else SenseCopy.presets).withIndex()) {
            if (i > 0) RowDivider()
            Row(Modifier.fillMaxWidth().clickable { tpl = p.tpl; ex = p.ex; sep = p.sep }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr(p.name), ff(FF.Body), modifier = Modifier.weight(1f))
                if (tpl == p.tpl && ex == p.ex && sep == p.sep) Icon(Icons.Rounded.Check, null, tint = T.greenInk)
            }
        }
    }
    val mono = ff(FF.Footnote).copy(fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace, color = T.glyph)
    @Composable fun tokens(list: List<String>, add: (String) -> Unit) {
        FlowRow(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            for (t in list) Txt(t, ff(FF.Caption), T.oliveInk, Modifier.clip(RoundedCornerShape(50)).background(T.fn)
                .border(1.dp, T.fnEdge, RoundedCornerShape(50)).clickable { add(t) }.padding(horizontal = 8.dp, vertical = 3.dp))
        }
    }
    SectionTitle(tr("整個意思"))
    Group {
        val fTpl = remember { androidx.compose.ui.focus.FocusRequester() }
        TextField(tpl, { tpl = it }, Modifier.fillMaxWidth().heightIn(min = 110.dp).focusRequester(fTpl), textStyle = mono,
            trailingIcon = { ClearIcon(tpl, { tpl = it }, fTpl) },
            colors = TextFieldDefaults.colors(focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent))
        tokens(if (zh) SenseCopy.zhWordTokens else SenseCopy.wordTokens) { tpl += it }
    }
    Txt(tr("{所有例句} 是例句放的位置（沒寫就放在最後）。值是空的時候，旁邊的括號或 ** 也會一起拿掉。點下面的名字可以加到最後面。"), ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
    SectionTitle(tr("每個例句"))
    Group {
        val fEx = remember { androidx.compose.ui.focus.FocusRequester() }
        TextField(ex, { ex = it }, Modifier.fillMaxWidth().heightIn(min = 80.dp).focusRequester(fEx), textStyle = mono,
            trailingIcon = { ClearIcon(ex, { ex = it }, fEx) },
            colors = TextFieldDefaults.colors(focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent))
        tokens(if (zh) SenseCopy.zhExTokens else SenseCopy.exTokens) { ex += it }
        RowDivider()
        MenuRow(tr("例句跟例句中間"), SenseCopy.seps[sep.coerceIn(0, SenseCopy.seps.size - 1)], SenseCopy.seps.mapIndexed { i, n -> i to n }) { sep = it }
    }
    Txt((if (zh) tr("{羅馬字} 和 {例句羅馬字} 跟著上面選的拼音或注音；也可以直接用 {拼音}、{注音}。{英文} 是英文解釋（用 ; 分開），{英文列表} 是一行一個、有編號。")
        else tr("{羅馬字} 和 {例句羅馬字} 跟著設定裡選的羅馬字；也可以直接用 {皓羅}、{台羅}、{白話字}。")) + tr("Discord 看得懂 **粗體**、*斜體*、## 標題、> 引用、- 清單、-# 小字。"),
        ff(FF.Footnote), T.muted, Modifier.padding(horizontal = 4.dp))
    SectionTitle(tr("預覽"))
    Group {
        val preview: String? = run {
            val z = Store.zh; val d = Store.dict
            if (zh && z != null) {
                val s = Store.savedSenses.firstOrNull { Lang.isZhKey(it.key) && Lang.charOf(it.key) == null }
                    ?: z.entries.firstOrNull { it.h == "吃飯" }?.let { SavedSense(it.k, 0) }
                s?.let { SenseCopy.zhText(z, it.key, it.sense, Prefs.zhRom.value, Prefs.zhPlace.value, tpl, ex, sep) }
            } else if (!zh && d != null) {
                val s = Store.savedSenses.firstOrNull { !Lang.isZhKey(it.key) } ?: listOf("食飯", "食", "行").firstNotNullOfOrNull { h -> d.raw.defs.m.keys.firstOrNull { Dict.hanOf(it) == h } }?.let { SavedSense(it, 0) }
                s?.let { SenseCopy.text(d, it.key, it.sense, rom, place, tpl, ex, sep) }
            } else null
        }
        Txt(preview ?: "詞典載入中…", mono, if (preview == null) T.muted else T.glyph, Modifier.fillMaxWidth().padding(14.dp))
    }
}

/** the same editor as a page of its own */
@Composable
fun SenseCopySettingsPage(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("複製意思的格式") + (if (Store.isZh) "（華語）" else "（台語）"), onBack, settings = false)
        Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            SenseCopyEditor(Store.isZh)
            Spacer(Modifier.height(40.dp))
        }
    }
}

@Composable
private fun Group(content: @Composable ColumnScope.() -> Unit) = ListCard(content = content)

@Composable
private fun SwitchRow(title: String, pref: Pref<Boolean>, enabled: Boolean = true) {
    Row(Modifier.fillMaxWidth().clickable(enabled = enabled) { pref.value = !pref.value }.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Txt(title, ff(FF.Body), if (enabled) T.glyph else T.muted, modifier = Modifier.weight(1f))
        Switch(pref.value, { pref.value = it }, enabled = enabled, colors = SwitchDefaults.colors(checkedTrackColor = T.btnEdge, checkedThumbColor = T.btnInk))
    }
}

@Composable
fun <V> MenuRow(title: String, current: String, options: List<Pair<V, String>>, onPick: (V) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.fillMaxWidth().clickable { open = true }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(title, ff(FF.Body), modifier = Modifier.weight(1f))
            Txt(current, ff(FF.Body), T.greenInk)
            Icon(Icons.Rounded.UnfoldMore, null, tint = T.muted, modifier = Modifier.size(18.dp))
        }
        DropdownMenu(open, { open = false }, containerColor = T.fn) {
            for ((v, name) in options) DropdownMenuItem(text = { Text(name, color = if (name == current) T.greenInk else T.glyph) }, onClick = { onPick(v); open = false })
        }
    }
}

@Composable
private fun StepRow(title: String, pref: Pref<Int>, min: Int, max: Int, step: Int) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Txt(title, ff(FF.Body), modifier = Modifier.weight(1f))
        IconButton(onClick = { pref.value = maxOf(min, pref.value - step) }, enabled = pref.value > min) { Icon(Icons.Rounded.Remove, tr("少"), tint = T.glyph) }
        IconButton(onClick = { pref.value = minOf(max, pref.value + step) }, enabled = pref.value < max) { Icon(Icons.Rounded.Add, tr("多"), tint = T.glyph) }
    }
}

@Composable
private fun ActionRow(title: String, danger: Boolean = false, onClick: () -> Unit) {
    Txt(title, ff(FF.Body), if (danger) Color(0xFFFF6B6B) else T.greenInk, Modifier.fillMaxWidth().clickable(onClick = onClick).padding(14.dp))
}

@Composable
private fun InfoRow(title: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(14.dp)) { Txt(title, ff(FF.Body), modifier = Modifier.weight(1f)); Txt(value, ff(FF.Body), T.muted) }
}

@Composable
private fun Credit(what: String, who: String) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Txt(what, ff(FF.Caption), T.muted)
        Txt(who, ff(FF.Footnote), T.glyph)
    }
}
