import SwiftUI
import UIKit

/// a dictionary word to open (key = "漢字\tcodes")
struct DictKey: Hashable, Identifiable {
    let k: String
    var id: String { k }
}

/// a category (分類) to list
struct CatRef: Hashable { let i: Int }

/// 查詞 → 更多: one of the result pages. Opened the same way as a word (a value), so going on to a word
/// from it and back again keeps the pages in the right order.
enum MoreRoute: Hashable {
    case keys(title: String, keys: [String])
    case sentences(title: String, hits: [Dict.SentenceHit])
    case places(groups: [PlaceGroup])
    case wordClass(String)
    case compare
    case classes
    case japanese
    case placeWords(Int)
    /// 1: 結合鑲嵌 (ABAB); 3: 疊字 (AABB); 4: 疊字 (ABB)
    case interleave(Int)
}
struct PlaceRow: Hashable { let han: String; let codes: String; let places: [Int] }
struct PlaceGroup: Hashable { let zh: String; let rows: [PlaceRow] }

extension View {
    /// where dictionary words and categories open
    func dictDestinations(_ d: Dict) -> some View {
        navigationDestination(for: DictKey.self) { DictEntryView(dict: d, key: $0.k) }
            .navigationDestination(for: MoreRoute.self) { MorePage(dict: d, route: $0) }
            .navigationDestination(for: CatRef.self) { CategoryWordsView(dict: d, cat: $0.i) }
            .navigationDestination(for: TwFreqRef.self) { TwFreqDestination(dict: d, level: $0.level) }
    }
}

extension View {
    /// a word tapped in an example sentence: on iPhone/iPad a sheet from the bottom (like in 轉換),
    /// on the Mac a page (sheets there have a fixed size)
    @ViewBuilder func wordOpener(_ d: Dict, _ item: Binding<DictKey?>) -> some View {
        #if targetEnvironment(macCatalyst)
        navigationDestination(item: item) { DictEntryView(dict: d, key: $0.k) }
        #else
        sheet(item: item) { WordEntrySheet(dict: d, key: $0.k).environmentObject(Store.shared) }
        #endif
    }
}

/// a dictionary entry in a sheet from the bottom (half height, pull up for more)
struct WordEntrySheet: View {
    let dict: Dict
    let key: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            DictEntryView(dict: dict, key: key)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
                .dictDestinations(dict)
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}

/// 查詞 as it looked the last time it was shown (per language): its search box's hint, its tiles, its help; kept so
/// that while the dictionary is being read the page already looks the same (LookupWaiting)
struct LookupLook: Codable {
    struct Tile: Codable { var icon: String; var title: String; var count: Int? = nil; var cap = 0 }
    var placeholder: String
    var help: String
    var tiles: [Tile]
    private static func key() -> String { "lookupLook.\(Lang.current).\(UILang.english ? "en" : "zh")" }
    static func save(_ l: LookupLook) {
        if let d = try? JSONEncoder().encode(l) { UserDefaults.standard.set(d, forKey: key()) }
    }
    static func load() -> LookupLook? {
        guard let d = UserDefaults.standard.data(forKey: key()) else { return nil }
        return try? JSONDecoder().decode(LookupLook.self, from: d)
    }
}

/// 查詞 while its dictionary is still being read: the page as it looked last time (its tabs, search box, tiles and
/// help), so that the reading is barely noticed; what's typed is searched the moment the dictionary is ready. (The
/// tiles open once it is.)
/// typing in the search box while the dictionary was read: the real page's box takes the keyboard over (so it isn't
/// put away mid-word)
@MainActor enum LookupFocus {
    static var carry = false
    /// when the box last let go of the keyboard (the waiting page being taken away does that too)
    static var lostAt: Date?
    /// typing when the real page came
    static func take() -> Bool {
        let t = carry || (lostAt.map { Date().timeIntervalSince($0) < 0.5 } ?? false)
        carry = false; lostAt = nil
        return t
    }
}

struct LookupWaiting: View {
    let name: String
    @FocusState private var typing: Bool
    /// (查詞 / 收藏 / 自訂 above it: 1 台語's, 2 the 漢字 languages')
    var tabs = 0
    @AppStorage("lookupQuery") private var query = ""
    @AppStorage("dictTab") private var tab = 0
    @AppStorage("zhDictTab") private var zhTab = 0
    var body: some View {
        let look = LookupLook.load()
        VStack(spacing: 0) {
            if tabs == 1 {
                Picker("", selection: .constant(tab == 1 || tab == 3 ? 0 : tab)) {
                    Text(tr("查詞")).tag(0)
                    Text(tr("收藏")).tag(2)
                    Text(tr("自訂")).tag(4)
                }.tip("#詞典分頁")
                .fitSegments()
                .padding(.horizontal).padding(.top, 6).padding(.bottom, 4)
            } else if tabs == 2 {
                Picker("", selection: .constant(zhTab)) {
                    Text(tr("查詞")).tag(0)
                    Text(tr("收藏")).tag(1)
                    Text(tr("自訂")).tag(2)
                }.tip("#詞典分頁")
                .fitSegments()
                .padding(.horizontal).padding(.top, 6).padding(.bottom, 4)
            }
            // (iPad, Mac: laid out as the real page is, the results on the left and the word on the right)
            EntrySplit {
            List {
                Section {
                    HStack(spacing: 8) {
                        TextField(look?.placeholder ?? trs("查詞"), text: $query)
                            .scaledFont(18)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .clearButton($query)
                            .focused($typing)
                            .onChange(of: typing) { _, v in
                                LookupFocus.carry = v
                                if !v { LookupFocus.lostAt = Date() }
                            }
                        if query.isEmpty {
                            Button {} label: { HistoryClock() }.tip("查過的詞")
                                .softButton().buttonBorderShape(.circle)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
                if let look {
                    Section {
                    } header: {
                        TileGrid(tiles: look.tiles.map { t in AnyView(TileLabel(icon: t.icon, title: t.title, count: t.count, cap: t.cap)) })
                            .padding(.vertical, 4)
                            .textCase(nil)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    }
                } else {
                    // (the very first time, nothing kept yet: a line saying it's coming)
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(tr("\(name)詞典載入中…")).ffFont(.footnote).foregroundStyle(T.muted)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            } detail: { _ in EmptyView() }
        }
        // (the dictionary is ready: the page that replaces this one is drawn in at once, not faded)
        .transaction { $0.animation = nil }
    }
}

/// shows its content once the dictionary is loaded
struct DictGate<Content: View>: View {
    @EnvironmentObject var store: Store
    /// 查詞: while waiting, the search box already (LookupWaiting)
    var lookup = false
    @ViewBuilder let content: (Dict) -> Content
    var body: some View {
        Group {
            if let d = store.dict {
                content(d).dictDestinations(d)
            } else if let e = store.dictError {
                Text(e).foregroundStyle(T.muted).padding()
            } else if lookup {
                LookupWaiting(name: trs("台語"), tabs: 1)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(tr("載入字典…")).ffFont(.footnote).foregroundStyle(T.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appBackground()
        .onAppear { store.loadDict() }
    }
}

// MARK: - 轉換 tab

/// 轉換: 漢字 ⇄ 皓羅 ⇄ 方音, all native and offline (only audio uses the network).
struct ConverterView: View {
    @EnvironmentObject var store: Store
    /// 0 轉換, 1 讀音 (a word in 台語, 華語 and 粵語 side by side), 2 歌詞 (the radio's song), 3 語法 (華語 grammar check),
    /// 5 筆記 (notes of your own)
    @AppStorage("convertTab") private var tab = 0
    var body: some View {
        VStack(spacing: 0) {
            // (歌詞 isn't here any more: it's in the 電台與音樂 window, its button at the bottom)
            Picker("", selection: Binding(get: { tab == 1 || tab == 3 || tab == 5 ? tab : 0 }, set: { tab = $0 })) {
                Text(tr("轉換")).tag(0)
                Text(tr("讀音")).tag(1)
                Text(tr("語法")).tag(3)
                Text(tr("筆記")).tag(5)
            }.tip("#詞典分頁")
            .fitSegments()
            .padding(.horizontal).padding(.top, 6).padding(.bottom, 4)
            Group {
                if tab == 1 {
                    ReadingsPane()
                } else if tab == 5 {
                    // 筆記: once the dictionary is read (what's written is read with it)
                    if store.isZh { ZhGate { _ in NotesView() } } else { DictGate { _ in NotesView() } }
                } else if tab == 3 {
                    // 華語 語法檢查 (offline; AI as a second step)
                    GrammarPane()
                } else if store.isSv {
                    ZhGate { z in SvConvertPane(dict: z) }
                } else if store.isZh {
                    ZhGate { z in ZhConvertPane(dict: z) }
                } else {
                    DictGate { d in ConvertPane(dict: d) }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .appBackground()
    }
}

// MARK: - 詞典 tab

/// 詞典: look up 華語 / 台語 words, browse categories, saved words.
struct DictionaryView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if store.isZh {
            ZhGate(lookup: true) { z in ZhDictTabs(dict: z) }
        } else {
            DictGate(lookup: true) { d in DictTabs(dict: d) }
        }
    }
}

/// 查詞 / 分類 / 收藏 (its own view, so switching always redraws the page below)
struct DictTabs: View {
    let dict: Dict
    @AppStorage("dictTab") private var tab = 0
    var body: some View {
        VStack(spacing: 0) {
            // (各地讀音 and 分類 had their own tabs; a word's entry has its 各地讀音 and its 分類 now, and 查詞 the
            // 分類 button: taken out)
            Picker("", selection: Binding(get: { tab == 1 || tab == 3 ? 0 : tab }, set: { tab = $0 })) {
                Text(tr("查詞")).tag(0)
                Text(tr("收藏")).tag(2)
                Text(tr("自訂")).tag(4)
            }.tip("#詞典分頁")
            .fitSegments()
            .padding(.horizontal).padding(.top, 6).padding(.bottom, 4)
            Group {
                switch tab {
                case 2: SavedPane(dict: dict)
                case 4: OwnPane(dict: dict)
                default:
                    // (iPad, Mac: the results on the left, the word on the right)
                    EntrySplit {
                        LookupPane(dict: dict)
                    } detail: { p in
                        if let k = p.base as? DictKey {
                            ScrollView { DictEntryBody(dict: dict, key: k.k).dictFontArea().padding().frame(maxWidth: 760).frame(maxWidth: .infinity) }
                                .lookedUp(k.k)
                        }
                    }
                }
            }
            .id(tab)
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: - conversion

@MainActor
final class ConvModel: ObservableObject {
    @Published var text: String { didSet { schedule() } }
    @Published private(set) var result = ConvResult()
    @Published var latinMode: LatinMode {
        didSet {
            engine?.latinMode = latinMode
            UserDefaults.standard.set(latinMode.rawValue, forKey: "ff-latin")
            run()
        }
    }
    private(set) var engine: ConvertEngine?
    private var task: Task<Void, Never>?
    /// where the text is kept (轉換's own, or the 歌詞 window's)
    let key: String

    init(key: String = "ff-text") {
        self.key = key
        text = UserDefaults.standard.string(forKey: key) ?? ""
        latinMode = LatinMode(rawValue: UserDefaults.standard.string(forKey: "ff-latin") ?? "") ?? .auto
    }

    /// the word of item k in the text replaced by another (各地講法: 柑仔蜜 → 柑仔得); false: not a word typed in
    /// 漢字, so not found in the text
    @discardableResult func replaceWord(_ k: Int, with han: String) -> Bool {
        guard result.items.indices.contains(k) else { return false }
        var pos = text.startIndex
        for (j, it) in result.items.enumerated() {
            guard it.src == "han", !it.opts.isEmpty, let h = it.current.han, !h.isEmpty else {
                if j == k { return false }
                continue
            }
            guard let r = text.range(of: h, range: pos..<text.endIndex) else { return false }
            if j == k {
                text.replaceSubrange(r, with: han)
                run()
                return true
            }
            pos = r.upperBound
        }
        return false
    }

    func attach(_ d: Dict) {
        guard engine == nil else { return }
        let e = ConvertEngine(dict: d)
        e.latinMode = latinMode
        engine = e
        run()
    }

    private func schedule() {
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            self?.run()
        }
    }

    /// 歌詞: the song the text is the lyrics of (its picked readings are kept for it)
    var songKey: (@MainActor () -> String?)?

    func run() {
        guard let engine else { return }
        engine.songKey = songKey?()
        var r = engine.convert(text)
        // (the 腔口 readings chosen stay with their words while you write)
        if !pins.isEmpty {
            for i in r.items.indices where !r.items[i].opts.isEmpty {
                if let k = engine.d.keyOf(r.items[i].current), let o = pins[k] { r.items[i].pinned = o }
            }
        }
        result = r
        UserDefaults.standard.set(text, forKey: key)
    }

    /// 轉換: words said the way of one 腔口 (the word's key → that reading), and which 腔口
    private var pins: [String: Opt] = [:]
    private(set) var pinPlace: [String: Int] = [:]
    /// a word whose 字 were given 腔口 one by one: each 字's place (-1: 通行, -2: the place in 設定)
    private(set) var sylPlace: [String: [Int]] = [:]

    /// item's word said the way place says it (-1: 通行)
    func pin(_ item: Int, _ place: Int) {
        guard result.items.indices.contains(item), let d = engine?.d else { return }
        let it = result.items[item]
        guard let k = d.keyOf(it.current), let han = it.current.han else { return }
        // (a word put together from its 字: each 字 as the place says it)
        let cs = d.composedCodes(k, place) ?? d.codesFor(k, place)
        let codes = cs.split(separator: " ").map(String.init)
        let o = Opt(han: han, codes: codes, parent: k,
                    label: place < 0 ? nil : (place < d.raw.places.count ? String(d.raw.places[place].prefix(2)) : nil),
                    tokens: d.tokensFor(k, place, codes: cs).joined(separator: " "))
        sylPlace[k] = nil
        apply(k, o, place)
    }

    /// item's word said one of its other ways (又唸作 / 俗唸作 / 合音唸作: [codes, label, tokens]), not a 腔口's
    func pinOther(_ item: Int, _ a: [String]) {
        guard result.items.indices.contains(item), let d = engine?.d, let first = a.first, !first.isEmpty else { return }
        let it = result.items[item]
        guard let k = d.keyOf(it.current), let han = it.current.han else { return }
        let o = Opt(han: han, codes: first.split(separator: " ").map(String.init), parent: k,
                    label: (a.count > 1 && !a[1].isEmpty) ? a[1] : "又", tokens: a.count > 2 ? a[2] : nil)
        sylPlace[k] = nil
        apply(k, o, nil)
    }

    /// 轉換, one 字 of a word: syllable j of item's word said the way place says it (-1: 通行, -2: the place in
    /// 設定, `setting`); the other 字 keep theirs. Every 字 the same place: the whole word's reading of that place
    func pinSyl(_ item: Int, _ j: Int, _ place: Int, setting: Int) {
        guard result.items.indices.contains(item), let d = engine?.d else { return }
        let it = result.items[item]
        guard let k = d.keyOf(it.current), let han = it.current.han else { return }
        let n = d.sylCount(k)
        var ps = sylPlace[k] ?? Array(repeating: pinPlace[k] ?? -2, count: n)
        if ps.count != n { ps = Array(repeating: -2, count: n) }
        guard ps.indices.contains(j) else { return }
        ps[j] = place
        if ps.allSatisfy({ $0 == -2 }) { unpin(item); return }
        if let f = ps.first, f != -2, ps.allSatisfy({ $0 == f }) { pin(item, f); return }
        let codes = ps.indices.map { d.sylAt(k, $0, ps[$0] == -2 ? setting : ps[$0]).code }
        let o = Opt(han: han, codes: codes, parent: k, label: nil,
                    tokens: d.tokensFor(k, -1, codes: codes.joined(separator: " ")).joined(separator: " "))
        sylPlace[k] = ps
        apply(k, o, nil)
    }

    /// (the reading put on every time the word comes in the text, those 腔口-picked before too)
    private func apply(_ k: String, _ o: Opt, _ place: Int?) {
        guard let d = engine?.d else { return }
        pins[k] = o; pinPlace[k] = place
        for i in result.items.indices where !result.items[i].opts.isEmpty {
            if result.items[i].pinned?.parent == k || (result.items[i].pinned == nil && d.keyOf(result.items[i].current) == k) {
                result.items[i].pinned = o
            }
        }
    }

    /// the 腔口 reading of item's word taken off (the place in 設定 again)
    func unpin(_ item: Int) {
        guard result.items.indices.contains(item), let k = result.items[item].pinned?.parent else { return }
        pins[k] = nil; pinPlace[k] = nil; sylPlace[k] = nil
        for i in result.items.indices where result.items[i].pinned?.parent == k { result.items[i].pinned = nil }
    }

    func choose(_ item: Int, _ opt: Int) {
        guard result.items.indices.contains(item) else { return }
        if result.items[item].pinned != nil { unpin(item) }
        result.items[item].sel = opt
        result.items[item].likely = nil          // your choice: no longer a guess
        engine?.remember(result.items, item)
    }
}

struct ConvertPane: View {
    let dict: Dict
    /// the 歌詞 window: no typing, only the 漢字 (left) and the chosen spelling (right)
    let lyrics: Bool
    /// the lyrics bar over the other pages: only the line being sung, in 漢字
    var bar = false
    @EnvironmentObject var store: Store
    /// (歌詞: the readings side can be turned off; it takes memory and slows a long song down)
    @AppStorage(LyricsBridge.readingsKey) private var lyricsReadings = true
    @AppStorage("convAnyPlace") private var anyPlace = false
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @StateObject private var model: ConvModel
    /// (歌詞: the page on screen. Off it (another tab, the lyrics bar over another page) its words stop following
    /// the song: they were redrawn a dozen times a second unseen)
    @State private var onScreen = true
    private var liveBeat: LyricsBeat? { lyrics && onScreen ? LyricsBeat.shared : nil }

    init(dict: Dict, textKey: String = "ff-text", lyrics: Bool = false, bar: Bool = false) {
        self.dict = dict
        self.lyrics = lyrics
        self.bar = bar
        let m = ConvModel(key: textKey)
        if lyrics || bar { m.songKey = { LyricsBridge.shared.song.map { SongLanguage.songKey($0.trackName, $0.artistName) } } }
        _model = StateObject(wrappedValue: m)
    }
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @FocusState private var focused: Bool
    @State private var openItem: ConvSelection?
    @State private var copied: Int?
    @State private var copySheet = false
    /// 拍文字: a photo's text into the box
    @State private var scanOpen = false

    private var hasOutput: Bool { model.result.items.contains(where: { $0.isWord }) }

    var body: some View {
        if bar { barBody } else { mainBody.onAppear { onScreen = true }.onDisappear { onScreen = false } }
    }

    /// 歌詞條: the word being sung lights up (on) or grows
    @AppStorage(LyricsBridge.barLightKey) private var barLight = true
    /// (the lyrics bar: the line's 漢字, the word being sung swelling; a word tapped opens its meaning)
    private var barBody: some View {
        let pieces = model.engine?.pieces(model.result.items, mode: 0, rom: min(max(rom, 0), 2), place: place) ?? []
        let sp = swellPieces(pieces, ink: T.glyph, mode: 0)
        return SwellWords(pieces: sp.pieces, lineSpacing: 2, vPad: 2, beat: LyricsBeat.shared, beatWhole: true, beatGlow: barLight,
                          ruby: lyricsReadings ? rubies(sp.items) : nil, rubyFont: rubyFont(12)) { n in
            if let i = sp.items[n], i >= 0 { openItem = ConvSelection(index: i) }
        }
        .foregroundStyle(T.glyph)
        .scaledFont(22)
        .onAppear { model.attach(dict) }
        // (a word's sheet open: its line stays until it's closed, the sheet points into it)
        .onReceive(NotificationCenter.default.publisher(for: LyricsBridge.changed)) { _ in
            guard openItem == nil else { return }
            let t = UserDefaults.standard.string(forKey: model.key) ?? ""
            if t != model.text { model.text = t }
        }
        .onChange(of: openItem == nil) { _, closed in
            guard closed else { return }
            let t = UserDefaults.standard.string(forKey: model.key) ?? ""
            if t != model.text { model.text = t }
        }
        .sheet(item: $openItem) { sel in
            WordSheet(dict: dict, model: model, index: sel.index)
                .environmentObject(store)
                .presentationDetents([.medium, .large])
                .presentationContentInteraction(.scrolls)
                .presentationDragIndicator(.visible)
        }
    }

    @Environment(\.lyricsEmbedded) private var embedded

    /// (one part of a song in more than one language: the page scrolls, not this)
    @ViewBuilder private var embeddedLyrics: some View {
        if hasOutput {
            LyricsColumns {
                panel(0, trs("漢字"))
            }
            .padding(.horizontal)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private var mainBody: some View {
        Group {
            if lyrics && embedded {
                embeddedLyrics
            } else {
                scrollingBody
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { model.attach(dict) }
        // (the 歌詞 window: a new song's lyrics)
        .onReceive(NotificationCenter.default.publisher(for: LyricsBridge.changed)) { _ in
            let t = UserDefaults.standard.string(forKey: model.key) ?? ""
            if t != model.text { model.text = t }
        }
        #if targetEnvironment(macCatalyst)
        .navigationDestination(item: $openItem) { sel in
            WordSheet(dict: dict, model: model, index: sel.index, inSheet: false)
        }
        #else
        .sheet(item: $openItem) { sel in
            WordSheet(dict: dict, model: model, index: sel.index)
                .environmentObject(store)
                .presentationDetents([.medium, .large])
                .presentationContentInteraction(.scrolls)
                .presentationDragIndicator(.visible)
        }
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("完成")) { focused = false }.barTip("完成")
            }
        }
    }

    private var scrollingBody: some View {
        GeometryReader { geo in
            if lyrics {
                ScrollView {
                    if hasOutput {
                        // (the readings right under each word, smaller, when they're on)
                        LyricsColumns {
                            panel(0, trs("漢字"))
                        }
                        .padding()
                        .frame(maxWidth: 1100)
                        .frame(maxWidth: .infinity)
                    }
                }
            } else if geo.size.width >= 820 {
                // wide (iPad landscape, Mac): text on the left, the three scripts on the right
                HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            input
                            if model.result.anyLatin { latinPicker }
                            if hasOutput { actions } else { help }
                        }
                        .padding()
                    }
                    .frame(width: min(440, geo.size.width * 0.42))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if hasOutput { panels } else {
                                Text(tr("轉換結果")).foregroundStyle(T.muted).padding(.top, 40)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding()
                        .frame(maxWidth: 820)
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        input
                        if model.result.anyLatin { latinPicker }
                        if hasOutput { panels; actions } else { help }
                    }
                    .padding()
                }
            }
        }
    }

    @ViewBuilder private var panels: some View {
        panel(0, trs("漢字"))
        panel(1, trs(ROM_NAMES[min(max(rom, 0), 2)]))
        panel(2, trs("方音"))
    }

    @ViewBuilder private var actions: some View {
        FitRow(spacing: 10) {
            Button { copy(all: true) } label: {
                Label(copied == 9 ? trs("已複製") : trs("全部複製"), systemImage: copied == 9 ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }.tip("已複製")
            .softButton()
            Button { copySheet = true } label: {
                Label(tr("選擇複製…"), systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }.tip("選擇複製…")
            .softButton()
        }
        .sheet(isPresented: $copySheet) {
            CopyOptionsSheet(texts: [plain(0), plain(1), plain(2)],
                             names: [trs("漢字"), trs(ROM_NAMES[min(max(rom, 0), 2)]), trs("方音")])
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        let keys = textKeys
        if !keys.isEmpty {
            let newOnes = keys.filter { store.cardStatus($0) == 0 }
            Button { withAnimation(.snappy) { store.addUnknown(keys) } } label: {
                Label(newOnes.isEmpty ? trs("新詞都已加入") : tr("新詞加入不熟（\(newOnes.count)）"),
                      systemImage: newOnes.isEmpty ? "star.fill" : "star")
                    .frame(maxWidth: .infinity)
            }.tip("新詞都已加入")
            .softButton()
            .disabled(newOnes.isEmpty)
            let all = keys.allSatisfy { store.isSaved($0) }
            Button { withAnimation(.snappy) { store.saveAll(keys) } } label: {
                Label(all ? trs("全部已收藏") : tr("全部收藏（\(keys.filter { !store.isSaved($0) }.count)）"),
                      systemImage: all ? "bookmark.fill" : "bookmark")
                    .frame(maxWidth: .infinity)
            }.tip("全部已收藏")
            .softButton()
            .disabled(all)
        }
        // 選讀音的時候也選腔口: some say a word another place's way, whatever the place they speak
        Toggle(isOn: $anyPlace) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("選讀音時選腔口")).ffFont(.subheadline).foregroundStyle(T.glyph)
                Text(tr("選了讀音以後，再選要用哪個地方的講法（不限設定的腔口）。")).ffFont(.caption).foregroundStyle(T.muted)
            }
        }.tip("選讀音時選腔口")
        .tint(T.greenInk)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.55)))
        HelpNote(tr("點詞可以看意思、換讀音、收藏、加到「不熟」。詞下面有彩色小星星 = 已收藏或在「不熟」，藍色星星 = 收藏了這個詞的某個意思。橘色 = 字典裡找不到，或讀音不太確定（猜對的機會約 80% 以下），點一下可以確認。"))
            .ffFont(.caption).foregroundStyle(T.muted)
    }

    private var input: some View {
        ZStack(alignment: .topLeading) {
            if model.text.isEmpty {
                Text(tr("輸入或貼上台語…"))
                    .foregroundStyle(T.muted)
                    .padding(.horizontal, 5).padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $model.text)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .scaledFont(18)
                .frame(minHeight: 110, maxHeight: 220)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(8)
        .glassSurface(RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 6) {
                GlowToggle()
                // 拍文字: the camera or a photo, its text read into the box
                Button { scanOpen = true } label: { Image(systemName: "camera.viewfinder") }.tip("拍文字")
                    .accessibilityLabel(tr("拍文字"))
                Button {
                    if let s = UIPasteboard.general.string { model.text = s }
                } label: { Image(systemName: "doc.on.clipboard") }.tip("貼上")
                if !model.text.isEmpty {
                    Button { model.text = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }.tip("#清除文字")
                }
            }
            .scaledFont(18)
            .foregroundStyle(T.muted)
            .padding(10)
        }
        // (on the box itself: the copy buttons' place, where it was first, is only there when there's a result)
        .sheet(isPresented: $scanOpen) {
            TextScanSheet(onDone: { t, after in
                if after && !model.text.isEmpty { model.text += (model.text.hasSuffix("\n") ? "" : "\n") + t } else { model.text = t }
            }, hasText: !model.text.isEmpty)
            .environmentObject(store)
        }
    }

    private var latinPicker: some View {
        let autoName = ["lat": "皓羅", "tl": "台羅", "poj": "白話字"][model.result.autoLatin] ?? "皓羅"
        return VStack(alignment: .leading, spacing: 4) {
            Text(tr("羅馬字當作")).ffFont(.caption).foregroundStyle(T.muted)
            Picker(tr("羅馬字"), selection: $model.latinMode) {
                Text(tr("自動（\(autoName)）", en: "Auto")).tag(LatinMode.auto)
                Text(tr("皓羅")).tag(LatinMode.lat)
                Text(tr("台羅")).tag(LatinMode.tl)
                Text(tr("白話字")).tag(LatinMode.poj)
            }.tip("羅馬字")
            .fitSegments()
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("例：")).ffFont(.footnote, .bold).foregroundStyle(T.muted)
            ForEach(["我欲去學校讀冊。", "Guá beh khì ha̍k-hāu tha̍k-tsheh.", "ㆣㄨㄚˋ ㄅㆤㆷ ㄎㄧˋ"], id: \.self) { s in
                Button { model.text = s } label: {
                    Group { if s.first.map({ $0.isASCII }) == true { Text(s).latFont(16) } else { Text(s).ffFont(.body) } }
                        .foregroundStyle(T.glyph)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.tip("#例子")
                .softButton()
            }
        }
    }

    // MARK: output

    private func panel(_ mode: Int, _ title: String) -> some View {
        let pieces = model.engine?.pieces(model.result.items, mode: mode, rom: min(max(rom, 0), 2), place: place) ?? []
        let ink = [T.glyph, T.greenInk, T.purpleInk][mode]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).ffFont(.caption, .bold).foregroundStyle(T.muted)
                Spacer()
                TaigiSpeakButton(text: speechText)
                Button { copy(mode) } label: {
                    Image(systemName: copied == mode ? "checkmark" : "doc.on.doc").ffFont(.footnote)
                }.tip("#複製結果")
                .foregroundStyle(T.muted)
            }
            let sp = swellPieces(pieces, ink: ink, mode: mode)
            SwellWords(pieces: sp.pieces, lineSpacing: 4, vPad: 3, beat: liveBeat,
                       ruby: lyrics && mode == 0 && lyricsReadings ? rubies(sp.items) : nil, rubyFont: rubyFont(15),
                       english: lyrics && mode == 0) { n in
                if let i = sp.items[n], i >= 0 {
                    focused = false
                    openItem = ConvSelection(index: i)
                }
            }
            .foregroundStyle(ink)
            .scaledFont(mode == 0 ? 22 : 20, on: mode != 1)
            .latFont(19)   // 羅馬字 box (the other boxes set their own size just above)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .glassSurface(RoundedRectangle(cornerRadius: 18))
    }

    /// 聲調顏色 in 轉換: the tone of every syllable of every word, working through the whole text
    /// (punctuation and line ends close a tone group). item index -> (tokens, tones)
    private func itemTones() -> [Int: (tokens: [String], tones: [Int])] {
        dict.convItemTones(model.result.items, place)
    }

    /// the output piece by piece (a piece's leading space included), ready to show; tappable words carry a link
    private func attributedPieces(_ pieces: [(text: String, item: Int?)], ink: Color, mode: Int) -> [AttributedString] {
        if toneSys != 0 { return toneAttributed(pieces, ink: ink, mode: mode) }
        var all: [AttributedString] = []
        for p in pieces {
            var out = AttributedString()
            defer { all.append(out) }
            var t = p.text
            if t.hasPrefix(" ") { out += AttributedString(" "); t.removeFirst() }
            var a = AttributedString(t)
            if let i = p.item {
                if i < 0 {
                    a.swiftUI.foregroundColor = .orange
                } else {
                    let it = model.result.items[i]
                    if it.current.codes == nil {
                        a.swiftUI.foregroundColor = .orange
                    } else {
                        var colored = false
                        if it.unsure { colored = true }                     // shaky guess: the whole word orange
                        else if mode != 0, let e = model.engine {
                            let ps = e.wordPieces(it.current, mode: mode, rom: min(max(rom, 0), 2), place: place)
                            if ps.contains(where: { $0.guessed }) { a = guessColored(ps, ink: ink); colored = true }
                        }
                        // your own word (自訂): purple
                        if !it.unsure, let k = dict.keyOf(it.current), dict.isUser(k) {
                            a.swiftUI.foregroundColor = T.ownInk; colored = true
                        }
                        a.link = URL(string: "ff://w/\(i)")
                        if it.unsure { a.swiftUI.foregroundColor = .orange }
                        else if !colored { a.swiftUI.foregroundColor = ink }
                        if it.opts.count > 1 { a.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: (it.unsure ? Color.orange : ink).opacity(0.6)) }
                        else if let h = it.current.han, dict.sayingHans.contains(h) { a.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: (it.unsure ? Color.orange : ink).opacity(0.6)) }
                    }
                }
            }
            out += a
        }
        return all
    }

    /// the output in tone colours (words still tappable, choices underlined, saved words shaded)
    private func toneAttributed(_ pieces: [(text: String, item: Int?)], ink: Color, mode: Int) -> [AttributedString] {
        let tones = itemTones()
        var all: [AttributedString] = []
        for p in pieces {
            var out = AttributedString()
            defer { all.append(out) }
            var t = p.text
            if t.hasPrefix(" ") { out += AttributedString(" "); t.removeFirst() }
            guard let i = p.item, i >= 0, let tt = tones[i] else {
                var a = AttributedString(t)
                if p.item != nil { a.swiftUI.foregroundColor = .orange }      // not in the dictionary
                out += a; continue
            }
            let it = model.result.items[i]
            var a: AttributedString
            if mode == 0 { a = dict.hanToneText(t, tones: tt.tones, system: toneSys, base: ink) }
            else { a = dict.toneText(tt.tokens, mode == 2 ? 3 : rom, place, tones: tt.tones, system: toneSys) }
            a.link = URL(string: "ff://w/\(i)")
            if it.opts.count > 1 { a.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: (it.unsure ? Color.orange : ink).opacity(0.6)) }
            // (other places say it differently: 各地講法, marked the same way)
            else if let h = it.current.han, dict.sayingHans.contains(h) { a.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: (it.unsure ? Color.orange : ink).opacity(0.6)) }
            out += a
        }
        return all
    }

    /// (歌詞) each 漢字 piece's reading, by the word it belongs to: 方音 when that's the only spelling, else the
    /// spelling chosen; in the tone colours like the words
    private func rubies(_ items: [Int?]) -> [AttributedString?] {
        let mode = rom == 3 ? 2 : 1
        let rp = model.engine?.pieces(model.result.items, mode: mode, rom: min(max(rom, 0), 2), place: place) ?? []
        let rs = swellPieces(rp, ink: mode == 1 ? T.greenInk : T.purpleInk, mode: mode)
        var byItem: [Int: AttributedString] = [:]
        for (k, it) in rs.items.enumerated() {
            guard let it, it >= 0 else { continue }
            var t = rs.pieces[k].text
            while let l = t.characters.last, l == " " { t.characters.removeLast() }
            byItem[it, default: AttributedString()] += t
        }
        return items.map { $0.flatMap { byItem[$0] } }
    }

    private func rubyFont(_ size: CGFloat) -> Font { rom == 3 ? .system(size: size) : T.lat(size) }

    /// the pieces for SwellWords: a word's link becomes its button (the link itself is taken off, so the
    /// word keeps its colours); a space in front of a word moves to the end of the piece before it, so a
    /// line never starts with a space; "\n" starts a new line
    private func swellPieces(_ pieces: [(text: String, item: Int?)], ink: Color, mode: Int)
        -> (pieces: [(text: AttributedString, tap: Bool, newLine: Bool, mark: Int)], items: [Int?]) {
        let texts = attributedPieces(pieces, ink: ink, mode: mode)
        var out: [(text: AttributedString, tap: Bool, newLine: Bool, mark: Int)] = [], items: [Int?] = []
        var newLine = false
        for (p, a0) in zip(pieces, texts) {
            if p.text == "\n" { if newLine { out.append((AttributedString(" "), false, true, 0)); items.append(nil) }; newLine = true; continue }
            var a = a0
            var tap = false
            for r in a.runs where r.link != nil { tap = true; a[r.range].link = nil }
            if a.characters.first == " " {
                a.removeSubrange(a.startIndex..<a.index(afterCharacter: a.startIndex))
                if !newLine, !out.isEmpty { out[out.count - 1].text += AttributedString(" ") }
            }
            // (no star under saved words any more: taken away on request)
            // a word with more than one reading (or said otherwise elsewhere): a small grey dot above it instead of
            // the dotted line under it; orange when the reading is a shaky guess
            var mark = 0
            if let i = p.item, i >= 0, i < model.result.items.count {
                let it = model.result.items[i]
                let several = it.opts.count > 1 || (it.current.han.map { dict.sayingHans.contains($0) } ?? false)
                if it.unsure && it.current.codes != nil { mark = 4 } else if several { mark = 3 }
                if mark != 0 { a.swiftUI.underlineStyle = nil }
            }
            out.append((a, tap, newLine, mark)); items.append(p.item)
            newLine = false
        }
        return (out, items)
    }

    /// dictionary words in the converted text, in order, once each
    private var textKeys: [String] {
        var seen = Set<String>(), out: [String] = []
        for it in model.result.items where it.isWord && it.current.codes != nil {
            if let k = dict.keyOf(it.current), dict.raw.defs.m[k] != nil || dict.baseKeys.contains(k), seen.insert(k).inserted { out.append(k) }
        }
        return out
    }

    /// the text in 台羅 (通行 readings), for reading aloud, whichever box the button is on.
    /// Never any 漢字: a word the dictionary doesn't know (still in 漢字) is left out.
    private var speechText: String {
        let t = (model.engine?.pieces(model.result.items, mode: 1, rom: 1, place: -1) ?? []).map { $0.text }.joined()
        let noHan = String(String.UnicodeScalarView(t.unicodeScalars.filter { !ConvertEngine.isHan($0.value) }))
        return noHan.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func plain(_ mode: Int) -> String {
        (model.engine?.pieces(model.result.items, mode: mode, rom: min(max(rom, 0), 2), place: place) ?? []).map { $0.text }.joined()
    }

    private func copy(_ mode: Int) {
        UIPasteboard.general.string = plain(mode)
        flash(mode)
    }
    private func copy(all: Bool) {
        UIPasteboard.general.string = [plain(0), plain(1), plain(2)].joined(separator: "\n")
        flash(9)
    }
    private func flash(_ m: Int) {
        copied = m
        Task { try? await Task.sleep(nanoseconds: 1_200_000_000); if copied == m { copied = nil } }
    }
}

struct ConvSelection: Identifiable, Hashable {
    let index: Int
    var id: Int { index }
}

/// a word in the converted text: pick the reading, see its dictionary entry
struct WordSheet: View {
    let dict: Dict
    @ObservedObject var model: ConvModel
    let index: Int
    /// false on the Mac: shown as a page in the 轉換 tab instead of a sheet (sheets there have a fixed size)
    var inSheet = true
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    @State private var addingOwn = false
    /// 轉換's setting: after choosing a reading, which 腔口's way of saying it
    @AppStorage("convAnyPlace") private var anyPlace = false
    @State private var placePick = false
    /// the place sheet: the whole word (-1) or one 字 of it
    @State private var sylPick = -1

    var body: some View {
        if inSheet {
            NavigationStack {
                page
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") }
                        ToolbarItem(placement: .topBarLeading) { RomButton() }
                    }
                    .dictDestinations(dict)
            }
        } else {
            page
                .navigationTitle(model.result.items.indices.contains(index) ? (model.result.items[index].current.han ?? "") : "")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        }
    }

    private var page: some View {
            Group {
                if model.result.items.indices.contains(index) {
                    let it = model.result.items[index]
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 14) {
                            if it.opts.count > 1 { options(it) }
                            // the 腔口 whose reading it has (轉換's setting on: choose another, for the whole word or
                            // one 字 of it; a word with one reading too)
                            if anyPlace, let pk = dict.keyOf(it.current), it.current.codes != nil, !dict.raw.places.isEmpty {
                                FitRow(spacing: 8) {
                                    Text(pinText(it, pk))
                                        .ffFont(.footnote).foregroundStyle(T.muted)
                                    Button { placePick = true } label: {
                                        Label(tr("各腔口讀音"), systemImage: "mappin.and.ellipse").ffFont(.subheadline, .semibold)
                                            .foregroundStyle(T.twInk).padding(.horizontal, 12).padding(.vertical, 6)
                                            .background(Capsule().fill(T.twFill)).overlay(Capsule().stroke(T.twEdge, lineWidth: 1.5))
                                    }.tip("各腔口讀音")
                                    .buttonStyle(.fangPlain)
                                    if it.pinned != nil { Button(tr("依設定的腔口")) { withAnimation(.snappy) { model.unpin(index) } }.tip("依設定的腔口") }
                                }
                                .sheet(isPresented: $placePick) { placeSheet(pk) }
                            }
                            if let h = it.current.han { sayings(h, canSwap: it.src == "han") }
                            if let k = dict.keyOf(it.current), dict.baseKeys.contains(k) || dict.raw.defs.m[k] != nil {
                                DictEntryBody(dict: dict, key: k).dictFontArea()
                            } else {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(model.engine?.wordText(it.current, mode: 0, rom: min(max(rom, 0), 2), place: place) ?? "")
                                        .scaledFont(30, weight: .semibold)
                                    if it.current.codes != nil {
                                        Text(optText(it.current, 1))
                                            .latFont(20).foregroundStyle(T.readingInk)
                                        Text(optText(it.current, 2))
                                            .foregroundStyle(T.purpleInk)
                                            .hongimLine()
                                    }
                                    if let k = dict.keyOf(it.current), dict.isUser(k) {
                                        HStack(spacing: 8) {
                                            OwnChip()
                                            Text(tr("自訂詞")).ffFont(.footnote).foregroundStyle(T.muted)
                                        }
                                    } else {
                                        Text(tr("查無此詞")).ffFont(.footnote).foregroundStyle(T.muted)
                                        if let h = it.current.han, !h.isEmpty {
                                            Button { addingOwn = true } label: {
                                                Label(tr("加入自訂"), systemImage: "plus.circle")
                                                    .ffFont(.subheadline, .semibold)
                                                    .foregroundStyle(T.ownInk)
                                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                                    .background(Capsule().fill(T.own))
                                                    .overlay(Capsule().stroke(T.ownEdge, lineWidth: 1.5))
                                            }.tip("加入自訂")
                                            .buttonStyle(.fangPlain)
                                            .padding(.top, 4)
                                            .sheet(isPresented: $addingOwn) {
                                                AddOwnWordSheet(dict: dict, han0: h,
                                                                codes0: it.current.codes ?? [])
                                                    .environmentObject(store)
                                                    .onDisappear { model.run() }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding()
                        .frame(maxWidth: 760, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    Text("")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .appBackground()
            .navigationBarTitleDisplayMode(.inline)
            // (轉換's setting on: a word with one reading has nothing to choose first, so the 腔口 straight away)
            .onAppear {
                guard anyPlace, model.result.items.indices.contains(index), !dict.raw.places.isEmpty else { return }
                let it = model.result.items[index]
                if it.opts.count <= 1, it.current.codes != nil, it.current.han != nil { placePick = true }
            }
    }

    /// which 腔口's reading the word has: the one in 設定, one place, or each 字 its own (家 鹿港・內 通行)
    private func pinText(_ it: ConvItem, _ pk: String) -> String {
        guard it.pinned != nil else { return trs("讀音：設定的腔口") }
        func name(_ p: Int) -> String {
            p == -2 ? trs("設定") : p < 0 || p >= dict.raw.places.count ? trs("通行") : trs(String(dict.raw.places[p].prefix(2)))
        }
        if let ps = model.sylPlace[pk] {
            let hs = Array(Dict.hanOf(pk))
            let parts = ps.indices.map { (hs.indices.contains($0) ? String(hs[$0]) : "") + " " + name(ps[$0]) }
            return trs("讀音：") + parts.joined(separator: "・")
        }
        return trs("讀音：") + name(model.pinPlace[pk] ?? -1)
    }

    /// the 腔口 to pick: for the whole word, or (a word of more than one 字) for one 字 of it
    private func placeSheet(_ pk: String) -> some View {
        let split = dict.canSplit(pk)
        let hs = Array(Dict.hanOf(pk))
        let j = split && sylPick < hs.count ? sylPick : -1
        let picked = pickedPlace(pk, j)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if split {
                        HStack(spacing: 6) {
                            sylChip(trs("整個詞"), j < 0) { sylPick = -1 }
                            ForEach(hs.indices, id: \.self) { i in sylChip(String(hs[i]), j == i) { sylPick = i } }
                        }
                    }
                    Text(j < 0 ? tr("點一個腔口，這段文字裡的這個詞就用那裡的講法。") : tr("點一個腔口，這個字就用那裡的讀音（別的字不變）。"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                    if j < 0 {
                        TwPlaceRows(dict: dict, key: pk, onPick: { p in model.pin(index, p); placePick = false }, picked: picked)
                        // the word's other ways of saying it that belong to no 腔口 (又唸作, 俗唸作, 合音): picked the same way
                        let alts = (dict.raw.alt[pk] ?? []).filter { !($0.first ?? "").isEmpty }
                        if !alts.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(tr("其他唸法（不分腔口）")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                                FlowLayout(spacing: 8) {
                                    ForEach(Array(alts.enumerated()), id: \.offset) { _, a in altCell(a) }
                                }
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        TwPlaceRows(dict: dict, key: pk, onPick: { p in withAnimation(.snappy) { model.pinSyl(index, j, p, setting: place) } },
                                    picked: picked, syl: j)
                    }
                }
                .padding()
            }
            .navigationTitle(trs("各地的讀音"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { placePick = false }.barTip("完成") } }
        }
        .presentationDetents([.medium, .large])
    }

    /// one of the word's other ways of saying it (又 / 俗 / 合), in the sheet of 腔口: tap to use it
    private func altCell(_ a: [String]) -> some View {
        let codes = a[0], label = (a.count > 1 && !a[1].isEmpty) ? a[1] : "又", tok = a.count > 2 ? a[2] : nil
        let cur = model.result.items.indices.contains(index) ? model.result.items[index].pinned : nil
        let on = cur?.codes?.joined(separator: " ") == codes && cur?.label == label
        return Button {
            model.pinOther(index, a)
            placePick = false
        } label: {
            VStack(alignment: .center, spacing: 2) {
                Chip(text: label, fill: on ? T.twFill : T.fn, edge: on ? T.twEdge : T.fnEdge, ink: on ? T.twInk : T.muted)
                Text(dict.codes(codes, rom, -1, tokens: tok)).latFont(15).foregroundStyle(T.readingInk).lineLimit(1)
                Text(dict.codes(codes, 3, -1, tokens: tok)).ffFont(.caption).foregroundStyle(T.purpleInk).hongimLine().lineLimit(1)
            }
            .padding(6)
            .frame(minWidth: 78)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? T.twFill.opacity(0.35) : T.fn.opacity(0.45)))
            .contentShape(Rectangle())
        }.tip("#各地唸法")
        .buttonStyle(.fangPlain)
    }

    /// the place lit in the sheet (a word whose 字 have places of their own: none, for the whole word)
    private func pickedPlace(_ pk: String, _ j: Int) -> Int {
        let whole = model.pinPlace[pk] ?? place
        guard let ps = model.sylPlace[pk] else { return whole }
        if j < 0 { return -99 }
        guard ps.indices.contains(j) else { return place }
        return ps[j] == -2 ? place : ps[j]
    }

    private func sylChip(_ t: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(t).ffFont(.subheadline, .semibold).foregroundStyle(on ? T.twInk : T.muted)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(on ? T.twFill : T.fn.opacity(0.6)))
                .overlay(Capsule().stroke(on ? T.twEdge : Color.clear, lineWidth: 1.5))
        }.tip("#選字")
        .buttonStyle(.fangPlain)
    }

    private func optText(_ o: Opt, _ mode: Int) -> AttributedString {
        guessColored(model.engine?.wordPieces(o, mode: mode, rom: min(max(rom, 0), 2), place: place) ?? [])
    }

    /// 各地講法: the words the places say for the same meaning, the usual ones first and each place's own after,
    /// each with where it's said and what it means (tap one for its entry)
    /// canSwap: tapping another word puts it in the text in place of this one (its entry: the arrow)
    @ViewBuilder private func sayings(_ han: String, canSwap: Bool) -> some View {
        let groups = dict.sayings(of: han)
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("各地講法")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    if groups.count > 1 { Text(tr("華語「\(g.zh)」")).ffFont(.caption).foregroundStyle(T.muted) }
                    ForEach(Array(g.words.enumerated()), id: \.offset) { _, w in
                        let other = Dict.hanOf(w.key) != han
                        let row = HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(Dict.hanOf(w.key)).scaledFont(19, weight: .semibold)
                                        .foregroundStyle(Dict.hanOf(w.key) == han ? T.greenInk : T.glyph)
                                    Text(dict.wordText(w.key, min(max(rom, 0), 2), place)).latFont(16).foregroundStyle(T.readingInk)
                                    Spacer(minLength: 0)
                                    if w.places.count <= 4 {
                                        PlaceChip(text: dict.placeNames(w.places, most: 4), on: place >= 0 && w.places.contains(place))
                                    }
                                }
                                // (said in many places: every one of them by name, on a row of its own)
                                if w.places.count > 4 {
                                    FlowLayout(spacing: 5) {
                                        ForEach(w.places, id: \.self) { p in
                                            PlaceChip(text: dict.placeNames([p]), on: p == place)
                                        }
                                    }
                                }
                                if let g = glossKey(w.key, plain: dict.raw.loc?[w.key] != nil) {
                                    Text(g).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.75))
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                }
                                if canSwap && other {
                                    Text(tr("換成這個講法")).ffFont(.caption2).foregroundStyle(T.muted)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // (its entry, when tapping the row puts the word in the text)
                            if canSwap && other {
                                NavigationLink(value: DictKey(k: w.key)) {
                                    Image(systemName: "chevron.right.circle").ffFont(.title3).foregroundStyle(T.muted)
                                        .padding(6).contentShape(Rectangle())
                                }.tip("#詞條")
                                .buttonStyle(.fangPlain)
                            }
                        }
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.6)))
                        .contentShape(Rectangle())
                        if canSwap && other {
                            // (the word in the text replaced by this one)
                            row.onTapGesture { withAnimation(.snappy) { _ = model.replaceWord(index, with: Dict.hanOf(w.key)) } }
                        } else {
                            NavigationLink(value: DictKey(k: w.key)) { row }.tip("#詞條").buttonStyle(.fangPlain)
                        }
                    }
                }
            }
        }
    }

    /// a short meaning for a reading choice: its 華語 words, or the start of its definition
    private func gloss(_ o: Opt) -> String? {
        guard let k = dict.keyOf(o) else { return nil }
        return glossKey(k)
    }
    /// plain: the definition, not the 華語 words (a 方言詞: 看「臭柿仔」…)
    private func glossKey(_ k: String, plain: Bool = false) -> String? {
        let pos = (dict.raw.pos[k] ?? "").split(separator: "|").first.map(String.init) ?? ""
        let text: String?
        if !plain, let g = dict.gl[k], !g.isEmpty { text = g.prefix(5).map { $0.t }.joined(separator: "、") }
        else if let t = dict.defText(k) {
            text = t.replacingOccurrences(of: #"\d+\.\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "\n", with: "／")
        } else { text = nil }
        guard let t = text else { return nil }
        return pos.isEmpty ? t : "〔\(pos)〕" + t
    }

    private func options(_ it: ConvItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(tr("選讀音／漢字")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                if let p = it.likely {
                    Text(tr("目前讀音：約 \(Int((p * 100).rounded()))% 可信"))
                        .ffFont(.caption).foregroundStyle(it.unsure ? Color.orange : T.muted)
                }
            }
            ForEach(Array(it.opts.enumerated()), id: \.offset) { i, o in
                Button {
                    withAnimation(.snappy) { model.choose(index, i) }
                    if anyPlace { placePick = true }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: i == it.sel ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(i == it.sel ? T.greenInk : T.muted)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(o.han ?? "—").scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                                if o.codes != nil {
                                    Text(optText(o, 1))
                                        .latFont(17).foregroundStyle(T.readingInk)
                                    Text(optText(o, 2))
                                        .ffFont(.footnote).foregroundStyle(T.purpleInk)
                                        .hongimLine()
                                }
                                if let l = o.label { Chip(text: l) }
                                if let k = dict.keyOf(o), let r = dict.raw.reg[k] { RegChip(reg: r) }
                            }
                            if let g = gloss(o) {
                                Text(g).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.75))
                                    .lineLimit(2).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6).padding(.horizontal, 10)
                    .contentShape(Rectangle())
                }.tip("#選讀音")
                .buttonStyle(.fangPlain)
                .background(RoundedRectangle(cornerRadius: 12).fill(i == it.sel ? T.btn.opacity(0.6) : T.fn.opacity(0.6)))
            }
        }
    }
}

// MARK: - dictionary entry

struct DictEntryView: View {
    let dict: Dict
    let key: String
    var body: some View {
        ScrollView { DictEntryBody(dict: dict, key: key).dictFontArea().padding().frame(maxWidth: 760).frame(maxWidth: .infinity) }
            .appBackground()
            .lookedUp(key)
            .navigationTitle(Dict.hanOf(key))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}

struct DictEntryBody: View {
    let dict: Dict
    let key: String
    /// 單詞比較: a 近義 / 反義 word tapped opens in the second window
    @Environment(\.compareOpen) private var compareOpen
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1

    private var han: String { Dict.hanOf(key) }
    @State private var tapped: DictKey?
    /// (a 華語 word of an explanation, tapped)
    @State private var tappedZh: ZhKey?

    /// 卷軸: the entry written as a scroll, or across as before (設定 kept)
    @AppStorage(ScrollEntry.acrossKey) private var across = false

    var body: some View {
        if AppTheme.current == .scroll && !across {
            ScrollEntryView(m: scrollModel, onSave: AnyView(VStack(spacing: 8) { saveButton; star }))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if AppTheme.current == .scroll {
                    Button { across = false } label: { Label(tr("直寫"), systemImage: "text.justify") .ffFont(.caption, .semibold) }.tip("直寫")
                        .buttonStyle(.fangPlain).foregroundStyle(T.muted)
                }
                classicBody
            }
        }
    }

    /// what the scroll shows: the word, its readings, its kinds, its meanings with their sentences, the English
    private var scrollModel: ScrollEntryModel {
        var m = ScrollEntryModel(head: dict.hanText(key, place, base: dict.isUser(key) ? T.ownInk : T.glyph),
                                 reading: dict.wordText(key, rom, place))
        if rom != 3 { m.reading2 = dict.wordText(key, 3, place) }
        m.audio = dict.raw.au[key].map { Audio.wordPath($0) }
        m.tags = wordClasses
        m.senses = dict.senses(key).map { s in
            ScrollEntryModel.Sense(n: s.n, pos: "", text: s.text, ex: s.ex.map { e in
                ScrollEntryModel.Ex(text: e[0],
                                    reading: e.count > 1 ? dict.sentenceText(e[1], rom, place: place, han: e[0], zh: e.count > 2 ? e[2] : nil) : nil,
                                    trans: e.count > 2 ? e[2] : nil,
                                    audio: e.count > 3 && !e[3].isEmpty ? Audio.examplePath(e[3]) : nil)
            })
        }
        m.english = TwEnglish.meanings(key)
        m.source = TwEnglish.sourceLine(key)
        return m
    }

    @ViewBuilder private var classicBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            let oth = dict.others(key, place)
            if !oth.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(oth.enumerated()), id: \.offset) { _, o in
                        OtherRow(label: o.label,
                                 rom: dict.codes(o.codes, rom, -1, tokens: o.tokens),
                                 zy: dict.codes(o.codes, 3, o.label == "通行" ? -1 : place, tokens: o.tokens))
                    }
                }
            }
            variantsRow
            otherWordsRow
            // 華語 and 英: side by side (one under the other when there's no room), each numbered. The 華語 numbers are the
            // meanings' own, the same as the numbered meanings and their example sentences below
            // the meanings and their sentences on one page, every 腔口's reading and the map on the other (swipe, or
            // tap the tabs): the two take the same room, so nothing jumps when you switch
            if dict.raw.places.isEmpty { meaningsPage }
            else {
                SwipePages([trs("解釋"), trs("各地讀音")]) {
                    meaningsPage
                } second: {
                    TwPlacesAndMap(dict: dict, key: key) { tapped = DictKey(k: $0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wordOpener(dict, $tapped)
        .sheet(item: $tappedZh) { k in
            if let z = ZhSynonyms.dict { ZhEntrySheet(dict: z, key: k.k).environmentObject(store) }
        }
        .defWordsOpen()
        .senseLights()
    }

    // MARK: parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            // tap a character to see it on its own (the entry with the same reading); the reading of the 腔口 chosen, in
            // the spelling chosen, right next to the word, or under it when they don't fit side by side (a long word
            // on a phone: the characters got squeezed and the reading broke in the middle)
            let head = TappableHeadword(text: dict.hanText(key, place, base: dict.isUser(key) ? T.ownInk : T.glyph),
                                        targets: charKeys) { tapped = DictKey(k: $0) }
                .toneGlow().fixedSize()
            let reading = Text(dict.wordText(key, rom, place) + AttributedString(dict.otherSpellings(key, rom, place))).toneGlow().latFont(22).foregroundStyle(T.readingInk).textSelection(.enabled)
            // (the tags right of the play button, two rows high; when they don't fit so: the reading under the word, then
            // three rows, then the second line with as many rows as it takes)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    head
                    reading.fixedSize()
                    play
                    tags()
                    Spacer(minLength: 0)
                    FrequencyBadge(key: key)
                }
                ForEach([2, 3], id: \.self) { n in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 12) {
                            head
                            play
                            tags(n)
                            Spacer(minLength: 0)
                            FrequencyBadge(key: key)
                        }
                        reading
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 12) {
                        head
                        Spacer(minLength: 0)
                        FrequencyBadge(key: key)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        reading.fixedSize()
                        play
                        tags(flex: true)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 12) {
                        head
                        Spacer(minLength: 0)
                        FrequencyBadge(key: key)
                    }
                    reading
                    HStack(alignment: .center, spacing: 12) {
                        play
                        tags(flex: true)
                    }
                }
            }
            FitRow(spacing: 8) {
                saveButton
                star
            }
            Text(dict.wordText(key, 3, place)).toneGlow().scaledFont(19).foregroundStyle(T.purpleInk).textSelection(.enabled).hongimLine()
            InputCodesRow(han: han)
            // (a local word's places: a long one, on a line of its own)
            if let ps = dict.raw.loc?[key], !ps.isEmpty { PlaceChip(text: dict.placeNames(ps, most: 12) + trs("的講法"), on: place >= 0 && ps.contains(place)) }
        }
    }

    @ViewBuilder private var play: some View {
        if let au = dict.raw.au[key] { PlayButton(path: Audio.wordPath(au)) }
    }

    /// the boxes, always in the same order of colours: green (白／文／俗), yellow (詞類), pink (分類: tap for its words), grey
    /// (the rest)
    private func tags(_ rows: Int = 2, flex: Bool = false) -> some View {
        TagGrid(rows: rows, flex: flex) {
            if let r = dict.raw.reg[key] { RegChip(reg: r) }
            ForEach(wordClasses, id: \.self) { p in InfoChip.yellow(p) }
            if han.count == 1, let l = Shuowen.liushu(han) { InfoChip.yellow(tr("六書：") + l) }
            ForEach(categories, id: \.self) { i in
                NavigationLink(value: CatRef(i: i)) { InfoChip.pink(tr("分類：") + (dict.raw.cats?[i] ?? "")) }.tip("分類：")
                    .buttonStyle(.fangPlain)
            }
            if dict.subst.contains(key) { Chip(text: tr("替"), fill: T.rust, edge: T.rustEdge, ink: T.rustInk) }
            if let t = dict.raw.typ[key], t > 0, let types = dict.raw.types, t < types.count, t != 1 {
                InfoChip.grey(types[t])
            }
            if dict.own.contains(key) { InfoChip.grey(tr("方方補")) }
            if dict.isUser(key) { OwnChip() }
        }
        .environment(\.chipFills, true)
    }

    /// the word's 詞類 (each once, in the order of its meanings)
    private var wordClasses: [String] {
        var out: [String] = []
        for s in dict.senses(key) where !s.pos.isEmpty && !out.contains(s.pos) { out.append(s.pos) }
        return out
    }
    /// its 分類 (topics)
    private var categories: [Int] {
        let n = dict.raw.cats?.count ?? 0
        return (dict.raw.cat?[key] ?? []).filter { $0 < n }
    }

    /// for each character of the headword: the single-character entry read the way this word reads it
    private var charKeys: [String?] {
        let codes = Dict.codesOf(key).split(separator: " ").map(String.init)
        var out: [String?] = [], n = 0
        for ch in han {
            let isHan = ch.unicodeScalars.first.map { ConvertEngine.isHan($0.value) } ?? false
            guard isHan else { out.append(nil); continue }
            defer { n += 1 }
            let c = String(ch)
            guard n < codes.count, dict.hanMap[c]?.contains(codes[n]) == true,
                  let k = dict.keyOf(Opt(han: c, codes: [codes[n]])), dict.raw.defs.m[k] != nil, k != key else { out.append(nil); continue }
            out.append(k)
        }
        return out
    }

    private var saveButton: some View {
        let on = store.isSaved(key)
        return Button { withAnimation(.snappy) { store.toggleSaved(key) } } label: {
            Label(on ? trs("已收藏") : trSaveVerb(), systemImage: on ? "bookmark.fill" : "bookmark")
                .ffFont(.subheadline, .semibold)
                .foregroundStyle(on ? T.saveInk : T.glyph)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(on ? T.saveFill : T.fn.opacity(0.8)))
                .overlay(Capsule().stroke(on ? T.saveEdge : T.fnEdge, lineWidth: 1.5))
        }.tip("已收藏")
        .buttonStyle(.fangPlain)
    }

    private var star: some View { CardMarkButtons(key: key) }

    @ViewBuilder private var namesRow: some View {
        if han.count == 1 {
            let part: (String, [[String]]?) -> String? = { lab, list in
                guard let list, !list.isEmpty else { return nil }
                return lab + "：" + list.prefix(4).map { dict.codes($0[0], rom, -1) }.joined(separator: "、")
            }
            let s = [part("人名", dict.raw.names[han]), part("姓", dict.raw.sur[han])].compactMap { $0 }.joined(separator: "　")
            if !s.isEmpty { Text(s).latFont(14).foregroundStyle(T.muted) }
        }
    }

    private var placesTable: some View { PlacesTable(dict: dict, key: key) }

    /// 各地講法: with a place chosen, the other words that place uses for the same meaning (做伙 → 鹿港 also 鬥陣)
    @ViewBuilder private var otherWordsRow: some View {
        if place >= 0 {
            let words: [(han: String, codes: String)] = {
                var out: [(han: String, codes: String)] = []
                for e in dict.raw.cmp where e.rows.contains(where: { $0.han == han }) {
                    for r in e.rows where r.place == place && r.han != han && !out.contains(where: { $0.han == r.han }) {
                        out.append((r.han, r.codes))
                    }
                }
                return out
            }()
            if !words.isEmpty, place < dict.raw.places.count {
                HStack(alignment: .top, spacing: 6) {
                    Chip(text: String(dict.raw.places[place].prefix(2)) + "也講", fill: T.twFill, edge: T.twEdge, ink: T.twInk)
                    FlowLayout(spacing: 6) {
                        ForEach(Array(words.enumerated()), id: \.offset) { _, w in
                            let k = dict.keyOf(Opt(han: w.han, codes: w.codes.split(separator: " ").map(String.init)))
                            let label = HStack(spacing: 4) {
                                Text(w.han).foregroundStyle(T.glyph)
                                Text(dict.codes(w.codes, rom, place)).latFont(13).foregroundStyle(T.purpleInk)
                            }
                            .ffFont(.subheadline)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(T.twFill.opacity(0.6)))
                            if let k, dict.raw.defs.m[k] != nil {
                                NavigationLink(value: DictKey(k: k)) { label }.tip("#詞條").buttonStyle(.fangPlain)
                            } else {
                                label
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var categoriesRow: some View {
        let cs = dict.raw.cat?[key] ?? []
        if !cs.isEmpty, let names = dict.raw.cats {
            HStack(alignment: .top, spacing: 6) {
                Chip(text: tr("分類"), fill: T.pink, edge: T.pinkEdge, ink: T.pinkInk)
                FlowLayout(spacing: 6) {
                    ForEach(cs.filter { $0 < names.count }, id: \.self) { i in
                        NavigationLink(value: CatRef(i: i)) {
                            Text(names[i]).ffFont(.subheadline).foregroundStyle(T.pinkInk)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(T.pink.opacity(0.6)))
                        }.tip("#分類")
                        .buttonStyle(.fangPlain)
                    }
                }
            }
        }
    }

    @ViewBuilder private var variantsRow: some View {
        let vs = dict.raw.variants.filter { $0.value.contains(key) }.map(\.key).sorted()
        if !vs.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Chip(text: tr("異用字"), fill: T.fn, edge: T.fnEdge, ink: T.muted)
                Text(vs.joined(separator: "、")).ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9))
            }
        }
    }

    private func sense(_ s: DictSense) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(s.n).").ffFont(.subheadline, .bold).foregroundStyle(T.muted)
                if !s.pos.isEmpty { Chip(text: s.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                SeeText(text: s.text, me: han, mandarin: true, openMandarin: { tappedZh = ZhKey(k: $0) },
                        find: { dict.seeKey($0) }, open: { tapped = DictKey(k: $0) })
                    .ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                Spacer(minLength: 4)
                SenseCopyButton(dict: dict, key: key, sense: s.n - 1)
                SenseSaveButton(item: SavedSense(key: key, sense: s.n - 1), store: store)
            }
            // a local word: the usual words its meaning comes from (看：某、牽手), each opening its entry
            if !s.see.isEmpty { links("看", s.see, T.olive, T.oliveEdge, T.oliveInk).padding(.leading, 18) }
            senseReadings(s)
            ForEach(Array(s.ex.enumerated()), id: \.offset) { _, e in
                ExampleBlock(dict: dict, ex: e, own: key, onWord: { tapped = DictKey(k: $0) })
                    .padding(.leading, 18)
            }
            if !s.syn.isEmpty || !s.ant.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    links("近", s.syn, T.blue, T.blueEdge, T.blueInk)
                    links("反", s.ant, T.rust, T.rustEdge, T.rustInk)
                }
                .padding(.leading, 18)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
        .senseBox(s.n)
    }

    /// places that read this meaning differently from the word (足「非常、很」: 臺南、高雄、金門 tsok)
    @ViewBuilder private func senseReadings(_ s: DictSense) -> some View {
        if let m = dict.raw.sdia?[key]?[String(s.n - 1)], !m.isEmpty {
            // with a place chosen: only that place; otherwise every place, those that say it the same way together
            let shown = place >= 0 ? m.filter { $0.key == String(place) } : m
            let groups = Dictionary(grouping: shown.keys.compactMap { Int($0) }.sorted(), by: { shown[String($0)] ?? "" })
            ForEach(groups.keys.sorted(), id: \.self) { codes in
                let ps = groups[codes] ?? []
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // yellow like 又: another reading, for this meaning
                    Chip(text: ps.map { $0 < dict.raw.places.count ? String(dict.raw.places[$0].prefix(2)) : "" }.joined(separator: "、"))
                    Text(dict.codes(codes, rom, ps.first ?? -1)).latFont(15).foregroundStyle(T.readingInk)
                    Text(dict.codes(codes, 3, ps.first ?? -1)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                    Text(tr("這個意思")).ffFont(.caption2).foregroundStyle(T.muted)
                }
                .padding(.leading, 18)
            }
        }
    }

    /// the short meanings, then each meaning with its example sentences, and the rest of the entry
    private var meaningsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            meaningsOverview
            ForEach(dict.senses(key), id: \.n) { s in sense(s) }
            if dict.senses(key).isEmpty { linkedMeanings }
            FoundSentences(key: key)
            // a single character: 說文解字 (when installed)
            if han.count == 1 { ShuowenBlock(ch: han) }
            if place >= 0, dict.senses(key).contains(where: { s in s.ex.contains { $0.count > 1 && dict.hasGuess($0[1], han: $0[0], place: place) } }) {
                GuessNote()
            }
            let wl = dict.wordLinks(key)
            if !wl.syn.isEmpty || !wl.ant.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    links("近", wl.syn, T.blue, T.blueEdge, T.blueInk)
                    links("反", wl.ant, T.rust, T.rustEdge, T.rustInk)
                }
            }
            // (names last: the least needed)
            namesRow
            // the words with this one in them, read the same way
            TwRelatedWords(dict: dict, key: key)
            // (where each part of the entry comes from: the very bottom)
            EntrySources(list: TwEnglish.sourceList(key), note: trs("「推測」：依規則推算"))
        }
    }

    /// each meaning's short 華語 (its first phrase), numbered as the meanings below
    private var zhShort: [(n: Int, t: String)] {
        let ss = dict.senses(key)
        let out = ss.compactMap { s -> (n: Int, t: String)? in
            var t = s.text.components(separatedBy: "\n").first ?? s.text
            if let r = t.range(of: "。") { t = String(t[..<r.lowerBound]) }
            t = t.trimmingCharacters(in: .whitespaces)
            if t.count > 28 { t = String(t.prefix(27)) + "…" }
            return t.isEmpty ? nil : (s.n, t)
        }
        if !out.isEmpty { return out }
        // (no meanings: the 華語 words the dictionary gives for it)
        return (dict.gl[key] ?? []).enumerated().map { (n: $0.offset + 1, t: $0.element.t) }
    }

    @ViewBuilder private var meaningsOverview: some View {
        let zh = zhShort
        let en = TwEnglish.meanings(key)
        // (each meaning, its English and its box have the same number: they light up together)
        let boxes = Set(dict.senses(key).map(\.n))
        let enTo = en.indices.map { i -> [Int] in
            let n = TwEnglish.numbers(key).map { $0.indices.contains(i) ? $0[i] : 0 } ?? i + 1
            return boxes.contains(n) ? [n] : []
        }
        let zhCol = VStack(alignment: .leading, spacing: 5) {
            ForEach(zh, id: \.n) { x in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Chip(text: "\(x.n)", fill: T.olive, edge: T.oliveEdge, ink: T.oliveInk).monospacedDigit()
                        .senseTap(boxes.contains(x.n) ? [x.n] : [])
                    SeeText(text: x.t, me: han, mandarin: true, openMandarin: { tappedZh = ZhKey(k: $0) },
                            find: { dict.seeKey($0) }, open: { tapped = DictKey(k: $0) })
                        .ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9)).textSelection(.enabled)
                }
                .senseLit(boxes.contains(x.n) ? [x.n] : [], T.oliveEdge, from: "z")
            }
            // (臺華共同詞 in the dictionary: written the same and meaning the same in 華語, a real 台語 word, not one
            // that came over from the 華語 side)
            if dict.raw.typ[key] == 1 {
                Text(tr("臺華共同詞")).ffFont(.caption).foregroundStyle(T.oliveInk)
            }
        }
        let enCol = VStack(alignment: .leading, spacing: 3) {
            // (each number in the colour of where its English is from, the same as the names at the bottom of the entry)
            ZhEnglishList(items: en, numbers: TwEnglish.numbers(key), sources: TwEnglish.sources(key), links: enTo, max: 12)
        }
        // (always two columns side by side, also on a phone: each column's label above it, so they have room)
        if !zh.isEmpty || !en.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                if !zh.isEmpty {
                    VStack(alignment: .leading, spacing: 6) { Chip(text: tr("華"), fill: T.fn, edge: T.fnEdge, ink: T.muted); zhCol }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !en.isEmpty {
                    VStack(alignment: .leading, spacing: 6) { Chip(text: tr("英"), fill: T.fn, edge: T.fnEdge, ink: T.muted); enCol }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .sourcesGoHere()
        }
    }

    /// a word with no meaning of its own, only listed as another word's 近義 / 反義 (光龐龐): those words with the
    /// meaning it's listed under
    @ViewBuilder private var linkedMeanings: some View {
        let back = dict.linkedFrom(key)
        if !back.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("辭典沒有另外解釋這個詞，只把它列做下面這些詞的近義詞或反義詞："))
                    .ffFont(.caption).foregroundStyle(T.muted)
                ForEach(Array(back.enumerated()), id: \.offset) { _, b in
                    let ss = dict.senses(b.key)
                    let s = ss.indices.contains(b.sense) ? ss[b.sense] : ss.first
                    VStack(alignment: .leading, spacing: 4) {
                        let head = HStack(spacing: 6) {
                            Chip(text: b.syn ? tr("近") : tr("反"), fill: b.syn ? T.blue : T.rust,
                                 edge: b.syn ? T.blueEdge : T.rustEdge, ink: b.syn ? T.blueInk : T.rustInk)
                            Text(Dict.hanOf(b.key)).ffFont(.headline).foregroundStyle(T.glyph)
                            Text(dict.wordText(b.key, rom, place)).latFont(15).foregroundStyle(T.readingInk)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(T.muted)
                        }
                        if let compareOpen {
                            Button { compareOpen(b.key) } label: { head }.tip("#詞條").buttonStyle(.fangPlain)
                        } else {
                            NavigationLink(value: DictKey(k: b.key)) { head }.tip("#詞條").buttonStyle(.fangPlain)
                        }
                        if let s {
                            Text((b.syn ? "" : trs("（反義）")) + s.text).ffFont(.body).foregroundStyle(T.glyph.opacity(0.9))
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
                }
            }
        }
    }

    @ViewBuilder private func links(_ name: String, _ keys: [String], _ fill: Color, _ edge: Color, _ ink: Color) -> some View {
        if !keys.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Chip(text: name, fill: fill, edge: edge, ink: ink)
                FlowLayout(spacing: 6) {
                    ForEach(keys, id: \.self) { k in
                        let chip = HStack(spacing: 4) {
                            Text(Dict.hanOf(k)).foregroundStyle(T.glyph)
                            Text(dict.wordText(k, rom, place)).latFont(13).foregroundStyle(ink)
                            // (a word only some places say: which)
                            if let ps = dict.raw.loc?[k], !ps.isEmpty {
                                Text(dict.placeNames(ps)).ffFont(.caption2).foregroundStyle(T.muted)
                            }
                        }
                        .ffFont(.subheadline)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(fill.opacity(0.5)))
                        // (單詞比較: opens in the second window, beside this one)
                        if let compareOpen {
                            Button { compareOpen(k) } label: { chip }.tip("#詞條").buttonStyle(.fangPlain)
                        } else {
                            NavigationLink(value: DictKey(k: k)) { chip }.tip("#詞條").buttonStyle(.fangPlain)
                        }
                    }
                }
            }
        }
    }
}

/// tags close together in a grid a few rows high: filled down, then across, each column as wide as its widest tag. More
/// columns than fit: another band of rows under them
struct TagGrid: Layout {
    var rows = 2
    /// as narrow as its widest tag when it's asked how wide it would like to be: it takes the room that's left
    var flex = false
    var spacing: CGFloat = 4
    private func frames(_ room: CGFloat, _ subviews: Subviews) -> (rects: [CGRect], size: CGSize) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = max(room, sizes.map(\.width).max() ?? 0)
        var rects: [CGRect] = [], x: CGFloat = 0, top: CGFloat = 0, band: CGFloat = 0, right: CGFloat = 0
        var i = 0
        while i < sizes.count {
            let column = Array(sizes[i..<min(i + max(rows, 1), sizes.count)])
            let w = column.map(\.width).max() ?? 0
            if x > 0 && x + w > width + 0.5 { top += band + spacing; x = 0; band = 0 }
            var y = top
            for s in column { rects.append(CGRect(x: x, y: y, width: w, height: s.height)); y += s.height + spacing }
            band = max(band, y - spacing - top)
            right = max(right, x + w)
            x += w + spacing
            i += column.count
        }
        return (rects, CGSize(width: right, height: sizes.isEmpty ? 0 : top + band))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        frames(proposal.width ?? (flex ? 0 : .infinity), subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, r) in zip(subviews, frames(bounds.width, subviews).rects) {
            s.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY), proposal: ProposedViewSize(r.size))
        }
    }
}

/// lays its children out in rows, wrapping like text
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat? = nil          // between rows (default: same as spacing)
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            // (one wider than the row: as wide as the row, wrapping inside)
            var sz = s.sizeThatFits(.unspecified)
            if sz.width > w { sz = s.sizeThatFits(ProposedViewSize(width: w, height: nil)) }
            if (x > 0 && x + sz.width > w + 0.5) || (s[FlowBreak.self] && (x > 0 || y > 0 || row > 0)) {
                x = 0; y += row + (lineSpacing ?? spacing); row = 0
            }
            x += sz.width + spacing; row = max(row, sz.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(maxX, w), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // wrap at the same width as when measuring (the bounds can be the narrower measured width), with a
        // little room for rounding: otherwise a row could wrap here but not when measured, and the last
        // line would hang over whatever comes below
        let maxX = bounds.minX + max(bounds.width, proposal.width ?? 0) + 0.5
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        let rowW = max(bounds.width, proposal.width ?? 0)
        for s in subviews {
            var sz = s.sizeThatFits(.unspecified)
            if sz.width > rowW { sz = s.sizeThatFits(ProposedViewSize(width: rowW, height: nil)) }
            if (x > bounds.minX && x + sz.width > maxX) || (s[FlowBreak.self] && (x > bounds.minX || y > bounds.minY || row > 0)) {
                x = bounds.minX; y += row + (lineSpacing ?? spacing); row = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; row = max(row, sz.height)
        }
    }
}

/// in a FlowLayout: this piece starts a new line
struct FlowBreak: LayoutValueKey { static let defaultValue = false }

/// words in a row that wrap like text; the tappable ones swell when pressed or under the pointer, and
/// (iPhone / iPad) holding a finger on them and sliding swells the word under it, letting go opens it
struct SwellWords: View {
    /// each piece: its text, whether it's tappable, whether it starts a new line
    let pieces: [(text: AttributedString, tap: Bool, newLine: Bool, mark: Int)]
    var lineSpacing: CGFloat = 0
    var vPad: CGFloat = 4
    /// room on each side of a word (例句的詞分開一點)
    var hPad: CGFloat = 0
    /// 歌詞 that follow the song: the word being sung swells (beatWhole: all of it is the line being sung, the bar's)
    var beat: LyricsBeat? = nil
    var beatWhole = false
    /// (the bar, set to 發光) the word being sung lights up instead of growing
    var beatGlow = false
    /// (歌詞: each word's reading right under it, smaller; nil where a piece has none)
    var ruby: [AttributedString?]? = nil
    var rubyFont: Font = .system(size: 12)
    /// (歌詞 with 英文翻譯 on: each line's English under it, in this text: the 漢字 side's, not the readings')
    var english = false
    /// (日語's sentences: each piece cut at its kanji, their readings over them; empty: none)
    var furigana: [[JaCell]]? = nil
    let onTap: (Int) -> Void
    @State private var frames: [Int: CGRect] = [:]
    /// which word is swollen: kept in its own object, so only the words notice when it changes
    /// (with @State here, every pointer move onto another word redrew the whole sentence)
    @StateObject private var sw = SwellState()
    @State private var space = UUID()
    /// (one part of a song in more than one language: the song's line its first line is)
    @Environment(\.lyricsLineOffset) private var lineOffset
    @Environment(\.lyricsEnglish) private var englishLines

    /// each piece's line (counting the lines with words) and where it is in it by length (0…1)
    private var beatMap: [(line: Int, f0: Double, f1: Double)] {
        guard beat != nil else { return [] }
        var groups: [[Int]] = [[]]
        for i in pieces.indices {
            if pieces[i].newLine && !groups[groups.count - 1].isEmpty { groups.append([]) }
            groups[groups.count - 1].append(i)
        }
        var map = Array(repeating: (line: -1, f0: 0.0, f1: 0.0), count: pieces.count)
        for (l, ids) in groups.enumerated() {
            // (every word's letters count, in the dictionary or not: a Swedish word it doesn't know is still sung)
            let lens = ids.map { i -> Double in
                Double(pieces[i].text.characters.filter { $0.isLetter || $0.isNumber }.count)
            }
            let total = max(1, lens.reduce(0, +))
            var acc = 0.0
            for (j, i) in ids.enumerated() {
                map[i] = (beatWhole ? -2 : l + lineOffset, acc / total, (acc + lens[j]) / total)
                acc += lens[j]
            }
        }
        return map
    }

    /// a piece's text, with its reading under it when there is one (歌詞)
    @ViewBuilder private func word(_ i: Int, _ t: AttributedString) -> some View {
        if let f = furigana, i < f.count {
            // (every piece as tall, so the line stays straight)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(f[i]) { c in
                    VStack(spacing: 0) {
                        Text(c.over ?? AttributedString(" ")).ffFont(.caption2).lineLimit(1).fixedSize()
                        Text(c.text)
                    }
                }
            }
            .toneGlow()
        } else if let r = ruby, i < r.count, let rt = r[i] {
            VStack(spacing: 0) {
                Text(t).toneGlow()
                Text(rt).font(rubyFont).lineLimit(1).fixedSize().environment(\.noToneGlow, true)
            }
        } else {
            Text(t).toneGlow()
        }
    }

    /// (英文翻譯: each line's last piece → the line, the English to go after it)
    private func englishAfter(_ bm: [(line: Int, f0: Double, f1: Double)]) -> [Int: Int] {
        guard english, englishLines != nil, beat != nil, !beatWhole, !bm.isEmpty else { return [:] }
        var out: [Int: Int] = [:]
        for i in pieces.indices where bm[i].line >= 0 && (i + 1 == pieces.count || bm[i + 1].line != bm[i].line) {
            out[i] = bm[i].line
        }
        return out
    }

    var body: some View {
        let bm = beatMap
        let after = englishAfter(bm)
        let flow = FlowLayout(spacing: 0, lineSpacing: lineSpacing) {
            ForEach(pieces.indices, id: \.self) { i in
                let p = pieces[i]
                Group {
                    if p.tap {
                        Button { if !sw.scrubbing { onTap(i) } } label: {
                            word(i, p.text).padding(.vertical, vPad).padding(.horizontal, hPad).contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    if p.mark == 1 { ToneStar().offset(y: 5) } else if p.mark == 2 { ToneStar(blue: true).offset(y: 5) }
                                }
                                .overlay(alignment: .top) {
                                    // (more than one reading: grey; a shaky guess: orange)
                                    if p.mark == 3 || p.mark == 4 {
                                        Circle().fill(p.mark == 4 ? Color.orange : T.muted).frame(width: 4, height: 4).offset(y: 1)
                                    }
                                }
                        }.tip("#句中的詞")
                        .buttonStyle(SwellButtonStyle())
                        // (no iPad pointer highlight: scrolling with a trackpad ran it on every word passing under the pointer)
                        .hoverEffectDisabled()
                        .swellHot(sw, i)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: WordFramesKey.self, value: [i: g.frame(in: .named(space))])
                        })
                    } else {
                        word(i, p.text).padding(.vertical, vPad).padding(.horizontal, hPad)
                    }
                }
                .modifier(BeatSwell(beat: beat ?? LyricsBeat.idle, line: bm.isEmpty ? -1 : bm[i].line,
                                    f0: bm.isEmpty ? 0 : bm[i].f0, f1: bm.isEmpty ? 0 : bm[i].f1, glow: beatGlow))
                .layoutValue(key: FlowBreak.self, value: p.newLine)
                // (英文翻譯: the line's English on a line of its own under it, plain, whatever the lyrics are read in)
                if let l = after[i], let en = englishLines, l < en.count, !en[l].isEmpty {
                    Text(en[l])
                        .font(.system(size: 15))
                        .italic()
                        .foregroundStyle(T.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1).padding(.bottom, 8)
                        .environment(\.noToneGlow, true)
                        .layoutValue(key: FlowBreak.self, value: true)
                }
            }
        }
        let tracked = flow
            .coordinateSpace(name: space)
            .onPreferenceChange(WordFramesKey.self) { frames = $0 }
            // one pointer tracker for the whole text, instead of one per word: with one per word, the Mac
            // checked every word on every mouse move (slow, and late to react)
            .onContinuousHover(coordinateSpace: .global) { sw.noteGlobal($0) }
            .onContinuousHover(coordinateSpace: .named(space)) { phase in
                // (only when the pointer itself moves: not while a trackpad scrolls the words under it)
                var hit: Int? = nil
                if case .active(let p) = phase, sw.pointerMoving { hit = frames.first { $0.value.contains(p) }?.key }
                if hit != sw.hover { sw.hover = hit }
            }
        #if targetEnvironment(macCatalyst)
        return tracked
        #else
        return tracked
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.3)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(space)))
                    .onChanged { v in
                        guard case .second(true, let drag) = v else { return }
                        if !sw.scrubbing { sw.scrubbing = true; Haptics.start() }
                        guard let drag else { return }
                        let hit = frames.first { $0.value.insetBy(dx: -4, dy: -2).contains(drag.location) }?.key
                        if hit != sw.scrub { sw.scrub = hit; if hit != nil { Haptics.tick() } }
                    }
                    .onEnded { _ in
                        let open = sw.scrub
                        sw.scrub = nil
                        if let open { onTap(open) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [sw] in sw.scrubbing = false }
                    }
            )
        #endif
    }
}

// MARK: - 華語 → 台語

struct LookupResult: Sendable {
    var exact: [String] = []
    var taigi: [String] = []         // words for a 台語 spelling (羅馬字 / 方音)
    var contains: [String] = []      // 台語 words that contain the 漢字
    var pattern: [String] = []       // 台語 words matching a * / ? pattern
    var patternZh: [String] = []     // 台語 words for 華語 words matching it
    var isPattern = false
    var gloss: [String] = []
    /// 華語 近義詞 of it (幫忙 → 幫助): the 台語 words for them, and the words whose 華語 meaning is one of them
    var synonyms: [String] = []
    var synWords: [String] = []
    var defs: [String] = []
    var places: [(zh: String, rows: [(han: String, codes: String, places: [Int])])] = []
    var tones: [String] = []                  // words with a tone pattern (4-5)
    var toneNote: String? = nil               // why a tone search found nothing (tone 6 in 通行)
    var sentences: [Dict.SentenceHit] = []    // example sentences that use the 台語 word(s) found
    var sentenceWords: [String] = []          // …those words (漢字), for the title
    /// several words searched at once (陰謀論 → 陰謀, 論; or 陰謀 論): each word and what it finds
    var parts: [String] = []
    var partResults: [LookupResult] = []
    /// 結合鑲嵌: the expression (not a word of the dictionary) taken apart, its parts above
    var interleave: Interleave.Split? = nil
    /// words whose English (Wiktionary) has the word: added after the rest, which stay as they are
    var english: [String] = []
    /// only your own words found, nothing of the dictionary's (Gemini is asked too)
    var onlyOwn = false
    var empty: Bool { english.isEmpty && parts.isEmpty && tones.isEmpty && taigi.isEmpty && contains.isEmpty && pattern.isEmpty && patternZh.isEmpty && exact.isEmpty && gloss.isEmpty && synonyms.isEmpty && defs.isEmpty && places.isEmpty }
}

/// 設定 → 詞典 → 搜尋結果的順序: 標準 (as the search gives them), or 自己排: up to three things to sort by, the first
/// one first
enum SearchOrder {
    static let key = "searchOrder"
    /// (id, name): what search results can be sorted by
    static let all: [(id: String, name: String)] = [
        ("freq", "常用的詞先"), ("exact", "和查的詞一模一樣的先"), ("place", "方言的講法先（選的腔口）"),
        ("short", "字少的先"), ("level", "HSK／TOCFL 等級低的先"),
    ]
    /// those that mean something for a language: word lists are only 華語's, 腔口 only 台語's
    static func usable(_ id: String, _ lang: Int) -> Bool { id == "level" ? lang == 1 : id == "place" ? lang == 0 : true }
    /// (the 台語 deck's order, set before a search: 常用的詞先)
    nonisolated(unsafe) static var twRank: [String: Int] = [:]
    static var chosen: [String] {
        (UserDefaults.standard.string(forKey: key) ?? "").split(separator: ",").map(String.init).filter { id in all.contains { $0.id == id } }
    }
    static func sort<T>(_ xs: [T], _ keys: [String], _ metric: (String, T) -> Double) -> [T] {
        guard !keys.isEmpty, xs.count > 1 else { return xs }
        return xs.enumerated().sorted { a, b in
            for k in keys {
                let x = metric(k, a.element), y = metric(k, b.element)
                if x != y { return x < y }
            }
            return a.offset < b.offset
        }.map(\.element)
    }
    /// how common a 台語 word is, as a number that grows as it gets rarer: from the 台語 deck's order (the words
    /// counted in real text), else from how common its characters are
    static func rarity(_ d: Dict, _ k: String) -> Double {
        if let n = twRank[k] { return log2(Double(n) + 2) }
        let cs = Array(Dict.hanOf(k))
        let f = cs.isEmpty ? 0 : cs.reduce(0) { $0 + (d.raw.freq[String($1)] ?? 0) } / Double(cs.count)
        return 15 + max(0, 12 - f) * 0.4
    }

    /// the core order (smaller first). Two groups:
    /// 1. the word written exactly as searched, and words whose meaning *is* the search word (食 = 吃。, 媠 = 漂亮的。):
    ///    by how common they are (the exact word with a head start, so a rare literary 說 sueh doesn't beat 講)
    /// 2. the rest, found inside a meaning: how common, plus a penalty for the meaning's length, more when the search
    ///    word is only part of a longer phrase (第一人稱單數) than when it's one of a short list (很、非常) or a short
    ///    word (吃喝), and a little for each later meaning
    static func core(_ d: Dict, _ k: String, q: String) -> Double {
        let r = rarity(d, k)
        if Dict.hanOf(k) == q { return 100 + r - 2 }
        func trim(_ x: String) -> String {
            var t = x.trimmingCharacters(in: CharacterSet(charactersIn: "「」『』 "))
            if t.count > 1, let l = t.last, l == "的" || l == "地" { t.removeLast() }
            return t
        }
        var best: Double?
        for (i, sense) in d.senses(k).enumerated() {
            let text = sense.text.components(separatedBy: "\n").first ?? sense.text
            guard text.contains(q) else { continue }
            var body = text
            while let l = body.last, l == "。" { body.removeLast() }
            body = trim(body)
            let parts = body.components(separatedBy: CharacterSet(charactersIn: "、，,；;。：:")).map(trim).filter { !$0.isEmpty }
            let score: Double
            if body == q || parts == [q] {
                score = 100 + r + 0.6 * Double(i)
            } else {
                let item = parts.filter { $0.contains(q) }.min { $0.count < $1.count } ?? body
                var pen = item == q ? 0 : (item.count <= q.count + 1 ? 1.5 : 6)
                if !(parts.count <= 4 && parts.allSatisfy { $0.count <= 4 }) { pen += 1 }
                score = 200 + r + 0.15 * Double(text.count) + pen + 0.6 * Double(i)
            }
            if best == nil || score < best! { best = score }
        }
        return best ?? (200 + r + 9)
    }

    /// 台語: a word's value for one of them (smaller first)
    static func metric(_ d: Dict, _ k: String, _ key: String, q: String, place: Int) -> Double {
        let han = Dict.hanOf(key)
        switch k {
        case "freq":
            // (the 台語 deck's order, how common a word is; else its characters')
            return rarity(d, key)
        case "exact":
            if han == q { return 0 }
            return (d.gl[key] ?? []).contains { $0.t == q } ? 0 : 1
        case "place":
            // (通行: the words only some places say, 方言詞, last)
            guard place >= 0 else { return d.raw.loc?[key] != nil ? 1 : 0 }
            if let ps = d.raw.loc?[key] { return ps.contains(place) ? 0 : 2 }
            return d.isStated(key, place) ? 0.5 : 1
        case "short": return Double(han.count)
        default: return 0
        }
    }
}

/// 華語's 近義詞 (教育部《重編國語辭典修訂本》): 幫忙 → 幫助、協助. The 台語 search uses them: a 台語 word may be explained
/// with another 華語 word of the same meaning than the one searched. Both ways: the word's own 近義詞, and the words
/// that have it as theirs.
enum ZhSynonyms {
    /// the 華語 dictionary, once it's read (Store); kept when 粵語 / 客語 is read after it
    nonisolated(unsafe) static var dict: ZhDict?
    nonisolated(unsafe) private static var rev: (n: Int, map: [String: [String]])?
    private static let lock = NSLock()
    static func of(_ q: String) -> [String] {
        guard let d = dict, d.lang == 1 else { return [] }
        lock.lock(); defer { lock.unlock() }
        var out: [String] = []
        for i in d.byHan[q] ?? [] { for s in d.entries[i].syn where s != q && !out.contains(s) { out.append(s) } }
        if rev?.n != d.entries.count {
            var m: [String: [String]] = [:]
            for e in d.entries { for s in e.syn where !(m[s]?.contains(e.h) ?? false) { m[s, default: []].append(e.h) } }
            rev = (d.entries.count, m)
        }
        for h in rev?.map[q] ?? [] where h != q && !out.contains(h) { out.append(h) }
        return Array(out.prefix(12))
    }
}

enum Lookup {
    /// * = one or more characters, ? = exactly one: 人* (starts with 人), *人 (ends with 人), *人* (人 in the middle), 一?一? …
    static func wildcard(_ d: Dict, _ q: String) -> LookupResult {
        var r = LookupResult()
        r.isPattern = true
        var pat = "^"
        for ch in q {
            switch ch {
            case "*", "＊": pat += ".+"
            case "?", "？": pat += "."
            default: pat += NSRegularExpression.escapedPattern(for: String(ch))
            }
        }
        pat += "$"
        guard let re = try? NSRegularExpression(pattern: pat) else { return r }
        func hit(_ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
        func rank(_ k: String) -> (Int, Double) { (Dict.hanOf(k).count, -d.score(Dict.hanOf(k), Dict.codesOf(k))) }
        // 台語 words
        var keys: [String] = []
        for (h, cs) in d.hanMap where hit(h) {
            for c in cs {
                let k = h + "\t" + c
                if d.baseKeys.contains(k) || d.isUser(k) { keys.append(k) }
            }
        }
        r.pattern = d.withLocal(Array(keys.sorted { rank($0) < rank($1) }.prefix(300)))
        // 華語 words that match → their 台語 words
        let seen = Set(r.pattern)
        var zh: [String] = []
        for (t, ks) in d.termIndex where hit(t) { zh += ks.filter { !seen.contains($0) } }
        r.patternZh = Array(Set(zh).sorted { rank($0) < rank($1) }.prefix(100))
        return r
    }

    /// words for a 台語 spelling: 皓羅, 台羅, 白話字 (with or without tones; syllables split by space or -) or 方音
    static func taigi(_ d: Dict, _ q: String) -> [String] {
        var keys: [String] = [], seen = Set<String>()
        func add(_ h: String, _ codes: [String]) {
            guard let k = d.keyOf(Opt(han: h, codes: codes)), d.raw.defs.m[k] != nil || d.baseKeys.contains(k) || d.isUser(k) else { return }
            if seen.insert(k).inserted { keys.append(k) }
        }
        if q.unicodeScalars.contains(where: { ConvertEngine.isZy($0.value) }) {
            // 方音: read it like the converter does
            let res = ConvertEngine(dict: d).convert(q)
            for it in res.items where it.isWord { for o in it.opts { if let h = o.han, let c = o.codes { add(h, c) } } }
        } else {
            let toks = q.precomposedStringWithCanonicalMapping
                .split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "‑" || $0 == "　" }).map(String.init)
            var lists: [[String]] = []
            for t in toks {
                var c = Set<String>()
                let low = t.lowercased()
                c.formUnion(d.latRev[low] ?? [])
                if let rk = ConvertEngine.romKey(t) {
                    c.formUnion(d.tlRev[rk] ?? []); c.formUnion(d.pojRev[rk] ?? [])
                }
                let toned = t.decomposedStringWithCanonicalMapping.unicodeScalars.contains {
                    ((0x300...0x36F).contains($0.value) && $0.value != 0x358) || ("1"..."9").contains(Character($0))
                }
                if !toned { c.formUnion(d.plainRev[Dict.plainKey(t)] ?? []) }
                if c.isEmpty { return [] }
                lists.append(Array(c))
            }
            func combos(_ ls: ArraySlice<[String]>) -> [[String]] {
                var acc: [[String]] = [[]]
                for l in ls {
                    var next: [[String]] = []
                    outer: for a in acc { for x in l { next.append(a + [x]); if next.count >= 400 { break outer } } }
                    acc = next
                }
                return acc
            }
            for cs in combos(lists[...]) { for h in d.codeMap[cs.joined(separator: " ")] ?? [] { add(h, cs) } }
            // not one word: the words it's made of, longest first from the left
            if keys.isEmpty && lists.count > 1 {
                var i = 0
                while i < lists.count {
                    var step = 1
                    for L in stride(from: lists.count - i, through: 1, by: -1) {
                        var hit = false
                        for cs in combos(lists[i..<i + L]) {
                            for h in d.codeMap[cs.joined(separator: " ")] ?? [] { add(h, cs); hit = true }
                        }
                        if hit { step = L; break }
                    }
                    i += step
                }
                return keys
            }
        }
        return Array(keys.sorted { d.score(Dict.hanOf($0), Dict.codesOf($0)) > d.score(Dict.hanOf($1), Dict.codesOf($1)) }.prefix(120))
    }

    /// the search, its lists in the order chosen in 設定 → 詞典 → 搜尋結果的順序 (標準: as they come)
    /// 各地講法: each comparison (詞彙比較: a 華語 meaning) with the words the places say for it (the first six)
    static func placeGroups(_ hits: [CmpEntry]) -> [(zh: String, rows: [(han: String, codes: String, places: [Int])])] {
        var out: [(zh: String, rows: [(han: String, codes: String, places: [Int])])] = []
        for e in hits.prefix(6) {
            var order: [String] = []
            var by: [String: [Int]] = [:]
            for row in e.rows {
                let k = row.han + "\t" + row.codes
                if by[k] == nil { order.append(k) }
                by[k, default: []].append(row.place)
            }
            out.append((zh: e.zh, rows: order.map { (han: Dict.hanOf($0), codes: Dict.codesOf($0), places: by[$0]!) }))
        }
        return out
    }

    /// your own words (自訂) whose word or meaning has the search: listed first, so a word you added always shows
    /// (light: only the words themselves, for a word of a longer search)
    static func run(_ d: Dict, _ q1: String, place: Int = -1, split: Bool = true, light: Bool = false) -> LookupResult {
        let q0 = Segmenter.tidy(q1)
        var r = runSorted(d, q0, place: place, split: split, light: light)
        // (是嗎？: no word like that, so the ? was a question mark)
        if r.isPattern, r.empty, Segmenter.endsAsking(q0) {
            let b = Segmenter.bare(q0)
            if !b.isEmpty, !Segmenter.isPattern(b) { return run(d, b, place: place, split: split, light: light) }
        }
        let q = q0
        guard !q.isEmpty, !r.isPattern, q.range(of: #"^[0-9\s-]+$"#, options: .regularExpression) == nil else { return r }
        let low = q.lowercased()
        let own = d.userKeys.filter { k in
            Dict.hanOf(k).contains(q) || (d.userInfo[k]?.first?.lowercased().contains(low) ?? false)
        }.sorted()
        // (one found already stays in its place; the others go first among the words found)
        let shown = Set(r.exact + r.taigi + r.contains + r.gloss + r.synonyms + r.defs + r.english + r.tones)
        let rest = own.filter { !shown.contains($0) }
        if !rest.isEmpty { r.exact = rest + r.exact }
        let all = r.exact + r.taigi + r.contains + r.gloss + r.synonyms + r.defs + r.english + r.tones
        r.onlyOwn = !all.isEmpty && r.parts.isEmpty && r.places.isEmpty && all.allSatisfy { d.isUser($0) }
        return r
    }

    private static func runSorted(_ d: Dict, _ q0: String, place: Int = -1, split: Bool = true, light: Bool = false) -> LookupResult {
        var r = run0(d, q0, place: place, split: split, light: light)
        // the core order of the words found by their meaning: (1) the more common, the higher; (2) the longer the
        // meaning that matched, the lower (人: the word 人 itself first, not 影 or 幹 because a meaning of theirs
        // begins with 人、…)
        let q1 = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        let core: (String) -> Double = { k in SearchOrder.core(d, k, q: q1) }
        let cs: ([String]) -> [String] = { SearchOrder.sort($0, ["c"]) { _, k in core(k) } }
        r.exact = cs(r.exact); r.gloss = cs(r.gloss); r.synonyms = cs(r.synonyms); r.defs = cs(r.defs)
        // 方言詞 (words only some places say): below the others; with a 腔口 on, that place's own ones first
        let local: (String) -> Double = { k in
            guard let ps = d.raw.loc?[k] else { return 0 }
            return place >= 0 && ps.contains(place) ? -1 : 1
        }
        let dl: ([String]) -> [String] = { SearchOrder.sort($0, ["d"]) { _, k in local(k) } }
        r.exact = dl(r.exact); r.taigi = dl(r.taigi); r.contains = dl(r.contains); r.gloss = dl(r.gloss)
        r.synonyms = dl(r.synonyms); r.english = dl(r.english); r.tones = dl(r.tones); r.defs = dl(r.defs)
        let keys = SearchOrder.chosen.filter { SearchOrder.usable($0, 0) }
        guard !keys.isEmpty else { return r }
        let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        let m: (String, String) -> Double = { k, key in SearchOrder.metric(d, k, key, q: q, place: place) }
        r.exact = SearchOrder.sort(r.exact, keys, m); r.taigi = SearchOrder.sort(r.taigi, keys, m)
        r.contains = SearchOrder.sort(r.contains, keys, m); r.gloss = SearchOrder.sort(r.gloss, keys, m)
        r.synonyms = SearchOrder.sort(r.synonyms, keys, m); r.synWords = SearchOrder.sort(r.synWords, keys, m)
        r.defs = SearchOrder.sort(r.defs, keys, m); 
        // (English: in the order of how common they are already, better than by that alone)
        r.english = SearchOrder.sort(r.english, keys.filter { $0 != "freq" }, m)
        r.tones = SearchOrder.sort(r.tones, keys, m)
        return r
    }

    private static func run0(_ d: Dict, _ q0: String, place: Int = -1, split: Bool = true, light: Bool = false) -> LookupResult {
        let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        var r = LookupResult()
        guard !q.isEmpty else { return r }
        if Segmenter.isPattern(q) { return wildcard(d, q) }
        // a tone pattern: 4-5, 45, 4 5 (1–8 syllables)
        if q.range(of: #"^[1-9](?:[-\s]?[1-9]){0,7}$"#, options: .regularExpression) != nil {
            let ts = q.filter { $0.isNumber }.compactMap { $0.wholeNumberValue }
            r.tones = toneSearch(d, ts, place: place)
            if r.tones.isEmpty && ts.contains(6) {
                r.toneNote = place < 0
                    ? trs("通行讀音沒有第 6 聲。先在上方選一個有第 6 聲的腔口（例如鹿港），再查一次。")
                    : trs("這個腔口找不到這個聲調組合的詞。第 6 聲只有部分腔口有（例如鹿港）。")
            }
            return r
        }
        let known: (String) -> Bool = { d.termIndex[$0] != nil || d.hanMap[$0] != nil }
        if q.unicodeScalars.contains(where: { ConvertEngine.isZy($0.value) || ConvertEngine.isLatinLetter($0.value) }) {
            // (漢字 and letters together: each word on its own)
            if split, let ps = Segmenter.parts(q, isWord: known) {
                r.parts = ps
                r.partResults = ps.map { run(d, $0, place: place, split: false, light: true) }
                return r
            }
            r.taigi = d.withLocal(taigi(d, Segmenter.words(q).joined(separator: " ")))
            if light { return r }
            addSentences(d, &r, r.taigi)
            // 各地講法 (詞彙比較) by a spelling too: the comparisons the words found are in (the first few words)
            let want = Array(r.taigi.prefix(12))
            let wantKeys = Set(want), wantHan = Set(want.map { Dict.hanOf($0) })
            let direct = d.raw.cmp.filter { e in e.rows.contains { wantKeys.contains($0.han + "\t" + $0.codes) } }
            let byHan = d.raw.cmp.filter { e in !e.rows.contains { wantKeys.contains($0.han + "\t" + $0.codes) } && e.rows.contains { wantHan.contains($0.han) } }
            r.places = placeGroups(direct + byHan)
            // (letters: maybe English too; a section of its own, after the 台語 results)
            if !q.unicodeScalars.contains(where: { ConvertEngine.isZy($0.value) }) {
                let seen = Set(r.taigi)
                r.english = TwEnglish.search(q, in: d).filter { !seen.contains($0) }
            }
            return r
        }
        var seen = Set<String>()
        func add(_ k: String, _ list: inout [String]) { if seen.insert(k).inserted { list.append(k) } }
        // the 華語 word itself, then words written the same in 台語
        for k in d.termIndex[q] ?? [] { add(k, &r.exact) }
        for c in d.hanMap[q] ?? [] {
            let k = q + "\t" + c
            add(d.baseKeys.contains(k) ? k : (d.keyOf(Opt(han: q, codes: c.split(separator: " ").map(String.init))) ?? k), &r.exact)
        }
        if light { r.exact = d.withLocal(r.exact); return r }
        // 台語 words written with it
        if q.unicodeScalars.allSatisfy({ ConvertEngine.isHan($0.value) }) {
            var c: [String] = []
            for (h, cs) in d.hanMap where h != q && h.contains(q) {
                for code in cs { let k = h + "\t" + code; if (d.baseKeys.contains(k) || d.isUser(k)) && !seen.contains(k) { c.append(k) } }
            }
            func crank(_ k: String) -> (Int, Double) { (Dict.hanOf(k).count, -d.score(Dict.hanOf(k), Dict.codesOf(k))) }
            r.contains = Array(c.sorted { crank($0) < crank($1) }.prefix(80))
            seen.formUnion(r.contains)
        }
        // 華語 glosses that contain it
        var g: [String] = []
        for (k, arr) in d.gl where !seen.contains(k) && arr.contains(where: { $0.t != q && $0.t.contains(q) }) { g.append(k) }
        func rank(_ k: String) -> Double { d.score(Dict.hanOf(k), Dict.codesOf(k)) - 0.15 * Double(Dict.hanOf(k).count) }
        r.gloss = Array(g.sorted { rank($0) > rank($1) }.prefix(60))
        seen.formUnion(r.gloss)
        // 華語 近義詞 (幫忙 → 幫助、協助): a 台語 word may be explained with another 華語 word of the same meaning
        if q.unicodeScalars.allSatisfy({ ConvertEngine.isHan($0.value) }) {
            let syns = ZhSynonyms.of(q)
            if !syns.isEmpty {
                let set = Set(syns)
                var sk: [String] = [], used: [String] = []
                for s in syns {
                    for k in d.termIndex[s] ?? [] where seen.insert(k).inserted { sk.append(k); if !used.contains(s) { used.append(s) } }
                }
                var sg: [(String, String)] = []
                for (k, arr) in d.gl where !seen.contains(k) {
                    if let t = arr.first(where: { set.contains($0.t) })?.t { sg.append((k, t)) }
                }
                for (k, t) in sg.sorted(by: { rank($0.0) > rank($1.0) }).prefix(60) {
                    seen.insert(k); sk.append(k); if !used.contains(t) { used.append(t) }
                }
                r.synonyms = sk
                r.synWords = syns.filter { used.contains($0) }
            }
        }
        // meanings that mention it
        var m: [String] = []
        let withText = d.raw.defs.t.indices(containing: q)
        for (k, i) in d.raw.defs.m where !seen.contains(k) && withText.contains(i) { m.append(k) }
        r.defs = Array(m.sorted { rank($0) > rank($1) }.prefix(60))
        // 各地講法
        var hits = d.raw.cmp.filter { $0.zh == q }
        if hits.count < 6 { hits += d.raw.cmp.filter { $0.zh != q && $0.zh.contains(q) }.prefix(6 - hits.count) }
        r.places = placeGroups(hits)
        // (each 方言詞 right after the usual word it points to: 臭柿仔 → 柑仔得 金門)
        r.exact = d.withLocal(r.exact)
        let shown = Set(r.exact)
        r.contains = d.withLocal(r.contains).filter { !shown.contains($0) }
        r.gloss = d.withLocal(r.gloss).filter { !shown.contains($0) && !r.contains.contains($0) }
        r.synonyms = d.withLocal(r.synonyms).filter { !shown.contains($0) && !r.contains.contains($0) && !r.gloss.contains($0) }
        addSentences(d, &r, r.exact)
        // not one word: the words it's made of, each searched on its own
        // (結合鑲嵌 the dictionary doesn't have: 憑心藉筆 → 憑藉 + 心 + 筆, before the words one after another)
        let woven = split && r.exact.isEmpty && d.hanMap[q] == nil ? Interleave.split(q, isWord: { d.hanMap[$0] != nil }) : nil
        if split, r.exact.isEmpty, let ps = woven?.parts ?? Segmenter.parts(q, isWord: known) {
            r.parts = ps
            r.interleave = woven
            r.partResults = ps.map { run(d, $0, place: place, split: false, light: true) }
        }
        return r
    }

    /// words whose syllables have exactly these tones (as written in the dictionary), most common first
    /// words whose syllables have these tones, in the chosen place's readings (so tone 6 is found
    /// where the place has it, e.g. 鹿港)
    static func toneSearch(_ d: Dict, _ tones: [Int], place: Int = -1) -> [String] {
        var out: [(k: String, s: Double)] = []
        for w in d.raw.words where w.count == 2 {
            let cs = (place >= 0 ? d.codesFor(w[0] + "\t" + w[1], place) : w[1]).split(separator: " ")
            guard cs.count == tones.count, w[0].count == tones.count else { continue }
            if zip(cs, tones).allSatisfy({ $0.0.last?.wholeNumberValue == $0.1 }) {
                out.append((w[0] + "\t" + w[1], d.score(w[0], w[1])))
            }
        }
        return out.sorted { $0.s > $1.s }.prefix(1000).map { $0.k }
    }

    /// 台語句子裡有「…」: example sentences using the 台語 word(s) found (the first few)
    static func addSentences(_ d: Dict, _ r: inout LookupResult, _ keys: [String]) {
        var ks: [String] = []
        for k in keys where !ks.contains(k) { ks.append(k) }
        ks = Array(ks.prefix(6))
        r.sentences = d.sentences(with: ks)
        var hs: [String] = []
        for k in ks where r.sentences.contains(where: { $0.word == k }) {
            let h = Dict.hanOf(k)
            if !hs.contains(h) { hs.append(h) }
        }
        r.sentenceWords = hs
    }
}

struct LookupPane: View {
    @FocusState private var typing: Bool
    /// the card under the tiles: where the tiles are on the screen
    @State private var tilesBox = TilesBox()
    let dict: Dict
    @EnvironmentObject var store: Store
    @AppStorage("lookupQuery") private var query = ""
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(SearchOrder.key) private var searchOrder = ""
    @State private var result = LookupResult()
    /// what `result` was searched for ("找不到" only once the search for what's typed has finished)
    @State private var searched = ""
    @State private var task: Task<Void, Never>?
    /// several words searched: the one whose 更多 is shown (nil = the whole search)
    @State private var picked: Int?
    /// …and everything found for it (searched once it's picked)
    @State private var pickedMore: LookupResult?
    /// a word Gemini gave, being saved as your own (自訂)
    @State private var addOwn: GeminiOwnItem?
    /// the 台語 words for each word Gemini gave (looked up before they're shown)
    @State private var geminiKeys = GeminiKeys()
    final class GeminiKeys: @unchecked Sendable { var m: [String: [String]] = [:] }

    /// a word Gemini gave: its 台語 words as the list shows them (nil: none, shown as a button that searches it)
    private func geminiRow(_ w: String) -> AnyView? {
        guard let ks = geminiKeys.m[w], !ks.isEmpty else { return nil }
        return AnyView(ForEach(ks, id: \.self) { k in
            EntryLink(value: DictKey(k: k)) { DictRow(dict: dict, key: k) }
        })
    }

    /// 部首查字, 依詞類列出, 單詞比較, 日語借詞, (a 腔口 chosen: its own words,) 依常用度列出
    private var placeholder: String { tr("台語、華語、英文或羅馬字") }
    private var help: String { tr("可以查華語、台語漢字、皓羅／台羅／白話字（聲調可以不打，例如 tsiah png）、方音或英文（eat）。\n往右滑一個詞加到「不熟」，往左滑收藏。\n* 代表一個以上的字，? 代表剛好一個字：\n人* → 人開頭的詞　*仔 → 仔結尾　*水* → 水在中間　?仔 → 兩個字、仔結尾\n打聲調數字找聲調組合：4-5、2 2、817…") }
    /// (the page as it looks, kept for LookupWaiting)
    private var look: LookupLook {
        var t: [LookupLook.Tile] = [.init(icon: "square.grid.3x3", title: trs("部首查字")), .init(icon: "list.bullet.indent", title: trs("依詞類列出")),
                                    .init(icon: "rectangle.split.2x1", title: trs("單詞比較")), .init(icon: "globe.asia.australia", title: trs("日語借詞"))]
        if place >= 0, place < dict.raw.places.count {
            t.append(.init(icon: "mappin.and.ellipse", title: PlaceWordsPage.title(dict, place), count: PlaceWordsPage.words(dict, place).count, cap: 1_000_000))
        }
        t.append(.init(icon: FrequencyRing.icon, title: trs("依常用度列出")))
        return LookupLook(placeholder: placeholder, help: help, tiles: t)
    }

    private var tiles: [AnyView] {
        var t: [AnyView] = [
            AnyView(NavigationLink {
                RadicalPage(isChar: { dict.hanMap[$0] != nil }) { query += $0 }
            } label: { TileLabel(icon: "square.grid.3x3", title: trs("部首查字")) }.tip("部首查字").buttonStyle(.fangPlain)),
            AnyView(NavigationLink(value: MoreRoute.classes) { TileLabel(icon: "list.bullet.indent", title: trs("依詞類列出")) }.tip("依詞類列出").buttonStyle(.fangPlain)),
            AnyView(NavigationLink(value: MoreRoute.compare) { TileLabel(icon: "rectangle.split.2x1", title: trs("單詞比較")) }.tip("單詞比較").buttonStyle(.fangPlain)),
            AnyView(NavigationLink(value: MoreRoute.japanese) { TileLabel(icon: "globe.asia.australia", title: trs("日語借詞")) }.tip("日語借詞").buttonStyle(.fangPlain)),
        ]
        // (with a 腔口 chosen: the words that place uses and (almost) no other does: 鹿港偏好用詞)
        if place >= 0, place < dict.raw.places.count {
            t.append(AnyView(NavigationLink(value: MoreRoute.placeWords(place)) {
                TileLabel(icon: "mappin.and.ellipse", title: PlaceWordsPage.title(dict, place),
                          count: PlaceWordsPage.words(dict, place).count, cap: 1_000_000)
            }.tip("#在地詞").buttonStyle(.fangPlain)))
        }
        // 依常用度列出: the words by how common they are (the 台語 cards' order)
        t.append(AnyView(NavigationLink(value: TwFreqRef()) {
            TileLabel(icon: FrequencyRing.icon, title: trs("依常用度列出"))
        }.tip("依常用度列出").buttonStyle(.fangPlain)))
        return t
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    TextField(placeholder, text: $query)
                        .focused($typing)
                        .scaledFont(18)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .clearButton($query)
                    if query.isEmpty {
                        LookupHistoryButton(lang: 0, has: { dict.gl[$0] != nil || dict.defText($0) != nil || dict.isUser($0) },
                                            pages: TwHistoryPages(dict: dict)) { k in
                            NavigationLink(value: DictKey(k: k)) { DictRow(dict: dict, key: k) }.tip("#詞條")
                        }
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
            // the tiles (as a header: a row's rounded corners would cut them off)
            Section {
            } header: {
                TileGrid(tiles: tiles)
                .padding(.vertical, 4)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tilesBox.frame = $0 }
                .textCase(nil)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            if !query.isEmpty && result.empty && searched == query {
                Text(tr("找不到「\(query)」")).foregroundStyle(T.muted).listRowBackground(Color.clear)
            }
            if result.isPattern {
                group(tr("台語詞「\(query)」（\(result.pattern.count == 300 ? "300+" : String(result.pattern.count))）"), result.pattern)
                group(tr("華語「\(query)」的台語講法"), result.patternZh)
            }
            if !result.tones.isEmpty {
                group(tr("聲調「\(query.filter { $0.isNumber }.map(String.init).joined(separator: "-"))」（\(result.tones.count >= 1000 ? "1000+" : String(result.tones.count))）"), result.tones)
            }
            if let note = result.toneNote {
                Text(note).ffFont(.footnote).foregroundStyle(T.muted).listRowBackground(Color.clear)
            }
            group(tr("台語「\(query)」"), result.taigi)
            group(trs("台語講法"), result.exact)
            // (華語 近義詞: 幫忙 → the 台語 words explained as 幫助)
            if !result.synonyms.isEmpty {
                group(tr("華語近義詞「\(result.synWords.prefix(4).joined(separator: "、"))」"), result.synonyms)
            }
            KeyListSection(dict: dict, title: tr("英文「\(query)」"), keys: result.english, englishQuery: query)
            if let s = result.interleave {
                Section(tr("結合鑲嵌")) { InterleaveBlock(word: query, split: s) }
                    .listRowBackground(T.fn.opacity(0.7))
            }
            if !result.parts.isEmpty {
                ForEach(Array(result.parts.enumerated()), id: \.offset) { i, w in
                    let pr = result.partResults[i]
                    let ks = pr.exact + pr.taigi.filter { !pr.exact.contains($0) }
                    if ks.isEmpty { NoSuchWord(word: w) } else { group("「\(w)」", ks) }
                }
                // which word 更多 is for
                Section {
                } header: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("相關的詞")).ffFont(.footnote).foregroundStyle(T.muted).padding(.leading, 16)
                        WordPickRow(words: result.parts, picked: $picked)
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
            }
            if let i = picked, i < result.parts.count {
                if let m = pickedMore { more(m, result.parts[i]) }
            } else {
                more(result, query)
            }
            // (nothing found, or only your own words: what Gemini thinks was meant, when it's turned on; tap one to search it),
            // after everything found
            if !query.isEmpty && (result.empty || result.onlyOwn) && searched == query {
                // (each word Gemini gives looked up in the background: its 台語 words listed right away)
                GeminiSuggestSection(query: query, lang: 0, search: { query = $0 }, row: { geminiRow($0) },
                                     addOwn: { addOwn = GeminiOwnItem(word: $0, meaning: query) },
                                     prefetch: { words in
                                         let d = dict, pl = place
                                         let m = await Task.detached(priority: .userInitiated) { () -> [String: [String]] in
                                             var out: [String: [String]] = [:]
                                             for w in words {
                                                 let r = Lookup.run(d, w, place: pl)
                                                 var seen = Set<String>()
                                                 out[w] = Array((r.taigi + r.exact).filter { seen.insert($0).inserted }.prefix(3))
                                             }
                                             return out
                                         }.value
                                         geminiKeys.m.merge(m) { _, new in new }
                                     })
            }
        }
        // nothing searched: a new word to swipe, in the room left under the tiles and above the tab bar (over the
        // list, not in it: so it's never bigger than the screen, and its squares fly over the whole page)
        .overlay { if query.isEmpty { HomeCardArea(box: tilesBox) } }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            search()
            // (typed in while the dictionary was read: the keyboard stays, in this box now)
            if LookupFocus.take() { Task { @MainActor in typing = true } }
            // (how the page looks, kept: shown at once the next time the app opens, while the dictionary is read)
            LookupLook.save(look)
            // build the sentence index ahead of the first search (台語句子裡有「…」)
            let d = dict
            Task.detached(priority: .utility) { _ = d.sentences(with: ["\t"]) }
        }
        .onChange(of: query) { picked = nil; search() }
        .task(id: "\(picked ?? -1)|\(place)") {
            pickedMore = nil
            guard let i = picked, i < result.parts.count else { return }
            let w = result.parts[i], d = dict, pl = place
            let r = await Task.detached(priority: .userInitiated) { Lookup.run(d, w, place: pl, split: false) }.value
            if !Task.isCancelled { pickedMore = r }
        }
        .sheet(item: $addOwn) { a in AddOwnWordSheet(dict: dict, han0: a.word, meaning0: a.meaning).environmentObject(store) }
        .onChange(of: place) { search() }
        // (設定 → 搜尋結果的順序 changed: the results again in the new order)
        .onChange(of: searchOrder) { search() }
    }

    /// everything else, as a short list of pages right under 台語講法 (less to scroll)
    @ViewBuilder private func more(_ r: LookupResult, _ query: String) -> some View {
        let words = r.sentenceWords.prefix(3).joined(separator: "、")
        if !r.sentences.isEmpty || !r.contains.isEmpty || !r.places.isEmpty || !r.gloss.isEmpty || !r.defs.isEmpty {
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("更多")).ffFont(.footnote).foregroundStyle(T.muted).padding(.leading, 16)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        if !r.sentences.isEmpty {
                            NavigationLink(value: MoreRoute.sentences(title: tr("台語句子裡有「\(words)」"), hits: r.sentences)) {
                                TileLabel(icon: "text.quote", title: tr("句子裡有「\(words)」"), count: r.sentences.count, cap: 300)
                            }.tip("台語句子裡有「{0}」")
                            .buttonStyle(.fangPlain)
                        }
                        if !r.contains.isEmpty {
                            NavigationLink(value: MoreRoute.keys(title: tr("台語詞裡有「\(query)」"), keys: r.contains)) {
                                TileLabel(icon: "character.textbox", title: tr("詞裡有「\(query)」"), count: r.contains.count, cap: 80)
                            }.tip("台語詞裡有「{0}」")
                            .buttonStyle(.fangPlain)
                        }
                        if !r.places.isEmpty {
                            NavigationLink(value: MoreRoute.places(groups: r.places.map { e in
                                PlaceGroup(zh: e.zh, rows: e.rows.map { PlaceRow(han: $0.han, codes: $0.codes, places: $0.places) })
                            })) {
                                TileLabel(icon: "map", title: trs("各地講法"), count: r.places.count, cap: 6)
                            }.tip("各地講法")
                            .buttonStyle(.fangPlain)
                        }
                        if !r.gloss.isEmpty {
                            NavigationLink(value: MoreRoute.keys(title: tr("華語意思有「\(query)」"), keys: r.gloss)) {
                                TileLabel(icon: "text.magnifyingglass", title: tr("華語意思有「\(query)」"), count: r.gloss.count, cap: 60)
                            }.tip("華語意思有「{0}」")
                            .buttonStyle(.fangPlain)
                        }
                        if !r.defs.isEmpty {
                            NavigationLink(value: MoreRoute.keys(title: tr("解釋裡有「\(query)」"), keys: r.defs)) {
                                TileLabel(icon: "book", title: tr("解釋裡有「\(query)」"), count: r.defs.count, cap: 60)
                            }.tip("解釋裡有「{0}」")
                            .buttonStyle(.fangPlain)
                        }
                    }
                }
                .padding(.vertical, 4)
                .textCase(nil)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
        }
    }

    private func search() {
        task?.cancel()
        let q = query, d = dict, pl = place
        if SearchOrder.twRank.isEmpty { SearchOrder.twRank = store.taigiRank }
        task = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let r = await Task.detached(priority: .userInitiated) { Lookup.run(d, q, place: pl) }.value
            guard !Task.isCancelled else { return }
            result = r
            searched = q
            if !q.isEmpty { HomeWordCard.searched(store.lang) }
        }
    }

    private func group(_ title: String, _ keys: [String]) -> some View {
        KeyListSection(dict: dict, title: title, keys: keys)
    }

    private func row(_ k: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Dict.hanOf(k)).scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                Text(dict.wordText(k, rom, place)).latFont(16).foregroundStyle(T.readingInk)
                Text(dict.wordText(k, 3, place)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                if let r = dict.raw.reg[k] { RegChip(reg: r) }
            }
            if let g = dict.gl[k], !g.isEmpty {
                Text(g.map { $0.t }.joined(separator: "、")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
            } else if let t = dict.defText(k) {
                Text(t.replacingOccurrences(of: "\n", with: " ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
            }
        }
    }
}

/// 查詞 → 更多 → a page of words, sentences or 各地講法
struct MorePage: View {
    let dict: Dict
    let route: MoreRoute
    var body: some View {
        switch route {
        case .sentences(let title, let hits):
            SentencesPage(dict: dict, title: title, hits: hits)
        case .keys(let title, let keys):
            List { KeyListSection(dict: dict, title: "", keys: keys) }
                .scrollContentBackground(.hidden)
                .appBackground()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        case .wordClass(let c):
            WordClassPage(dict: dict, cls: c)
        case .compare:
            ComparePage(dict: dict)
        case .classes:
            WordClassListPage(dict: dict)
        case .japanese:
            JapaneseWordsPage(dict: dict)
        case .placeWords(let p):
            PlaceWordsPage(dict: dict, place: p)
        case .interleave(let k):
            TwInterleavePage(dict: dict, kind: k)
        case .places(let groups):
            // (each meaning its own group, each word its own row, as in the dictionary's lists: one row with all the
            // words in it opened every word above the one tapped, one page on top of another)
            List {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    Section {
                        ForEach(Array(g.rows.enumerated()), id: \.offset) { _, row in PlaceWordRow(dict: dict, row: row) }
                            .listRowBackground(T.fn.opacity(0.7))
                    } header: {
                        Text(g.zh).ffFont(.headline).foregroundStyle(T.pinkInk)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 8).fill(T.pink))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.pinkEdge, lineWidth: 1.5))
                            .textCase(nil)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("各地講法"))
            .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        }
    }
}

/// a list of words (swipe right = 加到不熟, left = 收藏)
struct KeyListSection: View {
    let dict: Dict
    let title: String
    let keys: [String]
    /// found by their English (Wiktionary): the English shown too
    var englishQuery: String? = nil
    @EnvironmentObject var store: Store
    var body: some View {
        if !keys.isEmpty {
            Section(title) {
                EntryBoxes(items: keys, value: { AnyHashable(DictKey(k: $0)) }) { k in
                    DictRow(dict: dict, key: k, englishQuery: englishQuery)
                } rows: {
                    LongRows(keys, id: \.self) { k in
                        EntryLink(value: DictKey(k: k)) { DictRow(dict: dict, key: k, englishQuery: englishQuery) }
                            .swipeActions(edge: .leading) {
                                if store.cardStatus(k) == 0 {
                                    Button { store.toggleUnknown(k) } label: { Label(tr("加入不熟"), systemImage: "star") }
                                        .tint(T.rustEdge)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button { store.toggleSaved(k) } label: {
                                    Label(store.isSaved(k) ? trs("取消收藏") : trSaveVerb(), systemImage: "bookmark")
                                }
                                .tint(T.oliveEdge)
                            }
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
    }
}

/// one 各地講法 meaning: the words each place uses for it
struct PlacesBlockView: View {
    let dict: Dict
    let e: PlaceGroup
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(e.zh).ffFont(.headline).foregroundStyle(T.pinkInk)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(T.pink))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.pinkEdge, lineWidth: 1.5))
            ForEach(Array(e.rows.enumerated()), id: \.offset) { _, row in
                let key = dict.keyOf(Opt(han: row.han, codes: row.codes.split(separator: " ").map(String.init)))
                let content = VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.han).scaledFont(18, weight: .semibold).foregroundStyle(T.glyph)
                        Text(dict.codes(row.codes, rom, -1)).latFont(15).foregroundStyle(T.readingInk)
                        Text(dict.codes(row.codes, 3, row.places.first ?? -1)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                    }
                    Text(row.places.compactMap { $0 < dict.raw.places.count ? dict.raw.places[$0] : nil }.joined(separator: "、"))
                        .ffFont(.caption).foregroundStyle(row.places.contains(place) ? T.oliveInk : T.muted)
                }
                if let key, dict.raw.defs.m[key] != nil {
                    NavigationLink(value: DictKey(k: key)) { content }.tip("#詞條")
                } else {
                    content
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// 各地講法's page: one word and the places that say it, a row of its own (opens its entry)
struct PlaceWordRow: View {
    let dict: Dict
    let row: PlaceRow
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    var body: some View {
        let key = dict.keyOf(Opt(han: row.han, codes: row.codes.split(separator: " ").map(String.init)))
        let content = VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.han).scaledFont(18, weight: .semibold).foregroundStyle(T.glyph)
                Text(dict.codes(row.codes, rom, -1)).latFont(15).foregroundStyle(T.readingInk)
                Text(dict.codes(row.codes, 3, row.places.first ?? -1)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
            }
            Text(row.places.compactMap { $0 < dict.raw.places.count ? dict.raw.places[$0] : nil }.joined(separator: "、"))
                .ffFont(.caption).foregroundStyle(row.places.contains(place) ? T.oliveInk : T.muted)
        }
        if let key, dict.raw.defs.m[key] != nil {
            NavigationLink(value: DictKey(k: key)) { content }.tip("#詞條")
        } else {
            content
        }
    }
}

/// one example sentence: 漢字 word by word (tap a word to open it; with a 腔口, the place's own words in pink),
/// 羅馬字 in the place's readings, 華語, and on the right the 在地詞 switch / 選詞 and ▶.
/// Used in dictionary entries and in 台語句子裡有「…」.
struct ExampleBlock: View {
    let dict: Dict
    let ex: [String]                 // 漢字, template, 華語, audio
    /// the word the sentence is about: shown in yellow (boxed in 台語句子裡有「…」)
    var own: String? = nil
    var boxedOwn = false
    let onWord: (String) -> Void
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var swapWord: String?                  // the word picker for a place's own words
    @State private var swapZh: String?                    // …and the 華語 translation of its sentence
    // hold a finger on the sentence and slide over the words: the word under the finger swells,
    // letting go opens it (iPhone / iPad)
    @State private var wordFrames: [Int: CGRect] = [:]
    /// which word is swollen: kept in its own object, so only the words notice when it changes
    /// (with @State here, every pointer move onto another word redrew the whole sentence)
    @StateObject private var sw = SwellState()
    @State private var scrubSpace = UUID()
    @AppStorage("ff-swaps") private var swapsJSON = ""     // your choices (redraws when they change)
    @AppStorage("ff-swap-off") private var swapOffJSON = "" // sentences with the 在地詞 switch off
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    /// 設定 → 例句的詞分開一點
    @AppStorage("wordGap") private var gap = true

    var body: some View {
        let e = ex
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if e.count > 1 {
                    exampleWordsView(e[0], e[1], zh: e.count > 2 ? e[2] : nil)
                } else {
                    Text(e[0]).ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                }
                if e.count > 1 { Text(dict.sentenceText(e[1], rom, place: place, han: e[0], zh: e.count > 2 ? e[2] : nil)).toneGlow().latFont(15).foregroundStyle(T.readingInk).textSelection(.enabled) }
                TranslationLine(sentence: e[0])
                if e.count > 2, !e[2].isEmpty { Text(e[2]).ffFont(.footnote).foregroundStyle(T.muted).textSelection(.enabled) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                if e.count > 1 { swapControl(e[0], e[1], zh: e.count > 2 ? e[2] : nil) }
                if e.count > 3, !e[3].isEmpty { PlayButton(path: Audio.examplePath(e[3]), size: 28) }
                TranslateButton(sentence: e[0], lang: 0, hint: e.count > 2 ? e[2] : "")
            }
        }
        .confirmationDialog(swapTitle, isPresented: Binding(get: { swapWord != nil }, set: { if !$0 { swapWord = nil } }),
                            titleVisibility: .visible) {
            if let w = swapWord {
                ForEach(Array(dict.vocabOptions(w, place, zh: swapZh).enumerated()), id: \.offset) { _, o in
                    Button(o.han + "　" + dict.codes(o.codes.joined(separator: " "), min(max(rom, 0), 2), place)) { choose(w, o.han) }
                }
                Button(tr("原本的詞：") + w + "　" + dict.word(dict.hanMap[w]?.first.map { w + "\t" + $0 } ?? w, min(max(rom, 0), 2), -1)) { choose(w, w) }
            }
            Button(tr("取消"), role: .cancel) { swapWord = nil }
        }
    }

    private var swapTitle: String {
        place >= 0 && place < dict.raw.places.count ? dict.raw.places[place] + "怎麼講？" : "怎麼講？"
    }

    /// remember which word to show for this place (the original word = keep it)
    private func choose(_ word: String, _ pick: String) {
        var m = (try? JSONDecoder().decode([String: String].self, from: Data(swapsJSON.utf8))) ?? [:]
        m["\(place)|\(word)"] = pick
        swapsJSON = (try? String(data: JSONEncoder().encode(m), encoding: .utf8)) ?? swapsJSON
        swapWord = nil
    }

    /// 在地詞: a switch for the place's own words in this sentence, and a menu to pick which word to use
    @ViewBuilder private func swapControl(_ han0: String, _ tpl0: String, zh: String?) -> some View {
        let _ = swapsJSON + swapOffJSON          // redraw when a choice or the switch changes
        let words: [String] = {
            guard place >= 0 else { return [] }
            let loc = dict.localizedExample(han0, tpl0, place, zh: zh)
            var out: [String] = []
            for k in loc.words.keys.sorted() { if let w = loc.words[k], !w.isEmpty, !out.contains(w) { out.append(w) } }
            return out
        }()
        if !words.isEmpty {
            let k = Dict.swapOffKey(han0, place)
            let on = !dict.swapsOff().contains(k)
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Text(tr("在地詞")).ffFont(.caption, .bold).foregroundStyle(on ? T.pinkInk : T.muted)
                    Toggle(tr("在地詞"), isOn: Binding(get: { on }, set: { setSwapOn(k, $0) })).tip("在地詞")
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(T.swapInk)
                        .controlSize(.mini)
                }
                if on {
                    Menu {
                        ForEach(words, id: \.self) { w in
                            let cur = dict.vocabSwap(w, place, zh: zh)?.han ?? w
                            Section(w + " →") {
                                ForEach(Array(dict.vocabOptions(w, place, zh: zh).enumerated()), id: \.offset) { _, o in
                                    Button { choose(w, o.han) } label: {
                                        let t = o.han + "　" + dict.codes(o.codes.joined(separator: " "), min(max(rom, 0), 2), place)
                                        if cur == o.han { Label(t, systemImage: "checkmark") } else { Text(t) }
                                    }
                                }
                                Button { choose(w, w) } label: {
                                    let t = w + "（原本的詞）"
                                    if cur == w { Label(t, systemImage: "checkmark") } else { Text(t) }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(tr("選詞"))
                            Image(systemName: "chevron.down").ffFont(.caption2, .bold)
                        }
                        .ffFont(.caption, .semibold)
                        .foregroundStyle(T.pinkInk)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(T.pink))
                        .overlay(Capsule().stroke(T.pinkEdge, lineWidth: 1.5))
                    }.tip("選詞")
                    .menuStyle(.button)
                    .buttonStyle(.fangPlain)
                    .fixedSize()
                }
            }
        }
    }

    private func setSwapOn(_ k: String, _ on: Bool) {
        var s = dict.swapsOff()
        if on { s.remove(k) } else { s.insert(k) }
        withAnimation(.snappy) {
            swapOffJSON = (try? String(data: JSONEncoder().encode(Array(s).sorted()), encoding: .utf8)) ?? swapOffJSON
        }
    }

    /// one piece of an example's 漢字: a dictionary word (tap opens it), a word the place may say differently
    /// (tap = choose), or plain text
    private struct ExPiece { let text: String; let key: String?; let swapOf: String?; let swapped: Bool }

    private func examplePiecesHan(_ han0: String, _ tpl0: String, zh: String?) -> [ExPiece] {
        let loc = place >= 0 ? dict.localizedExample(han0, tpl0, place, zh: zh) : (han: han0, tpl: tpl0, swapped: Set<Int>(), words: [Int: String]())
        var out: [ExPiece] = []
        var at = 0
        for p in dict.exampleWords(loc.han, loc.tpl) {
            defer { at += p.text.count }
            if (0..<p.text.count).contains(where: { loc.words[at + $0] != nil }) {
                // group the characters by the original word they stand for
                var cur = "", curOrig: String? = nil, curSw = false
                func flush() { if !cur.isEmpty { out.append(ExPiece(text: cur, key: nil, swapOf: curOrig, swapped: curSw)) }; cur = "" }
                for (j, ch) in p.text.enumerated() {
                    let o = loc.words[at + j], sw = loc.swapped.contains(at + j)
                    if o != curOrig || sw != curSw { flush(); curOrig = o; curSw = sw }
                    cur.append(ch)
                }
                flush()
                continue
            }
            // plain text (punctuation, words not in the dictionary): one piece per character so lines can wrap anywhere
            if p.key == nil, p.text.count > 1 {
                for ch in p.text { out.append(ExPiece(text: String(ch), key: nil, swapOf: nil, swapped: false)) }
            } else {
                out.append(ExPiece(text: p.text, key: p.key, swapOf: nil, swapped: false))
            }
        }
        return out
    }

    /// the example's 漢字, word by word: the whole word (with a little room around it) is the button
    private func exampleWordsView(_ han0: String, _ tpl0: String, zh: String?) -> some View {
        let _ = swapsJSON + swapOffJSON + "\(toneSys)\(toneMarks)"   // redraw when a choice or a switch changes
        // 聲調顏色: the tone of every syllable, and where each piece starts
        let tones: [Int]? = toneSys != 0 ? dict.exampleTones(han0, tpl0, place: place, zh: zh).tones : nil
        let pieces = examplePiecesHan(han0, tpl0, zh: zh)
        var starts: [Int] = [], n = 0
        for p in pieces { starts.append(n); n += p.text.unicodeScalars.filter { ConvertEngine.isHan($0.value) }.count }
        func colored(_ i: Int, _ ink: Color) -> AttributedString {
            guard let tones else { var a = AttributedString(pieces[i].text); a.swiftUI.foregroundColor = ink; return a }
            return dict.hanToneText(pieces[i].text, tones: Array(tones.dropFirst(starts[i])), system: toneSys, base: ink)
        }
        // what tapping word i does (nil = not a button)
        func action(_ i: Int) -> (() -> Void)? {
            let p = pieces[i]
            if let orig = p.swapOf { return { swapWord = orig; swapZh = zh } }
            if let k = p.key, k != own { return { onWord(k) } }
            return nil
        }
        let layout = FlowLayout(spacing: 0, lineSpacing: -4) {     // taller boxes, lines as close as before
            ForEach(Array(pieces.enumerated()), id: \.offset) { i, p in
                if let orig = p.swapOf {
                    Button { if !sw.scrubbing { swapWord = orig; swapZh = zh } } label: {
                        wordLabel(colored(i, p.swapped ? T.swapInk : T.glyph), line: T.swapInk.opacity(0.8))
                    }.tip("#換講法")
                    .buttonStyle(SwellButtonStyle())
                        // (no iPad pointer highlight: scrolling with a trackpad ran it on every word passing under the pointer)
                        .hoverEffectDisabled()
                    .swellHot(sw, i)
                    .background(frameReader(i))
                } else if let k = p.key, k != own {
                    Button { if !sw.scrubbing { onWord(k) } } label: {
                        wordLabel(colored(i, T.blueInk), line: T.blueInk.opacity(0.45))
                    }.tip("#句中的詞")
                    .buttonStyle(SwellButtonStyle())
                        // (no iPad pointer highlight: scrolling with a trackpad ran it on every word passing under the pointer)
                        .hoverEffectDisabled()
                    .swellHot(sw, i)
                    .background(frameReader(i))
                } else {
                    Text(colored(i, p.key != nil && p.key == own ? T.oliveInk : T.glyph)).toneGlow().ffFont(.body)
                        .padding(.vertical, 7).padding(.horizontal, gap ? 2 : 0)
                        .background(RoundedRectangle(cornerRadius: 4).fill(boxedOwn && p.key != nil && p.key == own ? T.olive.opacity(0.6) : .clear))
                }
            }
        }
        let tracked = layout
            .coordinateSpace(name: scrubSpace)
            .onPreferenceChange(WordFramesKey.self) { wordFrames = $0 }
            // one pointer tracker for the whole sentence (see SwellWords)
            .onContinuousHover(coordinateSpace: .global) { sw.noteGlobal($0) }
            .onContinuousHover(coordinateSpace: .named(scrubSpace)) { phase in
                var hit: Int? = nil
                if case .active(let p) = phase, sw.pointerMoving { hit = wordFrames.first { $0.value.contains(p) }?.key }
                if hit != sw.hover { sw.hover = hit }
            }
        #if targetEnvironment(macCatalyst)
        return tracked
        #else
        return tracked
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.3)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(scrubSpace)))
                    .onChanged { v in
                        guard case .second(true, let drag) = v else { return }
                        if !sw.scrubbing { sw.scrubbing = true; Haptics.start() }
                        guard let drag else { return }
                        let hit = wordFrames.first { $0.value.insetBy(dx: -4, dy: -2).contains(drag.location) }?.key
                        if hit != sw.scrub { sw.scrub = hit; if hit != nil { Haptics.tick() } }
                    }
                    .onEnded { _ in
                        let open = sw.scrub.flatMap(action)
                        sw.scrub = nil
                        open?()
                        // the word's own button may fire too when the finger lifts: ignore it for a moment
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [sw] in sw.scrubbing = false }
                    }
            )
        #endif
    }

    /// where word i is (for sliding over the words)
    private func frameReader(_ i: Int) -> some View {
        GeometryReader { g in
            Color.clear.preference(key: WordFramesKey.self, value: [i: g.frame(in: .named(scrubSpace))])
        }
    }

    /// a tappable word: no underline (it swells under the pointer instead); the whole padded box reacts
    private func wordLabel(_ t: AttributedString, line: Color) -> some View {
        Text(t).ffFont(.body).toneGlow()
            .padding(.vertical, 7).padding(.horizontal, gap ? 2 : 0)
            .contentShape(Rectangle())
    }

}

/// 台語句子裡有「…」: example sentences that use the word, the word highlighted; tap 出自 to open the entry
struct SentencesPage: View {
    let dict: Dict
    let title: String
    let hits: [Dict.SentenceHit]
    @State private var tapped: DictKey?
    @State private var openEntry: DictKey?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text(tr("\(hits.count) 句")).ffFont(.caption).foregroundStyle(T.muted)
                ForEach(Array(hits.enumerated()), id: \.offset) { _, h in card(h) }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        .wordOpener(dict, $tapped)
        .navigationDestination(item: $openEntry) { DictEntryView(dict: dict, key: $0.k) }
    }

    private func card(_ h: Dict.SentenceHit) -> some View {
        let e = h.ex
        return VStack(alignment: .leading, spacing: 4) {
            ExampleBlock(dict: dict, ex: e, own: h.word, boxedOwn: true, onWord: { tapped = DictKey(k: $0) })
            NavigationLink(value: DictKey(k: h.entry)) {
                HStack(spacing: 4) {
                    Text(tr("出自")).foregroundStyle(T.muted)
                    Text(Dict.hanOf(h.entry)).foregroundStyle(T.blueInk)
                    Image(systemName: "chevron.right").ffFont(.caption2, .bold).foregroundStyle(T.muted)
                }
                .ffFont(.caption)
            }.tip("出自")
            .buttonStyle(.fangPlain)
            .padding(.top, 2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
        // anywhere on the card (except its own buttons) opens the entry the sentence comes from
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture { openEntry = DictKey(k: h.entry) }
    }
}

// MARK: - 收藏

struct SavedPane: View {
    let dict: Dict
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var shareItem: ShareItem?

    var body: some View {
        let keys = store.savedKeys
        let senses = store.savedSenses.filter { dict.raw.defs.m[$0.key] != nil }
        List {
            if keys.isEmpty && senses.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("還沒有收藏"), systemImage: "bookmark").ffFont(.headline).foregroundStyle(T.glyph)
                    Text(tr("還沒有收藏"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                }
                .listRowBackground(Color.clear)
            } else {
                // export (here rather than in the top bar, so the top bar is the same on every page)
                Menu {
                    Button { share(Data(store.savedCSV(dict).utf8), "方方-收藏.csv") } label: {
                        Label(tr("匯出 CSV（Anki）"), systemImage: "tablecells")
                    }
                    Button { share(Data(textExport(keys, senses).utf8), "方方-收藏.txt") } label: {
                        Label(tr("匯出文字"), systemImage: "doc.plaintext")
                    }
                } label: {
                    Label(tr("匯出收藏"), systemImage: "square.and.arrow.up").foregroundStyle(T.oliveInk)
                }.tip("匯出收藏")
                .listRowBackground(T.fn.opacity(0.7))
                if !keys.isEmpty {
                Section {
                    ForEach(keys, id: \.self) { k in
                        NavigationLink(value: DictKey(k: k)) { row(k) }.tip("#詞條")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { withAnimation { store.unsave([k]) } } label: {
                                    Label(tr("刪除"), systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                if let st = store.cardStatus(k), st != 2 {
                                    Button { store.toggleUnknown(k) } label: { Label(tr("加入不熟"), systemImage: "star") }
                                        .tint(T.rustEdge)
                                }
                            }
                    }
                } header: {
                    Text(tr("\(keys.count) 個詞"))
                }
                .listRowBackground(T.fn.opacity(0.7))
                }
                if !senses.isEmpty {
                    Section {
                        ForEach(senses, id: \.id) { s in
                            NavigationLink(value: DictKey(k: s.key)) { senseRow(s) }.tip("#詞條")
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { withAnimation { store.unsave(s) } } label: {
                                        Label(tr("刪除"), systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        Text(tr("\(senses.count) 個意思"))
                    }
                    .listRowBackground(T.fn.opacity(0.7))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .sheet(item: $shareItem) { ShareSheet(url: $0.url) }
    }

    private func row(_ k: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Dict.hanOf(k)).scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                Text(dict.wordText(k, rom, place)).latFont(16).foregroundStyle(T.readingInk)
                Text(dict.wordText(k, 3, place)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                Spacer(minLength: 0)
                if store.cardStatus(k) == 2 { Image(systemName: "star.fill").ffFont(.caption).foregroundStyle(T.rustInk) }
            }
            if let g = dict.gl[k], !g.isEmpty {
                Text(g.map { $0.t }.joined(separator: "、")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
            } else if let t = dict.defText(k) {
                Text(t.replacingOccurrences(of: "\n", with: " ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
            }
        }
    }

    /// 匯出文字: the words, then the meanings (with their sentences)
    private func textExport(_ keys: [String], _ senses: [SavedSense]) -> String {
        var lines = keys.map { Dict.hanOf($0) + "\t" + dict.word($0, rom, -1) }
        for s in senses {
            let all = dict.senses(s.key)
            guard s.sense < all.count else { continue }
            let m = all[s.sense]
            lines.append(Dict.hanOf(s.key) + "\t" + dict.word(s.key, rom, -1) + "\t" + (m.pos.isEmpty ? "" : "〔\(m.pos)〕") + m.text)
            for x in m.ex {
                lines.append("\t" + x[0] + (x.count > 1 ? "\t" + dict.sentence(x[1], rom) : "") + (x.count > 2 ? "\t" + x[2] : ""))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// a saved meaning: the word, its reading, the meaning and all its sentences
    private func senseRow(_ s: SavedSense) -> some View {
        let all = dict.senses(s.key)
        let m = s.sense < all.count ? all[s.sense] : nil
        return senseRowBody(s, m)
            .contextMenu {
                Button { UIPasteboard.general.string = SenseCopy.text(dict, key: s.key, sense: s.sense, rom: rom, place: place) } label: {
                    Label(tr("複製這個意思"), systemImage: "doc.on.doc")
                }
            }
    }

    private func senseRowBody(_ s: SavedSense, _ m: DictSense?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Dict.hanOf(s.key)).scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                Text(dict.wordText(s.key, rom, place)).latFont(16).foregroundStyle(T.readingInk)
                Text(dict.wordText(s.key, 3, place)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                Spacer(minLength: 0)
                Image(systemName: "bookmark.fill").ffFont(.caption).foregroundStyle(T.blueInk)
            }
            if let m {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(m.n).").ffFont(.footnote, .bold).foregroundStyle(T.muted)
                    if !m.pos.isEmpty { Chip(text: m.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                    Text(m.text).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.9))
                }
                ForEach(Array(m.ex.enumerated()), id: \.offset) { _, x in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dict.exampleHanText(x[0], x.count > 1 ? x[1] : "", place: place, zh: x.count > 2 ? x[2] : nil, base: T.linkInk))
                            .ffFont(.subheadline)
                        if x.count > 1 {
                            Text(dict.sentenceText(x[1], rom, place: place, han: x[0], zh: x.count > 2 ? x[2] : nil))
                                .latFont(14).foregroundStyle(T.readingInk)
                        }
                        if x.count > 2, !x[2].isEmpty { Text(x[2]).ffFont(.caption).foregroundStyle(T.muted) }
                    }
                    .padding(.leading, 18)
                }
            }
        }
    }

    private func share(_ data: Data, _ name: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        if (try? data.write(to: url, options: .atomic)) != nil { shareItem = ShareItem(url: url) }
    }
}

// MARK: - 分類

struct CategoryPane: View {
    let dict: Dict
    @State private var filter = ""
    var body: some View {
        let names = dict.raw.cats ?? []
        let counts = dict.catCounts
        let shown = names.indices.filter { filter.isEmpty || names[$0].contains(filter) }
        List {
            Section {
                TextField(tr("搜尋分類"), text: $filter).autocorrectionDisabled().clearButton($filter)
            }
            .listRowBackground(T.fn.opacity(0.7))
            Section(tr("\(shown.count) 個分類（教育部辭典）")) {
                ForEach(shown, id: \.self) { i in
                    NavigationLink(value: CatRef(i: i)) {
                        HStack {
                            Text(names[i]).foregroundStyle(T.glyph)
                            Spacer()
                            Text("\(counts[i, default: 0])").ffFont(.footnote).foregroundStyle(T.muted)
                        }
                    }.tip("#分類")
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }
}

struct CategoryWordsView: View {
    let dict: Dict
    let cat: Int
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    /// the words, the most common first (put in order once, not each time the page is drawn)
    @State private var sorted: [String]?

    var body: some View {
        let keys = sorted ?? []
        let newOnes = keys.filter { store.cardStatus($0) == 0 }
        List {
            Section {
                Button { withAnimation(.snappy) { store.addUnknown(keys) } } label: {
                    Label(newOnes.isEmpty ? trs("新詞都已加入") : tr("新詞加入不熟（\(newOnes.count)）"),
                          systemImage: newOnes.isEmpty ? "star.fill" : "star")
                }.tip("新詞都已加入")
                .disabled(newOnes.isEmpty)
            } footer: {
                Text(tr("最常用的在前面。往右滑一個詞加到「不熟」，往左滑收藏。"))
            }
            .listRowBackground(T.fn.opacity(0.7))
            Section(tr("\(keys.count) 個詞")) {
                EntryBoxes(items: keys, value: { AnyHashable(DictKey(k: $0)) }) { k in
                    DictRow(dict: dict, key: k)
                } rows: {
                    LongRows(keys, id: \.self) { k in
                        NavigationLink(value: DictKey(k: k)) { DictRow(dict: dict, key: k) }.tip("#詞條")
                            .swipeActions(edge: .leading) {
                                if store.cardStatus(k) == 0 {
                                    Button { store.toggleUnknown(k) } label: { Label(tr("加入不熟"), systemImage: "star") }
                                        .tint(T.rustEdge)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button { store.toggleSaved(k) } label: {
                                    Label(store.isSaved(k) ? trs("取消收藏") : trSaveVerb(), systemImage: "bookmark")
                                }
                                .tint(T.oliveEdge)
                            }
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .onAppear { if sorted == nil { sorted = dict.catWords[cat, default: []].sorted { store.rankOf($0) < store.rankOf($1) } } }
        .navigationTitle(dict.raw.cats.map { cat < $0.count ? $0[cat] : "" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}

/// one word in a list: 漢字, readings, a short meaning, and whether it's in 不熟 / 認識 / 收藏
struct DictRow: View {
    let dict: Dict
    let key: String
    /// found by its English (Wiktionary): that English (the meanings with the word first) above the 華語 meaning
    var englishQuery: String? = nil
    @AppStorage(ZhMeaning.twKey) private var twEnglish = false
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @Environment(\.entryBox) private var box
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    var body: some View {
        if box {
            EntryBoxLayout(key: key, head: { head }, meaning: { meaning }, marks: { chips; status },
                           lines: (first: AnyView(headWord), second: AnyView(headHongim)))
        } else {
            // (how common it is: on the right, in the middle of the row)
            HStack(alignment: .center, spacing: 10) {
                rowText.frame(maxWidth: .infinity, alignment: .leading)
                FrequencyBars(key: key)
            }
        }
    }
    @ViewBuilder private var head: some View { headWord; headHongim }
    @ViewBuilder private var headWord: some View {
        Text(dict.hanText(key, place, base: dict.isUser(key) ? T.ownInk : T.glyph)).scaledFont(20, weight: .semibold).toneGlow()
        Text(dict.wordText(key, rom, place) + AttributedString(dict.otherSpellings(key, rom, place))).toneGlow().latFont(16).foregroundStyle(T.readingInk)
    }
    private var headHongim: some View {
        Text(dict.wordText(key, 3, place) + AttributedString(dict.otherSpellings(key, 3, place))).toneGlow().ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
    }
    @ViewBuilder private var chips: some View {
        // (白 / 文 / 俗 / 替 where the places are marked; a 方言詞's places green only when your 腔口 is one)
        if let r = dict.raw.reg[key] { RegChip(reg: r) }
        if dict.subst.contains(key) { Chip(text: tr("替"), fill: T.rust, edge: T.rustEdge, ink: T.rustInk) }
        if let ps = dict.raw.loc?[key], !ps.isEmpty {
            PlaceChip(text: dict.placeNames(ps), on: place >= 0 && ps.contains(place))
        }
        if dict.isUser(key) { OwnChip() }
    }
    @ViewBuilder private var status: some View {
        if store.isSaved(key) { Image(systemName: "bookmark.fill").ffFont(.caption).foregroundStyle(T.oliveInk) }
        MarkIcon(mark: store.cardStatus(key)).ffFont(.caption)
    }
    private var rowText: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                head
                Spacer(minLength: 0)
                chips
                status
            }
            meaning
        }
    }
    @ViewBuilder private var meaning: some View {
        if let q = englishQuery {
            let en = EnglishMatch.first(TwEnglish.meanings(key), q)
            if !en.isEmpty {
                Text(en.prefix(3).joined(separator: "; ")).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85)).lineLimit(2)
            }
        } else if twEnglish, case let en = TwEnglish.meanings(key), !en.isEmpty {
            // 設定 → 主要解釋 → 台語: 英文
            Text(en.prefix(3).joined(separator: "; ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
        }
        if twEnglish && englishQuery == nil && !TwEnglish.meanings(key).isEmpty {
            EmptyView()
        } else if let g = dict.gl[key], !g.isEmpty {
            Text(g.map { $0.t }.joined(separator: "、")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
        } else if let t = dict.defText(key) {
            Text(t.replacingOccurrences(of: "\n", with: " ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(englishQuery == nil ? 2 : 1)
        }
    }
}

// MARK: - example sentences with guessed readings marked

extension Dict {
    /// 羅馬字 of an example; readings guessed by rule (not stated by the dictionary) are red
    func sentenceText(_ tpl: String, _ sys: Int, place: Int, han: String, zh: String? = nil, ink: Color = T.greenInk) -> AttributedString {
        let ts = ToneColors.system
        if ts != 0 { return sentenceToneText(han, tpl, sys, place: place, zh: zh, system: ts) }   // 聲調顏色
        var out = AttributedString()
        for p in examplePieces(tpl, sys, place: place, han: han, zh: zh) {
            var a = AttributedString(p.text)
            if p.mark == 1 { a.swiftUI.foregroundColor = T.guessInk }        // guessed reading: red
            if p.mark == 2 { a.swiftUI.foregroundColor = T.swapInk }         // the place's own word: pink
            out += a
        }
        return out
    }

    /// an example's 漢字 for a place: words the place says differently swapped in, in pink
    func exampleHanText(_ han: String, _ tpl: String, place: Int, zh: String?, base: Color) -> AttributedString {
        let ts = ToneColors.system
        if ts != 0 { return sentenceHanToneText(han, tpl, place: place, zh: zh, system: ts, base: base) }
        guard place >= 0 else { var a = AttributedString(han); a.swiftUI.foregroundColor = base; return a }
        let loc = localizedExample(han, tpl, place, zh: zh)
        var out = AttributedString()
        for (i, ch) in loc.han.enumerated() {
            var a = AttributedString(String(ch))
            a.swiftUI.foregroundColor = loc.swapped.contains(i) ? T.swapInk : base
            out += a
        }
        return out
    }
}

/// where a word is said (a 方言詞's places, 各地講法)
struct PlaceChip: View {
    let text: String
    /// green: the place is the 腔口 chosen (else grey)
    var on = true
    var body: some View {
        if on { Chip(text: text, fill: T.twFill, edge: T.twEdge, ink: T.twInk) }
        else { Chip(text: text, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
    }
}

/// shown under examples when some readings in them are guessed
struct GuessNote: View {
    var body: some View {
        Text(tr("紅色：推測的讀音"))
            .ffFont(.caption2).foregroundStyle(T.muted)
    }
}

/// guessed parts in red, the rest left to the view's colour
func guessColored(_ pieces: [(text: String, guessed: Bool)], ink: Color? = nil, guess: Color = T.guessInk) -> AttributedString {
    var out = AttributedString()
    for p in pieces {
        var a = AttributedString(p.text)
        if p.guessed { a.swiftUI.foregroundColor = guess } else if let ink { a.swiftUI.foregroundColor = ink }
        out += a
    }
    return out
}

extension Dict {
    /// a word spelled as in `place`, with its tones changed as in `tonesIn` (各地讀音: the 通行 box for 泉 places)
    func wordText(_ key: String, _ sys: Int, _ place: Int, tonesIn: Int) -> AttributedString {
        let ts = ToneColors.system
        guard ts != 0, tonesIn != place else { return wordText(key, sys, place) }
        let tok = tokensFor(key, place)
        let tones = wordTones(key, tonesIn)
        // the place's reading has a different number of syllables: keep the place's own tones
        let n = tok.filter { isCode($0.hasPrefix("^") ? String($0.dropFirst()) : $0) }.count
        guard n == tones.count else { return wordText(key, sys, place) }
        return toneText(tok, sys, place, tones: tones, system: ts)
    }

    /// a word's reading with guessed place readings in red
    func wordText(_ key: String, _ sys: Int, _ place: Int) -> AttributedString {
        let ts = ToneColors.system
        if ts != 0 { return wordToneText(key, sys, place, system: ts) }       // 聲調顏色
        return guessColored(wordPieces(key, sys, place))
    }
    /// a word's 漢字: in tone colours when 聲調顏色 is on, else in `base`
    func hanText(_ key: String, _ place: Int, base: Color) -> AttributedString {
        let ts = ToneColors.system
        if ts != 0 { return wordHanToneText(key, place, system: ts, base: base) }
        var a = AttributedString(Dict.hanOf(key)); a.swiftUI.foregroundColor = base
        return a
    }
}

/// 各地讀音: how a word is said in each of the 10 places (places that say it the same way share a box).
/// Readings MOE gives are in the usual colours; guessed ones are red with 推測.
struct PlacesTable: View {
    let dict: Dict
    let key: String
    /// show even when every place says it like 通行
    var always = false
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1

    var body: some View {
        let main = Dict.codesOf(key)
        let colours = ToneColors.system != 0
        // a 方言詞 (柑仔得): only the places that say it, not every place
        let local = dict.raw.loc?[key]
        let groups: [(codes: String, guessed: Bool, tones: [Int], places: [Int])] = {
            var out: [(codes: String, guessed: Bool, tones: [Int], places: [Int])] = []
            for p in local ?? Array(dict.raw.places.indices) where p < dict.raw.places.count {
                // a place that says it like 通行 (臺南/高雄 o → or included) shares the 通行 box
                let c = dict.differsFromCommon(key, p) ? dict.codesFor(key, p) : main
                let g = !dict.guessedSyllables(key, p).isEmpty
                // with tone colours on, places whose tones change differently (泉: 2→5, 5→3;
                // 漳: 2→1, 5→7) get boxes of their own, even when the reading is the same
                let t = colours ? dict.wordTones(key, p) : []
                if let i = out.firstIndex(where: { $0.codes == c && $0.guessed == g && $0.tones == t }) { out[i].places.append(p) }
                else { out.append((c, g, t, [p])) }
            }
            return out
        }()
        // more than one box with the 通行 reading: they differ only in how the tones change
        let commonBoxes = groups.filter { $0.codes == main }.count
        if always || groups.contains(where: { $0.codes != main }) || dict.raw.dia2?[key] != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("各地讀音")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(g.places.map { String(dict.raw.places[$0].prefix(2)) }.joined(separator: "、")
                             + (local != nil ? "" : g.codes == main ? (commonBoxes > 1 ? (g.places.contains(where: { dict.quanSandhi($0) }) ? trs("（同通行，泉腔變調）") : trs("（同通行，漳腔變調）")) : trs("（同通行）")) : ""))
                            .ffFont(.caption).foregroundStyle(g.places.contains(place) ? T.oliveInk : T.muted)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            // the 通行 box is written the 通行 way, whichever places share it
                            // (spelled the 通行 way, but with the tones as these places change them)
                            let shownIn = g.codes == main ? -1 : g.places[0]
                            Text(dict.wordText(key, rom, shownIn, tonesIn: g.places[0])).latFont(17).foregroundStyle(T.readingInk)
                            Text(dict.wordText(key, 3, shownIn, tonesIn: g.places[0])).ffFont(.subheadline).foregroundStyle(T.purpleInk).hongimLine()
                            if g.guessed { Chip(text: tr("推測"), fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                        }
                        // the place also says it another way
                        let also = Array(Set(g.places.flatMap { dict.alsoSaid(key, $0) })).sorted()
                        ForEach(also, id: \.self) { x in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Chip(text: dict.isContraction(x, key) ? tr("合音") : tr("也講"), fill: T.twFill, edge: T.twEdge, ink: T.twInk)
                                Text(dict.codes(x, rom, g.places[0])).latFont(15).foregroundStyle(T.readingInk)
                                Text(dict.codes(x, 3, g.places[0])).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                                let who = g.places.filter { dict.alsoSaid(key, $0).contains(x) }
                                if who.count < g.places.count {
                                    Text(who.map { String(dict.raw.places[$0].prefix(2)) }.joined(separator: "、"))
                                        .ffFont(.caption2).foregroundStyle(T.muted)
                                }
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.55)))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(g.places.contains(place) ? T.twEdge : .clear, lineWidth: 1.5))
                }
                HelpNote(colours ? trs("推測 = 辭典沒有寫這個地方的讀音，是照規則推出來的。顏色是在詞尾以外的字照各地的變調（泉腔：2→5、5→3；漳腔：2→1、5→7；各地：8→4，h 結尾的 8→3）。")
                             : trs("紅色：推測的讀音")).ffFont(.caption2).foregroundStyle(T.muted)
            }
        }
    }
}

// MARK: - 各地讀音 (search a word, see it in every place)

struct PronunciationPane: View {
    let dict: Dict
    @AppStorage("pronQuery") private var query = ""
    @AppStorage("rom") private var rom = 0
    @State private var keys: [String] = []
    @State private var task: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField(tr("台語或羅馬字"), text: $query)
                    .scaledFont(18)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .clearButton($query)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                if query.isEmpty {
                    HelpNote(tr("查一個詞，看它在鹿港、三峽、臺北、宜蘭、臺南、高雄、金門、馬公、新竹、臺中各地的讀音。紅色／推測 = 辭典沒有寫，照規則推出來的。"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                } else if keys.isEmpty {
                    Text(tr("找不到「\(query)」")).foregroundStyle(T.muted)
                }
                ForEach(keys, id: \.self) { k in
                    // the whole block opens the word's dictionary entry
                    NavigationLink(value: DictKey(k: k)) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(Dict.hanOf(k)).scaledFont(24, weight: .semibold).foregroundStyle(T.glyph)
                                Text(tr("通行")).ffFont(.caption).foregroundStyle(T.muted)
                                Text(dict.word(k, TwRom.lat(rom), -1)).latFont(16).foregroundStyle(T.readingInk)
                                Text(dict.word(k, 3, -1)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                            }
                            PlacesTable(dict: dict, key: k, always: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.35)))
                        .contentShape(RoundedRectangle(cornerRadius: 16))
                    }.tip("通行")
                    .buttonStyle(.fangPlain)
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { search() }
        .onChange(of: query) { search() }
    }

    /// only words that are exactly what was typed: the same 漢字 (all its readings), or the same 台語 spelling
    /// (romanization or 方音, whole word). 華語 meanings and longer words containing it are not included.
    nonisolated static func exact(_ d: Dict, _ q0: String) -> [String] {
        let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var out: [String] = []
        func add(_ k: String?) {
            if let k, !out.contains(k), d.raw.defs.m[k] != nil || d.baseKeys.contains(k) { out.append(k) }
        }
        if q.unicodeScalars.allSatisfy({ ConvertEngine.isHan($0.value) }) {
            for c in d.hanMap[q] ?? [] { add(d.keyOf(Opt(han: q, codes: c.split(separator: " ").map(String.init)))) }
            return out
        }
        // 台語 spelling: whole-word matches only (same number of syllables as typed)
        let typed = q.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "‑" || $0 == "　" }).count
        let zy = q.unicodeScalars.contains { ConvertEngine.isZy($0.value) }
        for k in Lookup.taigi(d, q) where zy || Dict.codesOf(k).split(separator: " ").count == typed { add(k) }
        if zy {   // 方音 has no separators: keep only words that are the whole input
            let res = ConvertEngine(dict: d).convert(q)
            let words = res.items.filter { $0.isWord }
            if words.count != 1 { return [] }
        }
        return out
    }

    private func search() {
        task?.cancel()
        let q = query, d = dict
        task = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let found: [String] = await Task.detached(priority: .userInitiated) { PronunciationPane.exact(d, q) }.value
            guard !Task.isCancelled else { return }
            keys = found
        }
    }
}


/// a word under the pointer (iPad trackpad / mouse, Mac) swells a little, like app icons on the iPad
/// a word in an example sentence grows a little while it's pressed, under the pointer (Mac, iPad with a
/// trackpad), or under the finger while sliding over the words (`hot`)
struct SwellButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SwellBody(label: configuration.label, pressed: configuration.isPressed)
    }
}

/// which word of a sentence is swollen (under the pointer, or under the finger while sliding)
final class SwellState: ObservableObject {
    @Published var hover: Int?
    @Published var scrub: Int?
    var scrubbing = false
    /// (the pointer on the screen, and when it last moved: scrolling with a trackpad moves the words under a
    /// pointer that stays still, and swelling every word passed then made scrolling lag)
    private var lastGlobal: CGPoint?
    private var movedAt = Date.distantPast
    var pointerMoving: Bool { Date().timeIntervalSince(movedAt) < 0.15 }
    func noteGlobal(_ phase: HoverPhase) {
        // (the pointer gone for a moment, as iPad hides it while two fingers scroll: where it was is kept, so its
        // coming back in the same place isn't taken for a move)
        guard case .active(let p) = phase else { return }
        if let l = lastGlobal, abs(l.x - p.x) < 2, abs(l.y - p.y) < 2 { return }
        lastGlobal = p
        movedAt = Date()
    }
}

private struct SwellHotKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var swellHot: Bool {
        get { self[SwellHotKey.self] }
        set { self[SwellHotKey.self] = newValue }
    }
}

/// word i watches the sentence's SwellState; only this small view is redrawn when the swollen word changes
private struct SwellHot<Content: View>: View {
    @ObservedObject var state: SwellState
    let i: Int
    let content: Content
    var body: some View { content.environment(\.swellHot, state.hover == i || state.scrub == i) }
}
extension View {
    func swellHot(_ state: SwellState, _ i: Int) -> some View { SwellHot(state: state, i: i, content: self) }
}

private struct SwellBody<L: View>: View {
    let label: L
    let pressed: Bool
    @Environment(\.swellHot) private var hot
    /// 設定 → 指到的字放大
    @AppStorage(SwellTest.key) private var on = SwellTest.standard
    var body: some View {
        let big = on && (pressed || hot)
        // the word (with its glow) is drawn once into a picture, and only the picture grows
        label
            .padding(8)
            .drawingGroup()
            .padding(-8)
            .scaleEffect(big ? 1.16 : 1)
            .zIndex(big ? 1 : 0)
            .animation(.easeOut(duration: 0.14), value: big)
    }
}

enum SwellTest {
    /// 設定 → 指到的字放大: words swell (drawn once as a picture, and the picture grows); off = they don't swell
    static let key = "swellOn"
    static let standard = true
}

struct WordFramesKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

enum Haptics {
    @MainActor static func start() {
        #if !targetEnvironment(macCatalyst)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    @MainActor static func tick() {
        #if !targetEnvironment(macCatalyst)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}


// MARK: - 依詞類列出

/// all the words of one word class (any of their meanings), most common first
struct WordClassPage: View {
    let dict: Dict
    let cls: String
    @EnvironmentObject var store: Store
    /// (put in order once, not each time the page is drawn)
    @State private var sorted: [String]?
    /// the word classes in the dictionary, plus 離合詞 (verbs that end in a noun: 洗身軀, 食飯)
    static let classes = ["名詞", "動詞", "離合詞", "形容詞", "副詞", "量詞", "時間詞", "代詞", "數詞", "方位詞",
                          "介詞", "連詞", "助詞", "疑問詞", "嘆詞", "擬聲詞", "擬態詞", "熟語"]

    var body: some View {
        List {
            if let keys = sorted {
            KeyListSection(dict: dict, title: cls == "離合詞" ? "動詞裡面有名詞（\(keys.count)）" : "\(keys.count) 個詞",
                           keys: keys)
            }
        }
        .onAppear { if sorted == nil { sorted = dict.wordsOfClass(cls).sorted { store.rankOf($0) < store.rankOf($1) } } }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(cls)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}

extension Dict {
    /// a verb (main meaning) whose last part is a noun in the dictionary: 洗身軀 (身軀), 食飯 (飯)
    /// words that look like 離合詞 but are normal verbs (picked by hand): their last syllable changes tone
    static let notVerbWithNoun: Set<String> = [
        "不服\tpuD4 hoG8",
        "交流\tkU1 diu5",
        "代理\ttI7 di2",
        "佩服\tpue7 hoG8",
        "保領\tpø2 dNia2",
        "信任\tsiD3 ziB7",
        "修理\tsiu1 di2",
        "克服\tKiøG4 hoG8",
        "再會\tcI3 hue7",
        "包領\tpU1 dNia2",
        "委任\tui2 ziB7",
        "安眠\taD1 biD5",
        "對指\ttui3 ci2",
        "對相\ttui3 sioG3",
        "對頭誤\ttui3 TU5 go7",
        "徛黃\tKia7 G5",
        "必叉\tpiD4 Ce1",
        "拑牢牢\tKNi5 tiU5 tiU5",
        "指教\tci2 kU3",
        "掩崁\taB1 KaB3",
        "掰會\tpue2 hue7",
        "搬運\tpNua1 uD7",
        "撙節\tcuD2 caD4",
        "擔任\ttaB1 ziB7",
        "支理\tci1 di2",
        "敗露\tpI7 do7",
        "整理\tciøG2 di2",
        "料理\tdiU7 di2",
        "明品\tbiøG5 PiD2",
        "暗崁\taB3 KaB3",
        "暴露\tpoG8 do7",
        "檢點\tkiaB2 tiaB2",
        "毋知影\tB7 cI1 Nia2",
        "發表\thuaD4 piU2",
        "相干\tsioG1 kaD1",
        "相會\tsioG1 hue7",
        "知影\tcI1 Nia2",
        "管理\tkuaD2 di2",
        "纘袂牢\tcaD3 be7 tiU5",
        "處理\tCu2 di2",
        "請教\tCiøG2 kU3",
        "貓貓相\tdNiU1 dNiU1 sioG3",
        "負擔\thu7 taB1",
        "辦理\tpaD7 di2",
        "違背\tui5 pue7",
        "金金相\tkiB1 kiB1 sioG3",
        "體會\tTe2 hue7",
    ]

    func isVerbWithNoun(_ key: String) -> Bool {
        if Dict.notVerbWithNoun.contains(key) { return false }
        guard let pos = raw.pos[key], (pos.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? "").contains("動詞") else { return false }
        let hs = Array(Dict.hanOf(key)), cs = Dict.codesOf(key).split(separator: " ").map(String.init)
        guard hs.count == cs.count, hs.count > 1 else { return false }
        for L in 1..<hs.count {
            let k = String(hs.suffix(L)) + "\t" + cs.suffix(L).joined(separator: " ")
            if baseKeys.contains(k), let p = raw.pos[k],
               (p.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? "").contains("名詞") { return true }
        }
        return false
    }

    func wordsOfClass(_ c: String) -> [String] {
        WordClassCache.lock.lock(); defer { WordClassCache.lock.unlock() }
        if let hit = WordClassCache.map[c] { return hit }
        let list: [String]
        if c == "離合詞" { list = raw.pos.keys.filter { isVerbWithNoun($0) } }
        else { list = raw.pos.compactMap { k, v in v.split(separator: "|").contains { $0.contains(c) } ? k : nil } }
        WordClassCache.map[c] = list
        return list
    }
    func wordClassCount(_ c: String) -> Int { wordsOfClass(c).count }
}

// MARK: - 單詞比較

private struct CompareOpenKey: EnvironmentKey { static let defaultValue: ((String) -> Void)? = nil }
extension EnvironmentValues {
    /// 單詞比較: where a 近義 / 反義 word tapped in an entry opens (the second window), instead of a page of its own
    var compareOpen: ((String) -> Void)? {
        get { self[CompareOpenKey.self] }
        set { self[CompareOpenKey.self] = newValue }
    }
}

/// two words next to each other (iPad / Mac: left and right; iPhone: top and bottom)
struct ComparePage: View {
    let dict: Dict
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        Group {
            if size == .regular {
                HStack(spacing: 0) {
                    ComparePane(dict: dict, slot: "A")
                    Rectangle().fill(T.fnEdge).frame(width: 1)
                    ComparePane(dict: dict, slot: "B")
                }
            } else {
                VStack(spacing: 0) {
                    ComparePane(dict: dict, slot: "A")
                    Rectangle().fill(T.fnEdge).frame(height: 1)
                    ComparePane(dict: dict, slot: "B")
                }
            }
        }
        .appBackground()
        .navigationTitle(tr("單詞比較"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}

/// one side of 比較: search, pick a word, read its entry (remembered for next time)
struct ComparePane: View {
    let dict: Dict
    let slot: String
    @AppStorage private var key: String
    @State private var query = ""
    @State private var found: [String] = []
    @State private var task: Task<Void, Never>?

    init(dict: Dict, slot: String) {
        self.dict = dict; self.slot = slot
        _key = AppStorage(wrappedValue: "", "compare" + slot)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                TextField(slot == "A" ? trs("第一個詞") : trs("第二個詞"), text: $query)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: query) { search() }
                    .clearButton($query)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.8)))
            .padding(10)
            if !query.isEmpty {
                List(found, id: \.self) { k in
                    Button { key = k; query = "" } label: { DictRow(dict: dict, key: k) }.tip("#選這個詞")
                        .listRowBackground(T.fn.opacity(0.7))
                }
                .scrollContentBackground(.hidden)
            } else if !key.isEmpty, dict.raw.defs.m[key] != nil || dict.baseKeys.contains(key) || dict.isUser(key) {
                ScrollView { DictEntryBody(dict: dict, key: key).dictFontArea().padding(.horizontal).padding(.bottom) }
                    // (a 近義 / 反義 word tapped: opened in the second window)
                    .environment(\.compareOpen, { k in UserDefaults.standard.set(k, forKey: "compareB") })
            } else {
                Text(tr("請先選一個詞")).foregroundStyle(T.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func search() {
        task?.cancel()
        let q = query, d = dict
        guard !q.isEmpty else { found = []; return }
        task = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let r = await Task.detached(priority: .userInitiated) { Lookup.run(d, q) }.value
            guard !Task.isCancelled else { return }
            var out: [String] = []
            for k in r.tones + r.taigi + r.exact + r.contains + r.gloss + r.synonyms where !out.contains(k) { out.append(k) }
            found = Array(out.prefix(40))
        }
    }
}

/// word class lists are worked out once
enum WordClassCache {
    nonisolated(unsafe) static var map: [String: [String]] = [:]
    static let lock = NSLock()
}


/// 收藏 one meaning of a word (with everything that belongs to it: reading, meaning, sentences, recordings)
struct SenseSaveButton: View {
    let item: SavedSense
    @ObservedObject var store: Store
    var body: some View {
        let on = store.isSaved(item)
        Button { withAnimation(.snappy) { store.toggleSaved(item) } } label: {
            Image(systemName: on ? "bookmark.fill" : "bookmark")
                .ffFont(.subheadline, .semibold)
                .foregroundStyle(on ? T.blueInk : T.muted)
                .frame(width: 28, height: 28)
                .background(Circle().fill(on ? T.blue : T.fn.opacity(0.8)))
                .overlay(Circle().stroke(on ? T.blueEdge : T.fnEdge, lineWidth: 1.5))
        }.tip("取消收藏這個意思")
        .buttonStyle(.fangPlain)
        .accessibilityLabel(on ? trs("取消收藏這個意思") : trs("收藏這個意思"))
    }
}

/// a little star in all the tone colours: under a word in 轉換 that's saved or in 不熟
struct ToneStar: View {
    var size: CGFloat = 8
    /// blue: only some meanings of the word are saved
    var blue = false
    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(blue ? AnyShapeStyle(ToneColors.blue)
                             : AnyShapeStyle(AngularGradient(colors: [ToneColors.red, ToneColors.orange, ToneColors.yellow, ToneColors.green,
                                                                      ToneColors.teal, ToneColors.blue, ToneColors.purple, ToneColors.pink, ToneColors.red],
                                                             center: .center)))
            .shadow(color: .black.opacity(0.4), radius: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}


/// a half-width button in 查詞 (two to a row)
struct TileLabel: View {
    let icon: String
    let title: String
    var count: Int? = nil
    var cap = 0
    var body: some View {
        HStack(spacing: 8) {
            if icon == FrequencyRing.icon { FrequencyRingView(size: 15, line: 2.6, fill: 0.7) }
            else { Image(systemName: icon).foregroundStyle(T.oliveInk) }
            Text(title).foregroundStyle(T.glyph).buttonName(0.75, center: false)
            Spacer(minLength: 2)
            if let count { Text(count >= cap ? "\(cap)+" : "\(count)").ffFont(.footnote, mono: true).foregroundStyle(T.muted) }
        }
        .ffFont(.subheadline)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// 依詞類列出: every word class, with how many words it has
struct WordClassListPage: View {
    let dict: Dict
    var body: some View {
        List {
            ForEach(WordClassPage.classes, id: \.self) { c in
                NavigationLink(value: MoreRoute.wordClass(c)) {
                    HStack {
                        Text(c).foregroundStyle(c == "離合詞" ? T.pinkInk : T.glyph)
                        Spacer()
                        Text("\(dict.wordClassCount(c))").ffFont(.footnote, mono: true).foregroundStyle(T.muted)
                    }
                }.tip("#詞類")
            }
            .listRowBackground(T.fn.opacity(0.7))
            // (not a word class: four-character expressions built of words woven together, 生龍活虎, 憑心藉筆)
            Section {
                ForEach(Interleave.lists, id: \.self) { k in
                    NavigationLink(value: MoreRoute.interleave(k)) { Text(Interleave.title(k)).foregroundStyle(T.pinkInk) }.tip("#疊字")
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("依詞類列出"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}


/// 選擇複製: pick which versions to copy, and a Discord style for each one (the text itself is wrapped in it)
struct CopyOptionsSheet: View {
    let texts: [String]
    let names: [String]
    @Environment(\.dismiss) private var dismiss
    @AppStorage("copyHan") private var useHan = true
    @AppStorage("copyRom") private var useRom = true
    @AppStorage("copyZy") private var useZy = true
    @AppStorage("copyStyleHan") private var styleHan = 0
    @AppStorage("copyStyleRom") private var styleRom = 0
    @AppStorage("copyStyleZy") private var styleZy = 0
    @AppStorage("copyPreHan") private var preHan = ""
    @AppStorage("copyPreRom") private var preRom = ""
    @AppStorage("copyPreZy") private var preZy = ""
    @AppStorage("copyGap") private var gap = true
    @State private var done = false

    /// name, and how a line is wrapped: (before, after); block = the whole text at once
    struct Style { let name: String; let before: String; let after: String; var block = false; var lineStart = false }
    static let styles: [Style] = [
        Style(name: "不加", before: "", after: ""),
        Style(name: "**粗體**", before: "**", after: "**"),
        Style(name: "*斜體*", before: "*", after: "*"),
        Style(name: "***粗斜體***", before: "***", after: "***"),
        Style(name: "__底線__", before: "__", after: "__"),
        Style(name: "~~刪除線~~", before: "~~", after: "~~"),
        Style(name: "||暗藏||", before: "||", after: "||"),
        Style(name: "`程式碼`", before: "`", after: "`"),
        Style(name: "```程式區塊```", before: "```\n", after: "\n```", block: true),
        Style(name: "> 引用", before: "> ", after: "", lineStart: true),
        Style(name: "# 大標題", before: "# ", after: "", lineStart: true),
        Style(name: "## 標題", before: "## ", after: "", lineStart: true),
        Style(name: "### 小標題", before: "### ", after: "", lineStart: true),
        Style(name: "-# 小字", before: "-# ", after: "", lineStart: true),
    ]

    static func wrap(_ text: String, _ i: Int) -> String {
        let st = styles[min(max(i, 0), styles.count - 1)]
        if st.block { return st.before + text + st.after }
        // every line on its own, so the marks never run across a line break
        return text.components(separatedBy: "\n").map { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { return line }
            return st.before + t + st.after
        }.joined(separator: "\n")
    }

    private var output: String {
        var parts: [String] = []
        let on = [useHan, useRom, useZy], styles = [styleHan, styleRom, styleZy], pre = [preHan, preRom, preZy]
        for i in 0..<3 where on[i] {
            let t = texts[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            let w = Self.wrap(t, styles[i])
            let p = pre[i].trimmingCharacters(in: .whitespaces)
            if p.isEmpty { parts.append(w) }
            else if Self.styles[min(max(styles[i], 0), Self.styles.count - 1)].block || Self.styles[min(max(styles[i], 0), Self.styles.count - 1)].lineStart { parts.append(p + "\n" + w) }
            else { parts.append(p + " " + w) }
        }
        return parts.joined(separator: gap ? "\n\n" : "\n")
    }

    var body: some View {
        NavigationStack {
            Form {
                typeSection(0, $useHan, $styleHan, $preHan)
                typeSection(1, $useRom, $styleRom, $preRom)
                typeSection(2, $useZy, $styleZy, $preZy)
                Section {
                    Toggle(tr("段落間空一行"), isOn: $gap).tip("段落間空一行")
                } footer: {
                    HelpNote(tr("這些是 Discord 的格式：文字本身會被包起來，例如 **粗體**、||暗藏||、> 引用。"))
                }
                .listRowBackground(T.fn.opacity(0.7))
                Section(tr("預覽")) {
                    Text(output.isEmpty ? trs("未選擇段落") : output)
                        .ffFont(.footnote, mono: true)
                        .foregroundStyle(output.isEmpty ? T.muted : T.glyph)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .listRowBackground(T.fn.opacity(0.7))
                Section {
                    Button {
                        UIPasteboard.general.string = output
                        done = true
                        Task { try? await Task.sleep(nanoseconds: 700_000_000); dismiss() }
                    } label: {
                        Label(done ? trs("已複製") : trs("複製"), systemImage: done ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }.tip("已複製")
                    .softButton()
                    .disabled(output.isEmpty)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 2))
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("選擇複製"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() }.barTip("取消") } }
        }
    }

    private func typeSection(_ i: Int, _ on: Binding<Bool>, _ style: Binding<Int>, _ pre: Binding<String>) -> some View {
        Section {
            Toggle(tr("複製\(names[i])"), isOn: on).tip("複製{0}")
            if on.wrappedValue {
                Picker(tr("格式"), selection: style) {
                    ForEach(0..<Self.styles.count, id: \.self) { Text(trs(Self.styles[$0].name)).tag($0) }
                }.tip("格式")
                .pickerStyle(.menu)
                HStack {
                    Text(tr("前面加")).foregroundStyle(T.muted)
                    TextField(tr("（不加）"), text: pre).multilineTextAlignment(.trailing).clearButton(pre)
                }
            }
        } header: {
            Text(names[i])
        }
        .listRowBackground(T.fn.opacity(0.7))
    }
}

/// 鹿港偏好用詞 …: from 詞彙比較 (各地講法), the words recorded for this place and for no more than one other of the
/// 10 places; the ones only this place has first
struct PlaceWordsPage: View {
    let dict: Dict
    let place: Int
    @AppStorage("rom") private var rom = 0
    // (shown again when 聲調顏色 changes)
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @EnvironmentObject var store: Store
    @State private var query = ""

    /// a spelling typed (皓羅, 台羅, 白話字 or 方音): the words the dictionary's search finds for it, here and 通行; nil: not a spelling
    private var spelledKeys: Set<String>? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, q.unicodeScalars.contains(where: { ConvertEngine.isZy($0.value) || ConvertEngine.isLatinLetter($0.value) }) else { return nil }
        return Set(Lookup.run(dict, q, place: place).taigi + Lookup.run(dict, q, place: -1).taigi)
    }

    struct Word: Hashable {
        let han: String
        let codes: String
        let zh: [String]           // the meanings (華語) it's listed for
        let others: [Int]          // the other place that uses it (empty: only this one)
        let usual: [String]        // the word(s) most places use for the same meaning instead (醫院 → 病院)
    }

    /// "鹿港偏好用詞" (the place's name without its 偏泉腔 / 混合腔)
    static func title(_ dict: Dict, _ place: Int) -> String {
        let n = place < dict.raw.places.count ? dict.raw.places[place] : ""
        return trs(String(n.prefix(2))) + tr("偏好用詞")
    }

    private static var cache: [Int: [Word]] = [:]
    static func words(_ dict: Dict, _ place: Int) -> [Word] {
        if let c = cache[place] { return c }
        // where each word is used, for any meaning (a word that's everywhere for another meaning isn't this place's)
        var placesOf: [String: Set<Int>] = [:]
        for e in dict.raw.cmp { for r in e.rows { placesOf[r.han, default: []].insert(r.place) } }
        var byWord: [String: (codes: String, zh: [String], usual: [String])] = [:]
        var order: [String] = []
        for e in dict.raw.cmp {
            // the words most places use for this meaning (the most places; at least 3)
            var count: [String: Set<Int>] = [:]
            for r in e.rows { count[r.han, default: []].insert(r.place) }
            for r in e.rows where r.place == place {
                guard let ps = placesOf[r.han], ps.count <= 2 else { continue }
                if byWord[r.han] == nil { byWord[r.han] = (r.codes, [], []); order.append(r.han) }
                if !byWord[r.han]!.zh.contains(e.zh) { byWord[r.han]!.zh.append(e.zh) }
                let others = count.filter { $0.key != r.han && $0.value.count >= 3 }
                if let most = others.values.map(\.count).max() {
                    for (h, _) in others.filter({ $0.value.count == most }).sorted(by: { $0.key < $1.key })
                    where !byWord[r.han]!.usual.contains(h) { byWord[r.han]!.usual.append(h) }
                }
            }
        }
        let out = order.compactMap { h -> Word? in
            guard let w = byWord[h] else { return nil }
            return Word(han: h, codes: w.codes, zh: w.zh, others: (placesOf[h] ?? []).subtracting([place]).sorted(), usual: w.usual)
        }
        // only here first, then here and one other place; each in the order of 詞彙比較
        let sorted = out.filter { $0.others.isEmpty } + out.filter { !$0.others.isEmpty }
        cache[place] = sorted
        return sorted
    }

    var body: some View {
        let all = Self.words(dict, place)
        // (the usual word finds the place's: 病院 → 金門 醫院; a spelling, as in the dictionary: the words it finds)
        let spelled = spelledKeys
        let list = query.isEmpty ? all : (spelled != nil ? all.filter { w in
            let k = dict.keyOf(Opt(han: w.han, codes: w.codes.split(separator: " ").map(String.init)))
            return (k != nil && spelled!.contains(k!)) || spelled!.contains { Dict.hanOf($0) == w.han || w.usual.contains(Dict.hanOf($0)) }
        } : all.filter { w in
            w.han.contains(query) || w.zh.contains { $0.contains(query) } || w.usual.contains { $0.contains(query) }
        })
        let only = list.filter { $0.others.isEmpty }, shared = list.filter { !$0.others.isEmpty }
        let name = trs(String((place < dict.raw.places.count ? dict.raw.places[place] : "").prefix(2)))
        List {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                    TextField(tr("台語或華語"), text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .clearButton($query)
                }
                HelpNote(tr("教育部辭典的「詞彙比較」（各地講法）裡，只記在這個地方，或這裡和另外一個地方的詞。只比較這 10 個地方，而且只有調查過的意思。"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
            }
            .listRowBackground(T.fn.opacity(0.7))
            if !only.isEmpty {
                Section(tr("僅\(name)（\(only.count)）")) { ForEach(only, id: \.self) { row($0) } }
                    .listRowBackground(T.fn.opacity(0.7))
            }
            if !shared.isEmpty {
                Section(tr("\(name)和另外一個地方（\(shared.count)）")) { ForEach(shared, id: \.self) { row($0) } }
                    .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .appBackground()
        .navigationTitle(Self.title(dict, place))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }

    @ViewBuilder private func row(_ w: Word) -> some View {
        let key = dict.keyOf(Opt(han: w.han, codes: w.codes.split(separator: " ").map(String.init)))
        // in tone colours, as the place says it (the reading 詞彙比較 gives for this place, its tone changes)
        let own = w.han + "\t" + w.codes
        let colours = toneSys != 0 && !w.codes.isEmpty
        let content = VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if colours {
                    Text(dict.hanText(own, place, base: T.glyph)).scaledFont(18, weight: .semibold).toneGlow()
                    Text(dict.wordText(own, rom, place)).toneGlow().latFont(15).foregroundStyle(T.readingInk)
                } else {
                    Text(w.han).scaledFont(18, weight: .semibold).foregroundStyle(T.glyph)
                    if !w.codes.isEmpty {
                        Text(dict.codes(w.codes, rom, place)).latFont(15).foregroundStyle(T.readingInk)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Chip(text: tr("華"), fill: T.blue, edge: T.blueEdge, ink: T.blueInk)
                Text(w.zh.joined(separator: "、")).ffFont(.footnote).foregroundStyle(T.glyph).lineLimit(2)
            }
            // what most places say instead, each in a box
            if !w.usual.isEmpty {
                HStack(alignment: .center, spacing: 6) {
                    Text(tr("一般講：")).ffFont(.caption).foregroundStyle(T.muted)
                    ForEach(w.usual.prefix(4), id: \.self) { h in
                        Text(h).ffFont(.subheadline).foregroundStyle(T.oliveInk)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 7).fill(T.olive))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(T.oliveEdge, lineWidth: 1.2))
                    }
                }
            }
            if !w.others.isEmpty {
                Text(tr("也在：") + w.others.compactMap { $0 < dict.raw.places.count ? trs(String(dict.raw.places[$0].prefix(2))) : nil }.joined(separator: "、"))
                    .ffFont(.caption).foregroundStyle(T.muted)
            }
        }
        if let key, dict.raw.defs.m[key] != nil {
            NavigationLink(value: DictKey(k: key)) { content }.tip("#詞條")
        } else {
            content
        }
    }
}


/// the three 腔 the places lean to, each in a colour of its own: 泉 teal (台語's 6th tone), 混 orange, 漳 purple
enum TwGroup {
    static func color(_ kind: String) -> Color {
        kind == "泉" ? ToneColors.teal : kind == "混" ? ToneColors.orange : ToneColors.purple
    }
    /// a place's 腔 colour (none for 通行)
    static func color(_ places: [String], _ p: Int) -> Color? {
        guard p >= 0, p < places.count else { return nil }
        for k in ["泉", "混", "漳"] where places[p].contains(k) { return color(k) }
        return nil
    }
    /// in colour: every place when 通行 is the one chosen, else only the chosen place
    static func lit(_ p: Int, _ chosen: Int) -> Bool { chosen == -1 || (p >= 0 && p == chosen) }
}

/// 台語: 通行 and every 腔口 with its reading; the one chosen in green, the others grey (the way 客語's accents are
/// shown); a reading the dictionary doesn't give (worked out by rule) is marked 推測
struct TwPlaceRows: View {
    let dict: Dict
    let key: String
    /// 轉換's 選腔口的讀音: tapping a place picks it (and the one picked is in colour)
    var onPick: ((Int) -> Void)? = nil
    var picked: Int? = nil
    /// the 通行 cell, the three groups (beside the map they're shown apart)
    var common = true
    var groups = true
    /// 轉換, one 字 at a time: only this syllable of the word (each place's way of saying that 字)
    var syl: Int? = nil
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @ObservedObject private var hover = TwMapHover.shared
    /// the 腔 the places lean to, in this order
    private static let kinds = ["泉", "混", "漳"]
    var body: some View {
        // 通行 first; then the places by 腔 (偏泉腔, 混合腔, 偏漳腔), as many to a row as fit, each as wide as its
        // name and readings (never cut or broken onto two lines: a place that doesn't fit goes on the next line)
        // (a 方言詞, 柑仔得: only the places that say it, not every place nor 通行)
        if !dict.raw.places.isEmpty {
            let local = dict.raw.loc?[key]?.filter { $0 < dict.raw.places.count }
            let all = local ?? Array(dict.raw.places.indices)
            VStack(alignment: .leading, spacing: 10) {
                if local == nil && common { cell(-1) }
                if groups {
                    ForEach(Self.kinds, id: \.self) { k in
                        let ps = all.filter { dict.raw.places[$0].contains(k) }
                        if !ps.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                // (the 腔 in its colour; lit with 通行 chosen, or when the place chosen is one of its)
                                let on = TwGroup.lit(-2, picked ?? place) || ps.contains(picked ?? place)
                                Text(trs(k)).ffFont(.caption, .bold).foregroundStyle(on ? T.glyph : T.muted)
                                    .modifier(TwGroupBadge(color: TwGroup.color(k), on: on))
                                FlowLayout(spacing: 8) {
                                    ForEach(ps, id: \.self) { p in cell(p).frame(minWidth: 78) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder private func cell(_ p: Int) -> some View {
        let mine = picked.map { $0 == p } ?? (p == place)
        // (a place in its 腔's colour: all of them with 通行 chosen, else only the one chosen)
        let lit = TwGroup.lit(p, picked ?? place) && !(onPick == nil && dict.usage(key)?.other[p] != nil) ? TwGroup.color(dict.raw.places, p) : nil
        let one = syl.map { dict.sylAt(key, $0, p) }
        // (a word 轉換 put together from its 字: each 字 as the place says it)
        let made = syl == nil && onPick != nil ? dict.composedCodes(key, p) : nil
        let guessed = one?.guessed ?? (p >= 0 && !dict.guessedSyllables(key, p).isEmpty)
        let name = trs(p < 0 ? "通行" : String(dict.raw.places[p].prefix(2)))
        // (a word's own page: a place that says another word for it, faint)
        let away = onPick == nil && p >= 0 && dict.usage(key)?.other[p] != nil
        let v = VStack(alignment: .center, spacing: 2) {
            HStack(spacing: 3) {
                // (never on two lines, one character under the other)
                Group {
                    if let lit {
                        Chip(text: name, fill: lit.opacity(0.28), edge: lit, ink: T.glyph)
                    } else {
                        Chip(text: name, fill: mine ? T.twFill : T.fn, edge: mine ? T.twEdge : T.fnEdge, ink: mine ? T.twInk : T.muted)
                    }
                    if guessed { Text(tr("推測")).ffFont(.caption2).foregroundStyle(T.muted) }
                }
                .lineLimit(1).fixedSize()
            }
            if let one {
                Text(dict.codes(one.code, rom, p)).latFont(15).foregroundStyle(T.readingInk).lineLimit(1)
                Text(dict.codes(one.code, 3, p)).ffFont(.caption).foregroundStyle(T.purpleInk).hongimLine().lineLimit(1)
                if p >= 0, let ck = one.charKey {
                    ForEach(dict.alsoSaid(ck, p), id: \.self) { x in
                        Text(tr("也講") + " " + dict.codes(x, rom, p)).ffFont(.caption2).foregroundStyle(T.muted).lineLimit(1)
                    }
                }
            } else if let made {
                Text(dict.codes(made, rom, p)).latFont(15).foregroundStyle(T.readingInk).lineLimit(1)
                Text(dict.codes(made, 3, p)).ffFont(.caption).foregroundStyle(T.purpleInk).hongimLine().lineLimit(1)
            } else {
            Text(dict.wordText(key, rom, p)).latFont(15).foregroundStyle(T.readingInk).lineLimit(1)
            Text(dict.wordText(key, 3, p)).ffFont(.caption).foregroundStyle(T.purpleInk).hongimLine().lineLimit(1)
            if p >= 0 {
                ForEach(dict.alsoSaid(key, p), id: \.self) { x in
                    Text(tr("也講") + " " + dict.codes(x, rom, p) + (dict.isContraction(x, key) ? trs("（合音）") : "")).ffFont(.caption2).foregroundStyle(T.muted).lineLimit(1)
                }
            }
            }
        }
        .fixedSize()
        // (pointed at, or tapped: the square lights up, and its dot on the map swells)
        let hot = p >= 0 && hover.place == p
        let glow = lit ?? T.btnEdge
        if let onPick {
            Button { onPick(p); if p >= 0 { TwMapHover.shared.flash(p) } } label: {
                v.padding(6).background(RoundedRectangle(cornerRadius: 10).fill(lit.map { $0.opacity(hot ? 0.34 : 0.16) } ?? (mine ? T.twFill.opacity(hot ? 0.6 : 0.35) : (hot ? glow.opacity(0.22) : T.fn.opacity(0.45)))))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(glow.opacity(hot ? 0.9 : 0), lineWidth: 1.5))
                    .shadow(color: glow.opacity(hot ? 0.55 : 0), radius: hot ? 8 : 0)
            }.tip("#各地唸法")
            .buttonStyle(.plain)
            .onHover { h in if p >= 0 { TwMapHover.shared.point(h ? p : nil, from: p) } }
            .animation(.easeInOut(duration: 0.25), value: hot)
        } else {
            v.opacity(away ? 0.4 : 1).padding(4)
                .background(RoundedRectangle(cornerRadius: 10).fill(glow.opacity(hot ? 0.2 : 0)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(glow.opacity(hot ? 0.85 : 0), lineWidth: 1.5))
                .shadow(color: glow.opacity(hot ? 0.5 : 0), radius: hot ? 8 : 0)
                .contentShape(RoundedRectangle(cornerRadius: 10))
                .onHover { h in if p >= 0 { TwMapHover.shared.point(h ? p : nil, from: p) } }
                .onTapGesture { if p >= 0 { TwMapHover.shared.flash(p) } }
                .animation(.easeInOut(duration: 0.25), value: hot)
        }
    }
}

/// two pages side by side (swipe between them, or tap a tab). The pages are laid out once and only slid: a swipe moves
/// them with the finger (or a trackpad), and letting go sends them the rest of the way in one movement. (It was a scroll
/// view that several things moved at once: its own paging, the page kept, its height changing half way.)
struct SwipePages<A: View, B: View>: View {
    let titles: [String]
    @AppStorage("entry.page") private var page = 0
    /// where the pages are: 0 the first, 1 the second, between them during a swipe (nil: where `page` says)
    @State private var at: CGFloat?
    /// each page's own height (measured)
    @State private var heights: [Int: CGFloat] = [:]
    @State private var slide = PageSlide.Shown()
    let first: A
    let second: B
    init(_ titles: [String], @ViewBuilder first: () -> A, @ViewBuilder second: () -> B) {
        self.titles = titles; self.first = first(); self.second = second()
    }
    private var shown: Int { min(max(page, 0), 1) }
    private var spot: CGFloat { at ?? CGFloat(shown) }
    /// (between the two pages' heights during a swipe, so nothing below jumps)
    private var height: CGFloat? {
        guard let a = heights[0], let b = heights[1] else { return heights[shown] }
        return a + (b - a) * spot
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ForEach(Array(titles.enumerated()), id: \.offset) { i, t in
                    tab(i, t).softButton().accessibilityAddTraits(page == i ? .isSelected : [])
                }
            }
            .buttonBorderShape(.capsule)
            .frame(maxWidth: .infinity)
            ZStack(alignment: .topLeading) {
                part(first, 0)
                part(second, 1)
            }
            .frame(height: height, alignment: .top)
            .clipped()
            .background(PageSwipe(from: { slide.at ?? spot }, moved: { at = $0 }, ended: { to, speed in settle(to, speed) }))
            .onChange(of: page) { if at != CGFloat(shown) { withAnimation(.snappy) { at = CGFloat(shown) } } }
            .padding(.horizontal, -16).padding(.vertical, -6)
        }
        // (a source tapped on the other page, or under both: its meanings are on the first)
        .onSourceTap { go(0) }
    }

    /// (a little room inside each page, 16 and 6 of it taken back outside: the boxes' edges and a lit box's glow were cut
    /// off. Each page as tall as its own content)
    private func part<V: View>(_ v: V, _ i: Int) -> some View {
        v.padding(.horizontal, 20).padding(.vertical, 10)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[i] = $0 }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .modifier(PageSlide(x: CGFloat(i) - spot, shown: i == 0 ? slide : nil))
            .allowsHitTesting(page == i)
            .accessibilityHidden(page != i)
    }

    private func go(_ i: Int) {
        guard page != i else { return }
        withAnimation(.snappy) { at = CGFloat(i); page = i }
    }
    /// let go: the rest of the way, going on at the speed it had (pages a second)
    private func settle(_ i: Int, _ speed: CGFloat) {
        let way = CGFloat(i) - spot
        let v = abs(way) > 0.01 ? min(max(speed / way, 0), 12) : 0
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 240, damping: 31, initialVelocity: v)) { at = CGFloat(i); page = i }
    }
    private func tab(_ i: Int, _ t: String) -> some View {
        // (plain glass; the one shown has its words lit in the colour of the app's borders)
        let on = page == i, light = T.edgeLight
        return Button { go(i) } label: {
            Text(t).ffFont(.subheadline, .semibold)
                .foregroundStyle(on ? light : T.glyph)
                .shadow(color: light.opacity(on ? 0.8 : 0), radius: on ? 6 : 0)
                .padding(.horizontal, 6)
                .animation(.easeInOut(duration: 0.2), value: on)
        }.tip(t)
    }
}

/// a page x of its own widths to the right of its place
private struct PageSlide: GeometryEffect {
    /// where the pages are on the screen now (a swipe can catch them on their way)
    final class Shown: @unchecked Sendable { var at: CGFloat? }
    var x: CGFloat
    let shown: Shown?
    var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        shown?.at = -x
        return ProjectionTransform(CGAffineTransform(translationX: x * size.width, y: 0))
    }
}

/// SwipePages' swipes: a pan of its own on the scroll view around the pages, which waits for it. It only begins sideways,
/// toward a page there is, so scrolling up and down, a row that scrolls sideways itself and the swipe back stay as they are
private struct PageSwipe: UIViewRepresentable {
    let from: () -> CGFloat
    let moved: (CGFloat) -> Void
    /// (the page it ends on, and how fast it was going, in pages a second)
    let ended: (Int, CGFloat) -> Void

    final class Pad: UIView, UIGestureRecognizerDelegate {
        var swipe: PageSwipe?
        private weak var host: UIScrollView?
        private lazy var pan: UIPanGestureRecognizer = {
            let p = UIPanGestureRecognizer(target: self, action: #selector(panned))
            p.maximumNumberOfTouches = 1
            p.allowedScrollTypesMask = .continuous
            p.delegate = self
            return p
        }()
        private var start: CGFloat = 0
        private var speed: CGFloat = 0
        private var lastMove = 0.0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            host = nil
            guard window != nil else { return }
            var v = superview
            while let u = v, !(u is UIScrollView) { v = u.superview }
            host = v as? UIScrollView
            (host ?? superview)?.addGestureRecognizer(pan)
        }

        @objc private func panned(_ g: UIPanGestureRecognizer) {
            guard let swipe, bounds.width > 0 else { return }
            let w = bounds.width, here = start - g.translation(in: self).x / w
            switch g.state {
            case .began:
                // (from where the pages are, also on their way; not with a jump of the few points it took to begin)
                g.setTranslation(.zero, in: self)
                start = min(max(swipe.from(), 0), 1)
                speed = 0
            case .changed:
                speed = -g.velocity(in: self).x / w
                lastMove = CACurrentMediaTime()
                // (past the first or last page: it gives a little)
                swipe.moved(here < 0 ? here * 0.25 : here > 1 ? 1 + (here - 1) * 0.25 : here)
            case .ended, .cancelled, .failed:
                // (a trackpad says it stands still when it's let go: the speed it had just before)
                let v = -g.velocity(in: self).x / w
                let s = abs(v) > 0.05 ? v : CACurrentMediaTime() - lastMove < 0.1 ? speed : 0
                let home = start.rounded(), gone = here - home
                var to = home
                if s > 0.4 { to = gone > -0.05 ? home + 1 : home }
                else if s < -0.4 { to = gone < 0.05 ? home - 1 : home }
                else if gone > 1.0 / 6 { to = home + 1 } else if gone < -1.0 / 6 { to = home - 1 }
                swipe.ended(Int(min(max(to, 0), 1)), s)
            default: break
            }
        }

        private func inside(_ g: UIGestureRecognizer) -> Bool { bounds.contains(g.location(in: self)) }
        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === pan else { return super.gestureRecognizerShouldBegin(g) }
            guard let swipe, inside(g) else { return false }
            let t = pan.translation(in: self), v = pan.velocity(in: self)
            let dx = t.x != 0 || t.y != 0 ? t.x : v.x, dy = t.x != 0 || t.y != 0 ? t.y : v.y
            guard abs(dx) > abs(dy) * 1.2 else { return false }
            let p = swipe.from()
            if dx > 0 ? p < 0.01 : p > 0.99 { return false }
            // (on a row that scrolls sideways itself)
            var h = host?.hitTest(pan.location(in: host), with: nil)
            while let u = h, u !== host {
                if let s = u as? UIScrollView, s.isScrollEnabled, s.contentSize.width > s.bounds.width + 1 { return false }
                h = u.superview
            }
            return true
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { bounds.contains(touch.location(in: self)) }
        /// (the scroll view around it waits until this one says it isn't a swipe)
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other === host?.panGestureRecognizer
        }
    }

    func makeUIView(context: Context) -> Pad {
        let p = Pad()
        p.isUserInteractionEnabled = false
        p.swipe = self
        return p
    }
    func updateUIView(_ p: Pad, context: Context) { p.swipe = self }
}

/// every 腔口's reading and a map of Taiwan: the map beside the three groups (泉, 混, 漳), as tall as they are,
/// when there's room; under them when not
struct TwPlacesAndMap: View {
    let dict: Dict
    let key: String
    /// a word tapped in 讀音從哪裡來's lists: opened the way the entry opens a word tapped in its sentences
    var open: (String) -> Void = { _ in }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 10) {
                    TwPlaceRows(dict: dict, key: key, groups: false)
                    HStack(alignment: .top, spacing: 16) {
                        TwPlaceRows(dict: dict, key: key, common: false).frame(minWidth: 360, maxWidth: .infinity, alignment: .leading)
                        TaiwanMap(dict: dict, key: key).frame(width: 260).frame(minHeight: 200, maxHeight: .infinity)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minWidth: 640)
                VStack(alignment: .center, spacing: 12) {
                    TwPlaceRows(dict: dict, key: key).frame(maxWidth: .infinity, alignment: .leading)
                    TaiwanMap(dict: dict, key: key).frame(height: 280)
                }
            }
            Text(tr("地圖上的點是辭典記錄各地讀音的地方，不是腔口的界線。")).ffFont(.caption2).foregroundStyle(T.muted)
            // (where each worked-out reading comes from, so you can judge it yourself: right under the map)
            PlaceSources(dict: dict, key: key, open: open).padding(.top, 10)
        }
    }
}

/// 讀音推測來源 (under the map), only the readings worked out (the dictionary's own aren't listed): for each 字 of the word, each place's reading of it and where that comes from: the
/// dictionary's own reading of this word there, or worked out (推測) from the 字's own entry; and how many of the
/// dictionary's words have the 字 said that way in that place. Tap the number: those words open right below, with
/// their meanings; tap one of them for its entry. Laid out like 各地讀音: by 腔. (No List and no links: a row with
/// several links in it opened all of them, one page on top of another.)
struct PlaceSources: View {
    let dict: Dict
    let key: String
    let open: (String) -> Void
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    /// the list opened: (syllable, place)
    @State private var shown: [Int]?
    private static let kinds = ["泉", "混", "漳"]

    /// a place's reading of syllable j that the dictionary doesn't give for this word, but was worked out
    /// (推測 by rule, or taken from the 字's own reading): the only ones shown here
    private func estimated(_ j: Int, _ p: Int) -> Bool {
        let s = dict.sylAt(key, j, p)
        let stated = !s.guessed && dict.raw.dia[key] != nil && dict.isStated(key, p)
        return !stated && (s.guessed || (s.charKey != nil && s.charKey != key))
    }

    var body: some View {
        let han = Array(Dict.hanOf(key)).map(String.init)
        let n = dict.sylCount(key)
        let places = dict.raw.places.indices
        // (the syllables with a place's reading worked out; the others are all the dictionary's own)
        let shownSyl = (0..<n).filter { j in places.contains { estimated(j, $0) } }
        if !shownSyl.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("讀音推測來源")).ffFont(.headline).foregroundStyle(T.glyph)
                HelpNote(tr("只列出辭典沒有記錄、照規則推測的讀音（「推測」）或照那個字自己的讀音（「照字」）。數字是辭典裡有幾個詞，這個字在那個地方也這樣講；點數字看那些詞。"))
                    .ffFont(.caption).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(shownSyl.enumerated()), id: \.element) { idx, j in
                    let ch: String? = han.count == n ? han[j] : nil
                    // (a line between the characters, in the theme's own edge colour)
                    if idx > 0 { Rectangle().fill(T.fnEdge).frame(height: 1).padding(.vertical, 2) }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if let ch { Text(ch).scaledFont(22, weight: .semibold).foregroundStyle(T.glyph) }
                            Text(dict.codes(dict.sylAt(key, j, -1).code, rom, -1)).latFont(15).foregroundStyle(T.readingInk)
                            Text(tr("（通行）")).ffFont(.caption).foregroundStyle(T.muted)
                        }
                        ForEach(Self.kinds, id: \.self) { k in
                            let ps = places.filter { dict.raw.places[$0].contains(k) && estimated(j, $0) }
                            if !ps.isEmpty {
                                // (the same look as 各地讀音 above: the 腔 in its colour, each place as a chip with its reading)
                                HStack(alignment: .top, spacing: 8) {
                                    let on = TwGroup.lit(-2, place) || ps.contains(place)
                                    Text(trs(k)).ffFont(.caption, .bold).foregroundStyle(on ? T.glyph : T.muted)
                                        .modifier(TwGroupBadge(color: TwGroup.color(k), on: on))
                                    FlowLayout(spacing: 8) {
                                        ForEach(ps, id: \.self) { p in cell(j, ch, p).frame(minWidth: 78) }
                                    }
                                }
                            }
                        }
                        if let sh = shown, sh[0] == j, let ch { words(ch, sh[1], j) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ j: Int, _ ch: String?, _ p: Int) -> some View {
        let s = dict.sylAt(key, j, p)
        let words = ch.map { dict.placeEvidence($0, code: s.code, place: p) } ?? []
        let on = shown == [j, p]
        let mine = p == place
        let lit = TwGroup.lit(p, place) ? TwGroup.color(dict.raw.places, p) : nil
        let name = trs(String(dict.raw.places[p].prefix(2)))
        VStack(alignment: .center, spacing: 2) {
            Group {
                if let lit {
                    Chip(text: name, fill: lit.opacity(0.28), edge: lit, ink: T.glyph)
                } else {
                    Chip(text: name, fill: mine ? T.twFill : T.fn, edge: mine ? T.twEdge : T.fnEdge, ink: mine ? T.twInk : T.muted)
                }
            }
            .lineLimit(1).fixedSize()
            Text(dict.codes(s.code, rom, p)).latFont(15).foregroundStyle(T.readingInk).lineLimit(1)
            Text(dict.codes(s.code, 3, p)).ffFont(.caption).foregroundStyle(T.purpleInk).hongimLine().lineLimit(1)
            // where it's from
            Text(s.guessed ? tr("推測") : tr("照字")).ffFont(.caption2)
                .foregroundStyle(s.guessed ? T.rustInk : T.muted)
            if let ck = s.charKey, s.charKey != key {
                Text(tr("從「") + Dict.hanOf(ck) + tr("」")).ffFont(.caption2).foregroundStyle(T.muted).lineLimit(1)
            }
            if !words.isEmpty {
                Button { withAnimation(.snappy) { shown = on ? nil : [j, p] } } label: {
                    HStack(spacing: 3) {
                        Text(tr("\(words.count) 個詞"))
                        Image(systemName: on ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .ffFont(.caption2, .semibold).foregroundStyle(on ? T.glyph : T.btnInk)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(on ? T.btn : T.fn))
                    .overlay(Capsule().stroke(on ? T.btnInk.opacity(0.5) : T.fnEdge, lineWidth: 1))
                }.tip("{0} 個詞")
                .buttonStyle(.borderless)
                .padding(.top, 2)
            }
        }
        .fixedSize()
    }

    /// the words with the 字 said this way in the place, most common first; tap one for its entry
    private func words(_ ch: String, _ p: Int, _ j: Int) -> some View {
        let s = dict.sylAt(key, j, p)
        let ws = dict.placeEvidence(ch, code: s.code, place: p)
        return VStack(alignment: .leading, spacing: 0) {
            Text(tr("\(dict.raw.places[p].prefix(2))：「\(ch)」這樣講的詞")).ffFont(.subheadline, .semibold).foregroundStyle(T.muted)
                .padding(.bottom, 4)
            ForEach(ws.prefix(200), id: \.self) { k in
                Button { open(k) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Dict.hanOf(k)).scaledFont(19, weight: .semibold).foregroundStyle(T.glyph)
                        Text(dict.wordText(k, rom, p)).latFont(14).foregroundStyle(T.readingInk)
                        if let g = dict.gl[k], !g.isEmpty {
                            Text(g.map { $0.t }.joined(separator: "、")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
                        } else if let t = dict.defText(k) {
                            Text(t.replacingOccurrences(of: "\n", with: " ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(T.muted)
                    }
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }.tip("#詞條")
                .buttonStyle(.borderless)
                Divider()
            }
            if ws.count > 200 { Text(tr("前 200 個")).ffFont(.caption).foregroundStyle(T.muted).padding(.top, 4) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.6)))
    }
}

/// 泉, 混, 漳 in a circle; in English their names are words, so a capsule as wide as the longest (the rows after them line up)
private struct TwGroupBadge: ViewModifier {
    let color: Color
    let on: Bool
    func body(content: Content) -> some View {
        content.lineLimit(1).fixedSize()
            .frame(width: UILang.english ? 54 : 22, height: 24)
            .background(Capsule().fill(color.opacity(on ? 0.55 : 0.18)))
            .overlay(Capsule().stroke(color.opacity(on ? 1 : 0.4), lineWidth: 1.5))
    }
}

/// a map of Taiwan: the outline, and where each 腔口 of the dictionary was recorded, with the word's reading there
struct TaiwanMap: View {
    let dict: Dict
    let key: String
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    /// the coast (longitude, latitude), going round from 富貴角; drawn simply, for showing where the places are
    static let taiwan: [(Double, Double)] = [
        (121.54, 25.30), (121.64, 25.21), (121.75, 25.15), (121.84, 25.12), (122.00, 25.01), (121.92, 24.93), (121.86, 24.87),
        (121.83, 24.72), (121.87, 24.59), (121.84, 24.52), (121.80, 24.44), (121.72, 24.28), (121.68, 24.18), (121.62, 23.98),
        (121.58, 23.80), (121.52, 23.60), (121.47, 23.40), (121.40, 23.18), (121.35, 23.06), (121.22, 22.88), (121.15, 22.75),
        (121.03, 22.62), (120.92, 22.40), (120.88, 22.25), (120.86, 22.06), (120.85, 21.90), (120.79, 21.94), (120.73, 21.93),
        (120.70, 22.02), (120.70, 22.10), (120.62, 22.27), (120.58, 22.37), (120.45, 22.46), (120.35, 22.55), (120.28, 22.62),
        (120.24, 22.75), (120.20, 22.86), (120.15, 23.00), (120.08, 23.10), (120.09, 23.22), (120.14, 23.35), (120.15, 23.46),
        (120.17, 23.62), (120.21, 23.73), (120.26, 23.86), (120.36, 23.98), (120.43, 24.07), (120.51, 24.20), (120.55, 24.30),
        (120.61, 24.42), (120.67, 24.51), (120.74, 24.60), (120.83, 24.68), (120.90, 24.78), (120.96, 24.86), (121.02, 24.95),
        (121.10, 25.05), (121.20, 25.10), (121.33, 25.14), (121.40, 25.18), (121.47, 25.25)]
    static let penghu: [(Double, Double)] = [(119.54, 23.70), (119.62, 23.68), (119.70, 23.62), (119.66, 23.53), (119.58, 23.54), (119.52, 23.60)]
    /// 金門 (drawn in the box at the top left: it's far to the west)
    static let kinmen: [(Double, Double)] = [(118.24, 24.45), (118.31, 24.50), (118.40, 24.50), (118.47, 24.46), (118.44, 24.41), (118.36, 24.40), (118.29, 24.42)]
    static let kdx = 0.80, kdy = 0.55
    /// where each place is (by the first two characters of its name), and which side its label goes on
    static let spots: [String: (Double, Double, Int)] = [
        "鹿港": (120.43, 24.06, -1), "三峽": (121.37, 24.93, -1), "臺北": (121.52, 25.04, 1), "宜蘭": (121.75, 24.75, 1),
        "臺南": (120.20, 23.00, -1), "高雄": (120.30, 22.63, -1), "金門": (118.37 + 0.80, 24.45 + 0.55, 1), "馬公": (119.57, 23.57, 0),
        "新竹": (120.97, 24.80, -1), "臺中": (120.68, 24.15, 1)]
    static let lon0 = 118.85, lon1 = 122.25, lat0 = 25.45, lat1 = 21.80
    static let kx = cos(23.7 * Double.pi / 180)
    static var aspect: CGFloat { CGFloat((lon1 - lon0) * kx / (lat0 - lat1)) }

    @ObservedObject private var hover = TwMapHover.shared

    var body: some View {
        let local = dict.raw.loc?[key]?.filter { $0 < dict.raw.places.count }
        // (another word said there: its dot faint, with that word in place of the reading)
        let other = dict.usage(key)?.other ?? [:]
        let shown = Set(local ?? dict.raw.places.indices.filter { other[$0] == nil })
        let places = dict.raw.places
        GeometryReader { geo in
            // (the map as big as fits, at the top)
            let size = geo.size
            let w0 = size.width, h0 = w0 / Self.aspect
            let h = h0 > size.height ? size.height : h0
            let w = h0 > size.height ? h * Self.aspect : w0
            let ox = (size.width - w) / 2
            let pt: (Double, Double) -> CGPoint = { lon, lat in
                CGPoint(x: ox + CGFloat((lon - Self.lon0) * Self.kx / ((Self.lon1 - Self.lon0) * Self.kx)) * w,
                        y: CGFloat((Self.lat0 - lat) / (Self.lat0 - Self.lat1)) * h)
            }
            ZStack(alignment: .topLeading) {
                // the coast
                Canvas { ctx, _ in
                    for (ps, dx, dy) in [(Self.taiwan, 0.0, 0.0), (Self.penghu, 0.0, 0.0), (Self.kinmen, Self.kdx, Self.kdy)] {
                        var path = Path()
                        for (i, q) in ps.enumerated() { let o = pt(q.0 + dx, q.1 + dy); if i == 0 { path.move(to: o) } else { path.addLine(to: o) } }
                        path.closeSubpath()
                        ctx.fill(path, with: .color(T.fn.opacity(0.55)))
                        ctx.stroke(path, with: .color(T.muted.opacity(0.8)), lineWidth: 1.5)
                    }
                    let a = pt(118.17 + Self.kdx, 24.58 + Self.kdy), b = pt(118.55 + Self.kdx, 24.33 + Self.kdy)
                    ctx.stroke(Path(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)), with: .color(T.muted.opacity(0.5)),
                               style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                }
                // the places: a dot each, with its name and the word's reading there (pointed at, or its square beside
                // the map pointed at: the dot and its reading swell and light up)
                ForEach(places.indices, id: \.self) { p in
                    let name = String(places[p].prefix(2))
                    if let s = Self.spots[name] {
                        spot(p, name, side: s.2, on: shown.contains(p), other: other[p] ?? "", places: places)
                            .position(pt(s.0, s.1))
                    }
                }
            }
        }
        .aspectRatio(Self.aspect, contentMode: .fit)
    }

    private func spot(_ p: Int, _ name: String, side: Int, on: Bool, other: String, places: [String]) -> some View {
        let mine = p == place
        let hot = hover.place == p
        // (the dot in its 腔's colour: every place's with 通行 in 設定, else only the place chosen)
        let lit = on && TwGroup.lit(p, place) ? TwGroup.color(places, p) : nil
        let glow = lit ?? (on ? T.btnEdge : T.muted)
        let dot = Circle()
            .fill(lit ?? (on ? T.muted.opacity(hot ? 1 : 0.75) : T.muted.opacity(0.3)))
            .frame(width: 10, height: 10)
            .scaleEffect(hot ? 1.8 : 1)
            .shadow(color: glow.opacity(hot ? 0.9 : 0), radius: hot ? 7 : 0)
        let texts = VStack(alignment: side < 0 ? .trailing : (side > 0 ? .leading : .center), spacing: 1) {
            Text(trs(name)).font(.system(size: 11, weight: .bold))
                .foregroundStyle(mine ? (lit ?? T.twInk) : (on ? T.glyph : T.muted.opacity(0.6)))
            Text(on ? String(dict.wordText(key, min(rom, 2), p).characters) : other).font(.system(size: 11, weight: hot ? .semibold : .regular))
                .foregroundStyle(on ? (mine ? (lit ?? T.twInk) : T.readingInk) : T.muted)
                .brightness(hot ? 0.15 : 0)
        }
        .fixedSize()
        .scaleEffect(hot ? 1.18 : 1, anchor: side < 0 ? .trailing : (side > 0 ? .leading : .top))
        .shadow(color: glow.opacity(hot ? 0.75 : 0), radius: hot ? 6 : 0)
        return dot
            .overlay(alignment: side < 0 ? .trailing : (side > 0 ? .leading : .top)) {
                texts.offset(x: side < 0 ? -13 : (side > 0 ? 13 : 0), y: side == 0 ? 13 : 0)
            }
            .frame(width: 26, height: 26)
            .contentShape(Circle())
            .onHover { h in TwMapHover.shared.point(h ? p : nil, from: p) }
            .onTapGesture { TwMapHover.shared.flash(p) }
            .animation(.spring(response: 0.32, dampingFraction: 0.62), value: hot)
            .accessibilityLabel(trs(name))
    }
}

/// the place pointed at (or tapped) on 各地讀音: on the map, its dot and reading swell and light up; beside the map,
/// its square lights up. Either side points it out to the other
@MainActor
final class TwMapHover: ObservableObject {
    static let shared = TwMapHover()
    @Published private(set) var place: Int?
    private var clear: Task<Void, Never>?
    /// the pointer onto a place (nil: off it again)
    func point(_ p: Int?, from: Int) {
        clear?.cancel()
        if let p { place = p } else if place == from { place = nil }
    }
    /// a tap (no pointer, on a touch screen): lit for a moment
    func flash(_ p: Int) {
        clear?.cancel()
        place = p
        clear = Task { try? await Task.sleep(nanoseconds: 1_400_000_000); if !Task.isCancelled { place = nil } }
    }
}

extension Dict {
    /// 聲調顏色 in 轉換: the tone of every syllable of every word, working through the whole text
    /// (punctuation and line ends close a tone group). item index -> (tokens, tones)
    func convItemTones(_ items: [ConvItem], _ place: Int) -> [Int: (tokens: [String], tones: [Int])] {
        var units: [ToneUnit] = []
        var ranges: [Int: (tokens: [String], from: Int, to: Int)] = [:]
        var prevKey: String? = nil
        func endPhrase() { if !units.isEmpty { units[units.count - 1].phraseEnd = true } }
        // the word right after each word (not across punctuation or a line end): to tell a 量詞 (這款種)
        var nextKeyOf: [Int: String] = [:]
        var upcoming: String? = nil
        for i in items.indices.reversed() {
            let it = items[i]
            if it.space { continue }
            if it.newline || it.raw != nil || it.current.codes == nil { upcoming = nil; continue }
            if let up = upcoming { nextKeyOf[i] = up }
            upcoming = keyOf(it.current)
        }
        for (i, it) in items.enumerated() {
            if it.newline { endPhrase(); prevKey = nil; continue }
            if it.space { continue }
            if let raw = it.raw {
                if ConvertEngine.isPunct(raw) && !ConvertEngine.openers.contains(raw) { endPhrase() }
                prevKey = nil
                continue
            }
            guard let codes = it.current.codes else { endPhrase(); prevKey = nil; continue }
            let key = keyOf(it.current)
            let tokens: [String]
            if let key, baseKeys.contains(key), it.current.parent == nil { tokens = tokensFor(key, place) }
            else { tokens = (it.current.tokens ?? codes.joined(separator: " ")).split(separator: " ").map(String.init) }
            let u = toneUnits(tokens: tokens, key: key, after: prevKey, before: nextKeyOf[i])
            prevKey = key
            // a word that starts with "--" (--ah): the syllable before it keeps its tone
            if tokens.first == "--", !units.isEmpty { units[units.count - 1].beforeLight = true }
            // a word that starts with 仔: 仔-sandhi on the syllable before it
            if it.current.han?.first == "仔", !units.isEmpty { units[units.count - 1].beforeA = true }
            ranges[i] = (tokens, units.count, units.count + u.count)
            units += u
        }
        endPhrase()
        let tones = realizedTones(units, place)
        return ranges.mapValues { (tokens: $0.tokens, tones: Array(tones[$0.from..<$0.to])) }
    }
}
