package com.unoki99.fangfang

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import com.unoki99.fangfang.engine.EngineSettings
import com.unoki99.fangfang.engine.KeyValue
import kotlin.reflect.KProperty

/** one setting: a Compose state (screens redraw when it changes), saved in the app's preferences */
class Pref<T>(private val key: String, private val default: T) {
    private var state: MutableState<T>? = null
    var onChange: ((T) -> Unit)? = null

    @Suppress("UNCHECKED_CAST")
    fun bind(sp: SharedPreferences) {
        val v: T = when (default) {
            is Int -> sp.getInt(key, default) as T
            is Boolean -> sp.getBoolean(key, default) as T
            is Float -> sp.getFloat(key, default) as T
            is String -> (sp.getString(key, default) ?: default) as T
            else -> default
        }
        state = mutableStateOf(v)
    }

    var value: T
        get() = state?.value ?: default
        set(v) {
            if (state?.value == v) return
            state?.value = v
            val e = Prefs.sp.edit()
            when (v) {
                is Int -> e.putInt(key, v)
                is Boolean -> e.putBoolean(key, v)
                is Float -> e.putFloat(key, v)
                is String -> e.putString(key, v)
            }
            e.apply()
            onChange?.invoke(v)
        }

    /** 使用者 (Profiles): the setting's key; set from a saved value; back to its default */
    val prefKey: String get() = key
    @Suppress("UNCHECKED_CAST")
    fun put(v: Any?) {
        val x: Any? = when (default) {
            is Int -> (v as? Number)?.toInt()
            is Boolean -> v as? Boolean
            is Float -> (v as? Number)?.toFloat()
            is String -> v as? String
            else -> null
        }
        value = (x ?: default) as T
    }
    fun reset() { value = default }

    operator fun getValue(thisRef: Any?, property: KProperty<*>): T = value
    operator fun setValue(thisRef: Any?, property: KProperty<*>, v: T) { value = v }
}

object Prefs : KeyValue {
    lateinit var sp: SharedPreferences
        private set

    val rom = Pref("rom", 0)
    val place = Pref("place", -1)
    val toneSys = Pref("toneColors", 0)
    val toneMarks = Pref("toneMarksSandhi", false)
    /** 設定 → 語言與讀音 → 台語: 方音's first-tone mark (ˉ) written or left out */
    val hongimTone1 = Pref("hongimTone1", true)
    /** …and, left out, a space in its place */
    val hongimTone1Space = Pref("hongimTone1Space", false)
    val hongimSpaceAll = Pref("hongimSpaceAll", false)
    val hongimLightKeep = Pref("hongimLightKeep", true)
    val toneGlow = Pref("toneGlow", true)
    val hideMeaning = Pref("hideMeaning", false)
    val autoPlay = Pref("autoPlay", false)
    /** 新卡片自動播放: how many times a new card's sound plays */
    val autoPlayTimes = Pref("autoPlayTimes", 1)
    val volume = Pref("volume", 0.8f)
    /** 電台 音量: the radio's own loudness (0…1), on top of the device's volume */
    val radioVolume = Pref("radioVolume", 1f)
    val goal = Pref("goal", 3)
    val sessionSize = Pref("sessionSize", 10)
    val audioBase = Pref("audioBase", "https://unoki99.github.io/fangfang/")
    val theme = Pref("appTheme", "night")
    /** 設定 → 指到的字放大: tappable words swell when pressed (off = they don't) */
    val swellAnim = Pref("swellOn", true)
    val widgetBG = Pref("widgetBG", 0.45f)
    val textSize = Pref("textSize", 0)
    /** 介面大小 (Windows only: Desk.zooms) */
    val deskZoom = Pref("deskZoom", com.unoki99.fangfang.ui.Desk.USUAL)
    val syncDevices = Pref("syncDevices", true)
    val topic = Pref("topic", -1)
    val dictTab = Pref("dictTab", 0)
    val lookupQuery = Pref("lookupQuery", "")
    val pronQuery = Pref("pronQuery", "")
    val convText = Pref("ff-text", "")
    val latin = Pref("ff-latin", "auto")
    /** 轉換: after choosing a reading, choose which 腔口's way of saying it too */
    val convAnyPlace = Pref("convAnyPlace", false)
    val swaps = Pref("ff-swaps", "")
    val swapOff = Pref("ff-swap-off", "")
    val compareA = Pref("compareA", "")
    val compareB = Pref("compareB", "")
    val backupFolder = Pref("backupFolder", "")
    val lastBackup = Pref("lastBackupMs", "")
    val deviceId = Pref("deviceId", "")
    // 華語 mode
    /** 0 = 台語, 1 = 華語 */
    val lang = Pref("lang", 0)
    /** the first time: the language to learn was chosen */
    val pickedLanguage = Pref("pickedLanguage", false)
    /** 華語 reading: 0 拼音, 1 注音 */
    val zhRom = Pref("zhRom", 0)
    /** 華語 reading of: 0 臺灣, 1 大陸 */
    val zhPlace = Pref("zhPlace", 0)
    /** the word list the 華語 cards follow: 0 HSK 3.0, 1 TOCFL */
    val zhList = Pref("zhList", 0)
    val zhTopic = Pref("zhTopic", -1)
    val zhDictTab = Pref("zhDictTab", 0)
    val zhLookupQuery = Pref("zhLookupQuery", "")
    val zhConvText = Pref("zhConvText", "")
    // 詞典
    val wordGap = Pref("wordGap", true)
    /** 標出不熟的語法: the course's structures you don't know, marked in the dictionary's sentences */
    val courseMarks = Pref("courseMarks", true)
    /** 我的進度: the videos and the time of one language ("": all) */
    val videoLang = Pref("videoLang", "")
    /** 每天的影片: each video's link shown */
    val videoLinks = Pref("videoLinks", false)
    /** 詞典: the lists as boxes, two words to a row */
    val entryBoxes = Pref("entryBoxes", false)
    val imeOn = Pref("imeOn", false)
    val imeCJ = Pref("imeCJ", true)
    val imeWB = Pref("imeWB", false)
    val imeLiu = Pref("imeLiu", false)
    // 複製意思 (the layout) and 選擇複製 (轉換)
    val copyTpl = Pref("senseCopyTpl", com.unoki99.fangfang.engine.SenseCopy.presets[0].tpl)
    val copyEx = Pref("senseCopyExTpl", com.unoki99.fangfang.engine.SenseCopy.presets[0].ex)
    val copySep = Pref("senseCopySep", 0)
    /** 選擇複製: which of 漢字 / 羅馬字 / 方音 are copied, the Discord style of each, and what goes in front */
    val copyOn = listOf(Pref("copyHan", true), Pref("copyRom", true), Pref("copyZy", true))
    val copyStyle = listOf(Pref("copyStyleHan", 0), Pref("copyStyleRom", 0), Pref("copyStyleZy", 0))
    val copyPreText = listOf(Pref("copyPreHan", ""), Pref("copyPreRom", ""), Pref("copyPreZy", ""))
    val copyGap = Pref("copyGap", true)
    val memoryPairs = Pref("memoryPairs", 6)
    // 練習範圍 (-1 = all of 不熟), for 台語 and 華語
    val practiceTw = Pref("practiceTopic.tw", -1)
    val practiceZh = Pref("practiceTopic.zh", -1)
    /** 練習範圍 for each language on its own ("0:5;1:3"; empty: from practiceTw / practiceZh above), and the 影片詞組
     *  or own scope chosen instead ({"1": "yt:abc"} / {"1": "folder:name"}), the same as the iPhone app */
    val practiceByLang = Pref("practiceTopicByLang", "")
    val practiceGroups = Pref("practiceGroups", "")
    // 華語: the main explanation on cards and lists (false 華語, true English)
    val zhEnglish = Pref("zhMainEnglish", false)
    /** …of which two languages: 0 中文 and English, 1 中文 and Swedish, 2 Swedish and English (zhEnglish: the second first) */
    val zhMeaningPair = Pref("zhMeaningPair", 0)
    /** the cards don't show the reading until you tap them */
    val hideReading = Pref("hideReading", false)
    /** 寫字題 in 開始練習 and 本週學習: write the whole word */
    val practiceWrite = Pref("practiceWrite", true)
    /** the themes' backgrounds and the potions move (off: less power) */
    val themeMotion = Pref("themeMotion", true)
    /** 省電動畫: the background drawn 12 times a second instead of 30 */
    val motionSaver = Pref("themeMotionSaver", false)
    /** 華語's own copy layout */
    val zhCopyTpl = Pref("zh.senseCopyTpl", com.unoki99.fangfang.engine.SenseCopy.zhPresets[0].tpl)
    val zhCopyEx = Pref("zh.senseCopyExTpl", com.unoki99.fangfang.engine.SenseCopy.zhPresets[0].ex)
    val zhCopySep = Pref("zh.senseCopySep", com.unoki99.fangfang.engine.SenseCopy.zhPresets[0].sep)
    // 手寫練習
    val handTrace = Pref("handwritingTrace", false)
    val handList = Pref("handwritingList", "scope")
    val handShuffle = Pref("handwritingShuffle", false)
    val handOwn = Pref("handwritingOwn", "")
    /** 自由寫字: the squares' size (dp) and the sentence typed */
    val freeCell = Pref("freeWritingCell", 90f)
    /** 鎖定畫面的詞: on / off, and which words ("" the 練習範圍, "unknown" all of 不熟) */
    val lockWord = Pref("lockWordOn", false)
    /** 電台: 我的電台 (JSON), and whether the starter stations were put in once */
    val radioStations = Pref("radioStations", "")
    val radioStarted = Pref("radioStarted", false)
    /** 瑞典語's and 英語's stations (added later, on a computer) given once to a list made before */
    val radioStartedSvEn = Pref("radioStartedSvEn", false)
    /** 電台鬧鐘: on / off, the time (minutes after midnight), the station; 我的歌 (JSON) */
    val radioAlarmOn = Pref("radioAlarmOn", false)
    val radioAlarmTime = Pref("radioAlarmTime", 7 * 60)
    val radioAlarmStation = Pref("radioAlarmStation", "")
    val savedSongs = Pref("savedSongs", "")
    /** 歌詞: each line's reading under it, on or off (off: lighter on memory) */
    val lyricsReadings = Pref("lyricsReadings", true)
    /** 歌詞 that follow the song: the word being sung 1 grows, 2 lights up */
    val lyricsWord = Pref("lyricsWord", 1)
    /** 浮動歌詞 (Windows): the letters' size, and the reading under the line on or off */
    val lyricsFloatSize = Pref("lyricsFloatSize", 24f)
    val lyricsFloatReadings = Pref("lyricsFloatReadings", true)
    /** …and its width (dp) */
    val lyricsFloatWidth = Pref("lyricsFloatWidth", 640f)
    /** …and its word being sung: 1 grows, 2 lights up (the others a little dim), as 卡拉 OK's */
    val lyricsFloatWord = Pref("lyricsFloatWord", 2)
    /** 卡拉 OK: the letters' size, and the reading under the line */
    val karaokeSize = Pref("karaokeSize", 48f)
    val karaokeReadings = Pref("karaokeReadings", false)
    /** 卡拉 OK: the word being sung 0 as it is, 1 grows, 2 lights up (the standard) */
    val karaokeWord = Pref("karaokeWord", 2)
    /** 卡拉 OK (日語 with readings): each word's reading under it (true), or under the whole line */
    val karaokeSpaced = Pref("karaokeSpaced", true)
    /** 卡拉 OK's microphone (this device as one): its volume (0…2) and echo (0…1) */
    val micVolume = Pref("micVolume", 1f)
    val micEcho = Pref("micEcho", 0.3f)
    /** 跳跳球: a ball hopping onto each syllable of the line being sung, lead seconds ahead of it */
    val lyricsBall = Pref("lyricsBall", false)
    val lyricsBallLead = Pref("lyricsBallLead", 0.3f)
    /** 歌的語言: songs tagged with the language they're sung in (JSON: song → 0 台語, 1 華語, 2 粵語, 3 客語) */
    val songLanguages = Pref("songLanguages", "")
    val lockSource = Pref("lockWordSource", "")
    val freeText = Pref("freeWritingText", "")
    /** 四字格手寫: which ones (common 成語, all 成語, the 練習範圍's four-character words), how many a round, the reading shown */
    val idiomSource = Pref("idiomSource", "mine")
    val idiomCount = Pref("idiomCount", 10)
    val idiomReading = Pref("idiomReading", true)
    /** how big the writing square is (dp); 格子大小 changes it, the shadow follows */
    val handPad = Pref("handwritingPadSize", 380f)
    /** how much a stylus's pressure changes the thickness (0 = not at all, 1.5 = a lot) */
    val handPressure = Pref("handwritingPressure", 0.6f)
    /** the writing in the rainbow instead of the dark ink */
    val handRainbow = Pref("handwritingRainbow", false)
    /** 筆的顏色: a colour of the tone colours' grid (0xRRGGBB); 0 = the dark ink */
    val handInk = Pref("handwritingInkColor", 0)
    /** 手寫練習's font: 0 文楷, 1 芫荽 */
    val handFont = Pref("handwritingFont", 0)
    /** how thick the pen is (dp) */
    val handWidth = Pref("handwritingPenWidth", 9f)
    /** a phone on its side, 新詞: the ✕ ↺ ✓ buttons shown */
    val sidewaysButtons = Pref("sidewaysButtons", false)
    /** 介面語言: 0 正體中文, 1 English, 2 简体中文 */
    val uiLanguage = Pref("uiLanguage", 0)
    /** 筆跡延遲: how many seconds after the pen the writing shows up (0 = right away) */
    val handDelay = Pref("handwritingInkDelay", 0f)
    val radicalMode = Pref("radicalMode", 0)
    val zhCompareA = Pref("zhCompareA", "")
    val zhCompareB = Pref("zhCompareB", "")
    /** the colours picked for each tone ("" = the standard ones): "1:ff6b6b,2:…" */
    val toneColorsTw = Pref("toneColorsTw", "")
    val toneColorsZh = Pref("toneColorsZh", "")
    val toneColorsYue = Pref("toneColorsYue", "")
    /** the other spellings kept while one language is shown (zhRom is the one shown: 華語 拼音/注音, 粵語 粵拼/耶魯) */
    val mandRom = Pref("mandRom", 0)
    val yueRom = Pref("yueRom", 0)
    /** 客語: the spelling (0 拼音, 1 注音) and the accent (0 四縣 … 5 南四縣) */
    val hakRom = Pref("hakRom", 0)
    val hakAccent = Pref("hakPlace", 0)
    val toneColorsHak = Pref("toneColorsHak", "")
    /** the one of 華語 / 粵語 used last (read in the background in 台語 mode) */
    val lastZh = Pref("lastZh", 1)
    /** 轉換: 0 轉換, 1 讀音 */
    val convertTab = Pref("convertTab", 0)
    val readingsQuery = Pref("readingsQuery", "學生")
    /** 設定 → 字形: 簡體字 (華語 and 粵語) */
    val simplified = Pref("simplified", false)
    /** 日語: the spelling (0 rōmaji, 1 かな; かな the first time) */
    val jaRom = Pref("jaRom", 1)
    /** 瑞典語: 0 = the morphemes under the word (be-tal-a), 1 = not */
    val svRom = Pref("svRom", 0)
    /** 英語 (the computer version): the reading (0 British + American, 1 American, 2 British, 3 none), which meanings
     *  are shown (英文, 中文, 瑞典文; at least one), the word list (0 常用度, 1 Collins, 2 考試) */
    val enRom = Pref("enRom", 0)
    val enShowEn = Pref("enShowEn", true)
    val enShowZh = Pref("enShowZh", true)
    val enShowSv = Pref("enShowSv", false)
    val enList = Pref("enList", 0)
    /** the word list in effect: 英語's own, else HSK / TOCFL */
    val listNow: Int get() = if (com.unoki99.fangfang.engine.EngineSettings.en) enList.value else zhList.value
    /** 瑞典語: the Chinese meanings guessed from the English ones shown */
    val svGuessZh = Pref("svGuessZh", true)
    /** 瑞典語的意思: 0 中文和英文, 1 只有中文, 2 只有英文 */
    val svMeanings = Pref("svMeanings", 0)
    /** 台語 and 客語: the main explanation on cards and lists (false the dictionary's, true English) */
    val twEnglish = Pref("twMainEnglish", false)
    val hakEnglish = Pref("hakMainEnglish", false)
    /** 日語's colours: kanji, hiragana, katakana, particles, endings (0xRRGGBB; -1 = the standard one) */
    val jaColors = listOf("kanji", "hira", "kata", "particle", "suffix").map { Pref("jaColor.$it", -1) }
    /** 瑞典語's colours (root, second root, prefix, suffix, linking letter, ending; -1 = the standard one) */
    val svColors = listOf("root", "root2", "prefix", "suffix", "link", "ending").map { Pref("svColor.$it", -1) }
    /** 手寫: a small number at the start of each stroke */
    val handNumbers = Pref("handwritingStrokeNumbers", false)
    /** the squares of a 寫字題 (dp): they stay this size, only the slider changes it */
    val handTestPad = Pref("handwritingTestPadSize", 300f)
    /** 遊戲: the best score */
    val fallingBest = Pref("fallingBest", 0)
    /** 數字練習: 0 算數, 1 白還是文; 算數 up to 20 / 100 / 1000 / 10 000 */
    val numbersMode = Pref("numbersMode", 0)
    val numbersLevel = Pref("numbersLevel", 1)
    /** 詞龍: the most words chained; the seconds a turn (0 no limit); 手寫 */
    val dragonBest = Pref("dragonBest", 0)
    val dragonSeconds = Pref("dragonSeconds", 0)
    val dragonHand = Pref("dragonHand", false)
    /** 一起玩 / 詞龍 together: the relay (設定 → 卡片與練習 → 一起玩), my name there, how I answer and how many words */
    val relayServer = Pref("relayServer", "")
    /** Gemini (設定 → 詞典 → Gemini): your own key, turned on, the model */
    val geminiKey = Pref("geminiKey", "")
    val geminiOn = Pref("geminiOn", false)
    val geminiModel = Pref("geminiModel", "")
    /** 設定 → 顏色與外觀 → 按鈕與標示的顏色: the colours chosen (JSON "green.e": "3fae66"…) */
    val customColors = Pref("customColors", "")
    /** 設定 → AI 查詞 → 例句翻成 (the language's English name, as told to the AI) */
    val aiTransLang = Pref("aiTransLang", "")
    /** example sentences translated already (JSON: language + sentence → translation) */
    val aiTransCache = Pref("aiTransCache", "")
    /** the first-run setup is done; the app's icon (0 dark, 1 light) */
    val setupDone = Pref("setupDone", false)
    val appIcon = Pref("appIcon", 0)
    /** 背景照片: how much of it shows, and a number that changes when it's picked again or taken away */
    val bgPhotoAmount = Pref("bgPhotoAmount", 0.5f)
    val bgPhotoVersion = Pref("bgPhotoVersion", 0)
    val coopName = Pref("coopName", "")
    val coopMode = Pref("coopMode", 0)
    val coopRounds = Pref("coopRounds", 5)
    /** 設定 → 詞典 → 字體: 0 the system's, then Kai's fonts (文楷, 芫荽) */
    val dictFont = Pref("dictFontAndroid", 0)
    /** 加一個詞: the spelling the reading is written in (0 皓羅, 1 台羅, 2 白話字, 3 方音), as last picked; -1: the app's own */
    val ownRom = Pref("ownRom", -1)
    /** 歌詞翻譯: shown under the lines; into which language; the translations made (JSON: song|language → source, lines) */
    val lyricsTrans = Pref("lyricsTrans", false)
    val lyricsTransLang = Pref("lyricsTransLang", "English")
    val lyricsTransLines = Pref("lyricsTransLines", "")
    /** the lines of a song sung in another language (JSON: song → line's words → language) */
    val songLineLangs = Pref("songLineLangs", "")
    /** 歌詞對時, 按的時候提早: seconds */
    val lrcReaction = Pref("lrcReactionK", 0.1f)
    /** YouTube 歌詞來源: 0 歌詞資料庫, 1 影片的字幕 */
    val ytLyricSource = Pref("ytLyricSource", 0)
    /** the lyrics page's settings open */
    val lyricsTools = Pref("lyricsTools", false)
    /** 筆記: 字形 (0 as written, 1 繁體, 2 簡體); the highlighter's colour */
    val noteScript = Pref("noteScript", 0)
    val noteMarkColor = Pref("noteMarkColor", 0)
    /** 語法 → 錯誤紀錄 (JSON) */
    val grammarHistory = Pref("grammarHistory", "")
    /** 問號 over the pages: shown, and where (0–1 across and down) */
    val helpButton = Pref("helpButton", true)
    val helpX = Pref("helpX", 1f)
    /** this device in the names of its own minutes (成就) */
    val deviceTag = Pref("deviceTag", "")
    /** 成就: the furthest each has been, and the medals looked at (JSON: "1|known" to a number) */
    val achieveBest = Pref("achieveBest", "")
    val achieveSeen = Pref("achieveSeen", "")
    /** 影片詞清單: when a video's list was cleared (JSON), so the other devices clear it too */
    val videoWordsCleared = Pref("videoWordsCleared", "")
    val helpY = Pref("helpY", 0.8f)
    /** 今天要學的詞: how many new words a day (0 = 不限) */
    val dailyNew = Pref("dailyNew", 10)
    /** en 或 ett 遊戲's best */
    val svGenderBest = Pref("svGenderBest", 0)
    /** 語法點: what language the AI explains in ("": the app's own) */
    val grammarExplainLang = Pref("grammarExplainLang", "")
    /** 轉換: the 筆記's readings shown */
    val noteReadings = Pref("noteReadings", true)

    private val all = listOf<Pref<*>>(rom, place, toneSys, toneMarks, hongimTone1, hongimTone1Space, hongimSpaceAll, hongimLightKeep, toneGlow, hideMeaning, autoPlay, autoPlayTimes, volume, radioVolume, goal, sessionSize,
        audioBase, theme, swellAnim, widgetBG, textSize, deskZoom, syncDevices, topic, dictTab, lookupQuery, pronQuery, convText, latin,
        swaps, swapOff, compareA, compareB, backupFolder, lastBackup, deviceId,
        lang, zhRom, zhPlace, zhList, zhTopic, zhDictTab, zhLookupQuery, zhConvText, wordGap, courseMarks, entryBoxes, imeOn, imeCJ, imeWB, imeLiu,
        copyTpl, copyEx, copySep, copyGap, memoryPairs, practiceTw, practiceZh, practiceByLang, practiceGroups, zhEnglish, zhMeaningPair, hideReading, practiceWrite, themeMotion, motionSaver,
        zhCopyTpl, zhCopyEx, zhCopySep, handTrace, freeCell, freeText, idiomSource, idiomCount, idiomReading, lockWord, lockSource, radioStations, radioStarted, radioStartedSvEn, handList, handShuffle, handOwn, handPad, handPressure, handRainbow, handInk, handFont, handWidth, handDelay, radicalMode, zhCompareA, zhCompareB, toneColorsTw, toneColorsZh, toneColorsYue, toneColorsHak, mandRom, yueRom, hakRom, hakAccent, lastZh, convertTab, readingsQuery, simplified, pickedLanguage, sidewaysButtons, uiLanguage, jaRom, twEnglish, hakEnglish, handNumbers, handTestPad, fallingBest, numbersMode, numbersLevel, dragonBest, dragonSeconds, dragonHand, relayServer, geminiKey, geminiOn, geminiModel, customColors, aiTransLang, aiTransCache, setupDone, appIcon, bgPhotoAmount, bgPhotoVersion, coopName, coopMode, coopRounds, dailyNew, helpButton, helpX, helpY, grammarHistory, noteScript, noteMarkColor, lyricsTrans, lyricsTransLang, lyricsTransLines, songLineLangs, lrcReaction, ytLyricSource, ownRom, svGenderBest, dictFont, lyricsReadings, lyricsWord, lyricsFloatSize, lyricsFloatReadings, lyricsFloatWidth, lyricsFloatWord, songLanguages, radioAlarmOn, radioAlarmTime, radioAlarmStation, savedSongs, karaokeSize, karaokeReadings, karaokeWord, karaokeSpaced, micVolume, micEcho, lyricsBall, lyricsBallLead, svRom, enRom, enShowEn, enShowZh, enShowSv, enList, svGuessZh, svMeanings, convAnyPlace) + copyOn + copyStyle + copyPreText + jaColors + svColors + listOf<Pref<*>>(grammarExplainLang, noteReadings, deviceTag, achieveBest, achieveSeen, videoWordsCleared, videoLang, videoLinks, lyricsTools)

    /** 使用者 (Profiles): the settings that are a user's (all but the device's own: the backup folder, its id) */
    fun userPrefs(): List<Pref<*>> = all.filter { it !== backupFolder && it !== deviceId && it !== deviceTag && it !== syncDevices && it !== deskZoom }

    fun init(ctx: Context) {
        if (::sp.isInitialized) return
        sp = ctx.getSharedPreferences("fangfang", Context.MODE_PRIVATE)
        UILang.init(ctx)
        for (p in all) p.bind(sp)
        if (deviceId.value.isEmpty()) deviceId.value = java.util.UUID.randomUUID().toString().take(4).uppercase()
        syncEngine()
        toneSys.onChange = { syncEngine() }
        toneMarks.onChange = { syncEngine() }
        radioVolume.onChange = { Radio.radioVolumeChanged() }
        hongimTone1.onChange = { syncEngine() }
        hongimTone1Space.onChange = { syncEngine() }
        hongimSpaceAll.onChange = { syncEngine() }
        hongimLightKeep.onChange = { syncEngine() }
        com.unoki99.fangfang.engine.ToneColors.load(toneColorsTw.value, toneColorsZh.value, toneColorsYue.value, toneColorsHak.value)
        simplified.onChange = { syncEngine() }
        loadJaColors()
        for (p in jaColors) p.onChange = { loadJaColors() }
        loadSvColors()
        for (p in svColors) p.onChange = { loadSvColors() }
        com.unoki99.fangfang.engine.SvGuess.on = svGuessZh.value
        svGuessZh.onChange = { com.unoki99.fangfang.engine.SvGuess.on = svGuessZh.value }
        com.unoki99.fangfang.engine.SvGuess.show = svMeanings.value
        svMeanings.onChange = { com.unoki99.fangfang.engine.SvGuess.show = svMeanings.value }
        val en = { _: Boolean -> com.unoki99.fangfang.engine.EngineSettings.let { e -> e.enShowEn = enShowEn.value; e.enShowZh = enShowZh.value; e.enShowSv = enShowSv.value } }
        en(true); enShowEn.onChange = en; enShowZh.onChange = en; enShowSv.onChange = en
        Profiles.init()
    }

    /** 瑞典語's colours, for the engine */
    fun loadSvColors() {
        val st = com.unoki99.fangfang.engine.SvColors.standard
        com.unoki99.fangfang.engine.SvColors.picked = IntArray(st.size) { i -> svColors[i].value.let { if (it == -1) st[i] else (it or 0xFF000000.toInt()) } }
    }

    /** 日語's colours, for the engine (-1 = the standard one) */
    fun loadJaColors() = com.unoki99.fangfang.engine.JaColors.load(jaColors.map { it.value })

    fun syncEngine() {
        EngineSettings.toneSystem = toneSys.value
        EngineSettings.toneMarks = toneMarks.value
        EngineSettings.hongimTone1 = hongimTone1.value
        EngineSettings.hongimTone1Space = hongimTone1Space.value
        EngineSettings.hongimSpaceAll = hongimSpaceAll.value
        EngineSettings.hongimLightKeep = hongimLightKeep.value
        EngineSettings.simplified = simplified.value
        EngineSettings.hakAccent = hakAccent.value.coerceIn(0, 5)
        EngineSettings.enRom = enRom.value
    }

    // the engine's own settings (remembered converter picks and the like)
    override fun getString(key: String): String? = when (key) {
        "ff-swaps" -> swaps.value
        "ff-swap-off" -> swapOff.value
        "ff-latin" -> latin.value
        else -> sp.getString(key, null)
    }

    override fun putString(key: String, value: String) {
        when (key) {
            "ff-swaps" -> swaps.value = value
            "ff-swap-off" -> swapOff.value = value
            "ff-latin" -> latin.value = value
            else -> sp.edit().putString(key, value).apply()
        }
    }
}
