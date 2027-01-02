import Foundation
import SwiftUI

@MainActor
final class Store: ObservableObject {
    /// one store for the app and for Shortcuts actions that run while the app isn't open
    static let shared = Store()
    @Published private(set) var cards: [Card] = [] { didSet { listsChanged(); listRecount() } }
    @Published private(set) var loaded = false
    @Published private(set) var loadError: String?
    @Published private(set) var progress = Progress() {
        didSet {
            recount()
            // (the 不熟 / 認識 lists only change when a word's status or date does, not with every save of practice
            // results; comparing is quick when nothing changed: it's the same storage then)
            if progress.status != oldValue.status || progress.added != oldValue.added || progress.srs != oldValue.srs {
                listsChanged()
            }
        }
    }
    /// the 不熟 / 認識 / review lists, made once and kept until a word changes (a swipe used to sort every list
    /// again on each page that shows one, also on tabs not in view)
    private var listCache: [String: [Card]] = [:]
    private var dueMadeAt = 0.0
    private func listsChanged() { listCache.removeAll(keepingCapacity: true) }
    // counted once per change instead of on every screen redraw
    private(set) var seenCount = 0
    private(set) var unknownCount = 0
    /// 認識 and 熟悉 together; familiarCount: how many of them are 熟悉
    private(set) var knownCount = 0
    private(set) var familiarCount = 0
    private var newStart = 0          // every card before this index has been seen
    private var saveTask: Task<Void, Never>?
    @Published private(set) var canUndo = false
    @Published var backupFolderName: String?
    @Published var lastBackup: Date?

    private(set) var byKey: [String: Card] = [:]
    /// the full dictionary for 轉換 (loaded in the background the first time it's needed)
    @Published private(set) var dict: Dict?
    @Published private(set) var dictError: String?
    private var dictLoading = false
    private(set) var syl: [String: [String]] = [:]
    private(set) var places: [String] = []
    private(set) var topics: [Topic] = []
    /// 台語: the most common words and characters in groups of 500 (常用詞 1–500 …), for 新詞 and 學習進度
    @Published private(set) var freqTopics: [Topic] = []
    private var freqTopic: [String: Int] = [:]
    private var rank: [String: Int] = [:]
    /// 台語 words by how common they are (the 台語 deck's order), for 搜尋結果的順序's 常用的詞先
    var taigiRank: [String: Int] { lang == 0 ? rank : (other?.kind == 0 ? other?.rank ?? [:] : [:]) }
    private var pools: [Int: [Card]] = [:]          // common words by syllable count, for wrong answers
    private var lengthPools: (tag: String, pools: [Int: [Card]]) = ("", [:])
    private var undoStack: [(key: String, status: Int?, added: Double?, streak: Int?)] = []

    // MARK: 華語 mode
    /// the cards shown are 華語 ones (the 台語 deck waits in `other` meanwhile)
    @Published private(set) var isZh = false { didSet { T.zh = isZh } }
    /// the language shown: 0 台語, 1 華語, 2 粵語, 3 客語 (粵語 and 客語 use the 華語 pages, with their own dictionaries)
    @Published private(set) var lang = 0 { didSet { T.yue = lang == 2; T.hak = lang == 3; T.ja = lang == 4; T.sv = lang == 5; T.en = lang == 6; listsChanged() } }
    /// a hint to show (粵語 without a Cantonese voice on the device)
    @Published var speechHint: String?
    var isYue: Bool { lang == 2 }
    var isHak: Bool { lang == 3 }
    var isJa: Bool { lang == 4 }
    /// 瑞典語 and 英語: the same pages (words in letters, no 漢字); isEn tells 英語 apart
    var isSv: Bool { lang == 5 || lang == 6 }
    var isEn: Bool { lang == 6 }
    /// which of 華語 / 粵語 / 客語 the dictionary in `zh` is (1, 2 or 3)
    private var zhKind: Int { zh?.lang ?? 1 }
    /// switching language: the other deck is being loaded
    @Published private(set) var switching = false
    /// the 華語 dictionary (zh.json), once loaded
    @Published private(set) var zh: ZhDict? { didSet { listsChanged(); if let d = zh, d.lang == 1 { ZhSynonyms.dict = d } } }
    @Published private(set) var zhError: String?
    /// 華語 reading shown: 0 拼音, 1 注音 (published, so every page redraws when it changes)
    @Published var zhRom = Lang.zhRom { didSet { UserDefaults.standard.set(zhRom, forKey: Lang.romKey) } }
    /// the word list the 華語 cards follow: 0 HSK 3.0, 1 TOCFL
    @Published var zhList = Lang.zhList {
        didSet {
            guard zhList != oldValue, !quietList else { return }
            UserDefaults.standard.set(zhList, forKey: Lang.listKey)
            UserDefaults.standard.set(-1, forKey: "zhTopic")
            rebuildZhDeck()
        }
    }
    /// (another language's list put in place: nothing is saved or made again)
    private var quietList = false
    /// (the dictionary in use being read again in the background, without the 載入 note)
    private var refreshing = false
    /// changes when the deck is made again (pages showing it start over)
    @Published private(set) var listVersion = 0
    /// 華語 reading of: 0 臺灣, 1 大陸
    @Published var zhPlace = UserDefaults.standard.integer(forKey: "zhPlace") { didSet { UserDefaults.standard.set(zhPlace, forKey: "zhPlace") } }
    /// 客語: the accent (0 四縣, 1 海陸, 2 大埔, 3 饒平, 4 詔安, 5 南四縣); another one reads the dictionary again
    @Published var hakAccent = Lang.hakAccent {
        didSet {
            UserDefaults.standard.set(hakAccent, forKey: Lang.hakPlaceKey)
            if hakAccent != oldValue { hakAccentChanged() }
        }
    }
    private struct Deck { var cards: [Card] = []; var byKey: [String: Card] = [:]; var rank: [String: Int] = [:]; var pools: [Int: [Card]] = [:]; var topics: [Topic] = []; var kind = 0 }
    /// which language the deck waiting in `other` is (0 台語, 1 華語, 2 粵語)
    private var otherKind: Int { other?.kind ?? -1 }
    /// the one of 華語 / 粵語 used last (read in the background in 台語 mode, ready for switching)
    private static let lastZhKey = "lastZhKind"
    private var other: Deck?
    /// how many 華語 words are cards to swipe (the most common ones; every word is in the dictionary)
    static let zhDeckSize = 20000

    private var progressURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("progress.json")
    }

    // MARK: loading

    /// 台語's cards as read from cards.json (nil: not installed)
    private struct TwLoad { var deck: Deck; var syl: [String: [String]]; var places: [String] }
    private var loadStarted = false
    private var loadTask: Task<Void, Never>?

    /// everything read (the Shortcuts actions: they act on your progress at once, so they wait for it)
    func ready() async {
        load()
        await loadTask?.value
    }

    /// reads 台語's cards (off the main thread)
    private nonisolated static func readTaigi() -> Result<TwLoad?, Error> {
        guard let url = DataFiles.url("cards"), let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return .success(nil) }
        do {
            let file = try JSONDecoder().decode(DeckFile.self, from: data)
            var d = Deck(cards: file.cards, kind: 0)
            d.byKey.reserveCapacity(file.cards.count)
            for (i, c) in file.cards.enumerated() { d.byKey[c.k] = c; d.rank[c.k] = i }
            for c in file.cards.prefix(4000) { d.pools[c.syllables, default: []].append(c) }
            d.topics = file.topics ?? []
            return .success(TwLoad(deck: d, syl: file.syl ?? [:], places: file.places ?? []))
        } catch { return .failure(error) }
    }

    /// the app starting: nothing heavy on the main thread, so the pages are drawn and answer at once. Your progress
    /// is read first (in the background); the app opening in 台語 waits for 台語's cards too (also in the
    /// background, the spinner going meanwhile); opening in another language, its pages come at once and 台語's
    /// cards are read behind them
    func load() {
        guard !loaded, !loadStarted else { return }
        loadStarted = true
        let pURL = progressURL
        let twFirst = !Lang.isZh
        loadTask = Task {
            async let tw = Task.detached(priority: twFirst ? .userInitiated : .utility) { Store.readTaigi() }.value
            let p = await Task.detached(priority: .userInitiated) { () -> Progress? in
                guard let d = try? Data(contentsOf: pURL) else { return nil }
                return try? JSONDecoder().decode(Progress.self, from: d)
            }.value
            DictOpenInfo.mark("讀好進度")
            if let p { progress = p }
            DictOpenInfo.mark("進度放好")
            if twFirst {
                guard applyTaigi(await tw) else { return }
                startUp()
            } else {
                startUp()
                _ = applyTaigi(await tw)
            }
        }
    }

    /// 台語's cards read: shown (台語 mode) or kept for switching; false: they couldn't be read
    private func applyTaigi(_ r: Result<TwLoad?, Error>) -> Bool {
        switch r {
        case .failure(let e):
            loadError = tr("詞典讀取失敗：\(e.localizedDescription)")
            return false
        case .success(nil):
            taigiMissing = true
            return true
        case .success(let t?):
            syl = t.syl
            places = t.places
            if !loaded || lang == 0 {
                byKey = t.deck.byKey; rank = t.deck.rank; pools = t.deck.pools; topics = t.deck.topics
                cards = t.deck.cards
                makeFreqTopics()
                if loaded { recount(); listVersion += 1 }
            } else {
                // (another language is shown: 台語's cards wait for switching back)
                makeFreqTopics(t.deck.cards)
                if other == nil || other?.kind == 0 { other = t.deck }
            }
            return true
        }
    }

    private func startUp() {
        DictOpenInfo.mark("開始讀詞典")
        loaded = true
        // (the language used last is the one the app opens in, right away: its dictionary is read meanwhile and the
        // app can be used already; no 台語 first and a switch after)
        // (the dictionary of the language used comes first, alone: read side by side, the two dictionaries took
        // the phone's cores and memory from each other, and the one wanted was ready later; the other one after it)
        let zhFirst = Lang.isZh
        if zhFirst { startIn(Lang.current) } else { loadDict() }
        migrateSenses()
        restoreBackupState()
        // (off the main thread: the app opens without waiting for iCloud's files; held until the dictionary is
        // usable)
        syncSoon()
        Task {
            // (the first one read, or given up on after 30 seconds)
            let t0 = Date()
            while Date().timeIntervalSince(t0) < 30 {
                if zhFirst ? (zh != nil || zhError != nil) : (dict != nil || dictError != nil) { break }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            // (the sync held back: let go when the loading screen has gone; this only if that never says so)
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            releaseStartSync()
            if zhFirst {
                // both dictionaries are read when the app starts (in the background), so neither has to be waited for later
                loadDict()
            } else {
                // (台語: the 華語 dictionary when it's installed, for its 近義詞 in the 台語 search; else the one used last)
                if DataFiles.has("zh") { preloadMandarin() } else { preloadZh() }
            }
        }
    }

    /// saves a moment later, off the main thread, so swiping never waits for the disk
    func save(syncChars: Bool = true) {
        // (a swipe does its own word's characters only: going through every 認識 word each time was slow)
        if syncChars { syncCharCards() }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let self, self.loaded else { return }
            // (made into JSON off the main thread too: with many words it took a moment, and the app stood still)
            let p = self.progress
            let url = self.progressURL
            await Task.detached(priority: .utility) {
                guard let d = try? JSONEncoder().encode(p) else { return }
                try? d.write(to: url, options: .atomic)
            }.value
        }
    }

    /// another user (使用者): their progress read, in their language and word list (Profiles.switchTo has put
    /// their files and settings in place)
    func reloadForProfile() {
        saveTask?.cancel()
        var p = Progress()
        if let d = try? Data(contentsOf: progressURL), let x = try? JSONDecoder().decode(Progress.self, from: d) { p = x }
        progress = p
        undoStack = []; canUndo = false
        lastBackup = nil
        restoreBackupState()
        resetSyncMerged()
        let want = Lang.current
        if want != lang || zhList != Lang.zhList { setLanguage(want) }
        recount()
        listVersion += 1
        objectWillChange.send()
        SafariImport.apply(self)
    }

    /// immediate save (when the app goes to the background)
    func saveNow() {
        saveTask?.cancel()
        guard loaded, let d = try? JSONEncoder().encode(progress) else { return }
        try? d.write(to: progressURL, options: .atomic)
    }

    private func recount() {
        var s = 0, u = 0, k = 0, f = 0
        // only the language shown (台語 and 華語 words are counted apart)
        for (key, v) in progress.status where Lang.kind(key) == lang {
            if v != 0 { s += 1 }
            if WordMark.knows(v) { k += 1 } else if v == 2 { u += 1 }
            if v == WordMark.familiar { f += 1 }
        }
        seenCount = s; unknownCount = u; knownCount = k; familiarCount = f
        newStart = 0
        listRecount()
    }
    /// 新詞's line: of the words in the list chosen, how many seen, 認識, 不熟 (the counts above are of every word of
    /// the language, the ones from other lists, videos and the dictionary too, so 已看 could be more than the list)
    private(set) var listSeen = 0
    private(set) var listKnown = 0
    private(set) var listFamiliar = 0
    private(set) var listUnknown = 0
    private func listRecount() {
        var s = 0, k = 0, u = 0, f = 0
        let st = progress.status
        for c in cards {
            guard let v = st[c.k], v != 0 else { continue }
            s += 1
            if WordMark.knows(v) { k += 1 } else if v == 2 { u += 1 }
            if v == WordMark.familiar { f += 1 }
        }
        listSeen = s; listKnown = k; listUnknown = u; listFamiliar = f
    }

    // MARK: lists

    // MARK: switching language

    func setLanguage(zh wantZh: Bool) { setLanguage(wantZh ? 1 : 0) }

    /// 0 台語, 1 華語, 2 粵語, 3 客語
    func setLanguage(_ want0: Int) {
        let want = min(max(want0, 0), Lang.count - 1)
        UserDefaults.standard.set(want, forKey: Lang.key)
        // (英語 has its own word lists)
        if zhList != Lang.zhList { quietList = true; zhList = Lang.zhList; quietList = false }
        guard want != lang, !switching else { return }
        if want != 0 { UserDefaults.standard.set(want, forKey: Store.lastZhKey) }
        func shown(_ l: Int) { lang = l; isZh = l != 0; zhRom = Lang.zhRom; undoStack = []; canUndo = false; missingDict = false; recount() }
        if want == 0 {
            if otherKind == 0 { swapDecks() }
            // (leaving a language whose dictionary isn't installed: its empty deck isn't kept)
            if missingDict { other = nil }
            shown(0)
            preloadMandarin()
            return
        }
        // the deck waiting is the one wanted (台語 → 華語 / 粵語)
        if lang == 0, otherKind == want {
            swapDecks(); shown(want)
            return
        }
        switching = true
        Task {
            let result = await zhLoadTask(priority: .userInitiated, kind: want).value
            switch result {
            case .success(let (d, deck)):
                useZh(d, deck: deck)
            case .failure(let e):
                zhLoad = nil
                if !DataFiles.has(["zh", "zh", "yue", "hak", "ja", "sv", "en"][want]) {
                    // its dictionary isn't installed yet: the language chosen is still the one shown (and the one the
                    // app opens in), with its dictionary offered to install where its words would be
                    showMissing(want)
                } else {
                    zhError = tr("\(trs(Lang.names[want]))詞典讀取失敗：\(e.localizedDescription)")
                    UserDefaults.standard.set(lang, forKey: Lang.key)
                }
            }
            switching = false
        }
    }

    /// the 華語 dictionary and deck being read (shared, so reading it at start-up and switching to 華語 meanwhile
    /// read it only once)
    private var zhLoad: Task<Result<(ZhDict, Deck), Error>, Never>?
    private var zhLoadKind = 0

    /// kind: 1 華語 (zh.json), 2 粵語 (yue.json), 3 客語 (hak.json); fresh: read again (客語: another accent)
    private func zhLoadTask(priority: TaskPriority, kind: Int, fresh: Bool = false) -> Task<Result<(ZhDict, Deck), Error>, Never> {
        if !fresh, let t = zhLoad, zhLoadKind == kind { return t }
        let keys = Array(progress.status.keys.filter { Lang.kind($0) == kind }) + Array(progress.saved.keys.filter { Lang.kind($0) == kind })
        let size = Store.zhDeckSize
        let loadedDict = !fresh && zh?.lang == kind ? zh : nil
        let list = zhList
        let accent = Lang.hakAccent
        ZhOwnWords.set(zhOwnSnapshot())
        let t = Task.detached(priority: priority) { () async -> Result<(ZhDict, Deck), Error> in
            do {
                let d: ZhDict
                if let have = loadedDict { d = have } else {
                    guard let url = DataFiles.url(["zh", "zh", "yue", "hak", "ja", "sv", "en"][kind]) else { throw CocoaError(.fileNoSuchFile) }
                    let t0 = Date()
                    if kind == 1 { DictOpenInfo.record("zhWait", secs: t0.timeIntervalSince(DictOpenInfo.launched), sql: false) }
                    CrashLog.shared.note("詞典：開始讀 " + url.lastPathComponent)
                    d = try ZhDict(data: try Data(contentsOf: url, options: .mappedIfSafe), accent: accent, from: url)
                    CrashLog.shared.note("詞典：讀好了 " + url.lastPathComponent)
                    if kind == 1 { DictOpenInfo.record("zh", secs: Date().timeIntervalSince(t0), sql: d.fromSQL) }
                    // (詞典 can be used now; the cards are made after)
                    let early = d
                    DictOpenInfo.mark("詞典讀好，交給畫面")
                    await MainActor.run { self.zhEarlyReady(early) }
                    // 粵語, 客語: the radicals (部首查字) from the 華語 data, if it's there
                    if d.lang != 1, d.lang != 4, d.lang != 5, d.lang != 6, let zu = DataFiles.url("zh"),
                       let zd = try? Data(contentsOf: zu, options: .mappedIfSafe) { d.borrowRadicals(from: zd) }
                }
                let t1 = Date()
                let deck = Store.makeZhDeck(d, list: list, keys: keys, size: size)
                if kind == 1 { DictOpenInfo.record("zhDeck", secs: Date().timeIntervalSince(t1), sql: d.fromSQL) }
                // (what the first word opened needed read first, made now instead: the 倉頡 / 五筆 codes and every
                // character's parts for 字的組成)
                Task.detached(priority: .background) {
                    _ = InputCodes.shared.has(0)
                    _ = d.components("一")
                }
                return .success((d, deck))
            } catch { return .failure(error) }
        }
        zhLoad = t; zhLoadKind = kind
        return t
    }

    /// reads the 華語 (or 粵語, if that was used last) dictionary in the background (at start-up, in 台語 mode),
    /// ready for switching
    /// 台語 mode: the 華語 dictionary read in the background, whichever language was used last (its 近義詞 help the
    /// 台語 search find words explained with another 華語 word), when it's installed
    func preloadMandarin() {
        guard zh?.lang != 1, DataFiles.has("zh") else { return }
        Task {
            if case .success(let (d, deck)) = await zhLoadTask(priority: .utility, kind: 1).value, lang == 0 { useZh(d, deck: deck) }
        }
    }

    func preloadZh() {
        guard zh == nil else { return }
        let last = UserDefaults.standard.integer(forKey: Store.lastZhKey)
        let kind = (1..<Lang.count).contains(last) ? last : 1
        Task {
            if case .success(let (d, deck)) = await zhLoadTask(priority: .utility, kind: kind).value { useZh(d, deck: deck) }
        }
    }

    /// a 華語 / 粵語 dictionary is read: keep it, and use its deck now (if that language is wanted) or keep it
    /// for switching
    /// the dictionary read, before its cards are made (about a second more): 詞典 can be used already
    @Published private(set) var zhEarly: ZhDict?
    fileprivate func zhEarlyReady(_ d: ZhDict) {
        if d.lang == 1 {
            DictOpenInfo.record("zhUsable", secs: Date().timeIntervalSince(DictOpenInfo.launched), sql: false)
            DictOpenInfo.mark("詞典能用")
        }

        if zh == nil, d.lang == Lang.current { zhEarly = d }
    }

    private func useZh(_ d: ZhDict, deck d0: Deck) {
        zhEarly = nil
        var deck = d0
        let kind = d.lang
        deck.kind = kind
        // (the other one of 華語 / 粵語, read in the background, finishing after this one was chosen: not kept)
        if lang != 0, kind != Lang.current { return }
        let first = zh == nil
        zh = d
        zhLoad = nil
        // words already in 認識: their characters' cards too (and saved, so other devices get them)
        if first { save() }        // (save() first marks the character cards)
        if Lang.current == kind {
            let starting = startingIn == kind
            startingIn = 0
            guard lang != kind || starting else { return }
            if lang == 0 { other = Deck(cards: cards, byKey: byKey, rank: rank, pools: pools, topics: topics, kind: 0) }
            cards = deck.cards; byKey = deck.byKey; rank = deck.rank; pools = deck.pools; topics = deck.topics
            lang = kind; isZh = true; zhRom = Lang.zhRom; undoStack = []; canUndo = false; missingDict = false; recount()
            newStart = 0; queueTopic = -1
            if starting { listVersion += 1 }
            save()
        } else if lang == 0 {
            other = deck
        }
    }

    func clearZhError() { zhError = nil }

    /// no 台語 data (cards.json): it can be installed in 設定 → 詞典資料
    @Published private(set) var taigiMissing = false
    /// the language shown (華語, 粵語, 客語 or 日語) has no dictionary installed yet: its pages offer to install it
    @Published private(set) var missingDict = false

    /// a language without its dictionary: shown anyway (empty), so the app stays in the language chosen
    /// (the app opening in 華語 / 粵語 / …: that language shown at once, its deck filled in once it's read)
    private var startingIn = 0
    private func startIn(_ want: Int) {
        if !DataFiles.has(["zh", "zh", "yue", "hak", "ja", "sv", "en"][want]) { showMissing(want); return }
        other = Deck(cards: cards, byKey: byKey, rank: rank, pools: pools, topics: topics, kind: 0)
        cards = []; byKey = [:]; rank = [:]; pools = [:]; topics = []
        newStart = 0; queueTopic = -1
        lang = want; isZh = true; zhRom = Lang.zhRom
        startingIn = want
        recount()
        Task {
            let result = await zhLoadTask(priority: .userInitiated, kind: want).value
            switch result {
            case .success(let (d, deck)): useZh(d, deck: deck)
            case .failure(let e):
                zhLoad = nil
                startingIn = 0
                zhError = tr("\(trs(Lang.names[want]))詞典讀取失敗：\(e.localizedDescription)")
            }
        }
    }

    private func showMissing(_ want: Int) {
        // 台語's words wait, ready to switch back
        if lang == 0 { other = Deck(cards: cards, byKey: byKey, rank: rank, pools: pools, topics: topics, kind: 0) }
        cards = []; byKey = [:]; rank = [:]; pools = [:]; topics = []
        newStart = 0; queueTopic = -1
        lang = want; isZh = true; zhRom = Lang.zhRom; undoStack = []; canUndo = false
        missingDict = true
        UserDefaults.standard.set(want, forKey: Lang.key)
        recount()
        listVersion += 1
    }

    /// 台語's words (cards.json) and dictionary, read again after installing them
    func reloadTaigi() {
        guard let url = DataFiles.url("cards"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(DeckFile.self, from: data) else { return }
        var d = Deck(cards: file.cards, kind: 0)
        for (i, c) in file.cards.enumerated() { d.byKey[c.k] = c; d.rank[c.k] = i }
        for c in file.cards.prefix(4000) { d.pools[c.syllables, default: []].append(c) }
        d.topics = file.topics ?? []
        syl = file.syl ?? [:]
        places = file.places ?? []
        taigiMissing = false
        if lang == 0 {
            cards = d.cards; byKey = d.byKey; rank = d.rank; pools = d.pools; topics = d.topics
            makeFreqTopics()
            recount()
            listVersion += 1
        } else {
            other = d
            makeFreqTopics(d.cards)
        }
        dict = nil
        dictLoading = false
        loadDict()
        objectWillChange.send()
    }

    /// Safari 查詞: a sentence a word was saved from (kept with the word, at most 5)
    func addFoundSentence(_ key: String, _ sentence: String) {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        var list = progress.found[key] ?? []
        list.removeAll { $0 == s }
        list.append(s)
        progress.found[key] = Array(list.suffix(5))
    }
    func foundSentences(_ key: String) -> [String] { progress.found[key] ?? [] }
    /// a found sentence's second-language line (the English of a subtitle line), "" none
    func foundTranslation(_ sentence: String) -> String { progress.foundInfo[sentence]?.first ?? "" }
    /// the name of the video / episode a found sentence is from (its 影片詞組), nil none
    func foundSource(_ sentence: String) -> String? {
        guard let i = progress.foundInfo[sentence], i.count > 1, !i[1].isEmpty else { return nil }
        return groupName(i[1])
    }
    /// 例句填空: the sentences you saved the word from yourself (from a video's subtitles with the line in the second
    /// language, a web page, lyrics: with the radio's sound when it was kept) with the word blanked out; a word with
    /// none: the dictionary's example sentences
    func blanks(_ c: Card) -> [Example] {
        let mine = foundSentences(c.k).filter { !c.h.isEmpty && $0.contains(c.h) }.map { s in
            Example(h: s, r: [s, s, s], z: foundTranslation(s), n: clip(s) ?? "", bh: s.replacingOccurrences(of: c.h, with: "＿＿"), br: nil)
        }
        // (a sentence of your own: that's the one asked, the dictionary's only when there's none)
        return mine.isEmpty ? c.blankExamples : mine
    }
    /// a found sentence's sound (from the radio), when it has one
    func clip(_ sentence: String) -> String? { progress.clips[sentence] }

    /// the 歌詞 page: the line a word was tapped in. When that word is then saved or added to 不熟, the line is kept
    /// with it (and, while the radio plays, the last seconds of the radio as its sound)
    var lyricContext: (key: String, sentence: String)?
    func attachContext(_ key: String) {
        guard let c = lyricContext, c.key == key else { return }
        lyricContext = nil
        addFoundSentence(key, c.sentence)
        if RadioPlayer.shared.isOn, let clip = RadioClip.shared.save() { progress.clips[c.sentence] = clip }
    }

    /// 練習統計: listening time (radio = 0, video = 1), added to today
    func addListening(_ minutes: Double, kind: Int, on date: Date = Date()) {
        guard minutes > 0 else { return }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        addListening(day: String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0), minutes, kind: kind)
    }
    /// (a day as "2026-11-14": the video minutes Safari 查詞 sends)
    func addListening(day: String, _ minutes: Double, kind: Int) {
        guard minutes > 0, kind >= 0, kind < 3 else { return }
        var v = progress.listen[day] ?? [0, 0]
        while v.count < max(2, kind + 1) { v.append(0) }
        v[kind] += minutes
        progress.listen[day] = v
        save()
    }

    /// 成就: minutes of the radio (0), videos (1) or music (2) in one language
    func addHeard(day: String? = nil, _ minutes: Double, kind: Int, lang: Int) {
        guard minutes > 0, (0..<3).contains(kind), Lang.names.indices.contains(lang) else { return }
        let device = UIDevice.current.identifierForVendor?.uuidString.prefix(4) ?? "0000"
        let k = Lang.names[lang] + "|" + (day ?? PracticeNumbers.dayString(Date())) + "|" + device
        var v = progress.heard[k] ?? [0, 0, 0]
        while v.count < 3 { v.append(0) }
        v[kind] += minutes
        progress.heard[k] = v
        save()
    }
    /// Safari 查詞: a day's whole time with videos in a language, from one browser. It's sent again each time; only what's
    /// new is added
    func addWatched(day: String, browser: String, code: String, minutes: Double) {
        let l = SafariKnownSync.langCodes.firstIndex(of: code)
        guard minutes > 0, minutes <= 1440, day.count == 10, l != nil || code == "other" else { return }
        let k = (l.map { Lang.names[$0] } ?? "其他") + "|" + day + "|w" + browser
        let had = progress.heard[k].flatMap { $0.count > 1 ? $0[1] : nil } ?? 0
        guard minutes > had + 0.005 else { return }
        progress.heard[k] = [0, minutes, 0]
        addListening(day: day, minutes - had, kind: 1)
    }
    /// 每天的影片: a video's language put right by hand
    func setSeenLang(_ id: String, _ code: String) {
        guard let v = progress.seen[id], v.count >= 2, let c = Store.seenLangCodes[code] else { return }
        progress.seen[id] = [v[0], v[1], c]
        save()
    }
    /// 語法課程: where a point is now; 程度: today's estimate
    func keepCourse(_ key: String, _ v: [Double]) { progress.course[key] = v; save() }
    func keepCourses(_ all: [String: [Double]]) { progress.course.merge(all) { _, new in new }; save() }
    func keepLevels(_ key: String, _ v: [Double]) {
        guard progress.levels[key] != v else { return }
        progress.levels[key] = v
        save()
    }
    /// 成就: a song listened to (a good part of it)
    func addHeardSong(_ song: String, lang: Int) {
        guard !song.isEmpty, Lang.names.indices.contains(lang) else { return }
        progress.heardSongs[Lang.names[lang] + "|" + song] = Date().timeIntervalSince1970
        save()
    }

    /// a dictionary was installed or removed (設定 → 詞典資料): read again if it's the one in use
    func dictionaryChanged(_ kind: Int) {
        if kind == 0 { if DataFiles.has("cards") { reloadTaigi() }; return }
        if zh?.lang == kind && lang != kind { zh = nil }
        if lang == kind {
            if kind == 3 && !missingDict { hakAccentChanged() }
            else if !switching && !refreshing {
                // (read again in the background: with the dictionary already open it stays in use meanwhile, and
                // nothing says it's loading. That happened by itself, e.g. after a sync brought words of your own
                // (自訂) from another device or from Safari 查詞, which are read into the dictionary)
                let quiet = zh?.lang == kind
                if quiet { refreshing = true } else { switching = true }
                Task {
                    let result = await zhLoadTask(priority: .userInitiated, kind: kind, fresh: true).value
                    zhLoad = nil
                    if case .success(let (d, d0)) = result, lang == kind {
                        var deck = d0
                        deck.kind = kind
                        zh = d
                        cards = deck.cards; byKey = deck.byKey; rank = deck.rank; pools = deck.pools; topics = deck.topics
                        undoStack = []; canUndo = false
                        missingDict = false
                        recount()
                        listVersion += 1
                    }
                    if quiet { refreshing = false } else { switching = false }
                    objectWillChange.send()
                }
            }
        }
    }

    /// 客語: another accent was chosen. The dictionary is read again with that accent's readings (the words stay
    /// the same, so 不熟 / 認識 don't change)
    func hakAccentChanged() {
        guard lang == 3, !switching else { return }
        switching = true
        Task {
            let result = await zhLoadTask(priority: .userInitiated, kind: 3, fresh: true).value
            zhLoad = nil
            if case .success(let (d, d0)) = result, lang == 3 {
                var deck = d0
                deck.kind = 3
                zh = d
                cards = deck.cards; byKey = deck.byKey; rank = deck.rank; pools = deck.pools; topics = deck.topics
                undoStack = []; canUndo = false
                listVersion += 1
            }
            switching = false
            objectWillChange.send()
        }
    }

    /// the 華語 cards: the words of a word list (HSK 3.0 or TOCFL), level by level, the more common ones first
    /// in each level (an older zh.json without levels: the most common words)
    nonisolated private static func makeZhDeck(_ d: ZhDict, list: Int, keys: [String], size: Int) -> Deck {
        var deck = Deck()
        var order = d.entries.indices.filter { d.entries[$0].level(list) > 0 }
        order.sort { (d.entries[$0].level(list), $0) < (d.entries[$1].level(list), $1) }
        if order.isEmpty { order = Array(0..<min(d.cardCount, size)) }
        // (華語 from its SQLite copy: the cards' meanings read in one pass)
        if let sql = d.entries.first?.sql { sql.prefetch(order.compactMap { d.entries[$0].sql != nil ? d.entries[$0].row : nil }) }
        deck.cards.reserveCapacity(order.count)
        var counts: [Int: Int] = [:]
        for (n, i) in order.enumerated() {
            let c = d.card(i, list: list)
            deck.cards.append(c)
            deck.byKey[c.k] = c
            deck.rank[c.k] = n
            if n < 4000 { deck.pools[c.syllables, default: []].append(c) }
            let l = d.entries[i].level(list)
            if l > 0 { counts[l, default: 0] += 1 }
        }
        deck.topics = counts.keys.sorted().map { Topic(id: $0, name: d.lang != 1 && d.lang != 6 ? "常用詞 \(($0 - 1) * Lang.yueGroup + 1)–\($0 * Lang.yueGroup)" : Lang.levelName(list, $0), count: counts[$0]!) }
        // the character cards, after the words: level by level of the word list's character list, the more
        // common first; then the more common characters the list doesn't have
        let corder = d.chars.indices.sorted { a, b in
            let la = d.chars[a].level(list), lb = d.chars[b].level(list)
            return (la == 0 ? 99 : la, a) < (lb == 0 ? 99 : lb, b)
        }
        var ccounts: [Int: Int] = [:]
        for i in corder {
            let c = d.charCard(i, list: list)
            deck.rank[c.k] = deck.cards.count
            deck.cards.append(c)
            deck.byKey[c.k] = c
            if let t = c.cats?.first { ccounts[t, default: 0] += 1 }
        }
        deck.topics += ccounts.keys.sorted().map { t in
            Topic(id: t, name: t == Lang.moreChars ? "漢字・更多常用字"
                    : "漢字・" + (d.lang != 1 ? Lang.yueCharLevelName(t - Lang.charTopicBase) : Lang.levelName(list, t - Lang.charTopicBase)), count: ccounts[t]!)
        }
        // rarer words you already have in 不熟 / 認識 / 收藏
        for k in keys where deck.byKey[k] == nil {
            if let i = d.index[k] { deck.byKey[k] = d.card(i, list: list) }
        }
        return deck
    }

    /// 設定 → 簡體字 changed: the 華語 / 粵語 cards are made again (their 漢字 shown the new way)
    func simplifiedChanged() { rebuildZhDeck(); objectWillChange.send() }

    /// another word list for the 華語 cards (HSK ⇄ TOCFL): the deck is made again
    private func rebuildZhDeck() {
        guard let d = zh, !switching else { return }
        switching = true
        let kind = zhKind
        let keys = Array(progress.status.keys.filter { Lang.kind($0) == kind }) + Array(progress.saved.keys.filter { Lang.kind($0) == kind })
        let list = zhList, size = Store.zhDeckSize
        Task {
            var deck = await Task.detached(priority: .userInitiated) { Store.makeZhDeck(d, list: list, keys: keys, size: size) }.value
            deck.kind = kind
            if lang == kind {
                cards = deck.cards; byKey = deck.byKey; rank = deck.rank; pools = deck.pools; topics = deck.topics
                newStart = 0; queueTopic = -1; undoStack = []; canUndo = false
            } else {
                other = deck
            }
            switching = false
            listVersion += 1
        }
    }

    private func swapDecks() {
        guard let o = other else { return }
        other = Deck(cards: cards, byKey: byKey, rank: rank, pools: pools, topics: topics, kind: lang)
        cards = o.cards; byKey = o.byKey; rank = o.rank; pools = o.pools; topics = o.topics
        newStart = 0; queueTopic = -1
    }

    /// a word of the language shown as a card (華語: rarer dictionary words become cards when they're needed)
    func card(for k: String) -> Card? {
        if let c = byKey[k] { return c }
        if let c = other?.byKey[k] { return c }          // the other language's word (from Shortcuts, widgets)
        if isZh, Lang.kind(k) == lang, lang == zhKind, let ch = Lang.charOf(k), let d = zh, let i = d.charIndex[ch] {
            let c = d.charCard(i, list: zhList)
            byKey[k] = c
            return c
        }
        guard isZh, Lang.kind(k) == lang, lang == zhKind, let d = zh, let i = d.index[k] else { return nil }
        let c = d.card(i, list: zhList)
        byKey[k] = c
        return c
    }

    /// a word of either language (for syncing: the other language's words are kept too; a 台語 dictionary word that
    /// isn't one of the cards too, as one Safari 查詞 marked, like 傳到 App takes it)
    private func isWord(_ k: String) -> Bool {
        byKey[k] != nil || other?.byKey[k] != nil
            || (Lang.kind(k) == 0 && dict?.raw.defs.m[k] != nil)
            || (Lang.isZhKey(k) && (zh == nil || Lang.kind(k) != zhKind || zh?.index[k] != nil || Lang.charOf(k).map { zh?.charIndex[$0] != nil } == true))
    }

    // MARK: 今天要學的詞: picked by the app out of 練習範圍

    /// how many new words a day (0 = 不限: one round after another)
    static let dailyKey = "dailyNew"
    static let dailyChoices = [5, 10, 15, 20, 30, 50]
    var dailyNew: Int { UserDefaults.standard.object(forKey: Self.dailyKey) as? Int ?? 10 }

    /// (kept in progress.week, which the backup and the other devices have: key → when it was picked; negative = taken
    /// out. A word is one of today's when it was picked today)
    private func pickedToday(_ t: Double) -> Bool { t > 0 && Calendar.current.isDateInToday(Date(timeIntervalSince1970: t)) }
    func isInToday(_ k: String) -> Bool { dailyNew > 0 && pickedToday(progress.week[k] ?? -1) }
    /// today's words (in the language shown), in the order they were picked
    var todayCards: [Card] {
        progress.week.filter { pickedToday($0.value) && isShownLanguage($0.key) }
            .sorted { $0.value < $1.value }
            .compactMap { card(for: $0.key) }
    }
    /// 練習範圍's words that aren't learned yet, in the order to learn them: picked on a day before and not learned then,
    /// then those begun (answered right already), then the others, the most common first; last those changed for
    /// another one today
    private func toLearn() -> [Card] {
        // (thousands of words by how common: kept until a word changes)
        let key = practiceGroup == nil ? "t\(practiceTopic)" : nil
        let list: [Card]
        if let key, let c = listCache[key] { list = c } else {
            let l = practiceCards.filter { status($0) != 1 }.map { (c: $0, rank: rankOf($0.k)) }
            list = l.sorted { $0.rank < $1.rank }.map { $0.c }
            if let key { listCache[key] = list }
        }
        var steps: [[Card]] = [[], [], [], []]
        for c in list {
            let w = progress.week[c.k] ?? 0
            steps[pickedToday(-w) ? 3 : (w > 0 ? 0 : (streak(c) > 0 ? 1 : 2))].append(c)
        }
        return steps.flatMap { $0 }
    }
    /// the words of the next round: today's that aren't learned yet, or (不限) the next ones of 練習範圍
    func todayRound() -> [Card] {
        let size = max(1, UserDefaults.standard.object(forKey: "sessionSize") as? Int ?? 10)
        let left = dailyNew > 0 ? todayCards.filter { status($0) != 1 } : toLearn()
        return Array(left.prefix(size))
    }
    /// today's words, as many as asked for: picked on a new day, or again when 練習範圍 or the number changed. The ones
    /// learned today count; one that isn't in 練習範圍 any more goes
    func refreshToday() {
        let n = dailyNew
        guard loaded, n > 0 else { return }
        let scope = Set(practiceCards.map { $0.k })
        guard !scope.isEmpty || practiceGroup == Self.familiarScope else { return }
        let picks = todayCards
        let done = picks.filter { status($0) == 1 }.count
        var keep = picks.filter { status($0) != 1 && scope.contains($0.k) }
        var drop = picks.filter { status($0) != 1 && !scope.contains($0.k) }.map { $0.k }
        let want = max(0, n - done)
        // (fewer than before: the ones not begun go, the last picked first)
        while keep.count > want {
            let i = keep.lastIndex { streak($0) == 0 } ?? keep.count - 1
            drop.append(keep.remove(at: i).k)
        }
        var add: [String] = []
        if keep.count < want {
            let have = Set(picks.map { $0.k })
            add = Array(toLearn().filter { !have.contains($0.k) }.prefix(want - keep.count).map { $0.k })
        }
        // (the days before: done with)
        let new = Set(add)
        let old = progress.week.filter { $0.value > 0 && !pickedToday($0.value) && isShownLanguage($0.key) && !new.contains($0.key) }.map { $0.key }
        guard !add.isEmpty || !drop.isEmpty || !old.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        var p = progress
        for (i, k) in add.enumerated() { p.week[k] = now + Double(i) * 0.001 }
        for k in drop { p.week[k] = -now }
        // (yesterday's time: not one of those changed today)
        for k in old { p.week[k] = -max(now - 86_400, (p.week[k] ?? 0) + 0.001) }
        progress = p
        // (a round left half way with other words isn't gone on with)
        if !add.isEmpty || !drop.isEmpty { PracticeSave.clear("today", zh: isZh); PracticeSave.clear("todayWrite", zh: isZh) }
        save()
    }
    /// one of today's words for another
    func swapToday(_ k: String) {
        progress.week[k] = -Date().timeIntervalSince1970
        refreshToday()
        save()
    }

    // MARK: word lists

    /// the words of a level of the word list (HSK / TOCFL), in order
    func levelCards(_ level: Int) -> [Card] { cards.filter { inTopic($0, level) } }

    /// 台語 常用詞 / 常用字 groups: the cards are the most common first, so every 500 words (or characters) a group
    private func makeFreqTopics(_ list: [Card]? = nil) {
        var nw = 0, nc = 0
        var counts: [Int: Int] = [:]
        for c in list ?? cards {
            let t: Int
            if c.h.count == 1 { t = Lang.freqCharBase + nc / Lang.freqSize; nc += 1 }
            else { t = Lang.freqWordBase + nw / Lang.freqSize; nw += 1 }
            freqTopic[c.k] = t
            counts[t, default: 0] += 1
        }
        freqTopics = counts.keys.sorted().map { Topic(id: $0, name: Lang.freqName($0, count: counts[$0]!), count: counts[$0]!) }
    }

    /// a card is in a topic: a 分類 or level (its cats), or a 台語 常用 group
    func inTopic(_ c: Card, _ t: Int) -> Bool {
        if Lang.isFreqTopic(t) { return !c.isZh && freqTopic[c.k] == t }
        return c.cats?.first == t || (!c.isZh && c.cats?.contains(t) == true)
    }

    /// many words at once to 認識 (or back to 新詞)
    func markAll(_ list: [Card], known: Bool) {
        let now = Date().timeIntervalSince1970
        var p = progress        // changed on a copy and put back once (counted once, not once per word)
        for c in list {
            if known {
                guard !WordMark.knows(p.status[c.k]) else { continue }
                p.status[c.k] = 1; p.streak[c.k] = nil
            } else {
                guard (p.status[c.k] ?? 0) != 0 else { continue }
                p.status[c.k] = 0; p.streak[c.k] = nil
            }
            p.added[c.k] = now
        }
        progress = p
        undoStack = []; canUndo = false
        save()
    }

    /// hskProgress for every topic at once (one pass over the cards)
    func allTopicProgress() -> [Int: MarkCount] {
        var out: [Int: MarkCount] = [:]
        for c in cards {
            let t: Int
            if !c.isZh, let f = freqTopic[c.k] { t = f } else if let l = c.cats?.first { t = l } else { continue }
            out[t, default: MarkCount()].total += 1
            out[t, default: MarkCount()].add(progress.status[c.k])
        }
        return out
    }

    /// progress on a level of the word list (HSK / TOCFL): (words, 認識, 不熟)
    func hskProgress(_ level: Int) -> MarkCount {
        var p = MarkCount()
        for c in cards where inTopic(c, level) {
            p.total += 1
            p.add(progress.status[c.k])
        }
        return p
    }

    /// 華語 漢字 you know: every character of a word in 認識 is known (also when it's in a word that's still in
    /// 不熟); the characters of 不熟 words that aren't in any 認識 word are 不熟. total = the characters of the
    /// word list's words, and of any other word you have marked
    func zhCharProgress() -> MarkCount {
        let c = zhCharSets()
        return MarkCount(total: c.all.count, known: c.known.count, familiar: c.familiar.count, unknown: c.unknown.count)
    }

    /// the characters for 認識的漢字: all of them in the order they come in the cards (the word list level by
    /// level, then any other word you've marked), and which are 認識 / 不熟
    /// (familiar: the known ones only 熟悉 words have)
    func zhCharSets() -> (all: [String], known: Set<String>, unknown: Set<String>, familiar: Set<String>) {
        func hans(_ s: String) -> [String] { Array(s.unicodeScalars).filter { Zhuyin.isHan($0) }.map { String($0) } }
        var known = Set<String>(), familiar = Set<String>(), unknown = Set<String>(), seen = Set<String>(), all: [String] = []
        func add(_ cs: [String]) { for ch in cs where seen.insert(ch).inserted { all.append(ch) } }
        // every card you can swipe: the word list's words and all the character cards
        for c in cards { add(hans(c.h)) }
        for (k, v) in progress.status where v != 0 && Lang.kind(k) == lang {
            let cs = hans(String(k.split(separator: "\t", maxSplits: 1).first ?? ""))
            add(cs)
            if v == 1 { known.formUnion(cs) } else if v == 2 { unknown.formUnion(cs) } else if v == WordMark.familiar { familiar.formUnion(cs) }
        }
        familiar.subtract(known)
        known.formUnion(familiar)
        unknown.subtract(known)
        // a character card marked 不熟 after its words were learned (held in 認識的漢字): 不熟 wins
        // (this language's character cards only: a 長 marked 不熟 in 台語 or 粵語 stayed orange here however often it
        // was marked known)
        for (k, v) in progress.status where WordMark.learns(v) && Lang.kind(k) == lang {
            guard let ch = Lang.charOf(k) else { continue }
            if v == WordMark.familiar { known.insert(ch); familiar.insert(ch); unknown.remove(ch) }
            else { known.remove(ch); familiar.remove(ch); unknown.insert(ch) }
        }
        return (all, known, unknown, familiar)
    }

    /// 華語: every character of a 認識 word is known, so its character card is marked 認識 too (you don't have
    /// to mark it again in the character lists). Done in one go, so the counts are worked out once.
    func syncCharCards() {
        guard let d = zh, !d.chars.isEmpty else { return }
        let kind = d.lang
        var want: [String] = []
        var seen = Set<String>()
        for (k, v) in progress.status where v == 1 && Lang.charOf(k) == nil && Lang.kind(k) == kind {
            guard let t = k.firstIndex(of: "\t") else { continue }
            for u in k[..<t].unicodeScalars where Zhuyin.isHan(u) {
                let ch = String(u)
                guard seen.insert(ch).inserted, d.charIndex[ch] != nil else { continue }
                let ck = Lang.charKey(ch, yue: d.isYue, hak: d.isHak, ja: d.isJa)
                switch progress.status[ck] {
                case 1?: break
                // marked 不熟 by hand after the word was learned: left as it is
                case 2? where (progress.added[ck] ?? 0) >= (progress.added[k] ?? 0),
                     WordMark.familiar? where (progress.added[ck] ?? 0) >= (progress.added[k] ?? 0): break
                default: want.append(ck)
                }
            }
        }
        guard !want.isEmpty else { return }
        var p = progress
        let now = Date().timeIntervalSince1970
        for ck in want { p.status[ck] = 1; p.added[ck] = now; p.streak[ck] = nil }
        progress = p
    }

    /// 認識的漢字: hold a character to make it 認識 or 不熟 (its character card); false = it has no card
    @discardableResult
    func setCharKnown(_ ch: String, _ known: Bool) -> Bool { setCharMark(ch, known ? WordMark.known : WordMark.unknown) }
    @discardableResult
    func setCharMark(_ ch: String, _ to: Int) -> Bool {
        // (the character card of the language shown: 粵語's, 客語's, 日語's have keys of their own)
        let key = zh.map { Lang.charKey(ch, yue: $0.isYue, hak: $0.isHak, ja: $0.isJa) } ?? Lang.charKey(ch)
        guard let c = card(for: key) else { return false }
        mark(c, to, undoable: false)
        return true
    }

    /// each language's cards and topics, whichever is shown now (for the widgets; 華語 once it has loaded)
    var twDeck: (cards: [Card], topics: [Topic]) {
        if !isZh { return (cards, topics) }
        if let o = other, o.kind == 0 { return (o.cards, o.topics) }
        return ([], [])
    }
    var zhDeck: (cards: [Card], topics: [Topic]) {
        if isZh { return (cards, topics) }
        if let o = other, o.kind != 0 { return (o.cards, o.topics) }
        return ([], [])
    }

    /// the words of the language shown
    func isShownLanguage(_ k: String) -> Bool { Lang.kind(k) == lang }

    func status(_ c: Card) -> Int? { progress.status[c.k] }
    func streak(_ c: Card) -> Int { progress.streak[c.k] ?? 0 }

    /// next unseen words, most common first
    private var queueTopic = -1
    /// a 台語 word or reading only some places say (方言詞, 醫院 i-īnn): not swiped unless it's said where the 腔口
    /// chosen in 設定 is (on 通行, none)
    private func localOnlyElsewhere(_ k: String) -> Bool {
        guard !isZh, let ps = dict?.raw.loc?[k], !ps.isEmpty else { return false }
        let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
        return !ps.contains(place)
    }
    /// a word not seen yet (and said where the 腔口 chosen is)
    func isNewWord(_ k: String) -> Bool { (progress.status[k] ?? 0) == 0 && !localOnlyElsewhere(k) }
    /// next unseen words, most common first; topic = a 分類 index or -1 for everything
    func newQueue(_ n: Int, topic: Int = -1) -> [Card] {
        if topic != queueTopic { queueTopic = topic; newStart = 0 }
        // 新詞 → 常用度 (很常用 … 少見): the whole dictionary's new words of that step, the most common first
        if let l = FreqLevels.level(ofTopic: topic) {
            let (lo, hi) = FreqLevels.bounds(l)
            var out: [Card] = []
            var first: Int?
            var i = max(newStart, lo)
            if isZh, let d = zh, d.lang == lang {
                let end = min(hi, d.entries.count)
                while i < end && out.count < n {
                    let k = d.entries[i].k
                    if (progress.status[k] ?? 0) == 0, let c = card(for: k) { if first == nil { first = i }; out.append(c) }
                    i += 1
                }
                newStart = first ?? end
            } else {
                let end = min(hi, cards.count)
                while i < end && out.count < n {
                    if (progress.status[cards[i].k] ?? 0) == 0 && !localOnlyElsewhere(cards[i].k) { if first == nil { first = i }; out.append(cards[i]) }
                    i += 1
                }
                newStart = first ?? end
            }
            return out
        }
        var out: [Card] = []
        var i = newStart
        var first: Int?
        while i < cards.count && out.count < n {
            if (progress.status[cards[i].k] ?? 0) == 0 && !localOnlyElsewhere(cards[i].k) && (topic < 0 || (Lang.isFreqTopic(topic) ? inTopic(cards[i], topic) : cards[i].cats?.contains(topic) == true)) {
                if first == nil { first = i }
                out.append(cards[i])
            }
            i += 1
        }
        newStart = first ?? cards.count
        return out
    }

    /// newest first
    private func list(_ s: [Int]) -> [Card] {
        let key = "s\(s)"
        if let c = listCache[key] { return c }
        let added = progress.added
        let out = progress.status.compactMap { s.contains($0.value) && isShownLanguage($0.key) ? card(for: $0.key) : nil }
            .map { ($0, added[$0.k] ?? 0) }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
        listCache[key] = out
        return out
    }
    /// 不熟's words: the 不熟 ones and the 熟悉 ones (to be practised until they're 認識)
    var unknownCards: [Card] { list([WordMark.unknown, WordMark.familiar]) }
    /// how many words 不熟 has (熟悉 ones too)
    var learnCount: Int { unknownCount + familiarCount }

    /// 不熟 → 練習範圍: practise only the 不熟 words of one level / group (-1 = all of 不熟).
    /// 華語: an HSK / TOCFL level (words) or 100 + level (characters); 台語: a 常用詞 / 常用字 group.
    /// (kept for each language on its own, so 粵語's choice doesn't undo 華語's; remembered when the app is opened again)
    @Published var practiceTopicByLang: [Int: Int] = Store.loadPracticeTopics() {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: practiceTopicByLang.map { (String($0.key), $0.value) }), forKey: "practiceTopicByLang") }
    }
    private static func loadPracticeTopics() -> [Int: Int] {
        let d = UserDefaults.standard
        if let m = d.dictionary(forKey: "practiceTopicByLang") as? [String: Int] {
            return m.reduce(into: [:]) { if let k = Int($1.key) { $0[k] = $1.value } }
        }
        // (from before: one for 台語, one shared by the others)
        var out: [Int: Int] = [:]
        if let t = d.object(forKey: "practiceTopic.tw") as? Int { out[0] = t }
        if let z = d.object(forKey: "practiceTopic.zh") as? Int { for l in 1..<Lang.names.count { out[l] = z } }
        return out
    }
    var practiceTopic: Int {
        get { practiceTopicByLang[lang] ?? -1 }
        set {
            practiceTopicByLang[lang] = newValue
            if newValue >= 0 { practiceGroups[lang] = nil }       // (a level chosen: not a 影片詞組 any more)
        }
    }
    /// the practice topics there are now (the levels / groups that have words)
    var practiceTopics: [Topic] { isZh ? topics : freqTopics }
    /// the 不熟 words to practise (練習範圍)
    var practiceCards: [Card] {
        // (收藏: the words you saved, whatever they are: 不熟, 認識 or not swiped yet)
        if practiceGroup == Self.savedScope { return savedKeys.compactMap { card(for: $0) } }
        // (熟悉: only the words marked so)
        if practiceGroup == Self.familiarScope { return familiarCards }
        let u = unknownCards
        // (an 影片詞組 chosen: its 不熟 words)
        if let g = practiceGroup, isGroup(g) || isFolderRef(g) {
            let ks = Set(isFolderRef(g) ? folderGroups(String(g.dropFirst(7))).flatMap { groupKeys($0) } : groupKeys(g))
            return u.filter { ks.contains($0.k) }
        }
        let t = practiceTopic
        guard t >= 0, practiceTopics.contains(where: { $0.id == t }) else { return u }
        let key = "p\(t)"
        if let c = listCache[key] { return c }
        let out = u.filter { inTopic($0, t) }
        listCache[key] = out
        return out
    }
    /// 練習範圍 = 收藏 (as practiceGroup)
    static let savedScope = "saved:"
    /// 練習範圍 = the words marked 熟悉 (as practiceGroup)
    static let familiarScope = "familiar:"
    /// the 練習範圍 as a number, for a practice left half way (so one from another range isn't carried on with)
    var practiceSaveScope: Int {
        guard let g = practiceGroup else { return practiceTopic }
        return -2 - g.utf8.reduce(0) { ($0 * 31 + Int($1)) % 1_000_000_007 }
    }
    var practiceName: String {
        if practiceGroup == Self.savedScope { return trs("收藏的詞") }
        if practiceGroup == Self.familiarScope { return trs("熟悉的詞") }
        if let g = practiceGroup, isGroup(g) { return groupName(g) }
        if let g = practiceGroup, isFolderRef(g) { return String(g.dropFirst(7)) }
        return practiceTopics.first(where: { $0.id == practiceTopic })?.name ?? trs("全部不熟的詞")
    }

    // MARK: 影片詞組

    /// the 影片詞組 chosen as 練習範圍 (nil: none), one for each language
    @Published var practiceGroups: [Int: String] = (UserDefaults.standard.dictionary(forKey: "practiceGroups") as? [String: String] ?? [:])
        .reduce(into: [:]) { if let k = Int($1.key) { $0[k] = $1.value } } {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: practiceGroups.map { (String($0.key), $0.value) }), forKey: "practiceGroups") }
    }
    var practiceGroup: String? {
        get { practiceGroups[lang] }
        set { practiceGroups[lang] = newValue; if newValue != nil { practiceTopic = -1 } }
    }
    func isGroup(_ id: String) -> Bool { (progress.groupTime[id] ?? -1) > 0 }
    func groupName(_ id: String) -> String { progress.groupInfo[id]?.first ?? id }
    /// Safari 查詞's 懂 % of a video when it was last watched (and its name and address, if the app has none yet)
    func noteSeen(_ id: String, name: String, url: String, pct: Double, at t: Double, lang: String = "") {
        guard !id.isEmpty, t > (progress.seen[id].flatMap { $0.count >= 2 ? $0[1] : nil } ?? 0) else { return }
        // (the language its subtitles were read in, as a number: kept from before when not sent)
        let code = Store.seenLangCodes[lang] ?? progress.seen[id].flatMap { $0.count > 2 ? $0[2] : nil }
        progress.seen[id] = code.map { [pct, t, $0] } ?? [pct, t]
        // (a name that was only the site's, or its address, gives way to a real one)
        if let i = progress.groupInfo[id] {
            if let old = i.first, !name.isEmpty, name != id, old == id || Store.siteNames.contains(old) { progress.groupInfo[id]?[0] = name }
        } else { progress.groupInfo[id] = [name.isEmpty ? id : name, url, ""] }
        save()
    }
    private static let siteNames: Set<String> = ["Netflix", "Disney+", "Prime Video", "Max", "HBO Max", "Hulu", "Viaplay", "TV4 Play", "SVT Play", "Viki"]
    /// 影片懂多少 by language: the languages' numbers as kept in seen's third place
    static let seenLangCodes: [String: Double] = ["zh": 1, "tw": 2, "yue": 3, "hak": 4, "sv": 5, "eng": 6, "ja": 7, "other": 8]
    static let seenLangNames: [(String, String)] = [("zh", "華語"), ("tw", "台語"), ("yue", "粵語"), ("hak", "客語"),
                                                    ("sv", "瑞典語"), ("eng", "英語"), ("ja", "日語"), ("other", "其他")]
    /// a video's language: the one its subtitles were read in; for one from before that was kept, the language of
    /// the words picked from it (nil: not known)
    func seenLang(_ id: String) -> String? {
        if let v = progress.seen[id], v.count > 2, let l = Store.seenLangCodes.first(where: { $0.value == v[2] })?.key { return l }
        let p = id + "\u{1}"
        var count: [String: Int] = [:]
        for (wk, t) in progress.groupWords where t > 0 && wk.hasPrefix(p) {
            count[Store.keyLang(String(wk.dropFirst(p.count))), default: 0] += 1
        }
        return count.max { $0.value < $1.value }?.key
    }
    /// (as the add-on tells a key's language: by the first letter of its reading)
    static func keyLang(_ key: String) -> String {
        let parts = key.split(separator: "\t", omittingEmptySubsequences: false)
        guard parts.count > 1, let c = parts[1].unicodeScalars.first else { return "tw" }
        switch c {
        case "粵": return "yue"
        case "客": return "hak"
        case "日": return "ja"
        case "瑞": return "sv"
        case "英": return "eng"
        case "˙", "字": return "zh"
        default:
            let v = c.value
            return (0x3100...0x312F).contains(v) || (0x31A0...0x31BF).contains(v) ? "zh" : "tw"
        }
    }
    func groupURL(_ id: String) -> URL? { (progress.groupInfo[id]?.dropFirst().first).flatMap { URL(string: $0) } }
    func groupDate(_ id: String) -> Date { Date(timeIntervalSince1970: abs(progress.groupTime[id] ?? 0)) }
    /// a group's words, in the order they were chosen
    func groupKeys(_ id: String) -> [String] {
        let p = id + "\u{1}"
        return progress.groupWords.filter { $0.key.hasPrefix(p) && $0.value > 0 }
            .sorted { $0.value < $1.value }.map { String($0.key.dropFirst(p.count)) }
    }
    /// the groups of the language open now, the newest first
    var groupIds: [String] {
        progress.groupTime.filter { $0.value > 0 }.map(\.key)
            .filter { id in groupKeys(id).contains { Lang.kind($0) == lang } }
            .sorted { groupDate($0) > groupDate($1) }
    }
    /// Safari 查詞's words, all at once, with one change to progress and one save. One by one, each word redrew the
    /// app and worked out the counts, the lists, the 認識 words' characters and the widgets again, which froze the app
    /// for a while when many words came. (groupOps: the words of the videos' 影片詞組; ops: the words to put in.)
    /// Returns the ones that wait for their language.
    func applySafari(groupOps: [[String]], groups: [String: [String]], ops: [[String]]) -> [[String]] {
        let now = Date().timeIntervalSince1970
        var p = progress
        var changed = false
        for op in groupOps where op.count >= 4 && op[1] != "k" && !op[3].isEmpty {
            let id = op[3], g = groups[id] ?? []
            if (p.groupTime[id] ?? -1) <= 0 { p.groupTime[id] = now }
            let old = p.groupInfo[id] ?? []
            p.groupInfo[id] = [old.first ?? (g.first ?? id), g.count > 1 ? g[1] : "", old.count > 2 ? old[2] : ""]
            let wk = id + "\u{1}" + op[0]
            if (p.groupWords[wk] ?? -1) <= 0 { p.groupWords[wk] = now + Double(p.groupWords.count % 1000) / 1e6 }
            changed = true
        }
        var waiting: [[String]] = []
        for (i, op) in ops.enumerated() where op.count >= 2 {
            let k = op[0]
            if op[1] == "g" { continue }          // (only its group: done when it came)
            // (the sentence on the page the word was saved from, at most 5 kept)
            if op.count >= 3 {
                let s = op[2].trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty {
                    var list = p.found[k] ?? []
                    list.removeAll { $0 == s }
                    list.append(s)
                    p.found[k] = Array(list.suffix(5))
                    // (a subtitle line's: the line in the second language, and the video it's from)
                    let tr = op.count >= 5 ? op[4].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    let g = op.count >= 4 ? op[3] : ""
                    if !tr.isEmpty || !g.isEmpty {
                        let old = p.foundInfo[s] ?? []
                        p.foundInfo[s] = [tr.isEmpty ? (old.first ?? "") : tr, g.isEmpty ? (old.count > 1 ? old[1] : "") : g]
                    }
                    changed = true
                }
            }
            if op[1] == "s" {
                if (p.saved[k] ?? -1) <= 0 { p.saved[k] = now + Double(ops.count - i) * 0.001; changed = true }
                continue
            }
            // 認識 → 認識, 熟悉 → 熟悉, 加到不熟 → 不熟. A word of the language open now that isn't one of the cards is kept by its key
            // all the same; another language's word waits for it.
            let want = op[1] == "k" ? WordMark.known : op[1] == "f" ? WordMark.familiar : WordMark.unknown
            guard card(for: k) != nil || Lang.kind(k) == lang else { waiting.append(op); continue }
            guard (p.status[k] ?? 0) != want else { continue }
            p.status[k] = want
            p.added[k] = now
            if want == 1 { p.streak[k] = nil; knowChars(of: k, in: &p) } else if p.streak[k] == nil { p.streak[k] = 0 }
            changed = true
        }
        if changed {
            progress = p
            save(syncChars: false)
        }
        return waiting
    }

    /// a word into a group (the group made when it's new)
    func addToGroup(_ id: String, name: String, url: String, key: String) {
        let now = Date().timeIntervalSince1970
        var p = progress
        if (p.groupTime[id] ?? -1) <= 0 { p.groupTime[id] = now }
        // (its name and folder as they are when it's renamed or put in a folder here)
        let old = p.groupInfo[id] ?? []
        p.groupInfo[id] = [old.first ?? name, url, old.count > 2 ? old[2] : ""]
        let wk = id + "\u{1}" + key
        if (p.groupWords[wk] ?? -1) <= 0 { p.groupWords[wk] = now + Double(p.groupWords.count % 1000) / 1e6 }
        progress = p
    }
    func removeFromGroup(_ id: String, key: String) {
        var p = progress
        p.groupWords[id + "\u{1}" + key] = -Date().timeIntervalSince1970
        progress = p
        save()
    }
    func deleteGroup(_ id: String) {
        var p = progress
        let now = Date().timeIntervalSince1970
        p.groupTime[id] = -now
        if practiceGroup == id { practiceGroup = nil }
        progress = p
        save()
    }
    func renameGroup(_ id: String, _ name: String) {
        var p = progress
        let info = p.groupInfo[id] ?? []
        p.groupInfo[id] = [name, info.count > 1 ? info[1] : "", info.count > 2 ? info[2] : ""]
        p.groupTime[id] = Date().timeIntervalSince1970
        progress = p
        save()
    }

    // 自己的範圍 (資料夾): a name and the 影片詞組 chosen for it (創作範圍 in 練習範圍), e.g. all of one show's episodes.
    // A group can be in more than one. They're kept in the third of each group's groupInfo, one name a line ("" none);
    // practising "folder:<name>" is all its groups' words.
    func groupFolderList(_ id: String) -> [String] {
        guard let info = progress.groupInfo[id], info.count > 2 else { return [] }
        return info[2].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// a group's first 範圍 ("" none)
    func groupFolder(_ id: String) -> String { groupFolderList(id).first ?? "" }
    private func putFolders(_ id: String, _ list: [String], in p: inout Progress) {
        let info = p.groupInfo[id] ?? [id, ""]
        var seen = Set<String>()
        let clean = list.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
        p.groupInfo[id] = [info.first ?? id, info.count > 1 ? info[1] : "", clean.joined(separator: "\n")]
        // (the change wins on the other devices, without the group moving to the top of the list)
        let t = abs(p.groupTime[id] ?? 0)
        p.groupTime[id] = (t > 0 ? t : Date().timeIntervalSince1970) + 0.001
    }
    /// a 範圍 made or changed: its name and its groups (`old`: the name it had, when it's renamed)
    func saveFolder(old: String?, name: String, groups: Set<String>) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        var p = progress
        for g in groupIds {
            let list = groupFolderList(g)
            var out = list.filter { $0 != n && $0 != old }
            if groups.contains(g) { out.append(n) }
            if out != list { putFolders(g, out, in: &p) }
        }
        progress = p
        save()
        if let old, old != n, practiceGroup == "folder:" + old { practiceGroup = "folder:" + n }
    }
    /// a 範圍 gone (its groups stay)
    func deleteFolder(_ f: String) {
        var p = progress
        for g in groupIds where groupFolderList(g).contains(f) { putFolders(g, groupFolderList(g).filter { $0 != f }, in: &p) }
        progress = p
        save()
        if practiceGroup == "folder:" + f { practiceGroup = nil }
    }
    /// the 範圍 of the language open now
    var groupFolders: [String] { Array(Set(groupIds.flatMap(groupFolderList))).sorted() }
    /// a 範圍's groups, the newest first
    func folderGroups(_ folder: String) -> [String] { groupIds.filter { groupFolderList($0).contains(folder) } }
    func isFolderRef(_ g: String) -> Bool { g.hasPrefix("folder:") && !folderGroups(String(g.dropFirst(7))).isEmpty }
    /// 認識's words: the 熟悉 ones too
    var knownCards: [Card] { list([WordMark.known, WordMark.familiar]) }
    /// only the 認識 / the 熟悉 / the 不熟 ones
    var activeCards: [Card] { list([WordMark.known]) }
    var familiarCards: [Card] { list([WordMark.familiar]) }
    var newlyUnknownCards: [Card] { list([WordMark.unknown]) }

    // MARK: changes

    /// swipe: right = known, left = unknown
    func mark(_ c: Card, known: Bool, undoable: Bool = true) { mark(c, known ? WordMark.known : WordMark.unknown, undoable: undoable) }
    /// a word marked 認識, 熟悉 or 不熟 (WordMark)
    func mark(_ c: Card, _ to: Int, undoable: Bool = true) {
        let known = to == WordMark.known
        if undoable {
            undoStack.append((c.k, progress.status[c.k], progress.added[c.k], progress.streak[c.k]))
            if undoStack.count > 50 { undoStack.removeFirst() }
            canUndo = true
        }
        // one change to progress (so the counts are worked out, and the screen redrawn, once)
        var p = progress
        p.status[c.k] = to
        p.added[c.k] = Date().timeIntervalSince1970
        if known { p.streak[c.k] = nil } else if p.streak[c.k] == nil { p.streak[c.k] = 0 }
        if known { knowChars(of: c.k, in: &p) }
        progress = p
        if !known { attachContext(c.k) }
        save(syncChars: false)
    }

    /// 華語: a word marked 認識 makes its characters' cards 認識 too (what syncCharCards does, for one word)
    private func knowChars(of k: String, in p: inout Progress) {
        guard let d = zh, !d.chars.isEmpty, Lang.charOf(k) == nil, Lang.kind(k) == d.lang, let t = k.firstIndex(of: "\t") else { return }
        let now = Date().timeIntervalSince1970
        for u in k[..<t].unicodeScalars where Zhuyin.isHan(u) {
            let ch = String(u)
            guard d.charIndex[ch] != nil else { continue }
            let ck = Lang.charKey(ch, yue: d.isYue, hak: d.isHak, ja: d.isJa)
            switch p.status[ck] {
            case 1?: break
            case 2? where (p.added[ck] ?? 0) >= (p.added[k] ?? 0),
                 WordMark.familiar? where (p.added[ck] ?? 0) >= (p.added[k] ?? 0): break
            default: p.status[ck] = 1; p.added[ck] = now; p.streak[ck] = nil
            }
        }
    }

    func undo() {
        guard let u = undoStack.popLast() else { return }
        var p = progress
        p.status[u.key] = u.status
        p.added[u.key] = u.added
        p.streak[u.key] = u.streak
        progress = p
        canUndo = !undoStack.isEmpty
        save(syncChars: false)
    }

    /// back to the new-word pile (kept as status 0 so other devices learn about it when syncing)
    func forget(_ c: Card) {
        progress.status[c.k] = 0
        progress.added[c.k] = Date().timeIntervalSince1970
        progress.streak[c.k] = nil
        progress.srs[c.k] = nil
        save()
    }

    /// (熟悉 words are practised like the 不熟 ones: enough right answers and they're 認識; wrong ones don't take them back)
    /// study answer; returns true when the word is done for now: learned (moved to 認識, back for review in a
    /// day), or reviewed right (back in a longer while).
    ///
    /// 複習 (spaced review, the way SM-2 does it): a word learned in practice comes back after 1 day, then 3, then
    /// each time about 2.5× longer (the "ease": a little less each time it's forgotten). Answered wrong when it's
    /// back: it goes to 不熟 again, to be learned again. Words swiped to 認識 aren't scheduled.
    @discardableResult
    func answer(_ c: Card, correct: Bool, goal: Int) -> Bool {
        let st = progress.status[c.k]
        let review = st == 1 && isDue(c.k)
        guard WordMark.learns(st) || review else { return false }
        var p = progress
        let now = Date().timeIntervalSince1970
        var s = p.srs[c.k] ?? [0, 0, SRS.ease, 0, 0, 0]
        while s.count < 6 { s.append(0) }
        var done = false
        if review {
            if correct {
                let iv = s[1] < 1 ? 1 : (s[1] < 2 ? 3 : (s[1] * s[2]).rounded())
                s[1] = min(iv, SRS.longest); s[3] += 1
                s[0] = now + SRS.days(s[1])
                done = true
            } else {
                // forgotten: back to 不熟 (learned again from the start)
                s[2] = max(SRS.minEase, s[2] - 0.2); s[4] += 1; s[1] = 0; s[0] = 0
                p.status[c.k] = 2; p.added[c.k] = now; p.streak[c.k] = 0
            }
        } else if correct {
            let n = (p.streak[c.k] ?? 0) + 1
            if n >= goal {
                // learned: to 認識, back for review tomorrow
                p.status[c.k] = 1; p.added[c.k] = now; p.streak[c.k] = nil
                s[1] = 1; s[3] += 1; s[0] = now + SRS.days(1)
                knowChars(of: c.k, in: &p)
                done = true
            } else { p.streak[c.k] = n }
        } else {
            p.streak[c.k] = 0
        }
        s[5] = now
        p.srs[c.k] = s
        // 練習統計
        let day = SRS.dayKey(Lang.names[lang], Date())
        var l = p.log[day] ?? [0, 0, 0]
        while l.count < 3 { l.append(0) }
        if correct { l[0] += 1 } else { l[1] += 1 }
        if done && !review { l[2] += 1 }
        p.log[day] = l
        progress = p
        save()
        return done
    }

    /// 練習統計 only: an answer that says nothing of whether the word is known (en or ett, a form of it), or about a
    /// word that isn't in 不熟
    func tally(correct: Bool) {
        let day = SRS.dayKey(Lang.names[lang], Date())
        var p = progress
        var l = p.log[day] ?? [0, 0, 0]
        while l.count < 3 { l.append(0) }
        l[correct ? 0 : 1] += 1
        p.log[day] = l
        progress = p
        save()
    }

    /// a word learned in practice whose review time has come
    func isDue(_ k: String, at t: Double = Date().timeIntervalSince1970) -> Bool {
        guard let s = progress.srs[k], s.count >= 2, s[1] >= 1 else { return false }
        return s[0] <= t
    }
    /// 練習中: a word learned in practice that its reviews haven't made sure of yet (back in less than three weeks)
    func isLearning(_ k: String) -> Bool {
        guard progress.status[k] == 1, let s = progress.srs[k], s.count >= 2, s[1] >= 1 else { return false }
        return s[1] < SRS.matureDays
    }
    /// the days until a word comes back (nil: not scheduled)
    func reviewDays(_ c: Card) -> Int? {
        guard progress.status[c.k] == 1, let s = progress.srs[c.k], s.count >= 2, s[1] >= 1 else { return nil }
        return Int(s[1])
    }
    /// the words of the shown language that are due for review now (in 練習範圍)
    var dueCards: [Card] { due(scoped: true) }
    /// all the words of the shown language that are due now (練習統計's 要複習, whatever 練習範圍 is chosen)
    var allDueCards: [Card] { due(scoped: false) }
    private func due(scoped wantScope: Bool) -> [Card] {
        let now = Date().timeIntervalSince1970
        // (練習範圍 熟悉: reviews are 認識 words, so none)
        if wantScope && practiceGroup == Self.familiarScope { return [] }
        let t = wantScope ? practiceTopic : -1
        // (kept for a minute: words come due by the hour or day, not by the second)
        let key = "d\(wantScope ? t : -99)"
        if now - dueMadeAt > 60 { for k in Array(listCache.keys) where k.hasPrefix("d") { listCache[k] = nil } }
        if let c = listCache[key] { return c }
        let scoped = t >= 0 && practiceTopics.contains(where: { $0.id == t })
        let out = progress.srs.compactMap { k, s -> Card? in
            guard s.count >= 2, s[1] >= 1, s[0] <= now, progress.status[k] == 1, Lang.kind(k) == lang,
                  let c = card(for: k) else { return nil }
            return scoped && !inTopic(c, t) ? nil : c
        }
        listCache[key] = out
        dueMadeAt = now
        return out
    }
    /// 開始練習 / 例句填空: the words due for review first, then the 不熟 words
    var studyCards: [Card] { dueCards.shuffled() + practiceCards }

    // MARK: what practice shows

    /// 華語 with 主要解釋 = 英文 (設定): a card's English meanings (nil: the 華語 ones; 粵語's are English already)
    func englishMeanings(_ c: Card) -> [String]? {
        let kind = Lang.kind(c.k)
        if kind == 0 {
            // 台語: Wiktionary's English (設定 → 主要解釋 → 台語)
            guard ZhMeaning.english(0) else { return nil }
            let l = TwEnglish.meanings(c.k)
            return l.isEmpty ? nil : l
        }
        guard kind == 1 || kind == 3, ZhMeaning.english(kind), let d = zh, !d.isYue, d.lang == kind else { return nil }
        let l = zhEntry(c)?.foreign ?? []
        return l.isEmpty ? nil : l
    }
    /// 華語, 客語: a card's entry in the dictionary (a character card's: of the reading on the card)
    func zhEntry(_ c: Card) -> ZhEntry? {
        guard let d = zh else { return nil }
        guard let ch = Lang.charOf(c.k) else { return d.entry(c.k) }
        return d.entry(char: ch, zy: c.zs?.first ?? "")
    }
    /// what a 華語 card shows of its meanings: the two languages chosen in 設定 → 解釋, as its entry does (a word without
    /// Swedish: its English; without either: the 中文 ones). nil: not a 華語 card
    func zhColumns(_ c: Card) -> (zh: [String], en: [String], sv: [String], svLabel: String, own: Bool)? {
        guard Lang.kind(c.k) == 1, zh?.lang == 1 else { return nil }
        let e = zhEntry(c), pair = ZhMeaning.pair
        // (a word of your own: its meaning in the column of the language you wrote it in)
        if let m = e?.ownMeanings, !m.isEmpty, let l = e?.ownIn {
            return (l == 0 ? m : [], l == 2 ? m : [], l == 1 ? m : [], trs("瑞"), false)
        }
        let sv = pair == 0 ? [] : e?.svList ?? []
        let en = pair == 1 && !sv.isEmpty ? [] : e?.enList ?? []
        let zh = pair == 2 && !(en.isEmpty && sv.isEmpty) ? [] : c.d.map(\.t)
        return (zh, en, sv, e.map { ZhSwedish.guessed($0.k) } == true ? tr("瑞（推測）") : trs("瑞"), e.map { ZhEnglishMore.own($0) } == true)
    }
    /// the meaning practice shows for a card: the English (the first two) when that's chosen, or the first meaning
    func practiceMeaning(_ c: Card) -> (p: String, t: String) {
        if let en = englishMeanings(c) { return ("", en.prefix(2).joined(separator: "; ")) }
        return (c.d.first?.p ?? "", c.firstMeaning)
    }
    /// 寫字題: a word of 1–4 characters, all of them 漢字
    static func canWrite(_ h: String) -> Bool {
        (1...4).contains(h.count) && h.unicodeScalars.allSatisfy { $0.properties.isUnifiedIdeograph }
    }

    /// words starred (☆) in the 轉換 tab go to 不熟 (unless switched off in 設定)
    func addFromConverter(_ saved: [String]) {
        guard loaded, UserDefaults.standard.object(forKey: "convSync") as? Bool ?? true else { return }
        let now = Date().timeIntervalSince1970
        var n = 0
        var p = progress
        for s in saved {
            let k = s.split(separator: "\t", omittingEmptySubsequences: false).prefix(2).joined(separator: "\t")
            guard byKey[k] != nil, (p.status[k] ?? 0) == 0 else { continue }
            p.status[k] = 2
            p.added[k] = now
            p.streak[k] = 0
            n += 1
        }
        if n > 0 { progress = p; save() }
    }

    func loadDict() {
        guard dict == nil, !dictLoading else { return }
        dictLoading = true
        Task {
            let result: Result<Dict, Error> = await Task.detached(priority: .userInitiated) { () -> Result<Dict, Error> in
                do {
                    guard let url = DataFiles.url("dict") else { throw CocoaError(.fileNoSuchFile) }
                    let t0 = Date()
                    let d = try Dict.read(url)
                    DictOpenInfo.record("dict", secs: Date().timeIntervalSince(t0), sql: d.fromSQL)
                    return .success(d)
                } catch { return .failure(error) }
            }.value
            switch result {
            case .success(let d):
                d.setUserWords(Set(self.ownKeys))       // your 自訂 words join the dictionary
                self.dict = d
            case .failure(let e): self.dictError = tr("詞典讀取失敗：\(e.localizedDescription)")
            }
            self.dictLoading = false
        }
    }

    /// the place's other way(s) of saying a card's word: (羅馬字, 方音)
    func alsoSaid(_ card: Card, _ rom: Int, _ place: Int) -> [(rom: String, zy: String)] {
        guard !card.isZh, place >= 0, let d = dict else { return [] }
        let r = TwRom.lat(rom)
        return d.alsoSaid(card.k, place).map { (d.codes($0, r, place), d.codes($0, 3, place)) }
    }

    /// 華語: the readings of the other 讀音 (國語 / 普通話 / 四川話) that aren't the one shown, where they differ
    func zhOtherReadings(_ card: Card) -> [(label: String, syl: [String])] {
        guard let tw = card.zs else { return [] }
        let p = Lang.zhPlace
        let shown = card.zhSyl(p) ?? tw
        var out: [(label: String, syl: [String])] = []
        for (i, s) in [tw, card.zl ?? tw, card.zc].enumerated() where i != p {
            guard let s, s != shown, !out.contains(where: { $0.syl == s }) else { continue }
            out.append((trs(Lang.zhPlaceNames[i]), s))
        }
        return out
    }

    /// a card's 漢字: in tone colours when 聲調顏色 is on
    func cardHan(_ card: Card, _ place: Int, base: Color) -> AttributedString {
        if let s = card.zhSyl(Lang.zhPlace), let d = zh {
            // (瑞典語: -n / -t as one letter)
            if d.isSv, !d.isEn, Lang.charOf(card.k) == nil, let e = d.entry(card.k) { return d.headText(e, s, base: base) }
            return d.hanText(card.h, s, base: base)
        }
        if ToneColors.system != 0, let d = dict { return d.hanText(card.k, place, base: base) }
        var a = AttributedString(card.h); a.swiftUI.foregroundColor = base
        return a
    }

    /// a card's reading, with syllables guessed for the place in red
    func cardRom(_ card: Card, _ rom: Int, _ place: Int) -> AttributedString {
        if let s = card.zhSyl(Lang.zhPlace), let d = zh {
            if d.isJa, Lang.charOf(card.k) == nil, let e = d.entry(card.k) { return d.reading(of: e, 0, Lang.zhRom) }
            let r = d.reading(s, Lang.zhRom)
            return d.isSv && !d.isEn ? SvIpa.after(r, card.k) : r
        }
        let r = TwRom.lat(rom)
        if r == 3 { if let d = dict { return d.wordText(card.k, 3, place) }; return AttributedString(card.zy(place)) }   // 只用方音
        if ToneColors.system != 0, let d = dict { return d.wordText(card.k, r, place) }      // 聲調顏色
        if place >= 0, let d = dict, !d.guessedSyllables(card.k, place).isEmpty { return d.wordText(card.k, r, place) }
        return AttributedString(card.rom(r, place))
    }
    func cardZy(_ card: Card, _ place: Int) -> AttributedString {
        if card.isZh || TwRom.hongimOnly { return AttributedString() }      // 華語: one reading line (拼音 or 注音); 只用方音: it's the main line
        if place >= 0 || ToneColors.system != 0, let d = dict { return d.wordText(card.k, 3, place) }
        return AttributedString(card.zy(place))
    }

    /// a card's example in 羅馬字, in the chosen place's readings when the dictionary is loaded
    /// (guessed readings are red)
    func exampleRom(_ card: Card, _ x: Example, _ rom: Int, _ place: Int) -> AttributedString {
        // 瑞典語: the sentence with its words split into morphemes (sam-tyck-lig-a)
        if card.isZh, let d = zh, d.isSv { return d.svSentence(x.h, hyphens: true, base: T.greenInk) }
        if let w = x.w, let d = zh { return d.sentence(ZhDict.pieces(x.h, w), Lang.zhRom, Lang.zhPlace) }
        // (客語: the sentences have no reading of their own: the dictionary's words, as in 轉換)
        if card.isZh { return zh.map { $0.sentence(examplePieces($0, card, x.h), Lang.zhRom, Lang.zhPlace) } ?? AttributedString() }
        let r = TwRom.lat(rom)
        guard place >= 0 || ToneColors.system != 0 || r == 3, let d = dict, let e = dictExample(d, card, x) else { return AttributedString(x.r[min(r, 2)]) }
        return d.sentenceText(e[1], r, place: place, han: e[0], zh: e.count > 2 ? e[2] : nil)
    }

    /// a card's example in 漢字; with a place, the words that place says differently are swapped in (pink)
    func exampleHan(_ card: Card, _ x: Example, _ place: Int) -> AttributedString {
        // 瑞典語: each word in its morphemes' colours
        if card.isZh, let d = zh, d.isSv { return d.svSentence(x.h, hyphens: false, base: T.linkInk) }
        if let w = x.w, let d = zh { return d.sentenceHan(ZhDict.pieces(x.h, w), Lang.zhPlace, base: T.linkInk) }
        if card.isZh {
            if let d = zh { return d.sentenceHan(examplePieces(d, card, x.h), Lang.zhPlace, base: T.linkInk) }
            var a = AttributedString(x.h); a.swiftUI.foregroundColor = T.blueInk; return a
        }
        if place >= 0 || ToneColors.system != 0, let d = dict, let e = dictExample(d, card, x) {
            return d.exampleHanText(e[0], e[1], place: place, zh: e.count > 2 ? e[2] : nil, base: T.linkInk)
        }
        var a = AttributedString(x.h); a.swiftUI.foregroundColor = T.blueInk
        return a
    }

    /// 例句填空: the example with the word blanked out, in the chosen place's readings
    func blankRom(_ card: Card, _ x: Example, _ rom: Int, _ place: Int) -> AttributedString? {
        if card.isZh, zh?.isSv == true { return nil }
        if let w = x.w, let d = zh { return d.sentence(ZhDict.pieces(x.h, w), Lang.zhRom, Lang.zhPlace, blank: card.h) }
        if card.isZh { return zh.map { $0.sentence(examplePieces($0, card, x.h), Lang.zhRom, Lang.zhPlace, blank: card.h) } }
        let r = TwRom.lat(rom)
        if place >= 0 || r == 3, let d = dict, let e = dictExample(d, card, x),
           let ps = d.blankSentencePieces(e[1], han: e[0], word: Dict.codesOf(card.k).split(separator: " ").map(String.init), r, place: place) {
            return guessColored(ps, guess: T.guessInk)
        }
        return x.br.map { AttributedString($0[min(r, 2)]) }
    }

    /// 客語: an example sentence in the dictionary's words (as in 轉換), the card's word kept whole and read as the
    /// card reads it
    func examplePieces(_ d: ZhDict, _ card: Card, _ text: String) -> [ZhPiece] {
        guard let syl = card.zs, !card.h.isEmpty, text.contains(card.h) else { return d.convertPieces(text) }
        let parts = text.components(separatedBy: card.h)
        let word = card.h.unicodeScalars.map { String($0) }
        var ps: [ZhPiece] = []
        for (i, part) in parts.enumerated() {
            ps += d.convertPieces(part)
            if i < parts.count - 1 { ps.append(ZhPiece(text: word, tw: Array(syl.prefix(word.count)), lu: nil)) }
        }
        return ps
    }

    /// does any example of this card have a guessed reading for the place?
    func cardHasGuess(_ card: Card, _ place: Int) -> Bool {
        guard !card.isZh, place >= 0, let d = dict else { return false }
        return card.d.contains { $0.x.contains { x in dictExample(d, card, x).map { d.hasGuess($0[1], han: $0[0], place: place) } ?? false } }
    }

    func dictExample(_ d: Dict, _ card: Card, _ x: Example) -> [String]? {
        d.raw.ex[card.k]?.joined().first(where: { $0.count > 3 && $0[0] == x.h && $0[3] == x.n })
    }

    /// the card's own reading for the place is worked out by rule, not stated by the dictionary
    func isGuessed(_ card: Card, _ place: Int) -> Bool {
        guard !card.isZh, place >= 0, cardDiffers(card, place), let d = dict else { return false }
        return !d.isStated(card.k, place) || !d.guessedSyllables(card.k, place).isEmpty
    }

    /// the card's reading in the place differs from 通行 (not counting 臺南/高雄 o → or, which is the same sound)
    func cardDiffers(_ card: Card, _ place: Int) -> Bool {
        if card.isZh { return false }
        if let d = dict { return d.differsFromCommon(card.k, place) }
        return card.differs(in: place)
    }

    /// status of a dictionary word in the cards: nil = not a card
    func cardStatus(_ key: String) -> Int? {
        guard card(for: key) != nil else { return nil }
        return progress.status[key] ?? 0
    }

    /// a dictionary word's place (0 新詞, 1 認識, 2 不熟, 3 熟悉), also when it isn't one of the cards: kept by its key, so
    /// it counts when it becomes a card and goes to Safari 查詞 with the words you know
    func setWord(_ key: String, status: Int) {
        if let c = card(for: key) {
            switch status {
            case WordMark.known, WordMark.unknown, WordMark.familiar: mark(c, status, undoable: false)
            default: forget(c)
            }
            return
        }
        var p = progress
        p.status[key] = status
        p.added[key] = Date().timeIntervalSince1970
        if WordMark.learns(status) { if p.streak[key] == nil { p.streak[key] = 0 } } else { p.streak[key] = nil }
        if status == 0 { p.srs[key] = nil }
        progress = p
        if WordMark.learns(status) { attachContext(key) }
        save()
    }
    func wordStatus(_ key: String) -> Int { progress.status[key] ?? 0 }

    /// ☆ in 轉換: add to 不熟, or tap again to take it back out to 新詞
    func toggleUnknown(_ key: String) {
        guard let c = card(for: key) else { return }
        if progress.status[key] == 2 { forget(c) } else { mark(c, known: false, undoable: false) }
    }

    // MARK: 收藏 (轉換)

    func isSaved(_ key: String) -> Bool { (progress.saved[key] ?? -1) > 0 }

    func toggleSaved(_ key: String) {
        let now = Date().timeIntervalSince1970
        let on = !isSaved(key)
        progress.saved[key] = on ? now : -now
        if on { attachContext(key) }
        save()
    }

    // MARK: 自訂 (your own words)

    /// your own words, newest first
    var ownKeys: [String] { progress.own.filter { $0.value > 0 && Lang.kind($0.key) == 0 }.sorted { $0.value > $1.value }.map { $0.key } }
    /// 華語, 粵語, 客語, 日語, 瑞典語: your own words of that language, newest first (ZhOwn.swift)
    func zhOwnKeys(_ lang: Int) -> [String] {
        progress.own.filter { $0.value > 0 && ZhOwnWords.isOwn($0.key) && Lang.kind($0.key) == lang }.sorted { $0.value > $1.value }.map { $0.key }
    }
    /// add one (華語 …): the dictionary is read again with it
    /// (lang: the meaning's language, "zh", "sv" or "en")
    func addZhOwn(_ key: String, meaning: String = "", example: String = "", lang: String = "") {
        addOwn([(key, meaning, example)], lang: lang)
    }
    /// what ZhDict reads your own words from
    func zhOwnSnapshot() -> [Int: [ZhOwnWords.Word]] {
        var m: [Int: [ZhOwnWords.Word]] = [:]
        for (k, t) in progress.own where t > 0 && ZhOwnWords.isOwn(k) {
            let i = ownInfo(k)
            m[Lang.kind(k), default: []].append(ZhOwnWords.Word(key: k, h: ZhOwnWords.han(k), tw: ZhOwnWords.syllables(k),
                                                               meaning: i.meaning, example: i.example, lang: ownMeaningIn(k)))
        }
        return m
    }
    func isOwn(_ key: String) -> Bool { (progress.own[key] ?? -1) > 0 }

    func addOwn(_ key: String, meaning: String = "", example: String = "") {
        addOwn([(key, meaning, example)])
    }
    /// several at once (加入 CSV 檔): one save
    func addOwn(_ words: [(key: String, meaning: String, example: String)], lang: String = "") {
        let now = Date().timeIntervalSince1970
        var p = progress
        for (i, w) in words.enumerated() {
            p.own[w.key] = now + Double(i) * 0.001       // (the file's order, newest last)
            let m = w.meaning.trimmingCharacters(in: .whitespacesAndNewlines), x = w.example.trimmingCharacters(in: .whitespacesAndNewlines)
            if m.isEmpty && x.isEmpty { p.ownInfo[w.key] = nil } else { p.ownInfo[w.key] = lang.isEmpty || m.isEmpty ? [m, x] : [m, x, lang] }
        }
        progress = p
        save()
        applyOwn()
    }
    /// a word's own meaning and example sentence ("" when none)
    func ownInfo(_ key: String) -> (meaning: String, example: String) {
        let i = progress.ownInfo[key] ?? []
        return (i.first ?? "", i.count > 1 ? i[1] : "")
    }
    /// the language its meaning is written in (OwnMeaning; -1: no meaning)
    func ownMeaningIn(_ key: String) -> Int { OwnMeaning.of(progress.ownInfo[key] ?? []) }
    func removeOwn(_ key: String) {
        progress.own[key] = -Date().timeIntervalSince1970
        save()
        applyOwn()
    }
    /// let 轉換 and 詞典 know about the current list
    func applyOwn() {
        let keys = Set(ownKeys)
        dict?.userInfo = progress.ownInfo.filter { keys.contains($0.key) }
        dict?.setUserWords(keys)
        // (華語 …: the dictionary in use read again when its own words changed)
        let snap = zhOwnSnapshot()
        let old = (1..<7).map { ZhOwnWords.of($0).map { $0.key + "\u{1}" + $0.meaning + "\u{1}" + $0.example + "\u{1}\($0.lang)" } }
        ZhOwnWords.set(snap)
        let new = (1..<7).map { (snap[$0] ?? []).map { $0.key + "\u{1}" + $0.meaning + "\u{1}" + $0.example + "\u{1}\($0.lang)" } }
        if let z = zh, Set(old[z.lang - 1]) != Set(new[z.lang - 1]) { dictionaryChanged(z.lang) }
    }

    /// how common a word is (its place in the card order)
    /// how common a word is (0 = the most): 華語 / 粵語 / 客語 / 日語 / 瑞典語 its place in the dictionary (which is in
    /// that order), 台語 its place among the cards. The same as Safari 查詞 uses (its "f"), so the bars and the
    /// subtitles' 不常用的詞 agree.
    /// the 台語 cards' places, for work away from the screen (FreqCache)
    func rankSnapshot() -> [String: Int] { rank }

    func rankOf(_ key: String) -> Int {
        if let d = zh, Lang.kind(key) == d.lang, let i = d.index[key] { return i }
        return Lang.kind(key) == 0 ? (rank[key] ?? Int.max) : Int.max
    }

    /// words not yet seen go to 不熟 (words already in 不熟 / 認識 stay where they are)
    func addUnknown(_ keys: [String]) {
        let now = Date().timeIntervalSince1970
        var n = 0
        var p = progress
        for k in keys where card(for: k) != nil && (p.status[k] ?? 0) == 0 {
            p.status[k] = 2
            p.added[k] = now
            p.streak[k] = 0
            n += 1
        }
        if n > 0 { progress = p; save() }
    }

    func saveAll(_ keys: [String]) {
        let now = Date().timeIntervalSince1970
        var p = progress
        for (i, k) in keys.enumerated() where (p.saved[k] ?? -1) <= 0 { p.saved[k] = now + Double(keys.count - i) * 0.001 }
        progress = p
        save()
    }

    func unsave(_ keys: [String]) {
        let now = Date().timeIntervalSince1970
        var p = progress
        for k in keys { p.saved[k] = -now }
        progress = p
        save()
    }

    // MARK: 收藏 of one meaning / one sentence

    func isSaved(_ s: SavedSense) -> Bool { (progress.senses[s.id] ?? -1) > 0 }

    func toggleSaved(_ s: SavedSense) {
        let now = Date().timeIntervalSince1970
        progress.senses[s.id] = isSaved(s) ? -now : now
        save()
    }

    func unsave(_ s: SavedSense) {
        progress.senses[s.id] = -Date().timeIntervalSince1970
        save()
    }

    /// saved meanings, newest first
    var savedSenses: [SavedSense] {
        progress.senses.filter { $0.value > 0 }.sorted { $0.value > $1.value }.compactMap { SavedSense(id: $0.key) }
            .filter { $0.ex.isEmpty && isShownLanguage($0.key) }
    }

    /// words with at least one meaning saved (the blue star in 轉換)
    var savedSenseKeys: Set<String> { Set(savedSenses.map(\.key)) }

    /// an earlier version could save single sentences: each becomes its whole meaning
    func migrateSenses() {
        var changed = false
        let now = Date().timeIntervalSince1970
        for (id, t) in progress.senses where t > 0 {
            guard let s = SavedSense(id: id), !s.ex.isEmpty else { continue }
            let m = SavedSense(key: s.key, sense: s.sense).id
            if (progress.senses[m] ?? -1) < t { progress.senses[m] = t }
            progress.senses[id] = -now
            changed = true
        }
        if changed { save() }
    }

    /// saved words, newest first
    var savedKeys: [String] {
        progress.saved.filter { $0.value > 0 && isShownLanguage($0.key) }.sorted { $0.value > $1.value }.map { $0.key }
    }

    /// 收藏 as the same nine-column CSV
    func savedCSV(_ d: Dict) -> String {
        func q(_ s: String) -> String {
            s.contains(where: { $0 == ";" || $0 == "\"" || $0 == "\n" })
                ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var rows = ["詞;皓羅;詞性;釋義;例句;例句皓羅;例句華語;音檔;例句音檔"]
        for k in savedKeys {
            let h = Dict.hanOf(k), r = d.word(k, 0, -1)
            let audio = d.raw.au[k].map { "\($0)(1)" } ?? ""
            let senses = d.senses(k)
            if senses.isEmpty { rows.append([h, r, "", "", "", "", "", audio, ""].map(q).joined(separator: ";")) }
            for s in senses {
                let x = s.ex.first
                rows.append([h, r, s.pos, s.text, x?[0] ?? "", x.map { $0.count > 1 ? d.sentence($0[1], 0) : "" } ?? "",
                             x.map { $0.count > 2 ? $0[2] : "" } ?? "", audio, x.map { $0.count > 3 ? $0[3] : "" } ?? ""]
                    .map(q).joined(separator: ";"))
            }
        }
        // saved meanings: one row each with everything that belongs to the meaning; its sentences (and their
        // recordings) one after another in the same columns, separated by <br> (a line break in Anki)
        for s in savedSenses {
            let senses = d.senses(s.key)
            guard s.sense < senses.count else { continue }
            let m = senses[s.sense]
            let h = Dict.hanOf(s.key), r = d.word(s.key, 0, -1)
            let audio = d.raw.au[s.key].map { "\($0)(1)" } ?? ""
            let xs = m.ex
            rows.append([h, r, m.pos, m.text,
                         xs.map { $0[0] }.joined(separator: "<br>"),
                         xs.map { $0.count > 1 ? d.sentence($0[1], 0) : "" }.joined(separator: "<br>"),
                         xs.map { $0.count > 2 ? $0[2] : "" }.joined(separator: "<br>"),
                         audio,
                         xs.map { $0.count > 3 ? $0[3] : "" }.joined(separator: "<br>")]
                .map(q).joined(separator: ";"))
        }
        return "\u{FEFF}" + rows.joined(separator: "\n") + "\n"
    }

    /// every word back to 新詞 (stamped with the time, so synced devices reset too)
    func resetAll() {
        let now = Date().timeIntervalSince1970
        var p = Progress()
        for k in progress.status.keys { p.status[k] = 0; p.added[k] = now }
        progress = p
        undoStack = []
        canUndo = false
        save()
    }

    // MARK: study helpers

    /// wrong answers for a multiple-choice question
    /// how many syllables a word has (日語: how many kana; 瑞典語 and 英語: not counted, 0)
    func syllables(_ c: Card) -> Int {
        switch Lang.kind(c.k) {
        case 0: return c.r[0].split(whereSeparator: { $0 == "-" || $0 == " " }).count
        case 5, 6: return 0
        case 4: return (c.zs ?? []).joined().count
        default: return (c.zs ?? []).filter { $0 != "-" && $0 != "_" }.count
        }
    }
    /// the most common words of each length (made once for the cards there are)
    private func samePool(_ c: Card, _ count: Int) -> [Card] {
        let tag = "\(lang)|\(cards.count)|\(cards.first?.k ?? "")"
        if lengthPools.tag != tag {
            var p: [Int: [Card]] = [:]
            for x in cards {
                let n = syllables(x)
                if p[n, default: []].count < 4000 { p[n, default: []].append(x) }
            }
            lengthPools = (tag, p)
        }
        let n = syllables(c)
        var out = lengthPools.pools[n] ?? []
        // (hardly any of that length: the nearest lengths too)
        var d = 1
        while out.count < count * 4 && d < 12 {
            out += (lengthPools.pools[n + d] ?? []).prefix(60)
            if n - d > 0 { out += (lengthPools.pools[n - d] ?? []).prefix(60) }
            d += 1
        }
        return out
    }

    func distractors(for c: Card, count: Int = 3) -> [Card] {
        // (as many syllables as the word itself: a longer or shorter one gives the answer away)
        let pool = samePool(c, count)
        var out: [Card] = []
        var usedH: Set<String> = [c.h], usedM: Set<String> = [c.firstMeaning], usedR: Set<String> = [c.r[0]]
        var tries = 0
        while out.count < count && tries < 200 {
            tries += 1
            guard let x = pool.randomElement() else { break }
            // (a word without a reading doesn't have the same reading as another: 瑞典語's have none, and nearly every
            // wrong choice was left out for it)
            if usedH.contains(x.h) || usedM.contains(x.firstMeaning) || (!x.r[0].isEmpty && usedR.contains(x.r[0])) { continue }
            usedH.insert(x.h); usedM.insert(x.firstMeaning); usedR.insert(x.r[0])
            out.append(x)
        }
        return out
    }

    // MARK: export / import

    /// nine columns, semicolon separated, one row per meaning (same as the website's 收藏 CSV)
    /// Anki: a file to import (File → Import): front = the word, back = its reading, meanings and a sentence (the one
    /// you saved the word from first), tagged 不熟 / 認識 and the language; into the deck 方方詞卡::<language>
    func ankiTSV(_ list: [Card], rom: Int, place: Int) -> String {
        func html(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: "<br>")
        }
        let langName = Lang.names[lang]
        var rows = ["#separator:tab", "#html:true", "#notetype:Basic", "#deck:方方詞卡::" + langName, "#tags column:3"]
        for c in list {
            let reading = String(cardRom(c, rom, place).characters)
            let means = c.d.prefix(3).map { ($0.p.isEmpty ? "" : "(" + $0.p + ") ") + $0.t }
            var back = "<div style=\"font-size:1.2em\">" + html(reading) + "</div><div>" + means.map(html).joined(separator: "<br>") + "</div>"
            if let s = foundSentences(c.k).last {
                back += "<br><div style=\"color:#888\">" + html(s) + "</div>"
            } else if let x = c.d.flatMap(\.x).first {
                back += "<br><div style=\"color:#888\">" + html(x.h) + (x.z.isEmpty ? "" : "<br>" + html(x.z)) + "</div>"
            }
            let st = progress.status[c.k] == 1 ? "認識" : progress.status[c.k] == WordMark.familiar ? "熟悉" : "不熟"
            rows.append([html(c.h), back, "方方 " + st + " " + langName].joined(separator: "\t"))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    func csv(_ list: [Card]) -> String {
        func q(_ s: String) -> String {
            s.contains(where: { $0 == ";" || $0 == "\"" || $0 == "\n" })
                ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var rows = ["詞;皓羅;詞性;釋義;例句;例句皓羅;例句華語;音檔;例句音檔"]
        for c in list {
            for d in c.d {
                let x = d.x.first
                let audio = c.isZh ? "" : (c.a.map { "\($0)(1)" } ?? "")
                let xr = x.map { x in c.isZh ? String(exampleRom(c, x, 0, -1).characters) : x.r[0] } ?? ""
                let xn = c.isZh ? "" : (x?.n ?? "")
                rows.append([c.h, c.isZh ? String(cardRom(c, 0, -1).characters) : c.r[0], d.p, d.t, x?.h ?? "", xr, x?.z ?? "", audio, xn]
                    .map(q).joined(separator: ";"))
            }
        }
        return "\u{FEFF}" + rows.joined(separator: "\n") + "\n"
    }

    /// Merge another device's / an older backup's progress: for each word the newer change wins.
    /// Returns how many words changed. (Worked on a copy and put back once: changing `progress` a word at a time
    /// recounted everything after every word, which made a big backup take a long time.)
    func mergeProgress(_ obj: [String: Any]) -> Int {
        mergeOthers(obj)
        var p = progress
        let r = Self.merge(&p, obj, from: 0, to: Int.max, isWord: isWord)
        progress = p
        if r.ownChanged { applyOwn() }
        return r.n
    }

    /// what isn't words: 語法點, 筆記, 我的歌, and Apple Music's 收藏 and 歌單, put together with these
    private func mergeOthers(_ obj: [String: Any]) {
        GrammarPoints.shared.merge(obj["grammar"])
        Notes.shared.merge(obj["notes"])
        SongList.shared.merge(obj["songs"])
        MusicLibrary.shared.merge(obj["music"])
        VideoWords.shared.merge(obj["videoWords"], seen: obj["seen"] as? [String: [Double]] ?? [:], mine: progress.seen)
    }

    /// the merge itself, on a copy. The words (status) can be done a slice at a time: from..<to of them, in key
    /// order (the rest — 收藏, 本週, 自訂 — with the first slice).
    private static func merge(_ p: inout Progress, _ obj: [String: Any], from: Int, to: Int,
                              isWord: (String) -> Bool) -> (n: Int, ownChanged: Bool) {
        let status = obj["status"] as? [String: Int] ?? [:]
        let added = obj["added"] as? [String: Double] ?? [:]
        let streak = obj["streak"] as? [String: Int] ?? [:]
        var n = 0
        var ownChanged = false
        if from == 0 {
            for (k, t) in obj["saved"] as? [String: Double] ?? [:] where abs(t) > abs(p.saved[k] ?? 0) {
                if (t > 0) != ((p.saved[k] ?? -1) > 0) { n += 1 }
                p.saved[k] = t
            }
            for (k, t) in obj["week"] as? [String: Double] ?? [:] where abs(t) > abs(p.week[k] ?? 0) {
                if (t > 0) != ((p.week[k] ?? -1) > 0) { n += 1 }
                p.week[k] = t
            }
            // the week that was started (or ended) last wins: a start is a time, an end is minus that time
            for (k, t) in obj["weekStart"] as? [String: Double] ?? [:] where abs(t) > abs(p.weekStart[k] ?? 0) {
                p.weekStart[k] = t
            }
            for (k, t) in obj["senses"] as? [String: Double] ?? [:] where abs(t) > abs(p.senses[k] ?? 0) {
                if (t > 0) != ((p.senses[k] ?? -1) > 0) { n += 1 }
                p.senses[k] = t
            }
            // 影片詞組: the one made / deleted last wins; its words likewise, one by one
            let gi = obj["groupInfo"] as? [String: [String]] ?? [:]
            for (k, t) in obj["groupTime"] as? [String: Double] ?? [:] where abs(t) > abs(p.groupTime[k] ?? 0) {
                if (t > 0) != ((p.groupTime[k] ?? -1) > 0) { n += 1 }
                p.groupTime[k] = t
                if let i = gi[k] { p.groupInfo[k] = i }
            }
            for (k, i) in gi where p.groupInfo[k] == nil { p.groupInfo[k] = i }
            // 你看到、聽到的句子: both devices' (the newest 5 of a word), and their second-language lines and videos
            for (k, l) in obj["found"] as? [String: [String]] ?? [:] {
                var list = p.found[k] ?? []
                for s in l where !list.contains(s) { list.append(s) }
                p.found[k] = Array(list.suffix(5))
            }
            for (s, i) in obj["foundInfo"] as? [String: [String]] ?? [:] where p.foundInfo[s] == nil { p.foundInfo[s] = i }
            // 影片懂多少: each video's newest
            for (k, v) in obj["seen"] as? [String: [Double]] ?? [:] where v.count >= 2 && v[1] > (p.seen[k].flatMap { $0.count >= 2 ? $0[1] : nil } ?? 0) {
                // (its language kept when the newer one came without it)
                let lang = v.count > 2 ? v[2] : p.seen[k].flatMap { $0.count > 2 ? $0[2] : nil }
                p.seen[k] = Array(v.prefix(2)) + (lang.map { [$0] } ?? [])
            }
            for (k, t) in obj["groupWords"] as? [String: Double] ?? [:] where abs(t) > abs(p.groupWords[k] ?? 0) {
                p.groupWords[k] = t
            }
            let oi = obj["ownInfo"] as? [String: [String]] ?? [:]
            for (k, t) in obj["own"] as? [String: Double] ?? [:] where abs(t) > abs(p.own[k] ?? 0) {
                if (t > 0) != ((p.own[k] ?? -1) > 0) { n += 1; ownChanged = true }
                p.own[k] = t
                // (its meaning and example come with it)
                if let i = oi[k] { p.ownInfo[k] = i; ownChanged = true }
            }
            for (k, i) in oi where p.ownInfo[k] == nil { p.ownInfo[k] = i; ownChanged = true }
            // 複習: the one answered last wins; 練習統計: the bigger count of each day (the same answers can be in both)
            for (k, v) in obj["srs"] as? [String: [Double]] ?? [:] where v.count >= 6 && v[5] > ((p.srs[k]?.count ?? 0) >= 6 ? p.srs[k]![5] : -1) {
                p.srs[k] = v
            }
            // 成就: each device's minutes only grow; the songs
            for (d, v) in obj["heard"] as? [String: [Double]] ?? [:] {
                let m = p.heard[d] ?? []
                p.heard[d] = (0..<max(v.count, m.count)).map { max($0 < v.count ? v[$0] : 0, $0 < m.count ? m[$0] : 0) }
            }
            for (k, t) in obj["heardSongs"] as? [String: Double] ?? [:] where t > (p.heardSongs[k] ?? 0) { p.heardSongs[k] = t }
            // 語法課程: the one answered last; 程度: the days this device hasn't got
            for (k, v) in obj["course"] as? [String: [Double]] ?? [:] where v.count >= 5 && v[2] > ((p.course[k]?.count ?? 0) >= 5 ? p.course[k]![2] : -1) {
                p.course[k] = v
            }
            for (d, v) in obj["levels"] as? [String: [Double]] ?? [:] where p.levels[d] == nil { p.levels[d] = v }
            for (d, v) in obj["log"] as? [String: [Int]] ?? [:] {
                let m = p.log[d] ?? []
                p.log[d] = (0..<max(v.count, m.count)).map { max($0 < v.count ? v[$0] : 0, $0 < m.count ? m[$0] : 0) }
            }
        }
        let keys = status.keys.sorted()
        guard from < keys.count else { return (n, ownChanged) }
        for k in keys[from..<min(to, keys.count)] where isWord(k) {
            let s = status[k]!
            let theirs = added[k] ?? 0, mine = p.added[k] ?? -1
            if theirs > mine || (p.status[k] == nil && theirs >= mine) {
                if p.status[k] != s { n += 1 }
                p.status[k] = s
                p.added[k] = theirs
                p.streak[k] = WordMark.learns(s) ? max(streak[k] ?? 0, p.streak[k] ?? 0) : nil
            } else if WordMark.learns(s), p.status[k] == s, let t = streak[k], t > (p.streak[k] ?? 0), theirs == mine {
                p.streak[k] = t
            }
        }
        return (n, ownChanged)
    }

    /// importing a backup, a slice at a time, so a progress bar can show how far it is (0–1)
    @MainActor
    func importBackup(_ data: Data, progress report: @escaping (Double) -> Void) async -> String {
        report(0.02)
        let parsed = await Task.detached(priority: .userInitiated) { () -> [String: Any]? in
            try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }.value
        guard let obj = parsed else { return "無法讀取檔案" }
        report(0.12)
        guard obj["app"] as? String == "fangfang-cards" else { return importBackup(data) }
        mergeOthers(obj)
        let total = (obj["status"] as? [String: Int])?.count ?? 0
        var p = progress
        var n = 0, own = false
        let step = 1500
        var from = 0
        repeat {
            let r = Self.merge(&p, obj, from: from, to: from + step, isWord: isWord)
            n += r.n; own = own || r.ownChanged
            from += step
            report(0.12 + 0.78 * (total == 0 ? 1 : min(1, Double(from) / Double(total))))
            await Task.yield()
        } while from < total
        progress = p
        if own { applyOwn() }
        report(0.95)
        await Task.yield()
        save()
        report(1)
        return tr("已匯入 \(String(n)) 個詞")
    }

    func backupData() -> Data { Store.serialize(backupObject()) }

    /// the backup made into its file (off the main thread where it can be: with many words it took a moment)
    nonisolated static func serialize(_ obj: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    func backupObject() -> [String: Any] {
        let obj: [String: Any] = [
            "app": "fangfang-cards", "version": 1,
            "exported": ISO8601DateFormatter().string(from: Date()),
            "status": progress.status, "added": progress.added, "streak": progress.streak,
            "saved": progress.saved, "own": progress.own, "ownInfo": progress.ownInfo, "senses": progress.senses,
            "week": progress.week, "weekStart": progress.weekStart,
            "srs": progress.srs, "log": progress.log, "heard": progress.heard, "heardSongs": progress.heardSongs,
            "course": progress.course, "levels": progress.levels,
            "groupTime": progress.groupTime, "groupInfo": progress.groupInfo, "groupWords": progress.groupWords,
            "seen": progress.seen, "found": progress.found, "foundInfo": progress.foundInfo,
            // 語法點 (with the ones deleted, so they stay deleted on the other devices)
            "grammar": GrammarPoints.shared.syncObject(),
            // 筆記 (with the ones deleted)
            "notes": Notes.shared.syncObject(),
            // 我的歌; Apple Music's 收藏 and 歌單
            "songs": SongList.shared.syncObject(),
            "music": MusicLibrary.shared.syncObject(),
            // 每天的影片's words
            "videoWords": VideoWords.shared.syncObject(progress.seen),
        ]
        return obj
    }

    /// Accepts this app's backup, or a 方方 website / Safari extension backup
    /// (its saved words go into 收藏). Returns a message for the user.
    func importBackup(_ data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return "無法讀取檔案"
        }
        let app = obj["app"] as? String
        if app == "fangfang-cards" {
            let n = mergeProgress(obj)
            save()
            return tr("已匯入 \(String(n)) 個詞")
        }
        if app == "fangfang", let saved = obj["saved"] as? [String] {
            var m = 0
            let now = Date().timeIntervalSince1970
            var p = progress
            for s in saved {
                let k = s.split(separator: "\t", omittingEmptySubsequences: false).prefix(2).joined(separator: "\t")
                if (p.saved[k] ?? -1) <= 0 { p.saved[k] = now; m += 1 }
            }
            progress = p
            save()
            return tr("已加入 \(String(m)) 個收藏")
        }
        return tr("不是有效的備份檔")
    }
}
