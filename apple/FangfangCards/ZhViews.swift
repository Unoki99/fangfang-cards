import SwiftUI

// MARK: - 華語: 詞典 and 轉換

/// a 華語 word to open (its key)
struct ZhKey: Hashable, Identifiable {
    let k: String
    var id: String { k }
}

/// 單詞比較 (華語)
struct ZhCompareRef: Hashable {}
/// 四川話的詞 / 國語用詞 / 普通話用詞: the words of a `spec` (a value, like the others: a page pushed without one is
/// taken off again when a word in it is opened)
struct ZhSpecRef: Hashable { let spec: Int }
/// 依詞類列出 (華語): nil = every word class, or the words of one
struct ZhClassRef: Hashable { var cls: String? = nil }

/// shows its content once the 華語 dictionary is loaded
struct ZhGate<Content: View>: View {
    @EnvironmentObject var store: Store
    /// 查詞: while waiting, the search box already (LookupWaiting)
    var lookup = false
    @ViewBuilder let content: (ZhDict) -> Content
    var body: some View {
        Group {
            if store.missingDict {
                // (its dictionary isn't installed: the page offers it; see the app's overlay)
                Color.clear
            } else if let d = store.zh ?? store.zhEarly {
                content(d)
                    // (a new dictionary (華語 ↔ 粵語): everything made again, nothing kept from the other one, such as
                    // search results pointing into it)
                    .id(ObjectIdentifier(d))
                    .zhEntryPages(d)
                    .navigationDestination(for: ZhCompareRef.self) { _ in ZhComparePage(dict: d) }
                    .navigationDestination(for: ZhInterleaveRef.self) { r in ZhInterleavePage(dict: d, kind: r.kind) }
                    .navigationDestination(for: ZhSpecRef.self) { r in ZhSpecWordsPage(dict: d, spec: r.spec) }
                    .navigationDestination(for: ZhFreqRef.self) { r in ZhFreqDestination(dict: d, level: r.level) }
                    .navigationDestination(for: ZhClassRef.self) { r in
                        if let c = r.cls { ZhWordClassPage(dict: d, cls: c) } else { ZhWordClassListPage(dict: d) }
                    }
            } else if lookup {
                LookupWaiting(name: trs(Lang.names[max(Lang.current, 1)]), tabs: 2)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(tr("載入\(trs(Lang.names[max(Lang.current, 1)]))詞典…")).ffFont(.footnote).foregroundStyle(T.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appBackground()
    }
}

/// 詞典 in 華語 mode: 查詞 / 收藏
struct ZhDictTabs: View {
    let dict: ZhDict
    @AppStorage("zhDictTab") private var tab = 0
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(tr("查詞")).tag(0)
                Text(tr("收藏")).tag(1)
                Text(tr("自訂")).tag(2)
            }.tip("#詞典分頁")
            .fitSegments()
            .padding(.horizontal).padding(.top, 6).padding(.bottom, 4)
            Group {
                if tab == 1 { ZhSavedPane(dict: dict) } else if tab == 2 { ZhOwnPane(dict: dict) } else {
                    // (iPad, Mac: the results on the left, the word on the right)
                    EntrySplit {
                        ZhLookupPane(dict: dict)
                    } detail: { p in
                        if let k = p.base as? ZhKey, let e = dict.entry(k.k) {
                            ScrollView {
                                ZhEntryBody(dict: dict, entry: e).dictFontArea().padding().frame(maxWidth: 760).frame(maxWidth: .infinity)
                            }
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

// MARK: 查詞

struct ZhLookupPane: View {
    @FocusState private var typing: Bool
    /// the card under the tiles: where the tiles are on the screen
    @State private var tilesBox = TilesBox()
    @AppStorage(SearchOrder.key) private var searchOrder = ""
    let dict: ZhDict
    @EnvironmentObject var store: Store
    // (the same search text as the 台語 dictionary's: a word looked up stays when the language is switched)
    @AppStorage("lookupQuery") private var query = ""
    @State private var found = ZhDict.Found()
    /// what `found` was searched for ("找不到" only once the search for what's typed has finished)
    @State private var searched = ""
    @State private var task: Task<Void, Never>?
    @State private var addTerm: GeminiTermItem?
    @State private var addOwn: GeminiOwnItem?

    /// a word Gemini gave, when the dictionary has it
    private func geminiRow(_ w: String) -> AnyView? {
        // (瑞典語, 英語: a form of a word too, ran → run)
        var found = dict.isSv ? dict.svIndices(w) : (dict.byHan[w] ?? [])
        if found.isEmpty && dict.isSv, let k = dict.svKey(w), let i = dict.index[k] { found = [i] }
        let idx = Array(found.prefix(3)).filter { $0 < dict.entries.count }
        guard !idx.isEmpty else { return nil }
        return AnyView(ForEach(idx, id: \.self) { i in
            EntryLink(value: ZhKey(k: dict.entries[i].k)) { ZhWordRow(dict: dict, entry: dict.entries[i]) }
        })
    }

    /// 部首查字 (not 日語 / 瑞典語: the radicals are the 華語 data's), 依詞類列出, 單詞比較, the language's own (華語:
    /// 國語用詞 / 普通話用詞 / 四川話的詞; 日語: 助詞, 實驗室), 依常用度列出
    private var placeholder: String { Lang.isEn ? tr("英文、中文或瑞典文") : Lang.isSv ? tr("瑞典文、英文或中文") : Lang.isJa ? tr("日語、羅馬字或英文") : Lang.isHak ? tr("客語、華語、英文或聲調") : Lang.isYue ? tr("粵語、粵拼、英文或聲調") : tr("華語、拼音、英文或瑞典文") }
    private var help: String {
        Lang.isEn ? tr("可以查英文（變化過的形也可以：ran → run）、中文的意思（跑步）或瑞典文（springa）。英文的解釋找得到的詞也會列出來。\n讀音用 IPA：英式和美式（設定 → 語言與讀音 → 英語）。解釋要顯示英文、中文或瑞典文，也在那裡選。\n* 代表一個以上的字母，? 代表剛好一個：*ness → ness 結尾\n往右滑一個詞加到「不熟」，往左滑收藏。")
                     : Lang.isSv ? tr("可以查瑞典文（變化過的形也可以：bilarna → bil）、英文（read）或中文的意思（汽車）。\n每個詞分成詞素：詞根、前綴、後綴、連接音和詞尾各用一種顏色。點進一個詞，再點它的一個部分，看那個部分的意思和作用。\n* 代表一個以上的字母，? 代表剛好一個：*het → het 結尾\n往右滑一個詞加到「不熟」，往左滑收藏。")
                     : Lang.isJa ? tr("可以查漢字、假名、羅馬字（taberu）或英文（eat）。變化過的形也找得到：食べなかった、書かれた → 食べる、書く。英文的意思越接近（剛好是那個詞）排越前面。\n* 代表一個以上的字，? 代表剛好一個字：食* → 食開頭\n往右滑一個詞加到「不熟」，往左滑收藏。")
                     : Lang.isHak ? tr("可以查漢字、客語拼音（不用打聲調：siid fan）、華語的意思（吃飯）或英文（eat）。\n* 代表一個以上的字，? 代表剛好一個字：\n*仔 → 仔結尾　食* → 食開頭\n打聲調類別的數字找聲調組合：1 陰平、2 上聲、3 去聲、4 陰入、5 陽平、7 陽去、8 陽入，例如 8-3。\n讀音照選的腔顯示。\n往右滑一個詞加到「不熟」，往左滑收藏。")
                     : Lang.isYue ? tr("可以查漢字（正體或簡體）、粵拼（聲調可以不打，或用數字：sik6 faan6）或英文（eat、computer）。打華語的詞（聊天、沒有）會列出粵語的講法。\n* 代表一個以上的字，? 代表剛好一個字：\n唔* → 唔開頭的詞　*仔 → 仔結尾\n打聲調數字找聲調組合：1-4、6 6。\n往右滑一個詞加到「不熟」，往左滑收藏。")
                     : tr("可以查漢字（正體或簡體）、拼音（聲調可以不打，或用數字：chi1fan4）、注音、英文（eat、computer）或瑞典文（allvarlig）。\n* 代表一個以上的字，? 代表剛好一個字：\n人* → 人開頭的詞　*子 → 子結尾　*水* → 水在中間　?子 → 兩個字、子結尾\n打聲調數字找聲調組合：1-4、3 3、2 0（0 或 5 = 輕聲）。\n讀音照上面選的「國語／普通話／四川話」和「拼音／注音」顯示（四川話拼音也可以查）。\n往右滑一個詞加到「不熟」，往左滑收藏。")
    }
    /// (the page as it looks, kept for LookupWaiting)
    private var look: LookupLook {
        var t: [LookupLook.Tile] = []
        if !dict.isJa && !dict.isSv { t.append(.init(icon: "square.grid.3x3", title: trs("部首查字"))) }
        t.append(.init(icon: "list.bullet.indent", title: trs("依詞類列出")))
        t.append(.init(icon: "rectangle.split.2x1", title: trs("單詞比較")))
        if dict.isJa {
            t.append(.init(icon: "point.3.connected.trianglepath.dotted", title: trs("助詞")))
            t.append(.init(icon: "slider.horizontal.3", title: trs("實驗室")))
        }
        let spec = [1, 2, ZhDict.sichuanSpec][min(max(store.zhPlace, 0), 2)]
        if dict.lang == 1, !dict.specWords(spec).isEmpty {
            t.append(.init(icon: spec == ZhDict.sichuanSpec ? "mountain.2" : "character.book.closed",
                           title: spec == 1 ? trs("國語用詞") : spec == 2 ? trs("普通話用詞") : trs("四川話的詞"),
                           count: dict.specWords(spec).count, cap: 1_000_000))
        }
        t.append(.init(icon: FrequencyRing.icon, title: trs("依常用度列出")))
        return LookupLook(placeholder: placeholder, help: help, tiles: t)
    }

    private var tiles: [AnyView] {
        var t: [AnyView] = []
        if !dict.isJa && !dict.isSv {
            t.append(AnyView(NavigationLink {
                RadicalPage(isChar: { dict.byHan[$0] != nil }) { query += $0 }
            } label: { TileLabel(icon: "square.grid.3x3", title: trs("部首查字")) }.tip("部首查字").buttonStyle(.fangPlain)))
        }
        t.append(AnyView(NavigationLink(value: ZhClassRef()) { TileLabel(icon: "list.bullet.indent", title: trs("依詞類列出")) }.tip("依詞類列出").buttonStyle(.fangPlain)))
        t.append(AnyView(NavigationLink(value: ZhCompareRef()) { TileLabel(icon: "rectangle.split.2x1", title: trs("單詞比較")) }.tip("單詞比較").buttonStyle(.fangPlain)))
        if dict.isJa {
            t.append(AnyView(NavigationLink { JaParticlesPage() } label: { TileLabel(icon: "point.3.connected.trianglepath.dotted", title: trs("助詞")) }.tip("助詞").buttonStyle(.fangPlain)))
            t.append(AnyView(NavigationLink(value: JaLabRef()) { TileLabel(icon: "slider.horizontal.3", title: trs("實驗室")) }.tip("實驗室").buttonStyle(.fangPlain)))
        }
        // 華語: the words of the 讀音 chosen: 國語用詞 (only 臺灣 uses them), 普通話用詞 (only 大陸), 四川話的詞
        let spec = [1, 2, ZhDict.sichuanSpec][min(max(store.zhPlace, 0), 2)]
        if dict.lang == 1, !dict.specWords(spec).isEmpty {
            t.append(AnyView(NavigationLink(value: ZhSpecRef(spec: spec)) {
                TileLabel(icon: spec == ZhDict.sichuanSpec ? "mountain.2" : "character.book.closed",
                          title: spec == 1 ? trs("國語用詞") : spec == 2 ? trs("普通話用詞") : trs("四川話的詞"),
                          count: dict.specWords(spec).count, cap: 1_000_000)
            }.tip("國語用詞").buttonStyle(.fangPlain)))
        }
        // 依常用度列出: the words by how common they are (the dictionary's order)
        t.append(AnyView(NavigationLink(value: ZhFreqRef()) {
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
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .clearButton($query)
                    if query.isEmpty {
                        LookupHistoryButton(lang: dict.lang, has: { dict.index[$0] != nil }, pages: ZhHistoryPages(dict: dict)) { k in
                            if let e = dict.entry(k) { NavigationLink(value: ZhKey(k: k)) { ZhWordRow(dict: dict, entry: e) }.tip("#詞條") }
                        }
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
            // the tiles, as in the 台語 dictionary (a header: a row's rounded corners would cut them off)
            Section {
            } header: {
                TileGrid(tiles: tiles)
                .padding(.vertical, 4)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tilesBox.frame = $0 }
                .textCase(nil)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            if !query.isEmpty && found.empty && searched == query {
                Text(tr("找不到「\(query)」")).foregroundStyle(T.muted).listRowBackground(Color.clear)
            }
            group(tr("聲調「\(found.toneLabel)」（\(found.tones.count >= 500 ? "500+" : String(found.tones.count))）"), found.tones)
            group(dict.isYue ? tr("華語「\(query)」的粵語講法") : (dict.isHak ? tr("華語「\(query)」的客語講法") : tr("「\(query)」的四川話講法")), found.mandarin)
            if found.swedishPlace == 0 { group(tr("瑞典文「\(query)」"), found.swedish, swedish: true) }
            if found.englishFirst { group(tr("英文「\(query)」"), found.english, english: true) }
            group("「\(query)」", found.words)
            if found.swedishPlace == 1 { group(tr("瑞典文「\(query)」"), found.swedish, swedish: true) }
            // 瑞典語: a compound the dictionary doesn't have, in its parts
            if let est = found.svEst {
                Section(tr("拆開來看")) { SvCompoundBlock(dict: dict, word: query, est: est).padding(.vertical, 4) }
                    .listRowBackground(T.fn.opacity(0.7))
            }
            // 結合鑲嵌 the dictionary doesn't have: its parts, each in its colour (their words below)
            if let s = found.interleave {
                Section(tr("結合鑲嵌")) { InterleaveBlock(word: query, split: s) }
                    .listRowBackground(T.fn.opacity(0.7))
            }
            ForEach(Array(found.parts.enumerated()), id: \.offset) { i, w in
                if found.partWords[i].isEmpty { NoSuchWord(word: w) } else { group("「\(w)」", found.partWords[i]) }
            }
            // 英語: the words whose Swedish is it (springa → run); 瑞典語: 華語 → English → 瑞典語, each marked as guessed
            if dict.isEn {
                group(tr("瑞典文「\(query)」"), found.svVia)
            } else if !found.svVia.isEmpty {
                Section {
                    let shown = found.svVia.prefix(60).filter { $0 < dict.entries.count }
                    EntryBoxes(items: shown, value: { AnyHashable(ZhKey(k: dict.entries[$0].k)) }) { i in
                        ZhWordRow(dict: dict, entry: dict.entries[i], guessed: true)
                    } rows: {
                        ForEach(shown, id: \.self) { i in
                            let e = dict.entries[i]
                            EntryLink(value: ZhKey(k: e.k)) {
                                HStack(spacing: 8) {
                                    ZhWordRow(dict: dict, entry: e)
                                    InfoChip.grey(tr("推測"))
                                }
                            }
                        }
                    }
                } header: {
                    Text(tr("經由英文推測：「\(query)」→ \(found.svViaEnglish)")).textCase(nil)
                } footer: {
                    Text(tr("由「\(query)」經英文推測，僅供參考"))
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
            group(tr("開頭是「\(query)」"), found.starts)
            if !found.englishFirst { group(tr("英文「\(query)」"), found.english, english: true) }
            if found.swedishPlace == 2 { group(tr("瑞典文「\(query)」"), found.swedish, swedish: true) }
            group(tr("裡面有「\(query)」"), found.contains)
            group(tr("解釋裡有「\(query)」"), found.defs)
            // (nothing found, or 瑞典語 / 英語 nothing as it was searched, or searched in Chinese (the meanings found
            // that way are rough): what Gemini thinks was meant, when it's on), after
            // everything the dictionary (and your own words) found
            if !query.isEmpty && (found.empty || found.onlyOwn || (dict.isSv && (found.weak || query.unicodeScalars.contains(where: Zhuyin.isHan)))) && searched == query {
                GeminiSuggestSection(query: query, lang: dict.lang, search: { query = $0 }, row: { geminiRow($0) },
                                     addTerm: dict.lang == 1 ? { addTerm = GeminiTermItem(term: $0) } : nil,
                                     addOwn: { addOwn = GeminiOwnItem(word: $0, meaning: query) })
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
            // make the English search's text ahead of the first English search
            let d = dict
            Task.detached(priority: .utility) { d.warmEnglish() }
        }
        .onChange(of: query) { search() }
        .onChange(of: searchOrder) { search() }
        .onChange(of: store.zhPlace) { search() }
        .sheet(item: $addTerm) { a in
            AddZhOwnSheet(dict: dict, word0: a.term.h, reading0: a.term.pinyin, meaning0: a.term.meaning).environmentObject(store)
        }
        .sheet(item: $addOwn) { a in
            AddZhOwnSheet(dict: dict, word0: a.word, meaning0: a.meaning).environmentObject(store)
        }
    }

    @ViewBuilder private func group(_ title: String, _ list: [Int], english: Bool = false, swedish: Bool = false) -> some View {
        if !list.isEmpty {
            Section(title) {
                let shown = list.prefix(english ? 250 : 500).filter { $0 < dict.entries.count }
                EntryBoxes(items: shown, value: { AnyHashable(ZhKey(k: dict.entries[$0].k)) }) { i in
                    ZhWordRow(dict: dict, entry: dict.entries[i], english: english, query: swedish ? found.swedishWord : english ? query : nil, swedish: swedish)
                } rows: {
                    ForEach(shown, id: \.self) { i in
                        let e = dict.entries[i]
                        EntryLink(value: ZhKey(k: e.k)) { ZhWordRow(dict: dict, entry: e, english: english, query: swedish ? found.swedishWord : english ? query : nil, swedish: swedish) }
                            .swipeActions(edge: .leading) {
                                Button { store.toggleUnknown(e.k) } label: { Label(tr("不熟"), systemImage: "star") }.tint(T.rustEdge)
                            }
                            .swipeActions(edge: .trailing) {
                                Button { store.toggleSaved(e.k) } label: {
                                    Label(store.isSaved(e.k) ? trs("取消收藏") : trSaveVerb(), systemImage: "bookmark")
                                }.tint(T.oliveEdge)
                            }
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
    }

    private func search() {
        task?.cancel()
        let q = query, d = dict, pl = store.zhPlace
        task = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let r = await Task.detached(priority: .userInitiated) { d.search(q, place: pl) }.value
            guard !Task.isCancelled else { return }
            found = r
            searched = q
            if !q.isEmpty { HomeWordCard.searched(store.lang) }
        }
    }
}

/// a word in a list: 漢字, reading, first meaning
struct ZhWordRow: View {
    let dict: ZhDict
    let entry: ZhEntry
    /// found by its English meaning: show that instead of the 華語 one
    var english = false
    /// how many meanings to show (more than 1: one a line)
    var meanings = 1
    /// found by this English word: the meanings with it first, and the 中文 meaning under them
    var query: String? = nil
    /// `query` is Swedish: the Swedish meanings shown
    var swedish = false
    /// (in a box: found by way of the English, 推測)
    var guessed = false
    @Environment(\.entryBox) private var box
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.key) private var zhMainEnglish = false
    @AppStorage(ZhMeaning.hakKey) private var hakMainEnglish = false
    /// 設定 → 主要解釋 for this dictionary's language
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @ObservedObject private var made = ZhSwedish.Made.shared
    private var mainEnglish: Bool { dict.isHak ? hakMainEnglish : zhMainEnglish || pair == 2 }
    var body: some View {
        if box {
            EntryBoxLayout(key: entry.k) { head } meaning: { meaning } marks: {
                level
                chips
                if guessed { InfoChip.grey(tr("推測")) }
                status
            }
        } else {
            // (how common it is: on the right, in the middle of the row)
            HStack(alignment: .center, spacing: 10) {
                rowText.frame(maxWidth: .infinity, alignment: .leading)
                FrequencyBars(key: entry.k)
            }
        }
    }
    @ViewBuilder private var head: some View {
        Text(dict.headText(entry, entry.syl(store.zhPlace), base: T.glyph)).scaledFont(20, weight: .semibold).toneGlow()
        Text(dict.reading(of: entry, store.zhPlace, store.zhRom)).latFont(16).toneGlow().foregroundStyle(T.readingInk)
    }
    @ViewBuilder private var chips: some View {
        if entry.spec != 0 { ZhSpecChip(spec: entry.spec) }
        if entry.own { OwnChip() }
        // 四川話: where the reading is from (no box: Wiktionary)
        if dict.lang == 1, store.zhPlace == 2, let k = SichuanChip.kind(entry.sc == nil ? nil : entry.scKind) {
            SichuanChip(kind: k, small: true)
        }
    }
    @ViewBuilder private var level: some View {
        if entry.level(store.zhList) > 0 {
            Text(UILang.label(Lang.levelName(store.zhList, entry.level(store.zhList)))).ffFont(.caption2, .bold).foregroundStyle(T.blueInk)
        }
    }
    @ViewBuilder private var status: some View {
        if store.isSaved(entry.k) { Image(systemName: "bookmark.fill").ffFont(.caption).foregroundStyle(T.oliveInk) }
        MarkIcon(mark: store.cardStatus(entry.k)).ffFont(.caption)
    }
    private var rowText: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                head
                chips
                level
                Spacer(minLength: 0)
                status
            }
            meaning
        }
    }
    @ViewBuilder private var meaning: some View {
        // found by its English meaning, or 設定 → 主要解釋: English
        if meanings > 1 {
            // 1–2 meanings, one a line (手寫練習's words)
            let en = ((english || mainEnglish) && entry.en != nil) || entry.senses.isEmpty
            let ms = en ? Array((english ? entry.enList : entry.foreign).prefix(meanings)) : entry.shownSenses.prefix(meanings).map(\.s.text)
            ForEach(Array(ms.enumerated()), id: \.offset) { i, m in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if ms.count > 1 { Text("\(i + 1).").ffFont(.caption, .bold).foregroundStyle(T.muted) }
                    Text(m).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
                }
            }
        } else if dict.isJa && !(query != nil && english) {
            // (日語: the meaning in the language 設定 puts first)
            let l = entry.jaLangs[0]
            Text(entry.jaMeanings(l).prefix(3).joined(separator: l == 0 ? "；" : "; ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
        } else if dict.isSv && !(query != nil && english) {
            // (瑞典語, 英語: the meaning in the language 設定 puts first)
            let m = entry.firstLine
            if !m.isEmpty { Text(m).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2) }
        } else if let q = query, swedish {
            // found by its Swedish: the Swedish (the meanings with the word first), then the other meaning
            Text(ZhSwedish.first(entry.svList + entry.svAlso, q).prefix(3).joined(separator: "; ")).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85)).lineLimit(2)
            let other = ZhMeaning.showZh ? entry.shownSenses.first?.s.text : entry.enList.prefix(3).joined(separator: "; ")
            if let other, !other.isEmpty { Text(other).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1) }
        } else if let q = query, english {
            // found by its English: the English (the meanings with the word first), then the 中文 meaning
            // (粵語: Wiktionary's meanings are English already)
            let ens = EnglishMatch.first(dict.isYue ? EnglishMatch.unique(entry.senses.map(\.text) + entry.enList) : entry.enList, q)
            Text(ens.prefix(3).joined(separator: "; ")).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85)).lineLimit(2)
            if !dict.isYue, !mainEnglish, let s = entry.shownSenses.first?.s {
                Text(s.text).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
            }
        } else if english || mainEnglish, entry.en != nil {
            Text((english ? entry.enList : entry.foreign).prefix(3).joined(separator: "; ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
        } else if let s = entry.shownSenses.first?.s {
            Text(s.text).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
        } else if entry.en != nil {
            Text((ZhMeaning.showEn ? entry.enList : entry.foreign).prefix(3).joined(separator: "; ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
        }
    }
}

struct ZhSpecChip: View {
    let spec: Int
    var body: some View {
        if spec == ZhDict.sichuanSpec {
            Chip(text: trs("四川話"), fill: Color(hex: 0x1d4a44), edge: ToneColors.teal, ink: Color(hex: 0xb4f2e8))
        } else {
            Chip(text: spec == 1 ? trs("臺灣用語") : trs("大陸用語"), fill: T.twFill, edge: T.twEdge, ink: T.twInk)
        }
    }
}

// MARK: one entry

struct ZhEntryView: View {
    let dict: ZhDict
    let key: String
    @EnvironmentObject var store: Store
    var body: some View {
        ScrollView {
            if let e = dict.entry(key) {
                ZhEntryBody(dict: dict, entry: e).dictFontArea()
                    .padding()
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            } else {
                Text(tr("查無此詞")).foregroundStyle(T.muted).padding()
            }
        }
        .appBackground()
        .lookedUp(key)
        .navigationTitle(dict.entry(key).map { dict.headPlain($0) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // (a word of another language, tapped in an explanation: not this language's spelling)
        .toolbar { if store.isZh && dict.lang == store.lang { ToolbarItem(placement: .topBarTrailing) { RomButton() } } }
    }
}

/// a 華語 entry in a sheet from the bottom (from the cards)
struct ZhEntrySheet: View {
    let dict: ZhDict
    let key: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ZhEntryView(dict: dict, key: key)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
                .zhEntryPages(dict)
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}

struct ZhEntryBody: View {
    let dict: ZhDict
    let entry: ZhEntry
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    /// (Swedish made for a word while its entry is open)
    @ObservedObject private var made = ZhSwedish.Made.shared
    @State private var tapped: ZhKey?

    /// for each character of the headword: the single-character entry read the way this word reads it
    private func charKeys(_ syl: [String]) -> [String?] {
        var out: [String?] = [], n = 0
        for u in entry.h.unicodeScalars {
            guard Zhuyin.isHan(u) else { out.append(nil); continue }
            defer { n += 1 }
            let ch = String(u)
            guard n < syl.count, syl[n] != "-" else { out.append(nil); continue }
            let s = syl[n]
            let hit = (dict.byHan[ch] ?? []).map { dict.entries[$0] }
                .first { $0.h == ch && $0.k != entry.k && ($0.tw.first == s || $0.lu?.first == s || (n < entry.tw.count && $0.tw.first == entry.tw[n])) }
            out.append(hit?.k)
        }
        return out
    }

    /// the readings of the other 讀音 (國語 0, 普通話 1, 四川話 2) that differ from the one shown
    private func otherPlaces(_ shown: [String]) -> [(Int, [String])] {
        var out: [(Int, [String])] = []
        for (i, s) in [entry.tw, entry.lu ?? entry.tw, entry.sc].enumerated() where i != store.zhPlace {
            guard let s, s != shown, !out.contains(where: { $0.1 == s }) else { continue }
            out.append((i, s))
        }
        return out
    }

    /// 卷軸: the entry written as a scroll, or across as before (設定 kept)
    @AppStorage(ScrollEntry.acrossKey) private var across = false
    @AppStorage(CourseMarks.key) private var marksOn = true

    var body: some View {
        // (瑞典語 and 英語 are written across)
        if AppTheme.current == .scroll && !across && !dict.isSv {
            ScrollEntryView(m: scrollModel)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if AppTheme.current == .scroll && !dict.isSv {
                    Button { across = false } label: { Label(tr("直寫"), systemImage: "text.justify").ffFont(.caption, .semibold) }.tip("直寫")
                        .buttonStyle(.fangPlain).foregroundStyle(T.muted)
                }
                classicBody
            }
        }
    }

    /// the meanings, each with its own word class (華語: worked out where the dictionary doesn't say: ZhPos)
    private var shown: [(no: Int, s: ZhSense)] { ZhPos.shown(dict, entry) }

    /// (華語, at the bottom: the classes worked out)
    private var guessNote: String { dict.lang == 1 && !entry.pos.isEmpty ? trs("部分詞類為推測") : "" }

    /// the word's classes: the lists', then any other its meanings have
    private var classTags: [String] {
        var out = entry.pos
        guard dict.lang == 1, !out.isEmpty else { return out }
        for x in shown where !x.s.pos.isEmpty && !out.contains(x.s.pos) { out.append(x.s.pos) }
        return out
    }

    private var scrollModel: ScrollEntryModel {
        let syl = entry.syl(store.zhPlace)
        var m = ScrollEntryModel(head: dict.headText(entry, syl, base: T.glyph), reading: dict.reading(of: entry, store.zhPlace, store.zhRom))
        m.audio = entry.audio ?? "tts:" + entry.h
        m.tags = classTags
        m.senses = shown.map { no, s in
            ScrollEntryModel.Sense(n: no, pos: s.pos, text: s.text, ex: s.ex.map { e in
                ScrollEntryModel.Ex(text: e.h, trans: e.src.isEmpty ? nil : e.src)
            })
        }
        m.english = (entry.en ?? "").split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(8).map { $0 }
        return m
    }

    private var play: some View { PlayButton(path: entry.audio ?? "tts:" + entry.h) }

    /// the boxes, always in the same order of colours: blue (levels), green (where it's said), yellow (詞類: tap one for
    /// the words of that class), grey (簡化字)
    private func tags(_ rows: Int = 2, flex: Bool = false) -> some View {
        TagGrid(rows: rows, flex: flex) {
            if dict.isEn {
                // 英語: how common, Collins, the first exam list it's on, Oxford 3000
                if entry.hsk > 0 { InfoChip.blue(UILang.label(Lang.levelName(0, entry.hsk, en: true))) }
                if entry.tocfl > 0 { InfoChip.blue(Lang.levelName(1, entry.tocfl, en: true)) }
                if entry.exam > 0 { InfoChip.blue(UILang.label(Lang.levelName(2, entry.exam, en: true))) }
                if entry.oxford { InfoChip.blue("Oxford 3000") }
            } else if dict.lang != 1 {
                if entry.hsk > 0 { InfoChip.blue(UILang.label(Lang.levelName(0, entry.hsk))) }
            } else if entry.hsk > 0 { InfoChip.blue(Lang.hskName(entry.hsk)) }
            if entry.tocfl > 0 && dict.lang == 1 { InfoChip.blue(UILang.label("TOCFL " + Lang.tocflName(entry.tocfl))) }
            if entry.spec != 0 { ZhSpecChip(spec: entry.spec) }
            if entry.own { OwnChip() }
            ForEach(classTags, id: \.self) { p in
                NavigationLink(value: ZhClassRef(cls: p)) { InfoChip.yellow(p) }.tip("#詞類")
                    .buttonStyle(.fangPlain)
            }
            if entry.h.count == 1, let l = Shuowen.liushu(entry.h) { InfoChip.yellow(tr("六書：") + l) }
            if let a = entry.alt, a != entry.h {
                InfoChip.grey(tr("簡") + "　" + a)
            }
        }
        .environment(\.chipFills, true)
    }

    @ViewBuilder private var classicBody: some View {
        let syl = dict.isSv ? dict.svSyl(entry) : entry.syl(store.zhPlace)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if dict.isSv {
                    // 瑞典語: the word, and its morphemes right under it (long words don't fit side by side)
                    let word = Text(dict.headText(entry, syl, base: T.glyph)).toneGlow().latFont(34).fontWeight(.semibold)
                        .textSelection(.enabled)
                    ViewThatFits(in: .horizontal) {
                        ForEach([2, 3], id: \.self) { n in
                            HStack(alignment: .center, spacing: 12) {
                                word.fixedSize()
                                play
                                tags(n)
                                Spacer(minLength: 0)
                                FrequencyBadge(key: entry.k)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .center, spacing: 12) {
                                word
                                Spacer(minLength: 0)
                                FrequencyBadge(key: entry.k)
                            }
                            HStack(alignment: .center, spacing: 12) {
                                play
                                tags(flex: true)
                            }
                        }
                    }
                    let r = dict.reading(of: entry, store.zhPlace, store.zhRom)
                    if !r.characters.isEmpty {
                        Text(r).toneGlow().latFont(22).foregroundStyle(T.readingInk).textSelection(.enabled)
                    }
                    if !entry.eq.isEmpty { SvWordForms(dict: dict, entry: entry) }
                    // (found through the English of a 華語 word: a guess)
                    if let v = SvVia.found[entry.k] {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            InfoChip.grey(tr("推測"))
                            Text(tr("由「\(v.zh)」經英文（\(v.en)）推測，僅供參考")).ffFont(.caption).foregroundStyle(T.muted)
                        }
                    }
                } else if dict.isJa {
                    // 日語: the word, its reading over it or under it, its pitch in light and dark
                    HStack(alignment: .top, spacing: 12) {
                        JaEntryHead(dict: dict, entry: entry, mode: store.zhRom).id(entry.k)
                        Spacer(minLength: 0)
                        FrequencyBadge(key: entry.k)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        play
                        tags(flex: true)
                    }
                } else {
                // tap a character to see it on its own (the entry with the same reading); the reading chosen (讀音 and
                // spelling) right next to the word, or under it when they don't fit side by side (a long word on a
                // phone: the characters got squeezed and the reading broke in the middle)
                let head = TappableHeadword(text: dict.hanText(entry.h, syl, base: T.glyph), targets: charKeys(syl)) { tapped = ZhKey(k: $0) }
                    .toneGlow().fixedSize()
                // (a very long word or saying, 一言既出，駟馬難追: smaller, and on two lines when even that doesn't fit)
                let small = TappableHeadword(text: dict.hanText(entry.h, syl, base: T.glyph), targets: charKeys(syl), size: 32) { tapped = ZhKey(k: $0) }
                    .toneGlow().fixedSize()
                let wrapped = TappableHeadword(text: dict.hanText(entry.h, syl, base: T.glyph), targets: charKeys(syl), size: 32, wrap: true) { tapped = ZhKey(k: $0) }
                    .toneGlow()
                let reading = Text(dict.reading(syl, store.zhRom)).toneGlow().latFont(22).foregroundStyle(T.readingInk).textSelection(.enabled)
                // (the tags right of the play button, two rows high; when they don't fit so: the reading under the word,
                // then three rows, then the second line with as many rows as it takes)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        head
                        reading.fixedSize()
                        play
                        tags()
                        Spacer(minLength: 0)
                        FrequencyBadge(key: entry.k)
                    }
                    ForEach([2, 3], id: \.self) { n in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .center, spacing: 12) {
                                head
                                play
                                tags(n)
                                Spacer(minLength: 0)
                                FrequencyBadge(key: entry.k)
                            }
                            reading
                        }
                    }
                    // (a word too long even for that: the reading, the play button and the tags under it)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 12) {
                            head
                            Spacer(minLength: 0)
                            FrequencyBadge(key: entry.k)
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
                            FrequencyBadge(key: entry.k)
                        }
                        reading
                        HStack(alignment: .center, spacing: 12) {
                            play
                            tags(flex: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 12) {
                            small
                            Spacer(minLength: 0)
                            FrequencyBadge(key: entry.k)
                        }
                        HStack(alignment: .center, spacing: 12) {
                            reading.fixedSize()
                            play
                            tags(flex: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 12) {
                            small
                            Spacer(minLength: 0)
                            FrequencyBadge(key: entry.k)
                        }
                        reading
                        HStack(alignment: .center, spacing: 12) {
                            play
                            tags(flex: true)
                        }
                    }
                    // (the last one always fits: the word and its reading wrap)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 12) {
                            wrapped.frame(maxWidth: .infinity, alignment: .leading)
                            FrequencyBadge(key: entry.k)
                        }
                        reading
                        HStack(alignment: .center, spacing: 12) {
                            play
                            tags(flex: true)
                        }
                    }
                }
                }
                FitRow(spacing: 8) {
                    saveButton
                    star
                }
                // a single character: its character card too
                if entry.h.count == 1 && !dict.isSv { ZhCharCardRow(dict: dict, ch: entry.h) }
                // the other reading system, small (四川話 too: 四川話拼音 and 注音)
                if !dict.isSv && !dict.isJa {
                    Text(dict.reading(syl, store.zhRom == 0 ? 1 : 0)).ffFont(.subheadline).foregroundStyle(T.purpleInk).textSelection(.enabled)
                }
                // 客語: how the other accents say it
                if dict.isHak { HakAccentRows(dict: dict, entry: entry) }
                // 四川話: no 四川話 reading (orange), or a guessed one (pink)
                if dict.lang == 1, store.zhPlace == 2 {
                    if let k = SichuanChip.kind(entry.sc == nil ? nil : entry.scKind) { SichuanNote(kind: k) }
                }
                // 國語, 普通話 and 四川話: every one, the one chosen in colour (like 客語's accents)
                if dict.lang == 1 { ZhPlaceRows(dict: dict, entry: entry) }
                if !dict.isJa && !dict.isSv { InputCodesRow(han: entry.h) }
                // (with two pages: the short meanings on the first one, as in the 台語 dictionary)
                if !paged { meaningsOverview }
                // 華語: a character of the word that has several readings (多音字): each reading and what it means
                if dict.lang == 1 && entry.h.count >= 2 {
                    let multi = dict.multiReadings(entry)
                    if !multi.isEmpty { MultiReadingBox(dict: dict, items: multi) }
                }
                // 粵語: the 華語 word(s) with the same meaning
                if !alsoWritten.isEmpty && !dict.isSv {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Chip(text: dict.isJa ? tr("也寫") : tr("華"), fill: T.blue, edge: T.blueEdge, ink: T.blueInk)
                        Text(alsoWritten.joined(separator: "、")).ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                    }
                }
                // (the word itself is a grammar point you don't know yet)
                CourseMarkTags(points: marksOn && dict.lang == store.lang ? CourseMarks.ofWord(entry.h, entry.tw, store) : [])
            }
            // the meanings and their sentences on one page, the parts of each character (字的組成) on the other
            // (swipe, or tap the tabs), as the 台語 dictionary's 各地讀音
            if paged {
                SwipePages([trs("解釋"), trs("組成・相關詞")]) {
                    meaningsPage.frame(maxWidth: .infinity, alignment: .leading)
                } second: {
                    // the parts of each character, then the words with this one in them (to learn more around it)
                    VStack(alignment: .leading, spacing: 16) {
                        ZhComponentsPage(dict: dict, word: entry.h)
                        ZhRelatedWords(dict: dict, entry: entry)
                    }
                }
            } else {
                meaningsPage
            }
            // 日語: the kanji of the word, and its 活用
            if dict.isJa { JaWordExtras(dict: dict, entry: entry) }
            // 瑞典語: the word's parts (tap one), its Chinese meanings, its forms
            if dict.isSv { SvWordExtras(dict: dict, entry: entry) }
            FoundSentences(key: entry.k)
            // a single character: 說文解字 (when installed)
            if entry.h.count == 1 && !dict.isJa && !dict.isSv { ShuowenBlock(ch: entry.h) }
            if entry.extra {
                Text(tr("這個詞表裡的詞《兩岸常用詞典》裡沒有：讀音用 CC-CEDICT 的（有臺灣讀音的話用臺灣的），沒有的話照組成它的詞推算；意思用 CC-CEDICT 的英文解釋。"))
                    .ffFont(.caption).foregroundStyle(T.muted)
            }
            if entry.moe {
                Text(tr("這個詞《兩岸常用詞典》裡沒有：讀音和解釋來自教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW）。"))
                    .ffFont(.caption).foregroundStyle(T.muted)
            }
            // 《重編國語辭典修訂本》 (a character's)
            moeChar
            // (where each part of the entry comes from: the very bottom)
            if !entry.own { EntrySources(list: sourceList, note: sourceNote) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $tapped) { k in ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) }
        .defWordsOpen()
        .senseLights()
        // (華語 with Swedish: a word without any written yet gets it from AI, once)
        .task(id: "\(entry.k) \(pair)") { if dict.lang == 1 && pair != 0 { await made.make(entry) } }
    }

    /// where the entry's meanings are from, each in its numbers' colour
    private var sourceList: [EntrySources.Source] {
        let moe = trs("教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW）")
        if dict.isEn {
            return [EntrySources.Source(name: "ECDICT（MIT）", from: ["w", "z"], edge: T.blueEdge, ink: T.blueInk), EntrySources.swedish("Folkets lexikon（KTH，CC BY-SA 2.5）")].filter { $0.from != ["v"] || !entry.enSv.isEmpty }
        }
        if dict.isSv {
            var l: [EntrySources.Source] = []
            let f = "Folkets lexikon（KTH，CC BY-SA 2.5）"
            l.append(entry.svHideEnglish ? EntrySources.Source(name: f, from: [], edge: T.fnEdge, ink: T.muted) : EntrySources.english(f))
            if !entry.svZh.isEmpty { l.append(EntrySources.own(trs("中文意思：維基詞典（CC BY-SA）"))) }
            return l
        }
        if dict.isJa {
            return [EntrySources.english("JMdict（EDRDG，CC BY-SA 4.0）")]
                + (entry.jaLangs.contains { $0 != 2 } ? [EntrySources.own(trs("中文、瑞典文：方方詞卡照 JMdict 寫的（AI），CC BY-SA 4.0"))] : [])
        }
        if dict.isYue { return [EntrySources.english(trs("CC-Canto、CC-CEDICT、維基詞典（CC BY-SA）"))] }
        var l = [EntrySources.own(dict.isHak ? trs("教育部《臺灣客語辭典》（CC BY-ND 3.0 TW）") : entry.moe ? moe : trs("中華文化總會《兩岸常用詞典》（CC BY-NC-ND）"))]
        if entry.extra { l = [] }
        if dict.lang == 1 && pair == 2 { l = [] }
        if !entry.enList.isEmpty && (dict.lang != 1 || pair != 1 || swedish.isEmpty) { l.append(ownEnglish ? EntrySources.english(trs("方方詞卡寫的英文（AI）"), "h") : EntrySources.english("CC-CEDICT（CC BY-SA 4.0）")) }
        if !swedish.isEmpty { l.append(EntrySources.swedish(ownEnglish ? trs("瑞典文：翻譯自方方詞卡的英文（AI）") : trs("瑞典文：翻譯自 CC-CEDICT（CC BY-SA 4.0）"))) }
        return l
    }
    /// the rest of what it's made with
    private var sourceNote: String {
        if dict.isEn { return trs("美式讀音：CMUdict（BSD）；例句：Folkets lexikon；正體字：CC-CEDICT（CC BY-SA）。") }
        if dict.isSv { return trs("常用詞：FrequencyWords（CC BY-SA 4.0）。詞的組成依規則推算，可能有誤。") }
        if dict.isJa { return trs("活用表依規則產生。") }
        if dict.isHak { return trs("英文是華語寫法相同的詞的。注音依拼音照規則轉寫；例句的讀音依詞典的詞推算，可能有誤。") }
        if dict.isYue { return trs("讀音：rime-cantonese（CC BY）、開放粵語字典（CC BY）。耶魯拼音依粵拼照規則轉寫；例句的讀音依維基詞典。") }
        return trs("拼音依注音照規則轉寫；例句的讀音依詞典的詞推算，可能有誤。") + guessNote
    }

    /// 華語's Swedish meanings, when 設定 shows them
    private var swedish: [String] { dict.lang == 1 && pair != 0 ? entry.svList : [] }
    /// 華語 in Swedish and English: no 中文 meanings (as long as it has others)
    /// (a word of your own: its meaning is in the box above, under its language)
    private var noZh: Bool { !entry.ownMeanings.isEmpty || dict.lang == 1 && pair == 2 && !entry.enList.isEmpty }

    /// two pages, 解釋 and 組成・相關詞
    private var paged: Bool { ZhComponentsPage.shows(dict, entry) }

    /// each meaning's short text with its number (瑞典語, 英語: the Chinese ones)
    private var shortMeanings: [(n: Int, t: String)] {
        if dict.isEn { return Lang.enShow.zh ? entry.enZhLines.enumerated().map { (n: $0.offset + 1, t: $0.element.text) } : [] }
        if dict.isSv { return entry.svZh.enumerated().map { (n: $0.offset + 1, t: $0.element) } }
        if dict.isJa || dict.isYue { return [] }
        var out: [(n: Int, t: String)] = []
        for x in shown {
            var t = x.s.text.components(separatedBy: "\n").first ?? x.s.text
            if let r = t.range(of: "。") { t = String(t[..<r.lowerBound]) }
            t = t.trimmingCharacters(in: .whitespaces)
            if t.count > 28 { t = String(t.prefix(27)) + "…" }
            if !t.isEmpty { out.append((n: x.no, t: t)) }
        }
        return out
    }

    /// its English was written for the app, not CC-CEDICT's
    private var ownEnglish: Bool { dict.lang == 1 && ZhEnglishMore.own(entry) }
    /// the short meanings, numbered as the ones below, beside the English
    @ViewBuilder private var meaningsOverview: some View {
        // the English meanings, one per line
        // (華語 / 客語: its own meanings, short and numbered as the meanings below, beside the English)
        // (瑞典語, 只有中文: no English)
        // (華語: the two languages 設定 says; no Swedish for the word: its English)
        let ens = dict.isJa || (dict.isSv && entry.svHideEnglish) || (dict.lang == 1 && pair == 1 && !swedish.isEmpty) ? [] : entry.enList
        // (瑞典語: its Chinese meanings beside the English, as in the 台語 dictionary)
        let enLines = dict.isEn && Lang.enShow.zh ? entry.enZhLines : []
        let zhShort = dict.lang == 1 && pair == 2 ? [] : shortMeanings
        // (英語: its Swedish words a third column, when 設定 shows them)
        let svs = dict.isEn ? entry.enSv : swedish
        let mine = entry.ownMeanings
        if !mine.isEmpty {
            // (a word of your own: its meaning under the language you wrote it in; 日語 shows its own below)
            if !dict.isJa {
                MeaningsOverview(zh: entry.ownIn == 0 ? mine.enumerated().map { (n: $0.offset + 1, t: $0.element) } : [], zhLabel: trs("中"),
                                 en: entry.ownIn == 2 ? mine : [], sv: entry.ownIn == 1 ? mine : [])
            }
        } else if !ens.isEmpty || !zhShort.isEmpty || !svs.isEmpty {
            // (the two dictionaries' words for each other)
            let svMore: [String] = swedish.isEmpty ? [] : entry.svAlso
            let zhMore: [String] = dict.isSv && !zhShort.isEmpty ? entry.zhAlso : []
            let guessed: [String] = dict.isSv ? entry.svZhMore.filter { !zhMore.contains($0) } : []
            let to = MeaningLinks.of(dict, entry, zh: zhShort, zhPos: enLines.map(\.pos), en: ens, sv: svs)
            MeaningsOverview(zh: zhShort, zhPos: enLines.map(\.pos), zhLabel: dict.isSv ? (entry.svZhGuessed ? tr("中（推測）") : tr("中")) : tr(dict.isHak ? "客" : "華"), zhAlso: zhMore, en: ens, enFrom: ownEnglish ? "h" : "w", sv: svs, svLabel: dict.lang == 1 && ZhSwedish.guessed(entry.k) ? tr("瑞（推測）") : trs("瑞"), svAlso: svMore, svFirst: dict.isEn ? MeaningOrder.langs(en: true).first == 1 : dict.lang == 1 && ZhMeaning.swedish, zhLast: dict.isSv ? MeaningOrder.langs(en: dict.isEn).first != 0 : dict.lang == 1 && pair != 2 && ZhMeaning.english, more: guessed, links: to,
                             me: entry.h, find: dict.isSv ? nil : { dict.seeKey($0) }, open: { tapped = ZhKey(k: $0) })
        }
    }

    /// 解釋: the other readings, each meaning with its sentences, 近義 / 反義
    private var meaningsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            if paged { meaningsOverview }
            // the same 漢字 read another way
            let others = dict.others(entry)
            if !others.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Chip(text: tr("又讀"), fill: T.fn, edge: T.fnEdge, ink: T.muted)
                    FlowLayout(spacing: 6) {
                        ForEach(others, id: \.k) { o in
                            NavigationLink(value: ZhKey(k: o.k)) {
                                Text(dict.reading(o.syl(store.zhPlace), store.zhRom)).latFont(15).foregroundStyle(T.readingInk)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(T.fn.opacity(0.8)))
                            }.tip("#詞條")
                            .buttonStyle(.fangPlain)
                        }
                    }
                }
            }
            // 日語: the meanings small and numbered (like the English ones), not as boxes
            if dict.isJa {
                let langs = entry.jaLangs
                if langs.first != 2 { jaWritten(langs) }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.senses, id: \.n) { s in
                        // (without English: only the sentences)
                        if langs.contains(2) { jaSense(s) } else if !s.ex.isEmpty {
                            ForEach(Array(s.ex.enumerated()), id: \.offset) { _, x in ZhExampleBlock(dict: dict, ex: x) }
                        }
                    }
                }
                .sourcesGoHere()
                if langs.first == 2 { jaWritten(langs) }
            } else {
                // (華語, Swedish and English: the 中文 meanings left out, only those with sentences kept)
                ForEach(shown.filter { !noZh || !$0.s.ex.isEmpty }, id: \.s.n) { x in sense(x.s, no: x.no) }
            }
            // 近義詞 / 反義詞 (《重編國語辭典修訂本》), the ones this dictionary has
            let ln = dict.links(entry)
            let syn = ln.syn.compactMap { dict.usual($0).map { dict.entries[$0] } }
            let ant = ln.ant.compactMap { dict.usual($0).map { dict.entries[$0] } }
            if !syn.isEmpty || !ant.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    links("近", syn, T.blue, T.blueEdge, T.blueInk)
                    links("反", ant, T.rust, T.rustEdge, T.rustInk)
                }
            }
        }
    }

    /// a single character: its meanings in 教育部《重編國語辭典修訂本》 too (the reading this entry has)
    @ViewBuilder private var moeChar: some View {
        if entry.h.count == 1, !dict.isHak, !dict.isJa, !noZh, let i = dict.charIndex[entry.h],
           let r = dict.chars[i].readings.first(where: { $0.zy == entry.tw.first }) {
            VStack(alignment: .leading, spacing: 8) {
                Text(dict.isYue ? tr("開放粵語字典") : tr("《重編國語辭典修訂本》")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                ForEach(Array(r.defs.enumerated()), id: \.offset) { n, d in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(n + 1).").ffFont(.subheadline, .bold).foregroundStyle(T.muted)
                        if !d.pos.isEmpty { Chip(text: d.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                        SeeText(text: d.text, me: entry.h, find: { dict.seeKey($0) }, open: { tapped = ZhKey(k: $0) })
                            .ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.4)))
            Text(dict.isYue ? tr("資料：開放詞典《開放粵語字典》（CC BY 3.0）。") : tr("資料：教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW），g0v 萌典整理。只收字的解釋和用例，引用的古書省略。"))
                .ffFont(.caption2).foregroundStyle(T.muted)
        }
    }

    /// no: the number shown (s.n: the meaning's own, what 收藏 keeps)
    private func sense(_ s: ZhSense, no: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // (瑞典語, 只有中文: the English meaning left out, its sentences kept)
            if !(dict.isSv && entry.svHideEnglish) && !noZh { HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(no).").ffFont(.subheadline, .bold).foregroundStyle(T.muted)
                // (its word class, as the 台語 dictionary's meanings show theirs)
                if !s.pos.isEmpty { Chip(text: s.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                SeeText(text: s.text, me: entry.h, find: { dict.isSv ? nil : dict.seeKey($0) }, open: { tapped = ZhKey(k: $0) })
                    .ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                Spacer(minLength: 4)
                ZhSenseCopyButton(dict: dict, key: entry.k, sense: s.n - 1)
                SenseSaveButton(item: SavedSense(key: entry.k, sense: s.n - 1), store: store)
            } }
            // 華語: the example sentences, then the quotations from old books in a place of their own under them
            let mandarin = !(dict.isYue || dict.isHak || dict.isJa || dict.isSv || dict.isEn)
            let quotes = mandarin ? s.ex.filter(\.isQuote) : []
            ForEach(Array(s.ex.filter { !mandarin || !$0.isQuote }.enumerated()), id: \.offset) { _, x in
                ZhExampleBlock(dict: dict, ex: x)
                    .padding(.leading, 18)
            }
            if !quotes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "quote.opening")
                        Text(tr("引文")).ffFont(.caption, .bold)
                    }
                    .ffFont(.caption)
                    .foregroundStyle(T.muted)
                    ForEach(Array(quotes.enumerated()), id: \.offset) { _, x in
                        ZhExampleBlock(dict: dict, ex: x)
                    }
                }
                .padding(.vertical, 10)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.6)))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(T.muted.opacity(0.4)).frame(width: 3).padding(.vertical, 12)
                }
                .padding(.leading, 18)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
        .senseBox(no)
    }

    /// 日語: one meaning, a small number in front of it, its examples under it
    private func jaWritten(_ langs: [Int]) -> some View {
        MeaningsOverview(zh: (langs.contains(0) ? entry.jaMeanings(0) : []).enumerated().map { (n: $0.offset + 1, t: $0.element) }, zhLabel: trs("中"),
                         en: [], sv: langs.contains(1) ? entry.jaMeanings(1) : [],
                         svFirst: (langs.firstIndex(of: 1) ?? 9) < (langs.firstIndex(of: 0) ?? 9))
    }
    /// other ways to write the word (日語: its kanji too, when it's shown in kana)
    private var alsoWritten: [String] {
        guard dict.isJa else { return entry.eq }
        let h = JaLook.head(entry)
        return ([entry.h] + entry.eq).filter { $0 != h }
    }
    private func jaSense(_ s: ZhSense) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            EnNum(n: s.n)
            VStack(alignment: .leading, spacing: 4) {
                SeeText(text: s.text, me: entry.h, find: { _ in nil }, open: { _ in })
                    .ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                ForEach(Array(s.ex.enumerated()), id: \.offset) { _, x in
                    ZhExampleBlock(dict: dict, ex: x)
                }
            }
            Spacer(minLength: 4)
            SenseSaveButton(item: SavedSense(key: entry.k, sense: s.n - 1), store: store)
        }
        .senseLit([], T.blueEdge, from: "w")
    }

    @ViewBuilder private func links(_ name: String, _ es: [ZhEntry], _ fill: Color, _ edge: Color, _ ink: Color) -> some View {
        if !es.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Chip(text: name, fill: fill, edge: edge, ink: ink)
                FlowLayout(spacing: 6) {
                    ForEach(es, id: \.k) { e in
                        NavigationLink(value: ZhKey(k: e.k)) {
                            HStack(spacing: 4) {
                                Text(Simp.show(e.h)).foregroundStyle(T.glyph)
                                Text(dict.reading(e.syl(store.zhPlace), store.zhRom)).latFont(13).foregroundStyle(ink)
                            }
                            .ffFont(.subheadline)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(fill.opacity(0.5)))
                        }.tip("#詞條")
                        .buttonStyle(.fangPlain)
                    }
                }
            }
        }
    }

    private var saveButton: some View {
        let on = store.isSaved(entry.k)
        return Button { withAnimation(.snappy) { store.toggleSaved(entry.k) } } label: {
            Label(on ? trs("已收藏") : trSaveVerb(), systemImage: on ? "bookmark.fill" : "bookmark")
                .ffFont(.subheadline, .semibold)
                .foregroundStyle(on ? T.saveInk : T.glyph)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(on ? T.saveFill : T.fn.opacity(0.8)))
                .overlay(Capsule().stroke(on ? T.saveEdge : T.fnEdge, lineWidth: 1.5))
        }.tip("已收藏")
        .buttonStyle(.fangPlain)
    }

    private var star: some View { CardMarkButtons(key: entry.k) }
}

/// an example sentence: 漢字 (tap a word to see it in the dictionary; the whole word is the button), reading, where it's from; ▶ reads it aloud
struct ZhExampleBlock: View {
    let dict: ZhDict
    let ex: ZhEx
    @EnvironmentObject var store: Store
    @Environment(\.practiceOpener) private var opener
    @State private var tapped: ZhKey?
    private func open(_ k: String) { if let opener { opener.open(k) } else { tapped = ZhKey(k: k) } }
    /// 日語: the sentence cut into its words (worked out once it's shown)
    @State private var jaPieces: [ZhPiece]?
    /// 設定 → 例句的詞分開一點
    @AppStorage("wordGap") private var gap = true
    @Environment(\.courseMarks) private var marksHere
    @AppStorage(CourseMarks.key) private var marksOn = true
    @AppStorage(JaLook.readingKey) private var jaReading = 0

    /// the course's points in it you don't know, and each piece with their places underlined
    private var marks: [CoursePoint] { marksHere && marksOn ? CourseMarks.unknown(ex, store) : [] }
    private func inked(_ ps: [ZhPiece], _ found: [CoursePoint]) -> [AttributedString] {
        let a = ps.map { dict.sentenceHan([$0], store.zhPlace, base: T.linkInk) }
        guard !found.isEmpty, a.map({ String($0.characters) }).joined() == ex.h else { return a }
        let places = CourseMarks.places(ex, found)
        var from = 0
        return a.map { p in
            defer { from += p.characters.count }
            return p.courseMarked(from: from, places)
        }
    }

    var body: some View {
        if dict.isJa { jaBody } else if dict.isSv { SvExampleBody(dict: dict, ex: ex) } else { zhBody }
    }

    /// ▶ reads it aloud; 譯 (AI 查詞 on) translates it, under the sentence
    private var buttons: some View {
        VStack(spacing: 8) {
            PlayButton(path: "tts:" + ex.h, size: 28)
            TranslateButton(sentence: ex.h, lang: dict.lang)
        }
    }

    /// 日語: the sentence (kanji, hiragana, katakana in their colours) and its English (Tatoeba's, through JMdict)
    private var jaBody: some View {
        HStack(alignment: .top, spacing: 10) {
            buttons
            VStack(alignment: .leading, spacing: 3) {
                if let ps = jaPieces {
                    let keys = ps.map { p in p.tw != nil ? dict.entry(for: p)?.k : nil }
                    let ink = inked(ps, marks)
                    SwellWords(pieces: ps.indices.map { i in (ink[i], keys[i] != nil, false, 0) },
                               lineSpacing: -4, vPad: jaReading == 1 ? 4 : 7,
                               furigana: jaReading == 1 ? ps.indices.map { dict.jaPieceCells(ps[$0], ink[$0], mode: store.zhRom) } : nil) { i in
                        if let k = keys[i] { open(k) }
                    }
                    .ffFont(.body)
                } else {
                    Text(JaInk.word(ex.h)).ffFont(.body).toneGlow()
                }
                TranslationLine(sentence: ex.h)
                if !ex.src.isEmpty { Text(ex.src).ffFont(.subheadline).foregroundStyle(T.muted).textSelection(.enabled) }
                CourseMarkTags(points: marks)
            }
        }
        .onAppear { if jaPieces == nil { jaPieces = dict.convertPieces(ex.h) } }
        .sheet(item: $tapped) { k in ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) }
    }

    @ViewBuilder private var zhBody: some View {
        // (客語: no reading word by word in the sentence: the dictionary's words, as in 轉換)
        let ps = ex.code.isEmpty ? dict.convertPieces(ex.h) : ZhDict.pieces(ex)
        HStack(alignment: .top, spacing: 10) {
            buttons
            VStack(alignment: .leading, spacing: 3) {
                // the same as the 台語 sentences: each word its own taller box (a bigger place to tap), a little apart
                // swells when pressed or under the pointer; hold and slide to swell the word under the finger
                let keys = ps.map { p in p.tw != nil ? dict.entry(for: p)?.k : nil }
                let ink = inked(ps, marks)
                SwellWords(pieces: ps.indices.map { i in (ink[i], keys[i] != nil, false, 0) },
                           lineSpacing: -4, vPad: 7, hPad: gap ? 2 : 0) { i in
                    if let k = keys[i] { open(k) }
                }
                .ffFont(.body)
                Text(dict.sentence(ps, store.zhRom, store.zhPlace)).latFont(15).toneGlow().foregroundStyle(T.readingInk).textSelection(.enabled)
                TranslationLine(sentence: ex.h)
                // (a quotation: the book it's from, after a dash)
                if !ex.src.isEmpty { Text((ex.isQuote ? "—— " : "") + ex.src).ffFont(.caption).foregroundStyle(T.muted) }
                CourseMarkTags(points: marks)
            }
        }
        .sheet(item: $tapped) { k in ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) }
    }
}

// MARK: 收藏

struct ZhSavedPane: View {
    let dict: ZhDict
    @EnvironmentObject var store: Store
    @State private var shareItem: ShareItem?
    var body: some View {
        let keys = store.savedKeys
        let senses = store.savedSenses
        List {
            if keys.isEmpty && senses.isEmpty {
                Text(tr("還沒有收藏"))
                    .ffFont(.footnote).foregroundStyle(T.muted).listRowBackground(Color.clear)
            } else {
                Button {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("方方-華語收藏.csv")
                    if (try? Data(csv(keys, senses).utf8).write(to: url, options: .atomic)) != nil { shareItem = ShareItem(url: url) }
                } label: {
                    Label(tr("匯出 CSV"), systemImage: "square.and.arrow.up").foregroundStyle(T.oliveInk)
                }.tip("匯出 CSV")
                .listRowBackground(T.fn.opacity(0.7))
            }
            if !keys.isEmpty {
                Section(tr("\(keys.count) 個詞（往左滑刪除）")) {
                    ForEach(keys, id: \.self) { k in
                        if let e = dict.entry(k) {
                            NavigationLink(value: ZhKey(k: k)) { ZhWordRow(dict: dict, entry: e) }.tip("#詞條")
                                .swipeActions { Button(role: .destructive) { store.toggleSaved(k) } label: { Label(tr("刪除"), systemImage: "trash") } }
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
            if !senses.isEmpty {
                Section(tr("\(senses.count) 個意思")) {
                    ForEach(senses, id: \.id) { s in
                        if let e = dict.entry(s.key), s.sense < e.senses.count {
                            NavigationLink(value: ZhKey(k: s.key)) { senseRow(e, e.senses[s.sense]) }.tip("#詞條")
                                .swipeActions { Button(role: .destructive) { store.unsave(s) } label: { Label(tr("刪除"), systemImage: "trash") } }
                                .contextMenu {
                                    Button {
                                        UIPasteboard.general.string = SenseCopy.zhText(dict, key: s.key, sense: s.sense, rom: store.zhRom, place: store.zhPlace)
                                    } label: { Label(tr("複製這個意思"), systemImage: "doc.on.doc") }
                                }
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .sheet(item: $shareItem) { ShareSheet(url: $0.url) }
    }

    /// word, 拼音 with tone numbers (a space between syllables), meaning (English first), sentences (a blank line
    /// between them); saved words first, then saved meanings
    private func csv(_ keys: [String], _ senses: [SavedSense]) -> String {
        func q(_ s: String) -> String {
            s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        func numbered(_ e: ZhEntry) -> String {
            e.syl(store.zhPlace).filter { $0 != "-" && $0 != "_" }.map { s -> String in
                let t = Zhuyin.tone(s)
                return Zhuyin.plainSyllable(s).replacingOccurrences(of: "v", with: "ü") + String(t == 0 ? 5 : t)
            }.joined(separator: " ")
        }
        func sentences(_ xs: [ZhEx]) -> String { xs.map(\.h).joined(separator: "\n\n") }
        var rows = ["word,pronunciation,meaning,sentences"]
        for k in keys {
            guard let e = dict.entry(k) else { continue }
            let meaning = e.en ?? e.senses.map(\.text).joined(separator: "；")
            rows.append([e.h, numbered(e), meaning, sentences(e.senses.flatMap(\.ex))].map(q).joined(separator: ","))
        }
        for s in senses {
            guard let e = dict.entry(s.key), s.sense < e.senses.count else { continue }
            let m = e.senses[s.sense]
            // the English meaning is for the whole word: with it, which meaning this is
            let meaning = e.en.map { $0 + "（\(m.text)）" } ?? m.text
            rows.append([e.h, numbered(e), meaning, sentences(m.ex)].map(q).joined(separator: ","))
        }
        return "\u{FEFF}" + rows.joined(separator: "\n") + "\n"
    }

    private func senseRow(_ e: ZhEntry, _ m: ZhSense) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(dict.headText(e, e.syl(store.zhPlace), base: T.glyph)).scaledFont(20, weight: .semibold).toneGlow()
                Text(dict.reading(of: e, store.zhPlace, store.zhRom)).latFont(16).toneGlow().foregroundStyle(T.readingInk)
                Spacer(minLength: 0)
                Image(systemName: "bookmark.fill").ffFont(.caption).foregroundStyle(T.blueInk)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(e.shownNumber(m.n)).").ffFont(.footnote, .bold).foregroundStyle(T.muted)
                Text(m.text).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.9))
            }
            ForEach(Array(m.ex.prefix(3).enumerated()), id: \.offset) { _, x in
                let ps = ZhDict.pieces(x)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dict.sentenceHan(ps, store.zhPlace, base: T.linkInk)).ffFont(.subheadline).toneGlow()
                    Text(dict.sentence(ps, store.zhRom, store.zhPlace)).latFont(14).toneGlow().foregroundStyle(T.readingInk)
                }
                .padding(.leading, 18)
            }
        }
    }
}

// MARK: - 轉換 (華語)

/// 華語 text → 拼音 / 注音, in tone colours; the readings are the dictionary's (most common reading of each word)
struct ZhConvertPane: View {
    let dict: ZhDict
    /// the 歌詞 window: no typing, only the 漢字 (left) and the chosen reading (right)
    let lyrics: Bool
    @EnvironmentObject var store: Store
    /// (歌詞: the readings side can be turned off; it takes memory and slows a long song down)
    @AppStorage(LyricsBridge.readingsKey) private var lyricsReadings = true
    @AppStorage private var text: String
    @State private var pieces: [ZhPiece] = []
    @State private var copied: Int?
    @State private var copySheet = false
    @State private var task: Task<Void, Never>?
    @State private var tapped: ZhKey?
    @FocusState private var focused: Bool

    /// the lyrics bar over the other pages: only the line being sung, in 漢字
    var bar = false

    /// (歌詞: the page on screen. Off it (another tab, the lyrics bar over another page) its words stop following
    /// the song: they were redrawn a dozen times a second unseen)
    @State private var onScreen = true
    private var liveBeat: LyricsBeat? { lyrics && onScreen ? LyricsBeat.shared : nil }

    init(dict: ZhDict, textKey: String = "zhConvText", lyrics: Bool = false, bar: Bool = false) {
        self.dict = dict
        self.lyrics = lyrics
        self.bar = bar
        _text = AppStorage(wrappedValue: "", textKey)
    }

    /// the reading chosen (拼音 / 注音, 粵拼 / 耶魯, rōmaji / かな…)
    private var romIndex: Int { min(max(store.zhRom, 0), 1) }

    var body: some View {
        if bar { barBody } else { mainBody.onAppear { onScreen = true }.onDisappear { onScreen = false } }
    }

    /// (the lyrics bar: the line's 漢字, the word being sung swelling; a word tapped opens its meaning)
    private var barBody: some View {
        let w = words
        return SwellWords(pieces: w.map { x in (dict.sentenceHan([x.piece], store.zhPlace, base: T.glyph), x.key != nil, false, 0) },
                          lineSpacing: 2, vPad: 2, beat: LyricsBeat.shared, beatWhole: true,
                          ruby: lyricsReadings ? rubies(w) : nil, rubyFont: .system(size: 12)) { j in
            if let k = w[j].key { tapped = ZhKey(k: k) }
        }
        .scaledFont(22)
        .onAppear { run() }
        .onChange(of: text) { run() }
        .sheet(item: $tapped) { k in ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) }
    }

    @Environment(\.lyricsEmbedded) private var embedded

    private var mainBody: some View {
        LyricsScroll {
            VStack(alignment: .leading, spacing: 12) {
                if lyrics {
                    if !pieces.isEmpty {
                        // how much of the song you know: 認識 of the words the dictionary has (not for each part of a
                        // song in more than one language)
                        let ks = embedded ? [] : words.compactMap(\.key).compactMap { store.cardStatus($0) }
                        if !ks.isEmpty {
                            let n = Int((100 * Double(ks.filter { WordMark.knows($0) }.count) / Double(ks.count)).rounded())
                            Text(tr("懂 \(n)%")).ffFont(.footnote).foregroundStyle(T.muted)
                        }
                        // (the readings right under each word, smaller, when they're on)
                        LyricsColumns {
                            panel(0, trs("漢字"), dict.sentenceHan(pieces, store.zhPlace, base: T.glyph))
                        }
                    }
                } else {
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(Lang.isHak ? tr("輸入或貼上客語…") : Lang.isYue ? tr("輸入或貼上粵語…") : tr("輸入或貼上華語…")).foregroundStyle(T.muted).padding(.horizontal, 5).padding(.vertical, 8)
                    }
                    TextEditor(text: $text)
                        .scaledFont(18)
                        .focused($focused)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 110)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                .overlay(alignment: .bottomTrailing) {
                    // the same as the 台語 轉換: paste, and empty it
                    HStack(spacing: 6) {
                        GlowToggle()
                        Button {
                            if let s = UIPasteboard.general.string { text = s }
                        } label: { Image(systemName: "doc.on.clipboard") }.tip("貼上")
                        if !text.isEmpty {
                            Button { text = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }.tip("清除")
                                .accessibilityLabel(tr("清除"))
                        }
                    }
                    .scaledFont(18)
                    .foregroundStyle(T.muted)
                    .padding(10)
                }
                if !pieces.isEmpty {
                    panel(0, trs("漢字"), dict.sentenceHan(pieces, store.zhPlace, base: T.glyph))
                    panel(1, trs(Lang.romNames[0]), dict.sentence(pieces, 0, store.zhPlace))
                    panel(2, trs(Lang.romNames[1]), dict.sentence(pieces, 1, store.zhPlace))
                    FitRow(spacing: 10) {
                        Button { copy(all: true) } label: {
                            Label(copied == 9 ? trs("已複製") : trs("全部複製"), systemImage: copied == 9 ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity)
                        }.tip("已複製")
                        .softButton()
                        Button { copySheet = true } label: {
                            Label(tr("選擇複製…"), systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                        }.tip("選擇複製…")
                        .softButton()
                    }
                    Text(tr("讀音照詞典裡最常見的唸法，一字多音的地方可能會錯。上面可以切換國語／普通話／四川話的讀音。"))
                        .ffFont(.caption).foregroundStyle(T.muted)
                }
                }
            }
            .padding()
            .frame(maxWidth: lyrics ? 1100 : 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { run() }
        .onChange(of: text) { run() }
        .sheet(item: $tapped) { k in ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) }
        .sheet(isPresented: $copySheet) {
            CopyOptionsSheet(texts: [plain(0), plain(1), plain(2)], names: [trs("漢字"), trs(Lang.romNames[0]), trs(Lang.romNames[1])])
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("完成")) { focused = false }.barTip("完成")
            }
        }
    }

    private func panel(_ i: Int, _ title: String, _ a: AttributedString) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).ffFont(.caption, .bold).foregroundStyle(T.muted)
                Spacer()
                if i == 0 { PlayButton(path: "tts:" + text, size: 28) }
                Button { copy(i) } label: {
                    Image(systemName: copied == i ? "checkmark" : "doc.on.doc").foregroundStyle(T.muted)
                }.tip("#複製結果")
                .buttonStyle(.fangPlain)
            }
            if i == 0 {
                // the 漢字: each word can be tapped to see it (it swells when pressed or under the pointer;
                // hold and slide to swell the word under the finger, let go to open it)
                let w = words
                SwellWords(pieces: w.map { x in
                    var a = dict.sentenceHan([x.piece], store.zhPlace, base: T.glyph)
                    // (the 歌詞 page: a word you don't know yet underlined; 不熟 in red, 熟悉 in yellow)
                    if lyrics, let k = x.key, let st = store.cardStatus(k), st != 1 {
                        let line: Text.LineStyle = st != 0 ? Text.LineStyle(pattern: .solid, color: T.markInk(st) ?? T.oliveInk)
                            : Text.LineStyle(pattern: .dot, color: (AppTheme.paper ? T.muted : Color.white.opacity(0.5)))
                        a.underlineStyle = line
                    }
                    return (a, x.key != nil, x.newLine, 0)
                }, vPad: 3, beat: liveBeat, ruby: lyrics && lyricsReadings ? rubies(w) : nil, rubyFont: .system(size: 14),
                   english: lyrics) { j in
                    if let k = w[j].key { focused = false; remember(k, j, w); tapped = ZhKey(k: k) }
                }
                .ffFont(.title3)
            } else if lyrics {
                // (the 歌詞 window: the reading's words swell and open too, like the 漢字)
                let w = words
                SwellWords(pieces: romPieces(w, i - 1), vPad: 3, beat: liveBeat) { j in
                    if let k = w[j].key { remember(k, j, w); tapped = ZhKey(k: k) }
                }
                .environment(\.noToneGlow, true)      // (letters: no glow here, it got slow)
                .ffFont(.body)
                .foregroundStyle(i == 1 ? T.greenInk : T.purpleInk)
            } else {
                Text(a).ffFont(.body).toneGlow().textSelection(.enabled)
                    .foregroundStyle(i == 1 ? T.greenInk : T.purpleInk)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
    }

    /// the reading word by word (a space before each word that follows another; only a line's first word with a
    /// capital letter in 拼音)
    /// (歌詞) each word's reading, to go right under it; nil for what isn't a word
    private func rubies(_ w: [(piece: ZhPiece, key: String?, newLine: Bool)]) -> [AttributedString?] {
        w.map { x in
            guard dict.pieceSyl(x.piece, store.zhPlace) != nil else { return nil }
            var a = dict.sentence([x.piece], romIndex, store.zhPlace)
            while let l = a.characters.last, l == " " { a.characters.removeLast() }
            if a.characters.isEmpty { return nil }
            if ToneColors.system == 0 { a.swiftUI.foregroundColor = T.greenInk }
            return a
        }
    }

    private func romPieces(_ w: [(piece: ZhPiece, key: String?, newLine: Bool)], _ mode: Int)
        -> [(text: AttributedString, tap: Bool, newLine: Bool, mark: Int)] {
        var out: [(text: AttributedString, tap: Bool, newLine: Bool, mark: Int)] = []
        var prevWord = false
        for (j, x) in w.enumerated() {
            let lineStart = j == 0 || x.newLine
            if lineStart { prevWord = false }
            var a = dict.sentence([x.piece], mode, store.zhPlace)
            let isWord = dict.pieceSyl(x.piece, store.zhPlace) != nil
            if isWord, mode == 0, dict.lang == 1, !lineStart, let f = a.characters.firstIndex(where: { $0.isLetter }) {
                let ch = a.characters[f]
                a.characters.replaceSubrange(f...f, with: String(ch).lowercased())
            }
            if isWord && prevWord { a = AttributedString(" ") + a }
            prevWord = isWord
            out.append((a, x.key != nil, x.newLine, 0))
        }
        return out
    }

    /// (the 歌詞 page: the line the word is in, kept with it if it's saved or added to 不熟 from here)
    private func remember(_ k: String, _ j: Int, _ w: [(piece: ZhPiece, key: String?, newLine: Bool)]) {
        guard lyrics else { return }
        var a = j
        while a > 0 && !w[a].newLine { a -= 1 }
        var b = j + 1
        while b < w.count && !w[b].newLine { b += 1 }
        let line = w[a..<b].map { $0.piece.text.joined() }.joined().trimmingCharacters(in: .whitespaces)
        store.lyricContext = (k, line)
    }

    /// the converted text's words (line breaks start a new line), with the entry each one opens
    private var words: [(piece: ZhPiece, key: String?, newLine: Bool)] {
        func latin(_ p: ZhPiece) -> Bool {
            p.tw == nil && !p.text.isEmpty && p.text.allSatisfy { t in
                t.unicodeScalars.allSatisfy { ($0.value < 0x250 && CharacterSet.alphanumerics.contains($0)) || $0 == "'" || $0 == "’" }
            }
        }
        var out: [(piece: ZhPiece, key: String?, newLine: Bool)] = []
        var newLine = false
        for p in pieces {
            if p.text == ["\n"] { newLine = true; continue }
            // (a word in letters (Catch) one piece, not a letter each: it lights up whole, as in 卡拉 OK)
            if !newLine, latin(p), let l = out.last, latin(l.piece) {
                out[out.count - 1].piece = ZhPiece(text: l.piece.text + p.text, tw: nil, lu: nil)
                continue
            }
            out.append((p, p.tw != nil ? dict.entry(for: p)?.k : nil, newLine))
            newLine = false
        }
        return out
    }

    private func plain(_ i: Int) -> String {
        switch i {
        case 0: return text
        case 1: return String(dict.sentence(pieces, 0, store.zhPlace, colours: 0).characters)
        default: return String(dict.sentence(pieces, 1, store.zhPlace, colours: 0).characters)
        }
    }

    private func copy(_ i: Int) { UIPasteboard.general.string = plain(i); flash(i) }
    private func copy(all: Bool) { UIPasteboard.general.string = [plain(0), plain(1), plain(2)].joined(separator: "\n"); flash(9) }
    private func flash(_ m: Int) {
        copied = m
        Task { try? await Task.sleep(nanoseconds: 1_200_000_000); if copied == m { copied = nil } }
    }

    private func run() {
        task?.cancel()
        let t = text, d = dict
        task = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            // line by line, so line breaks stay
            let r = await Task.detached(priority: .userInitiated) { () -> [ZhPiece] in
                var out: [ZhPiece] = []
                for (i, line) in t.components(separatedBy: "\n").enumerated() {
                    if i > 0 { out.append(ZhPiece(text: ["\n"], tw: nil, lu: nil)) }
                    out += d.convertPieces(line)
                }
                return out
            }.value
            guard !Task.isCancelled else { return }
            pieces = r
        }
    }
}


// MARK: - 單詞比較 (華語)

/// two 華語 words one above the other (side by side on a wide screen)
struct ZhComparePage: View {
    let dict: ZhDict
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        Group {
            if size == .regular {
                HStack(spacing: 0) {
                    ZhComparePane(dict: dict, slot: "A")
                    Rectangle().fill(T.fnEdge).frame(width: 1)
                    ZhComparePane(dict: dict, slot: "B")
                }
            } else {
                VStack(spacing: 0) {
                    ZhComparePane(dict: dict, slot: "A")
                    Rectangle().fill(T.fnEdge).frame(height: 1)
                    ZhComparePane(dict: dict, slot: "B")
                }
            }
        }
        .appBackground()
        .navigationTitle(tr("單詞比較"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}

/// one side: search, pick a word, read its entry (remembered for next time)
struct ZhComparePane: View {
    let dict: ZhDict
    let slot: String
    @EnvironmentObject var store: Store
    @AppStorage private var key: String
    @State private var query = ""
    @State private var found: [Int] = []
    @State private var task: Task<Void, Never>?

    init(dict: ZhDict, slot: String) {
        self.dict = dict; self.slot = slot
        _key = AppStorage(wrappedValue: "", "zhCompare" + slot)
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
                List(found, id: \.self) { i in
                    Button { key = dict.entries[i].k; query = "" } label: { ZhWordRow(dict: dict, entry: dict.entries[i]) }.tip("#選這個詞")
                        .listRowBackground(T.fn.opacity(0.7))
                }
                .scrollContentBackground(.hidden)
            } else if !key.isEmpty, let e = dict.entry(key) {
                ScrollView { ZhEntryBody(dict: dict, entry: e).dictFontArea().padding(.horizontal).padding(.bottom) }
            } else {
                Text(tr("請先選一個詞")).foregroundStyle(T.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func search() {
        task?.cancel()
        let q = query, d = dict, pl = store.zhPlace
        guard !q.isEmpty else { found = []; return }
        task = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let r = await Task.detached(priority: .userInitiated) { d.search(q, place: pl) }.value
            guard !Task.isCancelled else { return }
            var out: [Int] = []
            for i in r.tones + r.words + r.starts + r.english + r.contains + r.defs where !out.contains(i) {
                out.append(i)
                if out.count >= 40 { break }
            }
            found = out
        }
    }
}

/// 客語: the word in each of the six accents (the one chosen marked); an accent that says it with another word
/// shows that word
struct HakAccentRows: View {
    let dict: ZhDict
    let entry: ZhEntry
    @EnvironmentObject var store: Store
    var body: some View {
        // every accent side by side (the name, its reading under it), wrapping onto more lines when needed
        if let acc = entry.acc {
            FlowLayout(spacing: 10) {
                ForEach(0..<Lang.hakAccents.count, id: \.self) { a in
                    let mine = a == dict.accent
                    VStack(alignment: .center, spacing: 2) {
                        Chip(text: trs(Lang.hakAccents[a]), fill: mine ? T.hakFill : T.fn, edge: mine ? T.hakEdge : T.fnEdge, ink: mine ? T.hakInk : T.muted)
                        if a < acc.count, let syl = acc[a] {
                            Text(dict.reading(syl, store.zhRom)).latFont(15).foregroundStyle(T.readingInk)
                        } else if mine && entry.hakGuess {
                            // (put together from how this accent reads each character)
                            Text(dict.reading(entry.tw, store.zhRom)).latFont(15).foregroundStyle(T.readingInk)
                            Text(tr("推測")).ffFont(.caption2).foregroundStyle(T.muted)
                        } else if let w = entry.otherWords[a] {
                            Text(tr("說「\(w)」")).ffFont(.caption).foregroundStyle(T.glyph)
                        } else {
                            Text(tr("（沒有收）")).ffFont(.caption).foregroundStyle(T.muted)
                        }
                    }
                }
            }
        }
    }
}

/// English meanings found by a search: the ones with the searched word(s) first ("to park": "to park (a car)" before
/// "to anchor (a vessel)"); the rest keep their order
enum EnglishMatch {
    static func first(_ list: [String], _ q0: String) -> [String] {
        var q = q0.enFold.trimmingCharacters(in: .whitespaces)
        if q.hasPrefix("to ") { q = String(q.dropFirst(3)) }
        guard !q.isEmpty else { return list }
        let pat = #"(^|[^a-z])"# + NSRegularExpression.escapedPattern(for: q) + #"($|[^a-z])"#
        let hit = list.filter { $0.enFold.range(of: pat, options: .regularExpression) != nil }
        return hit + list.filter { !hit.contains($0) }
    }

    static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for x in list where !x.isEmpty && seen.insert(x.lowercased()).inserted { out.append(x) }
        return out
    }
}

extension String {
    /// English for searching: small letters, and the curly apostrophe the keyboard types ("one’s") the same as the
    /// straight one in the dictionaries ("one's")
    var enFold: String {
        lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{02BC}", with: "'")
    }
}

/// the words of a `spec`: 國語用詞 (1, only 臺灣 uses them), 普通話用詞 (2, only 大陸), 四川話的詞 (3, 四川話's own
/// words from Wiktionary, the ones with a reading from Wiktionary first)
struct ZhSpecWordsPage: View {
    let dict: ZhDict
    let spec: Int
    @EnvironmentObject var store: Store
    @State private var query = ""
    /// (the words of the spec, and of them the ones typed for: searched once, not each time the page is drawn)
    @State private var found: [Int]?
    private var title: String { spec == 1 ? tr("國語用詞") : spec == 2 ? tr("普通話用詞") : tr("四川話的詞") }
    var body: some View {
        let list = query.isEmpty ? dict.specWords(spec) : (found ?? [])
        List {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                    TextField(spec == ZhDict.sichuanSpec ? tr("搜尋") : tr("搜尋"), text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .clearButton($query)
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
            Section(tr("\(list.count) 個詞")) {
                EntryBoxes(items: list, value: { AnyHashable(ZhKey(k: dict.entries[$0].k)) }) { i in
                    ZhWordRow(dict: dict, entry: dict.entries[i])
                } rows: {
                    LongRows(list, id: \.self) { i in
                        NavigationLink(value: ZhKey(k: dict.entries[i].k)) { ZhWordRow(dict: dict, entry: dict.entries[i]) }.tip("#詞條")
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .appBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) {
            guard !query.isEmpty else { found = nil; return }
            let d = dict, all = dict.specWords(spec), q = query
            let r = await Task.detached(priority: .userInitiated) {
                all.filter { i in
                    let e = d.entries[i]
                    return e.h.contains(q) || (e.alt?.contains(q) ?? false) || e.eq.contains { $0.contains(q) }
                        || e.senses.contains { $0.text.contains(q) } || (e.en?.localizedCaseInsensitiveContains(q) ?? false)
                }
            }.value
            if !Task.isCancelled { found = r }
        }
    }
}


/// 國語, 普通話 and 四川話, each with its reading; the 讀音 chosen in blue, the others grey (the way 客語's accents are
/// shown). 四川話: where the reading is from when it's not Wiktionary's (pink: put together; yellow: predicted;
/// orange: no 四川話 reading, so 普通話's)
struct ZhPlaceRows: View {
    let dict: ZhDict
    let entry: ZhEntry
    @EnvironmentObject var store: Store
    var body: some View {
        // side by side (the name, its reading under it)
        FlowLayout(spacing: 10) {
            ForEach(0..<Lang.zhPlaceNames.count, id: \.self) { i in
                let mine = i == store.zhPlace
                let s: [String] = i == 0 ? entry.tw : (i == 1 ? (entry.lu ?? entry.tw) : (entry.sc ?? entry.lu ?? entry.tw))
                VStack(alignment: .center, spacing: 2) {
                    HStack(spacing: 3) {
                        Chip(text: trs(Lang.zhPlaceNames[i]), fill: mine ? T.blue : T.fn, edge: mine ? T.blueEdge : T.fnEdge, ink: mine ? T.blueInk : T.muted)
                        if i == 2, let k = SichuanChip.kind(entry.sc == nil ? nil : entry.scKind) { SichuanChip(kind: k, small: true) }
                    }
                    Text(dict.reading(s, store.zhRom)).latFont(15).foregroundStyle(T.readingInk)
                }
            }
        }
    }
}

/// the small boxes of an entry, by colour: blue = levels (HSK, TOCFL, 常用詞), green = where it's said, yellow = 詞類
/// and 六書, pink = 分類, grey = the rest
enum InfoChip {
    static func blue(_ t: String) -> Chip { Chip(text: t, fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
    static func green(_ t: String) -> Chip { Chip(text: t, fill: T.green, edge: T.greenEdge, ink: T.greenInk) }
    static func yellow(_ t: String) -> Chip { Chip(text: t, fill: T.olive, edge: T.oliveEdge, ink: T.oliveInk) }
    static func pink(_ t: String) -> Chip { Chip(text: t, fill: T.pink, edge: T.pinkEdge, ink: T.pinkInk) }
    static func grey(_ t: String) -> Chip { Chip(text: t, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
}


// MARK: - 多音字 (華語)

extension ZhDict {
    /// the characters of a word that are read more than one way (多音字): each reading of the character, the one
    /// this word uses marked
    func multiReadings(_ e: ZhEntry) -> [(ch: String, used: String, readings: [ZhEntry])] {
        let chars = e.h.map(String.init)
        var out: [(ch: String, used: String, readings: [ZhEntry])] = []
        var seen = Set<String>()
        for (i, ch) in chars.enumerated() where seen.insert(ch).inserted {
            guard let ch0 = ch.unicodeScalars.first, Zhuyin.isHan(ch0) else { continue }
            var byReading: [String: ZhEntry] = [:]
            var order: [String] = []
            for j in byHan[ch] ?? [] where j < entries.count {
                let c = entries[j]
                guard c.h == ch, c.tw.count == 1, !c.own, let zy = c.tw.first else { continue }
                // (a light-tone reading only as part of words: not one of its own)
                if byReading[zy] == nil { byReading[zy] = c; order.append(zy) }
            }
            guard order.count >= 2 else { continue }
            let used = chars.count == e.tw.count ? e.tw[i] : ""
            out.append((ch, used, order.compactMap { byReading[$0] }))
        }
        return out
    }
}

/// 多音字: a red box with each reading of the word's characters that are read more than one way, and their
/// meanings (in the language chosen for meanings); the reading this word uses in bold
struct MultiReadingBox: View {
    let dict: ZhDict
    let items: [(ch: String, used: String, readings: [ZhEntry])]
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chip(text: tr("多音字"), fill: T.rust, edge: T.rustEdge, ink: T.rustInk)
            ForEach(items, id: \.ch) { it in
                HStack(alignment: .top, spacing: 12) {
                    Text(it.ch).scaledFont(30, weight: .semibold).foregroundStyle(T.glyph)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(it.readings, id: \.k) { r in
                            let on = r.tw.first == it.used
                            NavigationLink(value: ZhKey(k: r.k)) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(dict.reading(r.tw, store.zhRom)).latFont(on ? 17 : 15)
                                        .fontWeight(on ? .bold : .regular)
                                        .foregroundStyle(on ? T.greenInk : T.greenInk.opacity(0.75))
                                    Text(meaning(r)).ffFont(.subheadline).foregroundStyle(on ? T.glyph : T.glyph.opacity(0.8))
                                        .multilineTextAlignment(.leading)
                                    if on { Text(tr("這個詞")).ffFont(.caption2, .semibold).foregroundStyle(T.rustInk) }
                                }
                            }.tip("這個詞")
                            .buttonStyle(.fangPlain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.rust.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.rustEdge, lineWidth: 1.5))
    }

    /// a reading's meanings, short: English when 主要解釋 is English, else its first Chinese ones
    private func meaning(_ r: ZhEntry) -> String {
        if ZhMeaning.english(1), !r.enList.isEmpty { return r.foreign.prefix(3).joined(separator: "; ") }
        let zh = r.senses.prefix(2).compactMap { s -> String? in
            var t = s.text.components(separatedBy: "\n").first ?? s.text
            if let x = t.range(of: "。") { t = String(t[..<x.lowerBound]) }
            t = t.trimmingCharacters(in: .whitespaces)
            if t.count > 24 { t = String(t.prefix(23)) + "…" }
            return t.isEmpty ? nil : t
        }
        return zh.isEmpty ? r.enList.prefix(3).joined(separator: "; ") : zh.joined(separator: "；")
    }
}
