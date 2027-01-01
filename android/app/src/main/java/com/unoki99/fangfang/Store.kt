package com.unoki99.fangfang

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.*
import java.io.File

/** Everything the app knows: the cards, your progress, and (loaded in the background) the full dictionary. */
object Store {
    lateinit var app: Context
        private set
    private val scope = MainScope()

    var cards: List<Card> by mutableStateOf(emptyList()); private set
    var loaded by mutableStateOf(false); private set
    var loadError by mutableStateOf<String?>(null); private set
    /** how far loading the cards has got (0–1), for the loading screen */
    var loadProgress by mutableStateOf(0f); private set
    var loadStep by mutableStateOf("讀取詞卡…"); private set
    var dict by mutableStateOf<Dict?>(null); private set
    var dictError by mutableStateOf<String?>(null); private set
    private var dictLoading = false

    var progress = Progress(); private set
    /** bumped on every change of progress: reading it makes a screen redraw on changes */
    private val revState = mutableIntStateOf(0)
    val rev: Int get() = revState.intValue

    var canUndo by mutableStateOf(false); private set
    var byKey: Map<String, Card> = emptyMap(); private set
    private var byKeyMutable = HashMap<String, Card>()
    var syl: Map<String, List<String>> = emptyMap(); private set
    var places: List<String> = emptyList(); private set
    var topics: List<Topic> = emptyList(); private set
    private var rank: Map<String, Int> = emptyMap()
    private var pools: Map<Int, List<Card>> = emptyMap()
    private class Undo(val key: String, val status: Int?, val added: Double?, val streak: Int?)
    private val undoStack = ArrayList<Undo>()
    private var saveJob: Job? = null

    var seenCount = 0; private set
    var unknownCount = 0; private set
    /** 認識 and 熟悉 together; familiarCount: how many of them are 熟悉 */
    var knownCount = 0; private set
    var familiarCount = 0; private set
    /** how many words 不熟 has (熟悉 ones too) */
    val learnCount: Int get() = unknownCount + familiarCount
    private var newStart = 0
    private var queueTopic = -1

    private val progressFile get() = File(app.filesDir, "progress.json")

    // MARK: 華語 mode
    /** the cards shown are 華語 ones (the 台語 deck waits in `other` meanwhile) */
    var isZh by mutableStateOf(false); private set
    /** the language shown: 0 台語, 1 華語, 2 粵語, 3 客語 (粵語 and 客語 use the 華語 pages, with their own dictionaries) */
    var lang by mutableIntStateOf(0); private set
    val isYue: Boolean get() = lang == 2
    val isHak: Boolean get() = lang == 3
    val isJa: Boolean get() = lang == 4
    /** 瑞典語 (the computer version only) */
    /** 瑞典語 and 英語: the same pages (words in letters); isEn tells 英語 apart */
    val isSv: Boolean get() = lang == 5 || lang == 6
    val isEn: Boolean get() = lang == 6
    /** which of 華語 / 粵語 / 客語 the dictionary in `zh` is (1, 2 or 3) */
    private val zhKind: Int get() = zh?.lang ?: 1
    /** a hint to show (粵語 without a Cantonese voice on the device) */
    var speechHint by mutableStateOf<String?>(null)
    /** switching language: the other deck is being loaded */
    var switching by mutableStateOf(false); private set
    /** the 華語 dictionary (zh.json), once loaded */
    private var zhState by mutableStateOf<ZhDict?>(null)
    var zh: ZhDict?
        get() = zhState
        private set(v) { zhState = v; if (v != null) com.unoki99.fangfang.engine.ZhSynonyms.use(v) }
    var zhError by mutableStateOf<String?>(null)
    /** changes when the deck is made again (pages showing it start over) */
    var listVersion by mutableIntStateOf(0); private set
    private class Deck(val cards: List<Card> = emptyList(), val byKey: HashMap<String, Card> = HashMap(), val rank: Map<String, Int> = emptyMap(),
                       val pools: Map<Int, List<Card>> = emptyMap(), val topics: List<Topic> = emptyList(), var kind: Int = 0)
    /** which language the deck waiting in `other` is (0 台語, 1 華語, 2 粵語) */
    private val otherKind: Int get() = other?.kind ?: -1
    private var other: Deck? = null
    const val zhDeckSize = 20000

    /** 倉頡 / 五筆 / 無蝦米 (read the first time they're shown; again after 華語 is installed) */
    private var inputCodesMade: InputCodes? = null
    val inputCodes: InputCodes get() = inputCodesMade ?: InputCodes(DataFiles.readText("inputcodes")).also { inputCodesMade = it }

    /** no 台語 data yet: the app still opens, and offers to install it (設定 → 詞典資料) */
    var taigiMissing by mutableStateOf(false); private set

    fun init(ctx: Context) {
        app = ctx.applicationContext
        // 台語 words' English, put in its place when the dictionary is read
        ZhMeaning.begin()
        GrammarCourse.source = { n -> try { app.assets.open(n).bufferedReader().use { it.readText() } } catch (_: Exception) { null } }
        TwEnglish.source = { try { app.assets.open("install/tw_en.tsv").bufferedReader().use { it.readText() } } catch (_: Exception) { null } }
        com.unoki99.fangfang.engine.ZhPos.source = { try { app.assets.open("install/zh_pos.json").bufferedReader().use { it.readText() } } catch (_: Exception) { null } }
    }

    private fun changed() {
        recount()
        // (the 不熟 / 認識 / review lists only change when a word's status, date or review does)
        val sig = progress.status.hashCode() * 31L * 31L + progress.added.hashCode() * 31L + progress.srs.hashCode()
        if (sig != listSig) { listSig = sig; listCache.clear() }
        revState.intValue++
    }

    /** the 不熟 / 認識 / review lists, made once and kept until a word changes (each page showing one used to sort
     *  every list again on every redraw) */
    private val listCache = HashMap<String, List<Card>>()
    private var listSig = 0L
    private var dueMadeAt = 0.0
    /** (and a list of another language or deck isn't this one's) */
    private fun listKey(k: String) = "$k|$lang|${System.identityHashCode(cards)}|${System.identityHashCode(zh)}"

    // MARK: loading

    fun load() {
        if (loaded || loadError != null) return
        scope.launch {
            try {
                val t0 = System.currentTimeMillis()
                loadStep = "讀取詞卡檔案…"
                val text = withContext(Dispatchers.IO) { DataFiles.readText("cards") }
                // (no 台語 data yet: the app still opens; 設定 → 詞典資料, or the first language chosen, installs it)
                taigiMissing = text == null
                loadStep = "整理詞卡…"
                val deck = if (text == null) DeckFile.parse("{\"cards\":[]}") { } else withContext(Dispatchers.Default) {
                    DeckFile.parse(text) { p -> launch(Dispatchers.Main) { loadProgress = p } }
                }
                loadProgress = 1f
                android.util.Log.i("Fangfang", "cards ready in ${System.currentTimeMillis() - t0} ms")
                val prog = withContext(Dispatchers.IO) {
                    try { if (progressFile.exists()) Progress.parse(progressFile.readText()) else Progress() } catch (_: Exception) { Progress() }
                }
                cards = deck.cards
                syl = deck.syl; places = deck.places; topics = deck.topics
                val bk = HashMap<String, Card>(); val rk = HashMap<String, Int>()
                for ((i, c) in deck.cards.withIndex()) { bk[c.k] = c; rk[c.k] = i }
                byKey = bk; rank = rk
                com.unoki99.fangfang.engine.EnglishRank.twRank = rk
                byKeyMutable = bk
                val pl = HashMap<Int, MutableList<Card>>()
                for (c in deck.cards.take(4000)) pl.getOrPut(c.syllables) { ArrayList() }.add(c)
                pools = pl
                progress = prog
                changed()
                loaded = true
                BrowserImport.apply()
                migrateSenses()
                makeFreqTopics()
                // both dictionaries are read when the app starts (in the background), so neither has to be waited for later
                loadDict()
                // (台語: the 華語 dictionary when it's installed, for its 近義詞 in the 台語 search; else the one used last)
                if (Prefs.lang.value in 1 until Lang.count) setLanguage(Prefs.lang.value) else if (DataFiles.has("zh")) preloadMandarin() else preloadZh()
                Backup.syncNow()
                WidgetBridge.appOpened()
            } catch (e: java.io.FileNotFoundException) {
                loadError = "找不到 cards.json"
            } catch (e: Throwable) {
                android.util.Log.e("Fangfang", "loading failed", e)
                loadError = "字典讀取失敗：${e.javaClass.simpleName} ${e.message ?: ""}"
            }
        }
    }

    fun loadDict() {
        if (dict != null || dictLoading) return
        dictLoading = true
        scope.launch {
            try {
                val d = withContext(Dispatchers.Default) {
                    val text = DataFiles.readText("dict") ?: throw java.io.FileNotFoundException("dict.json")
                    val raw = DictRaw.parse(text)
                    // (its English put in place meanwhile)
                    val en = Thread { try { TwEnglish.use(raw) } catch (_: Throwable) {} }.apply { start() }
                    Dict(raw, Prefs).also { en.join() }
                }
                d.setUserWords(ownKeys.toSet())
                dict = d
                WidgetBridge.rebuildIfNeeded()
                // build the sentence index ahead of the first search
                launch(Dispatchers.Default) { d.sentences(listOf("\t")) }
            } catch (e: Throwable) {
                dictError = "字典讀取失敗：${e.message}"
            }
            dictLoading = false
        }
    }

    /** saves a moment later, off the main thread */
    fun save() {
        syncCharCards()
        WidgetBridge.progressChanged()
        saveJob?.cancel()
        saveJob = scope.launch {
            delay(700)
            if (!loaded) return@launch
            val text = progress.toJson()
            withContext(Dispatchers.IO) { writeAtomic(progressFile, text) }
        }
    }

    /** another user (使用者): their progress read, in their language (Profiles.switchTo has put their files and
     *  settings in place) */
    fun reloadForProfile() {
        saveJob?.cancel()
        progress = try { if (progressFile.exists()) Progress.parse(progressFile.readText()) else Progress() } catch (_: Exception) { Progress() }
        undoStack.clear(); canUndo = false
        val want = Prefs.lang.value.coerceIn(0, Lang.count - 1)
        if (want != lang) setLanguage(want)
        changed()
        listVersion++
        BrowserImport.apply()
    }

    fun saveNow() {
        saveJob?.cancel()
        if (!loaded) return
        writeAtomic(progressFile, progress.toJson())
    }

    /** the progress as text, made now (on the window's thread), to write elsewhere: writeProgress */
    fun progressJson(): String? { saveJob?.cancel(); return if (loaded) progress.toJson() else null }
    @Synchronized fun writeProgress(text: String) = writeAtomic(progressFile, text)

    fun writeAtomic(f: File, text: String) {
        val tmp = File(f.parentFile, f.name + ".tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(f)) { f.writeText(text); tmp.delete() }
    }

    private fun recount() {
        var s = 0; var u = 0; var k = 0; var f = 0
        // only the language shown (台語 and 華語 words are counted apart)
        for ((key, v) in progress.status) {
            if (Lang.kind(key) != lang) continue
            if (v != 0) s++
            if (WordMark.knows(v)) k++ else if (v == 2) u++
            if (v == WordMark.FAMILIAR) f++
        }
        seenCount = s; unknownCount = u; knownCount = k; familiarCount = f
        newStart = 0
    }

    /** 新詞's line: of the words in the list chosen, how many seen, 認識, 不熟, 熟悉 (seenCount… are of every word of the
     *  language, the ones from other lists, videos and the dictionary too, so 已看 could be more than the list) */
    fun listCounts(): IntArray {
        val a = IntArray(4)
        val st = progress.status
        for (c in cards) {
            val v = st[c.k] ?: continue
            if (v == 0) continue
            a[0]++
            if (v == 1) a[1]++ else if (v == 2) a[2]++ else if (v == WordMark.FAMILIAR) a[3]++
        }
        return a
    }

    private val now: Double get() = System.currentTimeMillis() / 1000.0

    // MARK: switching language

    fun setLanguage(wantZh: Boolean) = setLanguage(if (wantZh) 1 else 0)

    /** the spelling shown for 華語 / 粵語 (Prefs.zhRom) is kept apart for each */
    private fun shownRom(l: Int) {
        val was = lang
        when (was) { 1 -> Prefs.mandRom.value = Prefs.zhRom.value; 2 -> Prefs.yueRom.value = Prefs.zhRom.value; 3 -> Prefs.hakRom.value = Prefs.zhRom.value; 4 -> Prefs.jaRom.value = Prefs.zhRom.value; 5 -> Prefs.svRom.value = Prefs.zhRom.value; 6 -> Prefs.enRom.value = Prefs.zhRom.value }
        when (l) { 1 -> Prefs.zhRom.value = Prefs.mandRom.value; 2 -> Prefs.zhRom.value = Prefs.yueRom.value; 3 -> Prefs.zhRom.value = Prefs.hakRom.value; 4 -> Prefs.zhRom.value = Prefs.jaRom.value; 5 -> Prefs.zhRom.value = Prefs.svRom.value; 6 -> Prefs.zhRom.value = Prefs.enRom.value }
    }

    private fun shown(l: Int) {
        shownRom(l)
        lang = l; isZh = l != 0
        EngineSettings.yue = l == 2; EngineSettings.hak = l == 3; EngineSettings.ja = l == 4; EngineSettings.sv = l == 5 || l == 6; EngineSettings.en = l == 6; EngineSettings.zhShown = l != 0
        if (l == 6) EngineSettings.enRom = Prefs.enRom.value
        undoStack.clear(); canUndo = false
        changed()
        // (words from the browser add-on waiting for this language)
        if (loaded) BrowserImport.apply()
    }

    /** 0 台語, 1 華語, 2 粵語, 3 客語 */
    fun setLanguage(want0: Int) {
        val want = want0.coerceIn(0, Lang.count - 1)
        Prefs.lang.value = want
        // (the latest one asked for: a language chosen while another is still being read is switched to after it,
        // instead of being forgotten)
        latestWanted = want
        if (want == lang || switching) return
        if (want != 0) Prefs.lastZh.value = want
        if (want == 0) {
            if (otherKind == 0) swapDecks()
            // (an empty deck shown while a dictionary was read: not kept)
            if (placeholder) { placeholder = false; if (otherKind != 0) other = null }
            shown(0); preloadMandarin(); return
        }
        // the deck waiting is the one wanted (台語 → 華語 / 粵語)
        if (lang == 0 && otherKind == want) { swapDecks(); shown(want); return }
        // from one of the other languages to another: the new language shown at once (its page says it's being
        // read), and the old one's deck let go meanwhile (two big dictionaries and their decks at once don't fit in
        // the phone's memory); the 台語 deck waiting stays
        // (also from 台語, and when the app opens in the language used last: shown at once, usable meanwhile, its
        // deck filled in once read; the 台語 deck waits, ready to switch back)
        if (lang == 0) other = Deck(cards, byKeyMutable, rank, pools, topics, 0)
        use(Deck(kind = want))
        placeholder = true
        shown(want)
        // (a language waiting in the background that isn't the one wanted: let go too)
        if (otherKind > 0 && otherKind != want) other = null
        switching = true
        scope.launch {
            try {
                val (d, deck) = zhLoad(want).await()
                useZh(d, deck)
            } catch (e: Throwable) {
                android.util.Log.e("Fangfang", "zh failed", e)
                zhJob = null
                // (said only when it's still the one wanted; another one chosen meanwhile is read next)
                if (latestWanted == want) {
                    zhError = if (e is java.io.FileNotFoundException) tr("未安裝{0}詞典（設定 → 詞典資料）", tr(Lang.names[want]))
                        else if (e is BrokenDictionary) tr("{0}詞典已損壞，請到「設定 → 詞典資料」重新安裝", tr(Lang.names[want]))
                        else "${Lang.names[want]}詞典讀取失敗：${e.javaClass.simpleName} ${e.message ?: ""}"
                    // (shown with an empty deck while it was being read: back to 台語)
                    if (placeholder) { placeholder = false; if (otherKind == 0) swapDecks(); shown(0) }
                    Prefs.lang.value = lang
                    latestWanted = lang
                }
                System.gc()
            }
            switching = false
            val next = latestWanted
            if (next != lang && next != want) setLanguage(next)
        }
    }
    private var latestWanted = 0
    /** a language shown with an empty deck while its dictionary is read */
    private var placeholder = false

    /** the 華語 / 粵語 dictionary and deck being read (shared: reading it at start-up and switching meanwhile read it once) */
    private var zhJob: kotlinx.coroutines.Deferred<Pair<ZhDict, Deck>>? = null
    private var zhJobKind = 0

    /** kind: 1 華語 (zh.json), 2 粵語 (yue.json), 3 客語 (hak.json); fresh: read again (客語: another accent) */
    private fun zhLoad(kind: Int, fresh: Boolean = false): kotlinx.coroutines.Deferred<Pair<ZhDict, Deck>> {
        if (!fresh) zhJob?.let { if (zhJobKind == kind) return it }
        ZhOwnWords.words = zhOwnSnapshot()
        val keys = progress.status.keys.filter { Lang.kind(it) == kind } + progress.saved.keys.filter { Lang.kind(it) == kind }
        val have = if (fresh) null else zh?.takeIf { it.lang == kind }
        // (英語 has its own word lists)
        val list = if (kind == 6) Prefs.enList.value else Prefs.zhList.value
        val accent = Prefs.hakAccent.value.coerceIn(0, 5)
        val j = scope.async(Dispatchers.Default) {
            val name = listOf("zh", "zh", "yue", "hak", "ja", "sv", "en")[kind.coerceIn(0, 6)]
            // (the dictionary shown before is let go first: two big ones at once don't fit in memory)
            if (have == null && zh != null) { withContext(Dispatchers.Main) { zh = null }; System.gc() }
            // (a file that isn't this language's dictionary, or can't be read as one, e.g. half made, or the iPad's
            // copy on a Mac from before: "not installed yet" when the app has none of its own, "broken" when it has)
            val d = have ?: (try { ZhDict(DataFiles.reader(name) ?: throw java.io.FileNotFoundException("$name.json"), accent) }
                catch (e: OutOfMemoryError) { throw e }
                catch (e: java.io.FileNotFoundException) { throw e }
                catch (e: Exception) { throw if (DataFiles.isInstalled(name)) BrokenDictionary(e) else java.io.FileNotFoundException("$name.json") }
                ).also { if (it.lang != kind) throw if (DataFiles.isInstalled(name)) BrokenDictionary(null) else java.io.FileNotFoundException("$name.json") }.also { d ->
                // 粵語, 客語: the radicals (部首查字) from the 華語 data, when it's there
                if (d.lang != 1 && d.lang != 4 && d.lang != 5 && d.lang != 6) DataFiles.reader("zh")?.let { z -> try { d.borrowRadicals(z) } catch (_: Exception) {} }
            }
            d to makeZhDeck(d, list, keys).also { it.kind = kind }
        }
        zhJob = j; zhJobKind = kind
        return j
    }

    /** reads the 華語 (or 粵語, if that was used last) dictionary in the background (at start-up, in 台語 mode) */
    /** 台語 mode: the 華語 dictionary read in the background, whichever language was used last (its 近義詞 help the 台語
     *  search find words explained with another 華語 word), when it's installed */
    fun preloadMandarin() {
        if (zh?.lang == 1 || !DataFiles.has("zh")) return
        scope.launch {
            try { val (d, deck) = zhLoad(1).await(); if (lang == 0) useZh(d, deck) } catch (e: Throwable) { zhJob = null }
        }
    }

    fun preloadZh() {
        if (zh != null) return
        val kind = Prefs.lastZh.value.let { if (it in 1 until Lang.count) it else 1 }
        scope.launch {
            try { val (d, deck) = zhLoad(kind).await(); useZh(d, deck) } catch (e: Throwable) { zhJob = null }
        }
    }

    /** a 華語 / 粵語 dictionary is read: keep it, and use its deck now (if that language is wanted) or keep it for switching */
    private fun useZh(d: ZhDict, deck: Deck) {
        val kind = d.lang
        deck.kind = kind
        // (the other one of 華語 / 粵語, read in the background, finishing after this one was chosen: not kept)
        if (lang != 0 && kind != Prefs.lang.value) return
        val first = zh == null
        zh = d
        zhJob = null
        if (first) { syncCharCards(); save() }
        if (Prefs.lang.value == kind) {
            // (shown already, with an empty deck while it was being read: its deck now)
            if (lang == kind && placeholder) { placeholder = false; use(deck); shown(kind); WidgetBridge.rebuildIfNeeded(); return }
            if (lang == kind) return
            if (lang == 0) other = Deck(cards, byKeyMutable, rank, pools, topics, 0)
            use(deck)
            shown(kind)
        } else if (lang == 0) {
            other = deck
        }
        WidgetBridge.rebuildIfNeeded()
    }

    /** 客語: another accent was chosen. The dictionary is read again with that accent's readings (the words stay the
     *  same, so 不熟 / 認識 don't change) */
    fun hakAccentChanged() {
        EngineSettings.hakAccent = Prefs.hakAccent.value.coerceIn(0, 5)
        if (lang != 3 || switching) return
        switching = true
        scope.launch {
            try {
                val (d, deck) = zhLoad(3, fresh = true).await()
                zhJob = null
                if (lang == 3) { deck.kind = 3; zh = d; use(deck); undoStack.clear(); canUndo = false; listVersion++; changed() }
            } catch (e: Throwable) { zhJob = null }
            switching = false
        }
    }

    /** a dictionary was installed or removed (設定 → 詞典資料): read again if it's the one in use */
    /** (the dictionary in use being read again in the background) */
    private var refreshing = false

    fun dictionaryChanged(kind: Int) {
        if (kind == 1) inputCodesMade = null
        if (kind == 0) { if (DataFiles.has("cards")) reloadTaigi(); return }
        if (kind < 0) return
        if (zh?.lang == kind && lang != kind) zh = null
        if (lang == kind && !switching && !refreshing) {
            // (the dictionary in use read again in the background (a sync brought words of your own, …): it stays in
            // use meanwhile, and nothing says it's loading)
            val quiet = zh?.lang == kind
            if (quiet) refreshing = true else switching = true
            scope.launch {
                try {
                    val (d, deck) = zhLoad(kind, fresh = true).await()
                    zhJob = null
                    if (lang == kind) { deck.kind = kind; zh = d; use(deck); undoStack.clear(); canUndo = false; listVersion++; changed() }
                } catch (e: Throwable) { zhJob = null }
                if (quiet) refreshing = false else switching = false
            }
        }
    }

    /** 台語's words (cards.json) and dictionary, read again after installing them */
    fun reloadTaigi() {
        scope.launch {
            val text = withContext(Dispatchers.IO) { DataFiles.readText("cards") } ?: return@launch
            val deck = withContext(Dispatchers.Default) { DeckFile.parse(text) { } }
            val bk = HashMap<String, Card>(); val rk = HashMap<String, Int>()
            for ((i, c) in deck.cards.withIndex()) { bk[c.k] = c; rk[c.k] = i }
            val pl = HashMap<Int, MutableList<Card>>()
            for (c in deck.cards.take(4000)) pl.getOrPut(c.syllables) { ArrayList() }.add(c)
            syl = deck.syl; places = deck.places
            taigiMissing = false
            val d = Deck(deck.cards, bk, rk, pl, deck.topics, 0)
            if (lang == 0) { use(d); makeFreqTopics(); listVersion++; changed() } else other = d
            dict = null; dictLoading = false
            loadDict()
        }
    }

    private fun use(d: Deck) {
        cards = d.cards; byKeyMutable = d.byKey; byKey = d.byKey; rank = d.rank; pools = d.pools; topics = d.topics
        newStart = 0; queueTopic = -1
    }

    /** the 華語 cards: the words of a word list (HSK 3.0 or TOCFL), level by level, the more common ones first in each level */
    private fun makeZhDeck(d: ZhDict, list: Int, keys: List<String>): Deck {
        var order = d.entries.indices.filter { d.entries[it].level(list) > 0 }
            .sortedWith(compareBy({ d.entries[it].level(list) }, { it }))
        if (order.isEmpty()) order = (0 until minOf(d.cardCount, zhDeckSize)).toList()
        val cs = ArrayList<Card>(order.size); val bk = HashMap<String, Card>(); val rk = HashMap<String, Int>()
        val pl = HashMap<Int, MutableList<Card>>(); val counts = java.util.TreeMap<Int, Int>()
        for ((n, i) in order.withIndex()) {
            val c = d.card(i, list)
            cs.add(c); bk[c.k] = c; rk[c.k] = n
            if (n < 4000) pl.getOrPut(c.syllables) { ArrayList() }.add(c)
            val l = d.entries[i].level(list)
            if (l > 0) counts[l] = (counts[l] ?: 0) + 1
        }
        val tops = ArrayList(counts.map { (l, n) -> Topic(l, if (d.lang != 1) Lang.yueLevelName(l) else Lang.levelName(list, l), n) })
        // the character cards, after the words: level by level of the word list's character list, the more
        // common first; then the more common characters the list doesn't have
        val corder = d.chars.indices.sortedWith(compareBy({ d.chars[it].level(list).let { l -> if (l == 0) 99 else l } }, { it }))
        val ccounts = java.util.TreeMap<Int, Int>()
        for (i in corder) {
            val c = d.charCard(i, list)
            rk[c.k] = cs.size; cs.add(c); bk[c.k] = c
            c.cats?.firstOrNull()?.let { t -> ccounts[t] = (ccounts[t] ?: 0) + 1 }
        }
        for ((t, n) in ccounts) tops.add(Topic(t, if (t == Lang.moreChars) "漢字・更多常用字"
            else "漢字・" + (if (d.lang != 1) Lang.yueCharLevelName(t - Lang.charTopicBase) else Lang.levelName(list, t - Lang.charTopicBase)), n))
        // rarer words you already have in 不熟 / 認識 / 收藏
        for (k in keys) if (bk[k] == null) d.index[k]?.let { bk[k] = d.card(it, list) }
        return Deck(cs, bk, rk, pl, tops)
    }

    /** another word list for the 華語 cards (HSK ⇄ TOCFL): the deck is made again */
    fun setZhList(list: Int) {
        if (list == Prefs.listNow) return
        if (EngineSettings.en) Prefs.enList.value = list else Prefs.zhList.value = list
        Prefs.zhTopic.value = -1
        val d = zh ?: return
        if (switching) return
        switching = true
        val kind = zhKind
        val keys = progress.status.keys.filter { Lang.kind(it) == kind } + progress.saved.keys.filter { Lang.kind(it) == kind }
        scope.launch {
            val deck = withContext(Dispatchers.Default) { makeZhDeck(d, list, keys) }.also { it.kind = kind }
            if (lang == kind) { use(deck); undoStack.clear(); canUndo = false } else if (otherKind == kind) other = deck
            switching = false
            listVersion++
            changed()
        }
    }

    /** 設定 → 字形 changed: the 華語 / 粵語 cards are made again (their 漢字 shown the new way) */
    fun simplifiedChanged() {
        val d = zh ?: return
        if (switching) return
        switching = true
        val kind = zhKind; val list = Prefs.listNow
        val keys = progress.status.keys.filter { Lang.kind(it) == kind } + progress.saved.keys.filter { Lang.kind(it) == kind }
        scope.launch {
            val deck = withContext(Dispatchers.Default) { makeZhDeck(d, list, keys) }.also { it.kind = kind }
            if (lang == kind) use(deck) else if (otherKind == kind) other = deck
            switching = false
            listVersion++
            changed()
        }
    }

    private fun swapDecks() {
        val o = other ?: return
        other = Deck(cards, byKeyMutable, rank, pools, topics, lang)
        use(o)
    }

    /** a word of the language shown as a card (華語: rarer dictionary words become cards when they're needed) */
    fun cardFor(k: String): Card? {
        byKey[k]?.let { return it }
        other?.byKey?.get(k)?.let { return it }
        if (!isZh || Lang.kind(k) != lang || lang != zhKind) return null
        val d = zh ?: return null
        Lang.charOf(k)?.let { ch ->
            val ci = d.charIndex[ch] ?: return null
            val c = d.charCard(ci, Prefs.listNow)
            byKeyMutable[k] = c
            return c
        }
        val i = d.index[k] ?: return null
        val c = d.card(i, Prefs.listNow)
        byKeyMutable[k] = c
        return c
    }

    /** a word of either language (for syncing: the other language's words are kept too) */
    private fun isWord(k: String): Boolean =
        byKey[k] != null || other?.byKey?.get(k) != null ||
            (Lang.isZhKey(k) && (zh == null || Lang.kind(k) != zhKind || zh?.index?.get(k) != null || Lang.charOf(k)?.let { zh?.charIndex?.get(it) != null } == true))

    /** each language's cards and topics, whichever is shown now (for the widgets; 華語 once it has loaded) */
    val twDeck: Pair<List<Card>, List<Topic>> get() {
        if (!isZh) return cards to topics
        val o = other
        return if (o != null && o.kind == 0) o.cards to o.topics else emptyList<Card>() to emptyList()
    }
    val zhDeck: Pair<List<Card>, List<Topic>> get() {
        if (isZh) return cards to topics
        val o = other
        return if (o != null && o.kind != 0) o.cards to o.topics else emptyList<Card>() to emptyList()
    }

    // MARK: 漢字 (華語)

    /** the characters for 認識的漢字: all of them in the order they come in the cards, and which are 認識 / 不熟 */
    /** (familiar: the known ones only 熟悉 words have) */
    class CharSets(val all: List<String>, val known: Set<String>, val unknown: Set<String>, val familiar: Set<String>) {
        val count: MarkCount get() = MarkCount(all.size, known.size, familiar.size, unknown.size)
        fun mark(ch: String): Int = if (ch in familiar) WordMark.FAMILIAR else if (ch in known) WordMark.KNOWN else if (ch in unknown) WordMark.UNKNOWN else 0
    }

    fun zhCharSets(): CharSets {
        rev
        fun hans(s: String) = s.cps().filter { Zhuyin.isHan(it.firstCp()) }
        val known = HashSet<String>(); val unknown = HashSet<String>(); val familiar = HashSet<String>(); val seen = HashSet<String>(); val all = ArrayList<String>()
        fun add(cs: List<String>) { for (ch in cs) if (seen.add(ch)) all.add(ch) }
        for (c in zhDeck.first) add(hans(c.h))
        for ((k, v) in progress.status) {
            if (v == 0 || Lang.kind(k) != lang) continue
            val cs = hans(k.substringBefore('\t'))
            add(cs)
            if (v == 1) known.addAll(cs) else if (v == 2) unknown.addAll(cs) else if (v == WordMark.FAMILIAR) familiar.addAll(cs)
        }
        familiar.removeAll(known)
        known.addAll(familiar)
        unknown.removeAll(known)
        // a character card marked 不熟 after its words were learned (held in 認識的漢字): 不熟 wins
        // (this language's character cards only: a 長 marked 不熟 in 台語 or 粵語 stayed orange here however often it
        // was marked known)
        for ((k, v) in progress.status) if (WordMark.learns(v) && Lang.kind(k) == lang) Lang.charOf(k)?.let {
            if (v == WordMark.FAMILIAR) { known.add(it); familiar.add(it); unknown.remove(it) } else { known.remove(it); familiar.remove(it); unknown.add(it) }
        }
        return CharSets(all, known, unknown, familiar)
    }

    /** every character of a 認識 word is known, so its character card is marked 認識 too */
    fun syncCharCards() {
        val d = zh ?: return
        if (d.chars.isEmpty()) return
        val kind = d.lang
        val want = ArrayList<String>(); val seen = HashSet<String>()
        for ((k, v) in progress.status) {
            if (v != 1 || Lang.charOf(k) != null || Lang.kind(k) != kind) continue
            for (ch in k.substringBefore('\t').cps()) {
                if (!Zhuyin.isHan(ch.firstCp()) || !seen.add(ch) || d.charIndex[ch] == null) continue
                val ck = Lang.charKey(ch, d.isYue, d.isHak, d.isJa)
                when (progress.status[ck]) {
                    1 -> {}
                    // marked 不熟 by hand after the word was learned: left as it is
                    2, WordMark.FAMILIAR -> if ((progress.added[ck] ?: 0.0) < (progress.added[k] ?: 0.0)) want.add(ck)
                    else -> want.add(ck)
                }
            }
        }
        if (want.isEmpty()) return
        val t = now
        for (ck in want) { progress.status[ck] = 1; progress.added[ck] = t; progress.streak.remove(ck) }
        changed()
    }

    /** 認識的漢字: hold a character to make it 認識 or 不熟 (its character card) */
    fun setCharKnown(ch: String, known: Boolean): Boolean = setCharMark(ch, if (known) WordMark.KNOWN else WordMark.UNKNOWN)
    /** its character card marked 認識, 熟悉 or 不熟 */
    fun setCharMark(ch: String, to: Int): Boolean {
        // (the character card of the language shown: 粵語's, 客語's, 日語's have keys of their own)
        val d = zh
        val c = cardFor(if (d != null) Lang.charKey(ch, d.isYue, d.isHak, d.isJa) else Lang.charKey(ch)) ?: return false
        mark(c, to, undoable = false)
        return true
    }

    /** the words of the language shown */
    fun isShownLanguage(k: String): Boolean = Lang.kind(k) == lang

    // MARK: 今天要學的詞 (as on the iPhone / iPad: Store.swift)

    val dailyChoices = listOf(5, 10, 15, 20, 30, 50)

    /** (kept in progress.week, which the backup and the other devices have: key → when it was picked; negative = taken
     *  out. A word is one of today's when it was picked today) */
    private fun pickedToday(t: Double): Boolean {
        if (t <= 0) return false
        val z = java.time.ZoneId.systemDefault()
        return java.time.Instant.ofEpochMilli((t * 1000).toLong()).atZone(z).toLocalDate() == java.time.LocalDate.now(z)
    }
    /** today's words (in the language shown), in the order they were picked */
    val todayCards: List<Card> get() {
        rev
        return progress.week.filter { pickedToday(it.value) && isShownLanguage(it.key) }.entries.sortedBy { it.value }.mapNotNull { cardFor(it.key) }
    }
    /** 練習範圍's words that aren't learned yet, in the order to learn them: picked on a day before and not learned then,
     *  then those begun (answered right already), then the others, the most common first; last those changed for
     *  another one today */
    private fun toLearn(): List<Card> {
        val list = practiceCards.filter { status(it) != 1 }.map { it to rankOf(it.k) }.sortedBy { it.second }.map { it.first }
        val steps = List(4) { ArrayList<Card>() }
        for (c in list) {
            val w = progress.week[c.k] ?: 0.0
            steps[if (pickedToday(-w)) 3 else if (w > 0) 0 else if (streak(c) > 0) 1 else 2].add(c)
        }
        return steps.flatten()
    }
    /** the words of the next round: today's that aren't learned yet, or (不限) the next ones of 練習範圍 */
    fun todayRound(): List<Card> {
        val left = if (Prefs.dailyNew.value > 0) todayCards.filter { status(it) != 1 } else toLearn()
        return left.take(maxOf(1, Prefs.sessionSize.value))
    }
    /** today's words, as many as asked for: picked on a new day, or again when 練習範圍 or the number changed. The ones
     *  learned today count; one that isn't in 練習範圍 any more goes */
    fun refreshToday() {
        val n = Prefs.dailyNew.value
        if (n <= 0 || cards.isEmpty()) return
        val scope = practiceCards.mapTo(HashSet()) { it.k }
        if (scope.isEmpty() && practiceGroup != FAMILIAR_SCOPE) return
        val picks = todayCards
        val done = picks.count { status(it) == 1 }
        val keep = picks.filter { status(it) != 1 && it.k in scope }.toMutableList()
        val drop = picks.filter { status(it) != 1 && it.k !in scope }.map { it.k }.toMutableList()
        val want = maxOf(0, n - done)
        // (fewer than before: the ones not begun go, the last picked first)
        while (keep.size > want) {
            val i = keep.indexOfLast { streak(it) == 0 }.let { if (it < 0) keep.size - 1 else it }
            drop.add(keep.removeAt(i).k)
        }
        var add: List<String> = emptyList()
        if (keep.size < want) {
            val have = picks.mapTo(HashSet()) { it.k }
            add = toLearn().filter { it.k !in have }.take(want - keep.size).map { it.k }
        }
        // (the days before: done with)
        val new = add.toHashSet()
        val old = progress.week.filter { it.value > 0 && !pickedToday(it.value) && isShownLanguage(it.key) && it.key !in new }.map { it.key }
        if (add.isEmpty() && drop.isEmpty() && old.isEmpty()) return
        val t = now
        for ((i, k) in add.withIndex()) progress.week[k] = t + i * 0.001
        for (k in drop) progress.week[k] = -t
        // (yesterday's time: not one of those changed today)
        for (k in old) progress.week[k] = -maxOf(t - 86_400, (progress.week[k] ?: 0.0) + 0.001)
        // (a round left half way with other words isn't gone on with)
        if (add.isNotEmpty() || drop.isNotEmpty()) { com.unoki99.fangfang.ui.PracticeSave.clear("today", isZh); com.unoki99.fangfang.ui.PracticeSave.clear("todayWrite", isZh) }
        changed(); save()
    }
    /** one of today's words for another */
    fun swapToday(k: String) { progress.week[k] = -now; refreshToday(); changed(); save() }

    // MARK: word lists

    /** the words of a level of the word list (HSK / TOCFL), in order */
    fun levelCards(level: Int): List<Card> = cards.filter { inTopic(it, level) }

    // MARK: 台語 常用詞 / 常用字 groups (500 each; the cards are the most common first)

    var freqTopics: List<Topic> by mutableStateOf(emptyList()); private set
    private var freqTopic: Map<String, Int> = emptyMap()

    private fun makeFreqTopics() {
        val tw = twDeck.first
        var nw = 0; var nc = 0
        val m = HashMap<String, Int>(); val counts = java.util.TreeMap<Int, Int>()
        for (c in tw) {
            val t = if (c.h.codePointCount(0, c.h.length) == 1) Lang.freqCharBase + nc++ / Lang.freqSize else Lang.freqWordBase + nw++ / Lang.freqSize
            m[c.k] = t
            counts[t] = (counts[t] ?: 0) + 1
        }
        freqTopic = m
        freqTopics = counts.map { (t, n) -> Topic(t, Lang.freqName(t, n), n) }
    }

    /** a card is in a topic: a 分類 or level (its cats), or a 台語 常用 group */
    fun inTopic(c: Card, t: Int): Boolean {
        if (Lang.isFreqTopic(t)) return !c.isZh && freqTopic[c.k] == t
        return c.cats?.firstOrNull() == t || (!c.isZh && c.cats?.contains(t) == true)
    }

    /** the progress of every topic at once (one pass over the cards) */
    fun allTopicProgress(): Map<Int, MarkCount> {
        rev
        val t = HashMap<Int, MarkCount>()
        for (c in cards) {
            val id = (if (!c.isZh) freqTopic[c.k] else null) ?: c.cats?.firstOrNull() ?: continue
            val a = t.getOrPut(id) { MarkCount() }
            a.total++
            a.add(progress.status[c.k])
        }
        return t
    }

    // MARK: 練習範圍

    /** -1 = all of 不熟; 華語: a level (words) or 100 + level (characters); 台語: a 常用詞 / 常用字 group.
     *  Kept for each language on its own (粵語's choice doesn't undo 華語's), and after the app is closed. */
    var practiceTopic: Int
        get() = practiceTopicMap()[lang] ?: -1
        set(v) {
            val m = practiceTopicMap().toMutableMap()
            m[lang] = v
            Prefs.practiceByLang.value = m.entries.joinToString(";") { "${it.key}:${it.value}" }
            if (v >= 0) practiceGroup = null        // (a level chosen: not a 影片詞組 any more)
        }
    private fun practiceTopicMap(): Map<Int, Int> {
        val s = Prefs.practiceByLang.value
        if (s.isEmpty()) {
            // (from before: one for 台語, one shared by the others)
            val out = HashMap<Int, Int>()
            out[0] = Prefs.practiceTw.value
            for (l in 1 until Lang.count) out[l] = Prefs.practiceZh.value
            return out
        }
        return s.split(";").mapNotNull { p ->
            val a = p.split(":"); if (a.size != 2) null else a[0].toIntOrNull()?.let { l -> a[1].toIntOrNull()?.let { l to it } }
        }.toMap()
    }
    /** the 影片詞組 (or "folder:<name>", an own scope) chosen as 練習範圍 for the language shown (null: none) */
    var practiceGroup: String?
        get() = practiceGroupMap()[lang.toString()]
        set(v) {
            val m = practiceGroupMap().toMutableMap()
            if (v == null) m.remove(lang.toString()) else m[lang.toString()] = v
            Prefs.practiceGroups.value = if (m.isEmpty()) "" else JWriter.any(m)
            if (v != null) {
                val t = practiceTopicMap().toMutableMap(); t[lang] = -1
                Prefs.practiceByLang.value = t.entries.joinToString(";") { "${it.key}:${it.value}" }
            }
        }
    @Suppress("UNCHECKED_CAST")
    private fun practiceGroupMap(): Map<String, String> {
        val s = Prefs.practiceGroups.value
        if (s.isEmpty()) return emptyMap()
        return try { (JReader(s).any() as? Map<String, Any?>)?.mapNotNull { (k, v) -> (v as? String)?.let { k to it } }?.toMap() ?: emptyMap() }
        catch (_: Exception) { emptyMap() }
    }
    val practiceTopics: List<Topic> get() = if (isZh) topics else freqTopics
    /** the 不熟 words to practise (練習範圍) */
    val practiceCards: List<Card> get() {
        // (收藏: the words you saved, whatever they are: 不熟, 認識 or not swiped yet)
        if (practiceGroup == SAVED_SCOPE) return savedKeys.mapNotNull { cardFor(it) }
        // (熟悉: only the words marked so)
        if (practiceGroup == FAMILIAR_SCOPE) return familiarCards
        val u = unknownCards
        // (an 影片詞組 or an own scope chosen: its 不熟 words)
        practiceGroup?.let { g ->
            if (isGroup(g) || isFolderRef(g)) {
                val ks = (if (g.startsWith("folder:")) folderGroups(g.removePrefix("folder:")).flatMap { groupKeys(it) } else groupKeys(g)).toHashSet()
                return u.filter { it.k in ks }
            }
        }
        val t = practiceTopic
        if (t < 0 || practiceTopics.none { it.id == t }) return u
        val key = listKey("p$t")
        listCache[key]?.let { return it }
        val out = u.filter { inTopic(it, t) }
        listCache[key] = out
        return out
    }
    /** 練習範圍 = 收藏 (as practiceGroup) */
    val SAVED_SCOPE = "saved:"
    /** 練習範圍 = the words marked 熟悉 (as practiceGroup) */
    val FAMILIAR_SCOPE = "familiar:"
    /** the 練習範圍 as a number, for a practice left half way (so one from another range isn't carried on with) */
    val practiceSaveScope: Int get() {
        val g = practiceGroup ?: return practiceTopic
        return (-2 - g.toByteArray().fold(0L) { a, b -> (a * 31 + (b.toInt() and 255)) % 1_000_000_007L }).toInt()
    }
    val practiceName: String get() {
        if (practiceGroup == SAVED_SCOPE) return tr("收藏的詞")
        if (practiceGroup == FAMILIAR_SCOPE) return tr("熟悉的詞")
        practiceGroup?.let { g ->
            if (g.startsWith("folder:") && isFolderRef(g)) return g.removePrefix("folder:")
            if (isGroup(g)) return groupName(g)
        }
        return practiceTopics.firstOrNull { it.id == practiceTopic }?.name ?: tr("全部不熟的詞")
    }

    // MARK: 影片詞組 (the same as the iPhone app's: made by the browser add-on, or read from a backup file)

    fun isGroup(id: String): Boolean { rev; return (progress.groupTime[id] ?: -1.0) > 0 }
    fun groupName(id: String): String = progress.groupInfo[id]?.firstOrNull() ?: id
    fun groupURL(id: String): String? = progress.groupInfo[id]?.getOrNull(1)?.takeIf { it.isNotEmpty() }
    fun groupDate(id: String): Double = Math.abs(progress.groupTime[id] ?: 0.0)
    /** a group's words, in the order they were chosen */
    fun groupKeys(id: String): List<String> {
        rev
        val p = id + "\u0001"
        return progress.groupWords.filter { it.key.startsWith(p) && it.value > 0 }.entries.sortedBy { it.value }.map { it.key.substring(p.length) }
    }
    /** the groups of the language shown, the newest first */
    val groupIds: List<String> get() {
        rev
        return progress.groupTime.filter { it.value > 0 }.keys
            .filter { id -> groupKeys(id).any { Lang.kind(it) == lang } }
            .sortedByDescending { groupDate(it) }
    }
    /** a word into a group (the group made when it's new) */
    /** the browser add-on's words, all at once: one recount, one save. One by one, each word did the counts, the
     *  lists, the 認識 words' characters and the widgets again, which froze the app for a while when many words came.
     *  (groupOps: the words of the videos' 影片詞組; ops: the words to put in.) Returns the ones that wait for their
     *  language. */
    fun applyBrowser(groupOps: List<List<String>>, groups: Map<String, List<String>>, ops: List<List<String>>): List<List<String>> {
        val t = now
        var any = false
        for (op in groupOps) if (op.size >= 4 && op[1] != "k" && op[3].isNotEmpty()) {
            val id = op[3]; val g = groups[id] ?: emptyList()
            if ((progress.groupTime[id] ?: -1.0) <= 0) progress.groupTime[id] = t
            val old = progress.groupInfo[id] ?: mutableListOf()
            progress.groupInfo[id] = mutableListOf(old.getOrNull(0) ?: (g.firstOrNull() ?: id), g.getOrNull(1) ?: "", old.getOrNull(2) ?: "")
            val wk = id + "\u0001" + op[0]
            if ((progress.groupWords[wk] ?: -1.0) <= 0) progress.groupWords[wk] = t + (progress.groupWords.size % 1000) / 1e6
            any = true
        }
        val waiting = ArrayList<List<String>>()
        for ((i, op) in ops.withIndex()) {
            if (op.size < 2) continue
            val k = op[0]
            if (op[1] == "g") continue           // (only its group: done when it came)
            // (the sentence the word was saved from, at most 5 kept; a subtitle line's with its second-language line
            // and the video it's from)
            if (op.size >= 3) {
                val s = op[2].trim()
                if (s.isNotEmpty()) {
                    val list = progress.found[k] ?: mutableListOf()
                    list.remove(s); list.add(s)
                    progress.found[k] = list.takeLast(5).toMutableList()
                    val tr = op.getOrNull(4)?.trim() ?: ""
                    val g = op.getOrNull(3) ?: ""
                    if (tr.isNotEmpty() || g.isNotEmpty()) {
                        val old = progress.foundInfo[s]
                        progress.foundInfo[s] = mutableListOf(tr.ifEmpty { old?.getOrNull(0) ?: "" }, g.ifEmpty { old?.getOrNull(1) ?: "" })
                    }
                    any = true
                }
            }
            if (op[1] == "s") {
                if ((progress.saved[k] ?: -1.0) <= 0) { progress.saved[k] = t + (ops.size - i) * 0.001; any = true }
                continue
            }
            // 認識 → 認識, f → 熟悉, 加到不熟 → 不熟; another language's word waits for it
            val want = if (op[1] == "k") WordMark.KNOWN else if (op[1] == "f") WordMark.FAMILIAR else WordMark.UNKNOWN
            if (cardFor(k) == null && Lang.kind(k) != lang) { waiting.add(op); continue }
            if ((progress.status[k] ?: 0) == want) continue
            progress.status[k] = want
            progress.added[k] = t
            if (want == 1) progress.streak.remove(k) else if (progress.streak[k] == null) progress.streak[k] = 0
            any = true
        }
        if (any) { changed(); save() }
        return waiting
    }

    /** 你看到、聽到的句子: the sentences a word was saved from in the browser add-on (the newest last) */
    fun foundSentences(key: String): List<String> = progress.found[key] ?: emptyList()
    /** a found sentence's second-language line (a subtitle line's English), "" none */
    fun foundTranslation(sentence: String): String = progress.foundInfo[sentence]?.getOrNull(0) ?: ""
    /** the name of the video / episode a found sentence is from (its 影片詞組), null none */
    fun foundSource(sentence: String): String? {
        val g = progress.foundInfo[sentence]?.getOrNull(1) ?: return null
        if (g.isEmpty()) return null
        return progress.groupInfo[g]?.firstOrNull() ?: g
    }
    /** 例句填空: the sentences you saved the word from yourself, the word blanked out (with the second-language line
     *  as their meaning); a word with none: the dictionary's example sentences */
    fun blanks(c: Card): List<Example> {
        val mine = foundSentences(c.k).filter { c.h.isNotEmpty() && it.contains(c.h) }.map { s ->
            Example(h = s, r = listOf(s, s, s), z = foundTranslation(s), n = "", bh = s.replace(c.h, "＿＿"), br = null)
        }
        return if (mine.isEmpty()) c.blankExamples else mine
    }

    fun addToGroup(id: String, name: String, url: String, key: String) {
        val t = now
        if ((progress.groupTime[id] ?: -1.0) <= 0) progress.groupTime[id] = t
        val old = progress.groupInfo[id] ?: mutableListOf()
        progress.groupInfo[id] = mutableListOf(old.getOrNull(0) ?: name, url, old.getOrNull(2) ?: "")
        val wk = id + "\u0001" + key
        if ((progress.groupWords[wk] ?: -1.0) <= 0) progress.groupWords[wk] = t + (progress.groupWords.size % 1000) / 1e6
        changed(); save()
    }
    /** every word's place (新詞 0, 認識 1, 不熟 2), for handing to the browser add-on */
    fun progressStatus(): Map<String, Int> = progress.status
    fun removeFromGroup(id: String, key: String) { progress.groupWords[id + "\u0001" + key] = -now; changed(); save() }
    fun deleteGroup(id: String) {
        progress.groupTime[id] = -now
        if (practiceGroup == id) practiceGroup = null
        changed(); save()
    }
    fun renameGroup(id: String, name: String) {
        val info = progress.groupInfo[id] ?: mutableListOf()
        progress.groupInfo[id] = mutableListOf(name, info.getOrNull(1) ?: "", info.getOrNull(2) ?: "")
        progress.groupTime[id] = now
        changed(); save()
    }

    // 自己的範圍: a name and the 影片詞組 chosen for it (創作範圍), kept in the third of each group's groupInfo, one
    // name a line (the same as the iPhone app's); practising "folder:<name>" is all its groups' words
    fun groupFolderList(id: String): List<String> =
        progress.groupInfo[id]?.getOrNull(2)?.split("\n")?.map { it.trim() }?.filter { it.isNotEmpty() } ?: emptyList()
    private fun putFolders(id: String, list: List<String>) {
        val info = progress.groupInfo[id] ?: mutableListOf(id, "")
        val clean = list.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        progress.groupInfo[id] = mutableListOf(info.getOrNull(0) ?: id, info.getOrNull(1) ?: "", clean.joinToString("\n"))
        // (the change wins when another device's backup is read, without the group moving to the top of the list)
        val t = Math.abs(progress.groupTime[id] ?: 0.0)
        progress.groupTime[id] = (if (t > 0) t else now) + 0.001
    }
    /** a 範圍 made or changed: its name and its groups (old: the name it had, when it's renamed) */
    fun saveFolder(old: String?, name: String, groups: Set<String>) {
        val n = name.trim()
        if (n.isEmpty()) return
        for (g in groupIds) {
            val list = groupFolderList(g)
            val out = list.filter { it != n && it != old }.toMutableList()
            if (g in groups) out.add(n)
            if (out != list) putFolders(g, out)
        }
        changed(); save()
        if (old != null && old != n && practiceGroup == "folder:$old") practiceGroup = "folder:$n"
    }
    /** a 範圍 gone (its groups stay) */
    fun deleteFolder(f: String) {
        for (g in groupIds) if (f in groupFolderList(g)) putFolders(g, groupFolderList(g).filter { it != f })
        changed(); save()
        if (practiceGroup == "folder:$f") practiceGroup = null
    }
    /** the 範圍 of the language shown */
    val groupFolders: List<String> get() = groupIds.flatMap { groupFolderList(it) }.distinct().sorted()
    /** a 範圍's groups, the newest first */
    fun folderGroups(f: String): List<String> = groupIds.filter { f in groupFolderList(it) }
    fun isFolderRef(g: String): Boolean = g.startsWith("folder:") && folderGroups(g.removePrefix("folder:")).isNotEmpty()

    /** many words at once to 認識 (or back to 新詞) */
    fun markAll(list: List<Card>, known: Boolean) {
        val t = now
        for (c in list) {
            if (known) {
                if (WordMark.knows(progress.status[c.k])) continue
                progress.status[c.k] = 1; progress.streak.remove(c.k)
            } else {
                if ((progress.status[c.k] ?: 0) == 0) continue
                progress.status[c.k] = 0; progress.streak.remove(c.k)
            }
            progress.added[c.k] = t
        }
        undoStack.clear(); canUndo = false
        changed(); save()
    }

    /** progress on a level of the word list (HSK / TOCFL) */
    fun hskProgress(level: Int): MarkCount {
        rev
        val p = MarkCount()
        for (c in cards) if (inTopic(c, level)) { p.total++; p.add(progress.status[c.k]) }
        return p
    }

    // MARK: lists

    fun status(c: Card): Int? { rev; return progress.status[c.k] }
    fun streak(c: Card): Int { rev; return progress.streak[c.k] ?: 0 }

    fun newQueue(n: Int, topic: Int = -1): List<Card> {
        rev
        if (topic != queueTopic) { queueTopic = topic; newStart = 0 }
        // 新詞 → 常用度 (很常用 … 少見, topics -105 … -101): the whole dictionary's new words of that step, the most
        // common first
        if (topic in -105..-101) {
            val level = -100 - topic
            // (the steps by how full the 常用度 ring is: FreqLevels)
            val b = com.unoki99.fangfang.ui.FreqLevels.bounds(level)
            val lo = b.first
            val hi = if (b.last == Int.MAX_VALUE - 1) Int.MAX_VALUE else b.last + 1
            val out = ArrayList<Card>()
            var first: Int? = null
            var i = maxOf(newStart, lo)
            val z = zh
            if (isZh && z != null && z.lang == lang) {
                val end = minOf(hi, z.entries.size)
                while (i < end && out.size < n) {
                    val k = z.entries[i].k
                    if ((progress.status[k] ?: 0) == 0) cardFor(k)?.let { if (first == null) first = i; out.add(it) }
                    i++
                }
                newStart = first ?: end
            } else {
                val end = minOf(hi, cards.size)
                while (i < end && out.size < n) {
                    if ((progress.status[cards[i].k] ?: 0) == 0) { if (first == null) first = i; out.add(cards[i]) }
                    i++
                }
                newStart = first ?: end
            }
            return out
        }
        val out = ArrayList<Card>()
        var i = newStart
        var first: Int? = null
        while (i < cards.size && out.size < n) {
            val c = cards[i]
            if ((progress.status[c.k] ?: 0) == 0 && (topic < 0 || (if (Lang.isFreqTopic(topic)) inTopic(c, topic) else c.cats?.contains(topic) == true))) {
                if (first == null) first = i
                out.add(c)
            }
            i++
        }
        newStart = first ?: cards.size
        return out
    }

    private fun list(vararg of: Int): List<Card> {
        rev
        val key = listKey("s" + of.joinToString("+"))
        listCache[key]?.let { return it }
        val added = progress.added
        val out = progress.status.mapNotNull { (k, v) -> if (v in of && isShownLanguage(k)) cardFor(k) else null }
            .sortedByDescending { added[it.k] ?: 0.0 }
        listCache[key] = out
        return out
    }
    /** 不熟's words: the 熟悉 ones too (both are practised) */
    val unknownCards: List<Card> get() = list(WordMark.UNKNOWN, WordMark.FAMILIAR)
    /** 認識's words: the 熟悉 ones too */
    val knownCards: List<Card> get() = list(WordMark.KNOWN, WordMark.FAMILIAR)
    /** only the 認識 / the 熟悉 / the 不熟 ones */
    val activeCards: List<Card> get() = list(WordMark.KNOWN)
    val familiarCards: List<Card> get() = list(WordMark.FAMILIAR)
    val newlyUnknownCards: List<Card> get() = list(WordMark.UNKNOWN)

    // MARK: changes

    fun mark(c: Card, known: Boolean, undoable: Boolean = true) = mark(c, if (known) WordMark.KNOWN else WordMark.UNKNOWN, undoable)
    /** a word marked 認識, 熟悉 or 不熟 (WordMark) */
    fun mark(c: Card, to: Int, undoable: Boolean = true) {
        val known = to == WordMark.KNOWN
        if (undoable) {
            undoStack.add(Undo(c.k, progress.status[c.k], progress.added[c.k], progress.streak[c.k]))
            if (undoStack.size > 50) undoStack.removeAt(0)
            canUndo = true
        }
        progress.status[c.k] = to
        progress.added[c.k] = now
        if (known) progress.streak.remove(c.k) else if (progress.streak[c.k] == null) progress.streak[c.k] = 0
        changed(); save()
    }

    fun undo() {
        val u = undoStack.removeLastOrNull() ?: return
        if (u.status != null) progress.status[u.key] = u.status else progress.status.remove(u.key)
        if (u.added != null) progress.added[u.key] = u.added else progress.added.remove(u.key)
        if (u.streak != null) progress.streak[u.key] = u.streak else progress.streak.remove(u.key)
        canUndo = undoStack.isNotEmpty()
        changed(); save()
    }

    /** a dictionary word's place (新詞 0, 認識 1, 不熟 2), also for a word that isn't one of the cards */
    fun wordStatus(key: String): Int { rev; return progress.status[key] ?: 0 }
    /** 認識: the word to 認識, or tap again to take it back out to 新詞 */
    fun toggleKnown(key: String) = setWord(key, if (wordStatus(key) == 1) 0 else 1)
    /** a keyboard's D: 認識 (as it is when it already is) */
    fun keyKnown(key: String) { if (wordStatus(key) != 1) setWord(key, 1) }
    /** a keyboard's A: 不熟, and S: 收藏 alone (the same keys as the browser add-on's) */
    fun keyUnknown(key: String) { if (wordStatus(key) != 2) setWord(key, 2) }
    fun keySave(key: String) { if (!isSaved(key)) toggleSaved(key) }
    /** 熟悉: known passively; again: back to 新詞 */
    fun toggleFamiliar(key: String) = setWord(key, if (wordStatus(key) == WordMark.FAMILIAR) 0 else WordMark.FAMILIAR)
    /** a keyboard's F: 熟悉 */
    fun keyFamiliar(key: String) { if (wordStatus(key) != WordMark.FAMILIAR) setWord(key, WordMark.FAMILIAR) }
    /** 加到「不熟」: or tap again to take it back out to 新詞 */
    fun toggleUnknownWord(key: String) = setWord(key, if (wordStatus(key) == 2) 0 else 2)
    fun setWord(key: String, status: Int) {
        val c = cardFor(key)
        if (c != null) {
            if (status in 1..3) mark(c, status, false) else forget(c)
            return
        }
        progress.status[key] = status
        progress.added[key] = now
        if (WordMark.learns(status)) { if (progress.streak[key] == null) progress.streak[key] = 0 } else progress.streak.remove(key)
        if (status == 0) progress.srs.remove(key)
        changed(); save()
    }

    fun forget(c: Card) {
        progress.status[c.k] = 0
        progress.added[c.k] = now
        progress.streak.remove(c.k)
        progress.srs.remove(c.k)
        changed(); save()
    }

    /** study answer; returns true when the word has been learned (moved to 認識) or a review was answered right.
     *  A word learned in practice comes back after 1 day, then 3, then each time about 2.5× longer (SM-2:
     *  Algorithm SM-2, (C) Copyright SuperMemo World, 1991. www.supermemo.com); answered wrong it goes back to 不熟. */
    fun answer(c: Card, correct: Boolean, goal: Int): Boolean {
        val st = progress.status[c.k]
        val review = st == 1 && isDue(c.k)
        if (!WordMark.learns(st) && !review) return false
        val t = now
        val s = progress.srs[c.k]?.toMutableList() ?: mutableListOf(0.0, 0.0, SRS.EASE, 0.0, 0.0, 0.0)
        while (s.size < 6) s.add(0.0)
        var done = false
        if (review) {
            if (correct) {
                val iv = if (s[1] < 1) 1.0 else if (s[1] < 2) 3.0 else Math.round(s[1] * s[2]).toDouble()
                s[1] = minOf(iv, SRS.LONGEST); s[3] += 1
                s[0] = t + SRS.days(s[1])
                done = true
            } else {
                // forgotten: back to 不熟 (learned again from the start)
                s[2] = maxOf(SRS.MIN_EASE, s[2] - 0.2); s[4] += 1; s[1] = 0.0; s[0] = 0.0
                progress.status[c.k] = 2; progress.added[c.k] = t; progress.streak[c.k] = 0
            }
        } else if (correct) {
            val n = (progress.streak[c.k] ?: 0) + 1
            if (n >= goal) {
                // learned: to 認識, back for review tomorrow
                progress.status[c.k] = 1; progress.added[c.k] = t; progress.streak.remove(c.k)
                s[1] = 1.0; s[3] += 1; s[0] = t + SRS.days(1.0)
                done = true
            } else progress.streak[c.k] = n
        } else progress.streak[c.k] = 0
        s[5] = t
        progress.srs[c.k] = s
        // 練習統計
        val day = SRS.dayKey(Lang.names[lang], java.util.Date())
        val l = progress.log[day]?.toMutableList() ?: mutableListOf(0, 0, 0)
        while (l.size < 3) l.add(0)
        if (correct) l[0] += 1 else l[1] += 1
        if (done && !review) l[2] += 1
        progress.log[day] = l
        changed(); save()
        return done
    }

    /** an answer that says nothing about whether a word is known (en 或 ett, a form of it…): only counted for the day */
    fun tally(correct: Boolean) {
        val day = SRS.dayKey(Lang.names[lang], java.util.Date())
        val l = progress.log[day]?.toMutableList() ?: mutableListOf(0, 0, 0)
        while (l.size < 3) l.add(0)
        l[if (correct) 0 else 1] += 1
        progress.log[day] = l
        changed(); save()
    }

    /** a word learned in practice whose review time has come */
    fun isDue(k: String, at: Double = now): Boolean {
        val s = progress.srs[k] ?: return false
        return s.size >= 2 && s[1] >= 1 && s[0] <= at
    }
    /** 練習中: learned in practice, but its reviews haven't made sure of it yet */
    fun isLearning(k: String): Boolean {
        val s = progress.srs[k] ?: return false
        return progress.status[k] == 1 && s.size >= 2 && s[1] >= 1 && s[1] < SRS.MATURE_DAYS
    }
    /** the days until a word comes back (null: not scheduled) */
    fun reviewDays(c: Card): Int? {
        if (progress.status[c.k] != 1) return null
        val s = progress.srs[c.k] ?: return null
        return if (s.size >= 2 && s[1] >= 1) s[1].toInt() else null
    }
    /** the words of the shown language that are due for review now (in 練習範圍; allDueCards: whatever it is) */
    val dueCards: List<Card> get() = due(true)
    val allDueCards: List<Card> get() = due(false)
    private fun due(inScope: Boolean): List<Card> {
        rev
        // (練習範圍 熟悉: reviews are 認識 words, so none)
        if (inScope && practiceGroup == FAMILIAR_SCOPE) return emptyList()
        val t0 = now
        val t = if (inScope) practiceTopic else -1
        // (kept for a minute: words come due by the hour or day, not by the second)
        if (t0 - dueMadeAt > 60) listCache.keys.removeAll { it.startsWith("d") }
        val key = listKey("d$t")
        listCache[key]?.let { return it }
        val scoped = t >= 0 && practiceTopics.any { it.id == t }
        val out = progress.srs.mapNotNull { (k, s) ->
            if (s.size < 2 || s[1] < 1 || s[0] > t0 || progress.status[k] != 1 || Lang.kind(k) != lang) return@mapNotNull null
            val c = cardFor(k) ?: return@mapNotNull null
            if (scoped && !inTopic(c, t)) null else c
        }
        listCache[key] = out
        dueMadeAt = t0
        return out
    }
    /** 開始練習 / 例句填空: the words due for review first, then the 不熟 words */
    val studyCards: List<Card> get() = dueCards.shuffled() + practiceCards

    // MARK: what practice shows

    /** 主要解釋 = 英文 (設定, each of 台語, 華語, 客語): a card's English meanings (null: the dictionary's own;
     *  粵語's and 日語's are English already). 台語's: TwEnglish. */
    /** 詞典's card: a word of the language not seen yet, picked at random (the more common ones more often) */
    fun randomNewWord(avoid: Set<String>): String? {
        val n = cards.size
        if (n == 0) return null
        repeat(400) {
            val x = Math.random()
            val k = cards[minOf(n - 1, (x * x * n).toInt())].k
            if (k !in avoid && (progress.status[k] ?: 0) == 0) return k
        }
        return null
    }
    /** one of 今天要學的詞 */
    fun isInToday(k: String): Boolean { rev; return Prefs.dailyNew.value > 0 && pickedToday(progress.week[k] ?: 0.0) }
    fun isNewWord(k: String): Boolean = (progress.status[k] ?: 0) == 0
    /** the English meanings, whichever language 設定 shows them in (台語: Wiktionary's; 華語, 客語: the dictionary's) */
    fun allEnglish(c: Card): List<String>? {
        val kind = Lang.kind(c.k)
        if (kind == 0) return TwEnglish.meanings(c.k).takeIf { it.isNotEmpty() }
        val d = zh ?: return null
        if (d.lang != kind) return null
        val e = Lang.charOf(c.k)?.let { d.entryForChar(it, "") } ?: d.entry(c.k)
        return e?.enList?.takeIf { it.isNotEmpty() }
    }
    fun englishMeanings(c: Card): List<String>? {
        val kind = Lang.kind(c.k)
        if (kind == 0) {
            if (!Prefs.twEnglish.value) return null
            return TwEnglish.meanings(c.k).takeIf { it.isNotEmpty() }
        }
        val on = when (kind) { 1 -> ZhMeaning.main; 3 -> Prefs.hakEnglish.value; else -> false }
        if (!on) return null
        val d = zh ?: return null
        if (d.lang != kind) return null
        return zhEntry(c)?.let { if (kind == 1) it.foreign else it.enList }?.takeIf { it.isNotEmpty() }
    }
    /** 華語, 客語: a card's entry in the dictionary (a character card's: of the reading on the card) */
    fun zhEntry(c: Card): ZhEntry? {
        val d = zh ?: return null
        return Lang.charOf(c.k)?.let { d.entryForChar(it, c.zs?.firstOrNull() ?: "") } ?: d.entry(c.k)
    }
    class ZhColumns(val zh: List<String>, val en: List<String>, val sv: List<String>, val svLabel: String)
    /** what a 華語 card shows of its meanings: the two languages chosen in 設定, as its entry does (a word without Swedish:
     *  its English; without either: the 中文 ones). null: not a 華語 card */
    fun zhColumns(c: Card): ZhColumns? {
        if (Lang.kind(c.k) != 1 || zh?.lang != 1) return null
        val e = zhEntry(c); val pair = ZhMeaning.pair
        val sv = if (pair == 0) emptyList() else e?.svList ?: emptyList()
        val en = if (pair == 1 && sv.isNotEmpty()) emptyList() else e?.enList ?: emptyList()
        val zhs = if (pair == 2 && !(en.isEmpty() && sv.isEmpty())) emptyList() else c.d.map { it.t }
        return ZhColumns(zhs, en, sv, if (e != null && ZhSwedish.guessed(e.k)) tr("瑞（推測）") else tr("瑞"))
    }
    /** the meaning practice shows for a card: the English (the first two) when that's chosen, or the first meaning */
    fun practiceMeaning(c: Card): Pair<String, String> {
        englishMeanings(c)?.let { return "" to it.take(2).joinToString("; ") }
        return (c.d.firstOrNull()?.p ?: "") to c.firstMeaning
    }
    /** 寫字題: a word of 1–4 characters, all of them 漢字 */
    fun canWrite(h: String): Boolean {
        val cps = h.codePoints().toArray()
        return cps.size in 1..4 && cps.all { Character.isIdeographic(it) }
    }

    /** the place's other way(s) of saying a card's word: (羅馬字, 方音) */
    fun alsoSaid(card: Card, rom: Int, place: Int): List<Pair<String, String>> {
        if (card.isZh) return emptyList()
        val d = dict ?: return emptyList()
        if (place < 0) return emptyList()
        val r = if (rom == 3) 3 else rom.coerceIn(0, 2)
        return d.alsoSaid(card.k, place).map { Pair(d.codes(it, r, place), d.codes(it, 3, place)) }
    }

    private fun zhSyl(card: Card): List<String> = when (Prefs.zhPlace.value) {
        // (四川話: the dictionary entry's reading, when it has one)
        2 -> zh?.entry(card.k)?.sc ?: card.zl ?: card.zs!!
        1 -> card.zl ?: card.zs!!
        else -> card.zs!!
    }

    fun cardHan(card: Card, place: Int, base: Int): Styled {
        val z = zh
        if (card.zs != null && z != null) return z.hanText(card.h, zhSyl(card), base)
        val d = dict
        if (EngineSettings.toneSystem != 0 && d != null) return d.hanText(card.k, place, base)
        return styled(card.h, base)
    }

    fun cardRom(card: Card, rom: Int, place: Int): Styled {
        val z = zh
        if (card.zs != null && z != null) return z.reading(zhSyl(card), Prefs.zhRom.value)
        val r = if (rom == 3) 3 else rom.coerceIn(0, 2)
        val d = dict
        // (方音 only: the 方音 is the reading)
        if (r == 3) return if (d != null) d.wordText(card.k, 3, place) else styled(card.zy(place))
        if (EngineSettings.toneSystem != 0 && d != null) return d.wordText(card.k, r, place)
        if (place >= 0 && d != null && d.guessedSyllables(card.k, place).isNotEmpty()) return d.wordText(card.k, r, place)
        return styled(card.rom(r, place))
    }

    fun cardZy(card: Card, place: Int): Styled {
        if (card.isZh) return emptyList()       // 華語: one reading line (拼音 or 注音)
        if (Prefs.rom.value == 3) return emptyList()      // 方音 only: it's the reading line already
        val d = dict
        if ((place >= 0 || EngineSettings.toneSystem != 0) && d != null) return d.wordText(card.k, 3, place)
        return styled(card.zy(place))
    }

    /** 客語: an example sentence in the dictionary's words (as in 轉換), the card's word kept whole and read as the
     *  card reads it */
    fun examplePieces(d: ZhDict, card: Card, text: String): List<ZhPiece> {
        val syl = card.zs
        if (syl == null || card.h.isEmpty() || !text.contains(card.h)) return d.convertPieces(text)
        val parts = text.split(card.h)
        val word = card.h.cps()
        val out = ArrayList<ZhPiece>()
        for ((i, part) in parts.withIndex()) {
            out.addAll(d.convertPieces(part))
            if (i < parts.size - 1) out.add(ZhPiece(word, syl.take(word.size), null))
        }
        return out
    }

    fun dictExample(d: Dict, card: Card, x: Example): List<String>? =
        d.raw.ex[card.k]?.flatten()?.firstOrNull { it.size > 3 && it[0] == x.h && it[3] == x.n }

    fun exampleRom(card: Card, x: Example, rom: Int, place: Int): Styled {
        val z = zh
        // 瑞典語: the sentence with its words split into morphemes (sam-tyck-lig-a)
        if (card.isZh && z != null && z.isSv) return if (Prefs.zhRom.value == 0) z.svSentence(x.h, true, null) else emptyList()
        if (x.w != null && z != null) return z.sentence(ZhDict.pieces(x.h, x.w), Prefs.zhRom.value, Prefs.zhPlace.value)
        // (客語: the sentences have no reading of their own: the dictionary's words, as in 轉換)
        if (card.isZh) return if (z != null) z.sentence(examplePieces(z, card, x.h), Prefs.zhRom.value, Prefs.zhPlace.value) else styled("")
        val r = if (rom == 3) 3 else rom.coerceIn(0, 2)
        val d = dict
        if ((place >= 0 || EngineSettings.toneSystem != 0 || r == 3) && d != null) {
            val e = dictExample(d, card, x)
            if (e != null) return d.sentenceText(e[1], r, place, e[0], if (e.size > 2) e[2] else null)
        }
        return styled(x.r[minOf(r, x.r.size - 1)])
    }

    fun exampleHan(card: Card, x: Example, place: Int, base: Int): Styled {
        val z = zh
        // 瑞典語: each word in its morphemes' colours
        if (card.isZh && z != null && z.isSv) return z.svSentence(x.h, false, base)
        if (x.w != null && z != null) return z.sentenceHan(ZhDict.pieces(x.h, x.w), Prefs.zhPlace.value, base)
        if (card.isZh) return if (z != null) z.sentenceHan(examplePieces(z, card, x.h), Prefs.zhPlace.value, base) else styled(x.h, base)
        val d = dict
        if ((place >= 0 || EngineSettings.toneSystem != 0) && d != null) {
            val e = dictExample(d, card, x)
            if (e != null) return d.exampleHanText(e[0], e[1], place, if (e.size > 2) e[2] else null, base)
        }
        return styled(x.h, base)
    }

    fun blankRom(card: Card, x: Example, rom: Int, place: Int): Styled? {
        val z = zh
        if (card.isZh && z != null && z.isSv) return null
        if (x.w != null && z != null) return z.sentence(ZhDict.pieces(x.h, x.w), Prefs.zhRom.value, Prefs.zhPlace.value, blank = card.h)
        if (card.isZh) return z?.sentence(examplePieces(z, card, x.h), Prefs.zhRom.value, Prefs.zhPlace.value, blank = card.h)
        val r = if (rom == 3) 3 else rom.coerceIn(0, 2)
        val d = dict
        if ((place >= 0 || r == 3) && d != null) {
            val e = dictExample(d, card, x)
            if (e != null) {
                val ps = d.blankSentencePieces(e[1], e[0], Dict.codesOf(card.k).split(' '), r, place)
                if (ps != null) return guessColored(ps)
            }
        }
        return x.br?.let { styled(it[minOf(r, it.size - 1)]) }
    }

    fun cardHasGuess(card: Card, place: Int): Boolean {
        if (card.isZh) return false
        val d = dict ?: return false
        if (place < 0) return false
        return card.d.any { def -> def.x.any { x -> dictExample(d, card, x)?.let { d.hasGuess(it[1], it[0], place) } ?: false } }
    }

    fun isGuessed(card: Card, place: Int): Boolean {
        if (card.isZh) return false
        val d = dict ?: return false
        if (place < 0 || !cardDiffers(card, place)) return false
        return !d.isStated(card.k, place) || d.guessedSyllables(card.k, place).isNotEmpty()
    }

    fun cardDiffers(card: Card, place: Int): Boolean = if (card.isZh) false else dict?.differsFromCommon(card.k, place) ?: card.differs(place)

    /** status of a dictionary word in the cards: null = not a card */
    fun cardStatus(key: String): Int? { rev; if (cardFor(key) == null) return null; return progress.status[key] ?: 0 }

    fun toggleUnknown(key: String) {
        val c = cardFor(key) ?: return
        if (progress.status[key] == 2) forget(c) else mark(c, false, undoable = false)
    }

    // MARK: 收藏

    fun isSaved(key: String): Boolean { rev; return (progress.saved[key] ?: -1.0) > 0 }

    fun toggleSaved(key: String) {
        progress.saved[key] = if (isSaved(key)) -now else now
        changed(); save()
    }

    // MARK: 自訂

    val ownKeys: List<String> get() { rev; return progress.own.filter { it.value > 0 && Lang.kind(it.key) == 0 }.entries.sortedByDescending { it.value }.map { it.key } }
    /** 華語, 粵語, 客語, 日語, 瑞典語: your own words of that language, newest first (engine/ZhOwn.kt) */
    fun zhOwnKeys(lang: Int): List<String> { rev; return progress.own.filter { it.value > 0 && ZhOwnWords.isOwn(it.key) && Lang.kind(it.key) == lang }.entries.sortedByDescending { it.value }.map { it.key } }
    /** what ZhDict reads your own words from */
    fun zhOwnSnapshot(): Map<Int, List<ZhOwnWords.Word>> {
        val m = HashMap<Int, MutableList<ZhOwnWords.Word>>()
        for ((k, t) in progress.own) {
            if (t <= 0 || !ZhOwnWords.isOwn(k)) continue
            val i = ownInfo(k)
            m.getOrPut(Lang.kind(k)) { ArrayList() }.add(ZhOwnWords.Word(k, ZhOwnWords.han(k), ZhOwnWords.syllables(k), i.first, i.second))
        }
        return m
    }
    fun isOwn(key: String): Boolean { rev; return (progress.own[key] ?: -1.0) > 0 }
    fun addOwn(key: String, meaning: String = "", example: String = "") { addOwn(listOf(Triple(key, meaning, example))) }
    /** several at once (加入 CSV 檔): one save. Each: key, meaning, example */
    fun addOwn(words: List<Triple<String, String, String>>) {
        val t = now
        for ((i, w) in words.withIndex()) {
            progress.own[w.first] = t + i * 0.001       // (the file's order, newest last)
            val m = w.second.trim(); val x = w.third.trim()
            if (m.isEmpty() && x.isEmpty()) progress.ownInfo.remove(w.first) else progress.ownInfo[w.first] = mutableListOf(m, x)
        }
        changed(); save(); applyOwn()
    }
    /** a word's own meaning and example sentence ("" when none) */
    fun ownInfo(key: String): Pair<String, String> { val i = progress.ownInfo[key] ?: emptyList<String>(); return Pair(i.getOrElse(0) { "" }, i.getOrElse(1) { "" }) }
    fun removeOwn(key: String) { progress.own[key] = -now; changed(); save(); applyOwn() }
    fun applyOwn() {
        val keys = ownKeys.toSet()
        dict?.userInfo = progress.ownInfo.filterKeys { it in keys }
        dict?.setUserWords(keys)
        // (華語 …: the dictionary in use read again when its own words changed)
        val snap = zhOwnSnapshot()
        fun sig(l: List<ZhOwnWords.Word>?) = (l ?: emptyList()).map { it.key + "\u0001" + it.meaning + "\u0001" + it.example }.toSet()
        val z = zh
        val changedLang = z != null && sig(ZhOwnWords.words[z.lang]) != sig(snap[z.lang])
        ZhOwnWords.words = snap
        if (changedLang && z != null) dictionaryChanged(z.lang)
    }

    fun rankOf(key: String): Int = rank[key] ?: Int.MAX_VALUE

    /** how common a word is, for the bars beside it (0 = the most common; MAX_VALUE: not known): its place in the
     *  dictionary for 華語 / 粵語 / 客語 / 日語 (their files are in that order), in the cards for 台語 */
    fun freqRank(key: String): Int {
        val kind = Lang.kind(key)
        val z = zh
        if (z != null && kind == zhKind) return z.index[key] ?: Int.MAX_VALUE
        if (kind == 0) return (if (lang == 0) rank[key] else other?.rank?.get(key)) ?: Int.MAX_VALUE
        return Int.MAX_VALUE
    }

    fun addUnknown(keys: List<String>) {
        var n = 0
        val t = now
        for (k in keys) if (cardFor(k) != null && (progress.status[k] ?: 0) == 0) {
            progress.status[k] = 2; progress.added[k] = t; progress.streak[k] = 0; n++
        }
        if (n > 0) { changed(); save() }
    }

    fun saveAll(keys: List<String>) {
        val t = now
        for ((i, k) in keys.withIndex()) if (!isSaved(k)) progress.saved[k] = t + (keys.size - i) * 0.001
        changed(); save()
    }

    fun unsave(keys: List<String>) {
        val t = now
        for (k in keys) progress.saved[k] = -t
        changed(); save()
    }

    val savedKeys: List<String> get() { rev; return progress.saved.filter { it.value > 0 && isShownLanguage(it.key) }.entries.sortedByDescending { it.value }.map { it.key } }

    // MARK: 收藏 of one meaning

    fun isSaved(s: SavedSense): Boolean { rev; return (progress.senses[s.id] ?: -1.0) > 0 }
    fun toggleSaved(s: SavedSense) { progress.senses[s.id] = if (isSaved(s)) -now else now; changed(); save() }
    fun unsave(s: SavedSense) { progress.senses[s.id] = -now; changed(); save() }

    /** saved meanings, newest first */
    val savedSenses: List<SavedSense> get() {
        rev
        return progress.senses.filter { it.value > 0 }.entries.sortedByDescending { it.value }.mapNotNull { SavedSense.fromId(it.key) }
            .filter { it.ex.isEmpty() && isShownLanguage(it.key) }
    }
    /** words with at least one meaning saved (the blue star in 轉換) */
    val savedSenseKeys: Set<String> get() = savedSenses.map { it.key }.toSet()

    /** an earlier version could save single sentences: each becomes its whole meaning */
    private fun migrateSenses() {
        var ch = false
        val t0 = now
        for ((id, t) in progress.senses.entries.toList()) {
            if (t <= 0) continue
            val s = SavedSense.fromId(id) ?: continue
            if (s.ex.isEmpty()) continue
            val m = SavedSense(s.key, s.sense).id
            if ((progress.senses[m] ?: -1.0) < t) progress.senses[m] = t
            progress.senses[id] = -t0
            ch = true
        }
        if (ch) save()
    }

    private fun q(s: String) = if (s.any { it == ';' || it == '"' || it == '\n' }) "\"" + s.replace("\"", "\"\"") + "\"" else s

    fun savedCSV(d: Dict): String {
        val rows = arrayListOf("詞;皓羅;詞性;釋義;例句;例句皓羅;例句華語;音檔;例句音檔")
        for (k in savedKeys) {
            val h = Dict.hanOf(k); val r = d.word(k, 0, -1)
            val audio = d.raw.au[k]?.let { "$it(1)" } ?: ""
            val senses = d.senses(k)
            if (senses.isEmpty()) rows.add(listOf(h, r, "", "", "", "", "", audio, "").joinToString(";") { q(it) })
            for (s in senses) {
                val x = s.ex.firstOrNull()
                rows.add(listOf(h, r, s.pos, s.text, x?.getOrNull(0) ?: "", if (x != null && x.size > 1) d.sentence(x[1], 0) else "",
                    x?.getOrNull(2) ?: "", audio, x?.getOrNull(3) ?: "").joinToString(";") { q(it) })
            }
        }
        // saved meanings: one row each; its sentences one after another, separated by <br> (a line break in Anki)
        for (s in savedSenses) {
            val senses = d.senses(s.key)
            if (s.sense >= senses.size) continue
            val m = senses[s.sense]
            val h = Dict.hanOf(s.key); val r = d.word(s.key, 0, -1)
            val audio = d.raw.au[s.key]?.let { "$it(1)" } ?: ""
            val xs = m.ex
            rows.add(listOf(h, r, m.pos, m.text,
                xs.joinToString("<br>") { it.getOrNull(0) ?: "" },
                xs.joinToString("<br>") { if (it.size > 1) d.sentence(it[1], 0) else "" },
                xs.joinToString("<br>") { it.getOrNull(2) ?: "" },
                audio,
                xs.joinToString("<br>") { it.getOrNull(3) ?: "" }).joinToString(";") { q(it) })
        }
        return "﻿" + rows.joinToString("\n") + "\n"
    }

    /** 華語 收藏 as CSV: word, 拼音 with tone numbers (a space between syllables), meaning (English first),
     *  sentences (a blank line between them); saved words first, then saved meanings */
    fun zhSavedCSV(d: ZhDict): String {
        fun qc(s: String) = if (s.any { it == ',' || it == '"' || it == '\n' }) "\"" + s.replace("\"", "\"\"") + "\"" else s
        fun numbered(e: ZhEntry) = e.syl(Prefs.zhPlace.value).filter { it != "-" && it != "_" }.joinToString(" ") { s ->
            val t = Zhuyin.tone(s); Zhuyin.plainSyllable(s).replace("v", "ü") + (if (t == 0) 5 else t)
        }
        val rows = arrayListOf("word,pronunciation,meaning,sentences")
        for (k in savedKeys) {
            val e = d.entry(k) ?: continue
            val meaning = e.en ?: e.senses.joinToString("；") { it.text }
            rows.add(listOf(e.h, numbered(e), meaning, e.senses.flatMap { it.ex }.joinToString("\n\n") { it.h }).joinToString(",") { qc(it) })
        }
        for (s in savedSenses) {
            val e = d.entry(s.key) ?: continue
            if (s.sense >= e.senses.size) continue
            val m = e.senses[s.sense]
            val meaning = e.en?.let { it + "（${m.text}）" } ?: m.text
            rows.add(listOf(e.h, numbered(e), meaning, m.ex.joinToString("\n\n") { it.h }).joinToString(",") { qc(it) })
        }
        return "\uFEFF" + rows.joinToString("\n") + "\n"
    }

    fun resetAll() {
        val t = now
        val p = Progress()
        for (k in progress.status.keys) { p.status[k] = 0; p.added[k] = t }
        p.saved.putAll(progress.saved); p.own.putAll(progress.own); p.senses.putAll(progress.senses)
        progress = p
        undoStack.clear(); canUndo = false
        changed(); save()
    }

    // MARK: study helpers

    /** how many syllables a word has (日語: how many kana; 瑞典語 and 英語: not counted, 0) */
    fun syllables(c: Card): Int = when (Lang.kind(c.k)) {
        0 -> c.r[0].split('-', ' ').count { it.isNotEmpty() }
        5, 6 -> 0
        4 -> (c.zs ?: emptyList()).sumOf { it.length }
        else -> (c.zs ?: emptyList()).count { it != "-" && it != "_" }
    }
    private var lengthPools: Pair<List<Card>?, Map<Int, List<Card>>> = null to emptyMap()
    /** the most common words of the same length (as many syllables as the word itself: a longer or shorter one gives the
     *  answer away); hardly any of that length: the nearest lengths too */
    private fun samePool(c: Card, count: Int): List<Card> {
        if (lengthPools.first !== cards) {
            val p = HashMap<Int, ArrayList<Card>>()
            for (x in cards) { val l = p.getOrPut(syllables(x)) { ArrayList() }; if (l.size < 4000) l.add(x) }
            lengthPools = cards to p
        }
        val p = lengthPools.second
        val n = syllables(c)
        val out = ArrayList(p[n] ?: emptyList())
        var d = 1
        while (out.size < count * 4 && d < 12) {
            out += (p[n + d] ?: emptyList()).take(60)
            if (n - d > 0) out += (p[n - d] ?: emptyList()).take(60)
            d++
        }
        return out
    }

    fun distractors(c: Card, count: Int = 3): List<Card> {
        val pool = samePool(c, count)
        val out = ArrayList<Card>()
        val usedH = hashSetOf(c.h); val usedM = hashSetOf(c.firstMeaning); val usedR = hashSetOf(c.r[0])
        var tries = 0
        while (out.size < count && tries < 200) {
            tries++
            val x = pool.randomOrNull() ?: break
            // (a word without a reading, 瑞典語's, doesn't have the same one as another)
            if (usedH.contains(x.h) || usedM.contains(x.firstMeaning) || (x.r[0].isNotEmpty() && usedR.contains(x.r[0]))) continue
            usedH.add(x.h); usedM.add(x.firstMeaning); usedR.add(x.r[0])
            out.add(x)
        }
        return out
    }

    // MARK: export / import

    fun csv(list: List<Card>): String {
        val rows = arrayListOf("詞;皓羅;詞性;釋義;例句;例句皓羅;例句華語;音檔;例句音檔")
        for (c in list) for (d in c.d) {
            val x = d.x.firstOrNull()
            val audio = if (c.isZh) "" else c.a?.let { "$it(1)" } ?: ""
            val xr = x?.let { if (c.isZh) exampleRom(c, it, 0, -1).plain() else it.r[0] } ?: ""
            val r = if (c.isZh) cardRom(c, 0, -1).plain() else c.r[0]
            rows.add(listOf(c.h, r, d.p, d.t, x?.h ?: "", xr, x?.z ?: "", audio, if (c.isZh) "" else x?.n ?: "").joinToString(";") { q(it) })
        }
        return "﻿" + rows.joinToString("\n") + "\n"
    }

    @Suppress("UNCHECKED_CAST")
    fun mergeProgress(obj: Map<String, Any?>): Int {
        val n = mergeSlice(obj, 0, Int.MAX_VALUE)
        com.unoki99.fangfang.ui.GrammarPoints.merge(obj["grammar"])
        com.unoki99.fangfang.ui.Notes.merge(obj["notes"])
        com.unoki99.fangfang.ui.VideoWords.merge(obj["videoWords"], obj["seen"], progress.seen)
        changed()
        if (ownChangedInMerge) applyOwn()
        return n
    }

    private var ownChangedInMerge = false

    /** the merge, the words (status) from..<to of them in key order (the rest with the first slice) */
    @Suppress("UNCHECKED_CAST")
    private fun mergeSlice(obj: Map<String, Any?>, from: Int, to: Int): Int {
        fun dmap(k: String): Map<String, Double> = (obj[k] as? Map<String, Any?>)?.mapNotNull { (a, b) -> (b as? Number)?.let { a to it.toDouble() } }?.toMap() ?: emptyMap()
        val statusAll = dmap("status")
        val keys = statusAll.keys.sorted()
        val status = keys.subList(minOf(from, keys.size), minOf(to, keys.size)).associateWith { statusAll[it]!!.toInt() }
        val added = dmap("added")
        val streak = dmap("streak").mapValues { it.value.toInt() }
        var n = 0
        if (from == 0) ownChangedInMerge = false
        if (from == 0) for ((k, t) in dmap("saved")) if (Math.abs(t) > Math.abs(progress.saved[k] ?: 0.0)) {
            if ((t > 0) != isSaved(k)) n++
            progress.saved[k] = t
        }
        if (from == 0) for ((k, t) in dmap("week")) if (Math.abs(t) > Math.abs(progress.week[k] ?: 0.0)) {
            if ((t > 0) != ((progress.week[k] ?: -1.0) > 0)) n++
            progress.week[k] = t
        }
        // the week that was started (or ended) last wins
        if (from == 0) for ((k, t) in dmap("weekStart")) if (Math.abs(t) > Math.abs(progress.weekStart[k] ?: 0.0)) progress.weekStart[k] = t
        if (from == 0) for ((k, t) in dmap("senses")) if (Math.abs(t) > Math.abs(progress.senses[k] ?: 0.0)) {
            if ((t > 0) != ((progress.senses[k] ?: -1.0) > 0)) n++
            progress.senses[k] = t
        }
        // 影片詞組: the one made / deleted last wins; its words likewise, one by one
        if (from == 0) {
            val gi = (obj["groupInfo"] as? Map<String, Any?>)?.mapNotNull { (k, v) ->
                (v as? List<Any?>)?.let { l -> k to l.map { (it as? String) ?: "" }.toMutableList() }
            }?.toMap() ?: emptyMap()
            for ((k, t) in dmap("groupTime")) if (Math.abs(t) > Math.abs(progress.groupTime[k] ?: 0.0)) {
                if ((t > 0) != ((progress.groupTime[k] ?: -1.0) > 0)) n++
                progress.groupTime[k] = t
                gi[k]?.let { progress.groupInfo[k] = it }
            }
            for ((k, i) in gi) if (progress.groupInfo[k] == null) progress.groupInfo[k] = i
            for ((k, t) in dmap("groupWords")) if (Math.abs(t) > Math.abs(progress.groupWords[k] ?: 0.0)) progress.groupWords[k] = t
            // 你看到、聽到的句子: both devices' (the newest 5 of a word), and their second-language lines and videos
            for ((k, v) in (obj["found"] as? Map<String, Any?>) ?: emptyMap()) {
                val l = (v as? List<Any?>)?.mapNotNull { it as? String } ?: continue
                val list = progress.found[k] ?: mutableListOf()
                for (s in l) if (s !in list) list.add(s)
                progress.found[k] = list.takeLast(5).toMutableList()
            }
            for ((s, v) in (obj["foundInfo"] as? Map<String, Any?>) ?: emptyMap()) {
                val l = (v as? List<Any?>)?.map { (it as? String) ?: "" } ?: continue
                if (progress.foundInfo[s] == null) progress.foundInfo[s] = l.toMutableList()
            }
            // 影片懂多少: each video's newest
            for ((k, v) in (obj["seen"] as? Map<String, Any?>) ?: emptyMap()) {
                val l = (v as? List<Any?>)?.mapNotNull { (it as? Number)?.toDouble() } ?: continue
                // (its language, the third, kept when the newer one came without it)
                if (l.size >= 2 && l[1] > (progress.seen[k]?.getOrNull(1) ?: 0.0)) progress.seen[k] = (l.take(2) + listOfNotNull(l.getOrNull(2) ?: progress.seen[k]?.getOrNull(2))).toMutableList()
            }
            // 成就: each device's minutes only grow; the songs
            fun nums(k: String): Map<String, List<Double>> = (obj[k] as? Map<String, Any?>)?.mapNotNull { (a, b) -> (b as? List<Any?>)?.let { l -> a to l.mapNotNull { (it as? Number)?.toDouble() } } }?.toMap() ?: emptyMap()
            for ((d, v) in nums("heard")) { val m = progress.heard[d] ?: emptyList(); progress.heard[d] = MutableList(maxOf(v.size, m.size)) { maxOf(v.getOrElse(it) { 0.0 }, m.getOrElse(it) { 0.0 }) } }
            for ((k, t) in dmap("heardSongs")) if (t > (progress.heardSongs[k] ?: 0.0)) progress.heardSongs[k] = t
            // 語法課程: the one answered last; 程度: the days this device hasn't got
            for ((k, v) in nums("course")) if (v.size >= 5 && v[2] > (progress.course[k]?.getOrNull(2) ?: -1.0)) progress.course[k] = v.toMutableList()
            for ((d, v) in nums("levels")) if (progress.levels[d] == null) progress.levels[d] = v.toMutableList()
        }
        val oi = if (from == 0) (obj["ownInfo"] as? Map<String, Any?>)?.mapNotNull { (k, v) ->
            (v as? List<Any?>)?.let { l -> k to l.map { (it as? String) ?: "" }.toMutableList() }
        }?.toMap() ?: emptyMap() else emptyMap()
        if (from == 0) for ((k, t) in dmap("own")) if (Math.abs(t) > Math.abs(progress.own[k] ?: 0.0)) {
            if ((t > 0) != isOwn(k)) { n++; ownChangedInMerge = true }
            progress.own[k] = t
            // (its meaning and example come with it)
            oi[k]?.let { progress.ownInfo[k] = it; ownChangedInMerge = true }
        }
        for ((k, i) in oi) if (progress.ownInfo[k] == null) { progress.ownInfo[k] = i; ownChangedInMerge = true }
        // 複習: the one answered last wins; 練習統計: the bigger count of each day (the same answers can be in both)
        if (from == 0) (obj["srs"] as? Map<String, Any?>)?.forEach { (k, v) ->
            val l = (v as? List<Any?>)?.mapNotNull { (it as? Number)?.toDouble() } ?: return@forEach
            val m = progress.srs[k]
            if (l.size >= 6 && l[5] > (if (m != null && m.size >= 6) m[5] else -1.0)) progress.srs[k] = l.toMutableList()
        }
        if (from == 0) (obj["log"] as? Map<String, Any?>)?.forEach { (d, v) ->
            val l = (v as? List<Any?>)?.mapNotNull { (it as? Number)?.toInt() } ?: return@forEach
            val m = progress.log[d] ?: emptyList<Int>()
            progress.log[d] = MutableList(maxOf(l.size, m.size)) { maxOf(l.getOrElse(it) { 0 }, m.getOrElse(it) { 0 }) }
        }
        for ((k, s) in status) {
            if (!isWord(k)) continue
            val theirs = added[k] ?: 0.0; val mine = progress.added[k] ?: -1.0
            if (theirs > mine || (progress.status[k] == null && theirs >= mine)) {
                if (progress.status[k] != s) n++
                progress.status[k] = s
                progress.added[k] = theirs
                if (WordMark.learns(s)) progress.streak[k] = maxOf(streak[k] ?: 0, progress.streak[k] ?: 0) else progress.streak.remove(k)
            } else if (WordMark.learns(s) && progress.status[k] == s && theirs == mine) {
                val t = streak[k]
                if (t != null && t > (progress.streak[k] ?: 0)) progress.streak[k] = t
            }
        }
        return n
    }

    /** importing a backup a slice at a time, so a progress bar can show how far it is (0–1) */
    @Suppress("UNCHECKED_CAST")
    suspend fun importBackupWithProgress(text: String, report: (Float) -> Unit): String {
        report(0.02f)
        val obj = withContext(Dispatchers.Default) {
            try { JReader(text).any() as? Map<String, Any?> } catch (_: Exception) { null }
        } ?: return "無法讀取檔案"
        report(0.12f)
        if (obj["app"] != "fangfang-cards") return importBackup(text)
        val total = (obj["status"] as? Map<*, *>)?.size ?: 0
        var n = 0
        var from = 0
        val step = 1500
        do {
            n += mergeSlice(obj, from, from + step)
            from += step
            report(0.12f + 0.78f * (if (total == 0) 1f else minOf(1f, from.toFloat() / total)))
            kotlinx.coroutines.yield()
        } while (from < total)
        com.unoki99.fangfang.ui.GrammarPoints.merge(obj["grammar"])
        com.unoki99.fangfang.ui.Notes.merge(obj["notes"])
        com.unoki99.fangfang.ui.VideoWords.merge(obj["videoWords"], obj["seen"], progress.seen)
        changed()
        if (ownChangedInMerge) applyOwn()
        report(0.95f)
        syncCharCards()
        save()
        report(1f)
        return "已匯入，更新了 $n 個詞。"
    }

    /** 我的進度: listening time (radio = 0, video = 1), added to a day ("2026-11-14"; null: today) */
    fun addListening(minutes: Double, kind: Int, day: String? = null) {
        if (minutes <= 0 || kind !in 0..1) return
        val d = day ?: java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
        val v = progress.listen.getOrPut(d) { mutableListOf(0.0, 0.0) }
        while (v.size < 2) v.add(0.0)
        v[kind] += minutes
        save()
    }
    /** this device, in the names of its own minutes */
    private val deviceTag: String by lazy {
        Prefs.deviceTag.value.ifEmpty { (1..4).map { "0123456789ABCDEF".random() }.joinToString("").also { Prefs.deviceTag.value = it } }
    }
    private fun dayNow() = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
    /** 成就, 程度: the same minutes, by the language they were in (radio 0, video 1, music 2) */
    fun addHeard(minutes: Double, kind: Int, lang: Int, day: String? = null) {
        if (minutes <= 0 || kind !in 0..2 || lang !in Lang.all.indices) return
        val v = progress.heard.getOrPut(Lang.all[lang] + "|" + (day ?: dayNow()) + "|" + deviceTag) { mutableListOf(0.0, 0.0, 0.0) }
        while (v.size < 3) v.add(0.0)
        v[kind] += minutes
        save()
    }
    /** a song listened to (a good part of it) */
    fun addHeardSong(song: String, lang: Int) {
        if (song.isEmpty() || lang !in Lang.all.indices) return
        progress.heardSongs[Lang.all[lang] + "|" + song] = now
        save()
    }
    /** the add-on's names of the languages, in Lang's order, and the numbers kept with a video */
    val langCodes = listOf("tw", "zh", "yue", "hak", "ja", "sv", "eng")
    /** the add-on: a day's whole time with videos in a language, from one browser. It's sent again each time; only what's
     *  new is added */
    fun addWatched(day: String, browser: String, code: String, minutes: Double) {
        val l = langCodes.indexOf(code)
        if (minutes <= 0 || minutes > 1440 || day.length != 10 || (l < 0 && code != "other")) return
        val k = (if (l >= 0) Lang.all[l] else "其他") + "|" + day + "|w" + browser
        val had = progress.heard[k]?.getOrNull(1) ?: 0.0
        if (minutes <= had + 0.005) return
        progress.heard[k] = mutableListOf(0.0, minutes, 0.0)
        addListening(minutes - had, 1, day)
    }
    /** 每天的影片: a video's language put right by hand */
    fun setSeenLang(id: String, code: String) {
        val v = progress.seen[id] ?: return; val c = SEEN_CODES[code] ?: return
        if (v.size < 2) return
        progress.seen[id] = mutableListOf(v[0], v[1], c)
        changed(); save()
    }
    /** a video's language ("zh"…): the one the add-on said, else the one of the words picked from it */
    fun seenLang(id: String): String? {
        progress.seen[id]?.getOrNull(2)?.let { v -> SEEN_CODES.entries.firstOrNull { it.value == v }?.let { return it.key } }
        val p = id + "\u0001"
        return progress.groupWords.filter { it.value > 0 && it.key.startsWith(p) }.keys.groupingBy { langCodes[Lang.kind(it.substring(p.length)).coerceIn(0, 6)] }.eachCount().maxByOrNull { it.value }?.key
    }

    /** 語法課程: where a point is now; 程度: today's estimate */
    fun keepCourse(k: String, v: List<Double>) { progress.course[k] = v.toMutableList(); changed(); save() }
    fun keepCourses(all: Map<String, List<Double>>) { for ((k, v) in all) progress.course[k] = v.toMutableList(); changed(); save() }
    fun keepLevels(k: String, v: List<Double>) { if (progress.levels[k] == v) return; progress.levels[k] = v.toMutableList(); save() }

    /** the browser add-on's 懂 % of a video when it was last watched (and its name and address, if the app has none yet) */
    fun noteSeen(id: String, name: String, url: String, pct: Double, at: Double, code: String = "") {
        if (id.isEmpty() || at <= (progress.seen[id]?.getOrNull(1) ?: 0.0)) return
        progress.seen[id] = (listOf(pct, at) + listOfNotNull(SEEN_CODES[code] ?: progress.seen[id]?.getOrNull(2))).toMutableList()
        if (progress.groupInfo[id] == null) progress.groupInfo[id] = mutableListOf(name.ifEmpty { id }, url, "")
        save()
    }

    fun backupData(): String {
        val exported = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", java.util.Locale.US)
            .apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }.format(java.util.Date())
        return JWriter.any(mapOf("app" to "fangfang-cards", "version" to 1, "exported" to exported,
            "status" to progress.status, "added" to progress.added, "streak" to progress.streak,
            "saved" to progress.saved, "own" to progress.own, "ownInfo" to progress.ownInfo, "senses" to progress.senses,
            "week" to progress.week, "weekStart" to progress.weekStart, "srs" to progress.srs, "log" to progress.log,
            "groupTime" to progress.groupTime, "groupInfo" to progress.groupInfo, "groupWords" to progress.groupWords,
            "seen" to progress.seen, "found" to progress.found, "foundInfo" to progress.foundInfo,
            "heard" to progress.heard, "heardSongs" to progress.heardSongs, "course" to progress.course, "levels" to progress.levels,
            // 每天的影片's words
            "videoWords" to com.unoki99.fangfang.ui.VideoWords.syncObject(progress.seen),
            // 語法點 and 筆記 (the same shape as the iPhone's)
            "grammar" to com.unoki99.fangfang.ui.GrammarPoints.syncObject(),
            "notes" to com.unoki99.fangfang.ui.Notes.syncObject()), pretty = true)
    }

    @Suppress("UNCHECKED_CAST")
    fun importBackup(text: String): String {
        val obj = try { JReader(text).any() as? Map<String, Any?> } catch (_: Exception) { null } ?: return "無法讀取檔案"
        val app = obj["app"] as? String
        if (app == "fangfang-cards") {
            val n = mergeProgress(obj)
            save()
            return "已匯入，更新了 $n 個詞。"
        }
        val saved = obj["saved"] as? List<Any?>
        if (app == "fangfang" && saved != null) {
            var m = 0
            val t = now
            for (s in saved.filterIsInstance<String>()) {
                val k = s.split("\t").take(2).joinToString("\t")
                if (!isSaved(k)) { progress.saved[k] = t; m++ }
            }
            changed(); save()
            return "已把方方收藏的 $m 個詞加到「收藏」。"
        }
        return "不是有效的備份檔"
    }
}

/** a dictionary file installed in the app that can't be read as that language's dictionary */
class BrokenDictionary(cause: Throwable?) : Exception("broken dictionary file", cause)

/** a video's language as the number kept with it (as on the iPhone) */
private val SEEN_CODES = mapOf("zh" to 1.0, "tw" to 2.0, "yue" to 3.0, "hak" to 4.0, "sv" to 5.0, "eng" to 6.0, "ja" to 7.0, "other" to 8.0)
