package com.unoki99.fangfang

// The app's screens, from the top: the theme, the tabs, the first-time language choice. The same code makes the
// Android app (MainActivity) and the Windows app (windows/, Main.kt): nothing here is Android's own.

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.ui.Text
import com.unoki99.fangfang.ui.Icon
import com.unoki99.fangfang.ui.*
// (the app's own switch, like the iPhone's, not Material's)
import com.unoki99.fangfang.ui.Switch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun App() {
    // (a dictionary made by an older version of the app: made again, with what's new)
    LaunchedEffect(Unit) { DictInstaller.updateOutdated() }
    val theme = Prefs.theme.value
    // the theme's colours are read while drawing: set it first, then draw everything again
    key(theme) {
        T.syncEngine()
        val scheme = darkColorScheme(primary = T.btnInk, onPrimary = T.bg, background = T.bg, surface = T.fn, onSurface = T.glyph,
            onBackground = T.glyph, surfaceVariant = T.fn, onSurfaceVariant = T.muted, secondary = T.oliveInk, outline = T.fnEdge,
            // (menus, dialogs and sheets: the theme's own panel colour, not Material's purple-grey)
            surfaceContainerLowest = T.bg, surfaceContainerLow = T.fn, surfaceContainer = T.fn, surfaceContainerHigh = T.fn,
            surfaceContainerHighest = T.fn, surfaceBright = T.key, surfaceDim = T.bg, outlineVariant = T.fnEdge)
        // (rounder corners everywhere, as on the iPhone: menus, text fields, dialogs)
        val shapes = Shapes(extraSmall = RoundedCornerShape(12.dp), small = RoundedCornerShape(14.dp), medium = RoundedCornerShape(18.dp),
            large = RoundedCornerShape(24.dp), extraLarge = RoundedCornerShape(30.dp))
        val base = LocalDensity.current
        val factor = TextSize.factor(Prefs.textSize.value)
        CompositionLocalProvider(LocalDensity provides Density(base.density, base.fontScale * factor)) {
            MaterialTheme(colorScheme = scheme, shapes = shapes) {
                // (a press dims a little instead of Android's ripple)
                CompositionLocalProvider(LocalRippleConfiguration provides null, androidx.compose.foundation.LocalIndication provides PressDim,
                    // (a mouse doesn't need the room a finger does around small buttons)
                    LocalMinimumInteractiveComponentSize provides if (Desk.on) 30.dp else LocalMinimumInteractiveComponentSize.current) {
                    ProvideTextStyle(TextStyle(fontFamily = AppTheme.of(theme).fontFamily, color = T.glyph)) {
                        // (the loading screen over it while it opens: Launch.kt)
                        LaunchCover { HelpHost { Root() } }
                    }
                }
            }
        }
    }
}

@Composable
private fun Root() {
    LaunchedEffect(Unit) { Store.load() }
    // (設定 closed: it opens on its first page next time)
    LaunchedEffect(UI.settingsOpen) { if (!UI.settingsOpen) Kept.map.remove("settings.page") }
    // a place or tone colours chosen: the dictionary is needed (local readings, word classes)
    val place = Prefs.place.value; val tones = Prefs.toneSys.value; val rom = Prefs.rom.value
    LaunchedEffect(place, tones, Prefs.toneMarks.value, Prefs.hongimTone1.value, Prefs.hongimTone1Space.value, Prefs.hongimSpaceAll.value, Prefs.hongimLightKeep.value) {
        if (place >= 0 || tones != 0) Store.loadDict()
        if (Store.loaded) { WidgetBridge.writeState(); WidgetBridge.rebuildIfNeeded() }
    }
    LaunchedEffect(rom) { if (Store.loaded) WidgetBridge.writeState() }
    // (coming back to the app: the backup folder read again — in MainActivity.onResume, and the Windows window's focus)

    AppBackground {
        if (!Store.loaded) {
            Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
                if (Store.loadError == null) CircularProgressIndicator(color = T.greenInk)
                Spacer(Modifier.height(14.dp))
                Txt(Store.loadError ?: Store.loadStep, ff(FF.Body), T.muted)
                if (Store.loadError == null) {
                    Spacer(Modifier.height(10.dp))
                    LinearProgressIndicator(progress = { Store.loadProgress }, modifier = Modifier.width(220.dp), color = T.greenInk, trackColor = T.fn)
                    Spacer(Modifier.height(8.dp))
                    Txt(tr("{0}%", Math.round(Store.loadProgress * 100)), ff(FF.Footnote), T.muted)
                }
            }
        } else {
            Tabs()
            // no 台語 data yet: install it here
            TaigiMissingOverlay()
        }
    }
    Store.zhError?.let { e ->
        AlertDialog(onDismissRequest = { Store.zhError = null }, containerColor = T.fn,
            title = { Txt(tr("詞典"), ff(FF.Headline)) }, text = { Txt(e, ff(FF.Body)) },
            confirmButton = { TextButton(onClick = { Store.zhError = null }) { Text(tr("好"), color = T.btnInk) } })
    }
    Store.speechHint?.let { e ->
        AlertDialog(onDismissRequest = { Store.speechHint = null }, containerColor = T.fn,
            title = { Txt(tr("粵語的語音"), ff(FF.Headline)) }, text = { Txt(e, ff(FF.Body)) },
            confirmButton = { TextButton(onClick = { Store.speechHint = null }) { Text(tr("好"), color = T.btnInk) } })
    }
    UI.practice?.let { PracticeHost(it) }
    if (UI.radioOpen) RadioScreen()
    if (UI.settingsOpen) SettingsScreen()
    // 卡拉 OK's microphones (收麥克風, 當麥克風, 點歌)
    KaraokePages()
    if (UI.profileOpen) { BackHandler { UI.profileOpen = false }; ProfileScreen { UI.profileOpen = false } }
    // 語法課程, 終極測驗, 聽力測驗, 程度, 成就
    CourseHost()
    // (the course read before it's asked for: the first sentence shown waited for it)
    LaunchedEffect(Store.lang) { kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { com.unoki99.fangfang.engine.GrammarCourse.points(Store.lang) } }
    Sheets()
    // the very first time: which language to learn (later: 設定 → 語言). Not asked of someone who used the app
    // before this question was added.
    if (Store.loaded && !Prefs.pickedLanguage.value) {
        if (Store.seenCount > 0 || Prefs.lang.value != 0) SideEffect { Prefs.pickedLanguage.value = true }
        else LanguageWelcome { l -> Store.setLanguage(l); Prefs.pickedLanguage.value = true }
    }
    // 使用者: there's always one; who's using the app comes first of all
    if (Store.loaded && Profiles.needsFirst) ProfileFirst()
}

private class TabItem(val value: Int, val title: String, val icon: ImageVector, val on: ImageVector)

@Composable
private fun Tabs() {
    // order: 新詞 不熟 詞典 認識 轉換
    val items = listOf(
        TabItem(0, "新詞", Icons.Outlined.Layers, Icons.Rounded.Layers),
        TabItem(1, "不熟", Icons.Outlined.HelpOutline, Icons.Rounded.Help),
        TabItem(4, "詞典", Icons.Outlined.MenuBook, Icons.Rounded.MenuBook),
        TabItem(2, "認識", Icons.Outlined.CheckCircle, Icons.Rounded.CheckCircle),
        TabItem(3, "轉換", Icons.Outlined.SwapHoriz, Icons.Rounded.SwapHoriz),
    )
    Column(Modifier.fillMaxSize().imePadding()) {
        Box(Modifier.weight(1f)) {
            val tab = UI.tab
            // 台語 ⇄ 華語 ⇄ 粵語: every page starts again with the other deck
            val zh = Store.lang
            val lv = Store.listVersion
            // (another user: every page starts again too)
            val pv = Profiles.version
            LaunchedEffect(zh, pv) { for (t in UI.tabs) t.stack.clear() }
            key(tab, zh, lv, Prefs.uiLanguage.value, pv) { StackHost(UI.tabs[tab]) {
                when (tab) {
                    0 -> NewDeckTab()
                    1 -> UnknownTab()
                    2 -> KnownTab()
                    3 -> ConverterTab()
                    else -> DictionaryTab()
                }
            } }
        }
        // (the tabs on a glass capsule, as on the iPhone)
        if (!(UI.hideTabs && UI.tab == 0)) Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            GlassTabBar(items.map { it ->
                val on = UI.tab == it.value
                GlassTab(tr(it.title), if (on) it.on else it.icon, on) { if (on) UI.tabs[it.value].stack.clear() else UI.tab = it.value }
            })
        }
    }
}

/** the very first time the app opens: the app's language and each language's spelling, then which language to learn
 *  first; its dictionary is downloaded and made then (the app has none built in). Changed later in 設定. */
@Composable
private fun LanguageWelcome(pick: (Int) -> Unit) {
    BackHandler { }
    var step by remember { mutableStateOf(0) }
    var installing by remember { mutableStateOf<Int?>(null) }
    // made: into the app, in that language
    val v = DictInstaller.version
    LaunchedEffect(v, installing) {
        val l = installing ?: return@LaunchedEffect
        val p = DictPack.of(l) ?: return@LaunchedEffect
        if (DataFiles.has(p.outputs.first())) pick(l)
    }
    fun choose(l: Int) {
        val p = DictPack.of(l)
        if (p == null || DataFiles.has(p.outputs.first())) { pick(l); return }
        installing = l
        if (DictInstaller.state(p) !is InstallState.Working) DictInstaller.install(p)
    }
    AppBackground {
        val l = installing
        if (l != null) {
            Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()), verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally) {
                InstallPanel(l, onSkip = { pick(l) }, onBack = { installing = null })
            }
        } else if (step < SETUP_STEPS) {
            // the steps before choosing the language (the same as the iPhone app's): 0 the app's language and 正體 /
            // 簡體; 1 the meanings and each language's spelling; 2 each language's 腔口 / reading; 3 tone colours and 方音
            fun meaningsEnglish(en: Boolean) { Prefs.zhEnglish.value = en; Prefs.twEnglish.value = en; Prefs.hakEnglish.value = en }
            LaunchedEffect(Unit) { if (Prefs.uiLanguage.value == 1) meaningsEnglish(true) }
            Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(22.dp, Alignment.CenterVertically), horizontalAlignment = Alignment.CenterHorizontally) {
                Row(Modifier.widthIn(max = 520.dp).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    if (step > 0) TextButton(onClick = { step -= 1 }) { Text(tr("上一步"), color = T.muted) }
                    Spacer(Modifier.weight(1f))
                    Txt("${step + 1}／${SETUP_STEPS + 1}", ff(FF.Caption), T.muted)
                }
                Txt(tr("方方詞卡"), ff(FF.LargeTitle, FontWeight.Bold), T.glyph)
                Column(Modifier.widthIn(max = 520.dp).clip(RoundedCornerShape(22.dp)).background(T.fn.copy(alpha = 0.8f))
                    .border(1.5.dp, T.fnEdge, RoundedCornerShape(22.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    when (step) {
                        0 -> {
                            SetupHeading(tr("介面語言"), tr("按鈕與選單"))
                            Segmented(listOf(0 to "正體中文", 2 to "简体中文", 1 to "English"), Prefs.uiLanguage.value, { Prefs.uiLanguage.value = it; meaningsEnglish(it == 1) })
                            SetupHeading(tr("字形"), tr("華語、粵語、日語的漢字"))
                            Segmented(listOf(false to tr("正體字"), true to tr("簡體字")), Prefs.simplified.value, { Prefs.simplified.value = it; Store.simplifiedChanged() })
                        }
                        1 -> {
                            SetupHeading(tr("解釋語言"), tr("優先顯示的解釋"))
                            Segmented(listOf(false to tr("中文"), true to tr("英文")), Prefs.zhEnglish.value, { meaningsEnglish(it) })
                            SetupHeading(tr("拼寫"), tr("各語言的標音方式"))
                            Spelling(0, Prefs.rom, listOf("皓羅", "台羅", "白話字", "方音"))
                            Spelling(1, Prefs.mandRom, listOf("拼音", "注音"))
                            Spelling(2, Prefs.yueRom, listOf("粵拼", "耶魯"))
                            Spelling(3, Prefs.hakRom, listOf("拼音", "注音"))
                            Spelling(4, Prefs.jaRom, listOf("羅馬字", "假名"))
                            Spelling(5, Prefs.svRom, listOf("詞素", "不顯示"))
                            Spelling(6, Prefs.enRom, listOf("英式＋美式", "美式", "英式", "不顯示"))
                        }
                        2 -> {
                            SetupHeading(tr("讀音地區"), tr("「通行」為教育部辭典讀音"))
                            val place = Prefs.place.value
                            SetupMenu(0, if (place in PLACE_NAMES.indices) tr(PLACE_NAMES[place]) else tr("通行"), listOf(-1 to tr("通行")) + PLACE_NAMES.mapIndexed { i, p -> i to tr(p) }) { Prefs.place.value = it }
                            Spelling(1, Prefs.zhPlace, listOf("臺灣", "大陸"))
                            SetupMenu(3, tr(com.unoki99.fangfang.engine.Lang.hakAccents.getOrElse(Prefs.hakAccent.value) { "四縣" }),
                                com.unoki99.fangfang.engine.Lang.hakAccents.mapIndexed { i, p -> i to tr(p) }) { Prefs.hakAccent.value = it }
                        }
                        else -> {
                            SetupHeading(tr("聲調顏色"), tr("依聲調上色"))
                            Segmented(listOf(0 to tr("關"), 7 to tr("七聲"), 5 to tr("五聲")), Prefs.toneSys.value, { Prefs.toneSys.value = it })
                            SetupHeading(tr("方音"))
                            SetupSwitch(tr("標示第一聲（ˉ）"), Prefs.hongimTone1)
                            SetupSwitch(tr("第一聲留空格"), Prefs.hongimTone1Space, enabled = !Prefs.hongimTone1.value)
                            SetupSwitch(tr("音節間空一格"), Prefs.hongimSpaceAll)
                            SetupSwitch(tr("輕聲保留調號"), Prefs.hongimLightKeep)
                            // (what it looks like: 食飯, 一寡; read again whenever one of them changes)
                            Prefs.hongimTone1.value; Prefs.hongimTone1Space.value; Prefs.hongimSpaceAll.value; Prefs.hongimLightKeep.value
                            val e = com.unoki99.fangfang.engine.EngineSettings
                            val sample = e.hongim("ㄐㄧㄚㆷ˙ㄅㆭ˫") + "　" + e.hongim("ㄐㄧㆵ˙") + (if (Prefs.hongimSpaceAll.value) " " else "") + e.hongimLight("ㄍㄨㄚˋ")
                            Txt(tr("例：") + sample, ff(FF.Title3), T.purpleInk)
                        }
                    }
                }
                ProminentButton(onClick = { step += 1 }, modifier = Modifier.widthIn(min = 240.dp)) { Text(tr("下一步")) }
                Txt(tr("之後可在設定更改"), ff(FF.Caption), T.muted)
            }
        } else {
            Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterVertically), horizontalAlignment = Alignment.CenterHorizontally) {
                Row(Modifier.widthIn(max = 520.dp).fillMaxWidth()) {
                    TextButton(onClick = { step = SETUP_STEPS - 1 }) { Text(tr("上一步"), color = T.muted) }
                }
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Txt(tr("方方詞卡"), ff(FF.LargeTitle, FontWeight.Bold), T.glyph)
                    Txt(tr("選擇學習語言"), ff(FF.Title3), T.muted)
                }
                Column(Modifier.widthIn(max = 520.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    for (n in 0..4) {
                        val (fill, edge, ink) = langColors(n)
                        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(fill).border(2.dp, edge, RoundedCornerShape(22.dp))
                            .clickable { choose(n) }.padding(18.dp), verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                            Box(Modifier.size(70.dp).clip(CircleShape).background(edge.copy(alpha = 0.35f)), contentAlignment = Alignment.Center) {
                                Txt(listOf("台", "華", "粵", "客", "日")[n], sz(44f, FontWeight.Bold), ink)
                            }
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Txt(listOf("台語", "華語", "粵語", "客語", "日語")[n], ff(FF.Title2, FontWeight.Bold), ink)
                                    Txt(listOf("Taiwanese", "Mandarin", "Cantonese", "Hakka", "Japanese")[n], ff(FF.Subheadline), ink.copy(alpha = 0.8f))
                                }
                                Txt(tr(listOf("教育部《臺灣台語常用詞辭典》的詞，皓羅、台羅、白話字或方音", "《兩岸常用詞典》的詞，HSK／TOCFL，拼音或注音",
                                    "CC-Canto、CC-CEDICT 和 rime-cantonese 的詞，粵拼或耶魯拼音", "教育部《臺灣客語辭典》的詞，六個腔，拼音或注音",
                                    "JMdict 和 KANJIDIC2 的詞和漢字，假名或羅馬字")[n]), ff(FF.Footnote), T.glyph.copy(alpha = 0.85f))
                            }
                            Icon(Icons.Rounded.ChevronRight, null, tint = ink.copy(alpha = 0.7f))
                        }
                    }
                }
                Txt(tr("將下載該語言的詞典"),
                    ff(FF.Footnote), T.muted, Modifier.widthIn(max = 520.dp))
            }
        }
    }
}

private const val SETUP_STEPS = 4

@Composable
private fun SetupHeading(t: String, note: String? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Txt(t, ff(FF.Headline), T.glyph)
        if (note != null) Txt(note, ff(FF.Caption), T.muted)
    }
}

@Composable
private fun SetupSwitch(t: String, pref: Pref<Boolean>, enabled: Boolean = true) {
    Row(Modifier.fillMaxWidth().clickable(enabled = enabled) { pref.value = !pref.value }, verticalAlignment = Alignment.CenterVertically) {
        Txt(t, ff(FF.Body), if (enabled) T.glyph else T.muted, Modifier.weight(1f))
        Switch(pref.value, { pref.value = it }, enabled = enabled, colors = SwitchDefaults.colors(checkedTrackColor = T.btnEdge, checkedThumbColor = T.btnInk))
    }
}

/** one language's 腔口, as a menu */
@Composable
private fun <V> SetupMenu(l: Int, current: String, options: List<Pair<V, String>>, onPick: (V) -> Unit) {
    val (_, _, ink) = langColors(l)
    var open by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Txt(tr(listOf("台語", "華語", "粵語", "客語", "日語", "瑞典語", "英語")[l]), ff(FF.Subheadline, FontWeight.Bold), ink, Modifier.width(64.dp))
        Box(Modifier.weight(1f)) {
            SoftButton({ open = true }, Modifier.fillMaxWidth()) { Text(current) }
            DropdownMenu(open, { open = false }, containerColor = T.fn) {
                for ((v, n) in options) DropdownMenuItem(text = { Text(n, color = T.glyph) }, onClick = { onPick(v); open = false })
            }
        }
    }
}

/** one language's spelling, on the first screen */
@Composable
private fun Spelling(l: Int, pref: Pref<Int>, names: List<String>) {
    val (_, _, ink) = langColors(l)
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Txt(tr(listOf("台語", "華語", "粵語", "客語", "日語", "瑞典語", "英語")[l]), ff(FF.Subheadline, FontWeight.Bold), ink, Modifier.width(64.dp))
        Box(Modifier.weight(1f)) {
            Segmented(names.indices.map { it to tr(names[it]) }, pref.value.coerceIn(0, names.size - 1), { pref.value = it })
        }
    }
}
