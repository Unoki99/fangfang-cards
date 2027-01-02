import SwiftUI

// 華語: English meanings as a list, 依詞類列出, and the 主要解釋 setting

/// 設定 → 華語 → 主要解釋: the 華語 meaning (from 《兩岸常用詞典》) or the English one (CC-CEDICT), on the cards and in lists
enum ZhMeaning {
    /// 華語's
    static let key = "zhMainEnglish"
    /// 台語's (English from Wiktionary) and 客語's
    static let twKey = "twMainEnglish"
    static let hakKey = "hakMainEnglish"
    static var english: Bool { UserDefaults.standard.bool(forKey: key) }
    /// 華語's two languages: 0 中文 and English, 1 中文 and Swedish, 2 Swedish and English. `key` is which of the two comes
    /// first (on the cards, in practice and in lists): false the first, true the second
    static let pairKey = "zhMeaningPair"
    static var pair: Int { UserDefaults.standard.integer(forKey: pairKey) }
    static var showZh: Bool { pair != 2 }
    static var showEn: Bool { pair != 1 }
    static var showSv: Bool { pair != 0 }
    /// 華語's main meaning is the Swedish one
    static var swedish: Bool { let p = pair; return p == 1 ? english : p == 2 && !english }
    /// a pair's two languages, as the switches name them
    static func names(_ pair: Int) -> (String, String) {
        switch pair {
        case 1: return (trs("中文"), trs("瑞典文"))
        case 2: return (trs("瑞典文"), trs("英文"))
        default: return (trs("中文"), trs("英文"))
        }
    }
    /// a language's main meaning is the English one, or 華語's Swedish one: not the 中文 one (粵語's meanings are English
    /// already). ZhEntry.foreign gives it
    static func english(_ lang: Int) -> Bool {
        switch lang {
        case 0: return UserDefaults.standard.bool(forKey: twKey)
        case 2: return true
        case 3: return UserDefaults.standard.bool(forKey: hakKey)
        default: return english || pair == 2
        }
    }
}

/// a meaning that names other words in 【】 or 「」 (參見【繾綣】, 參見「繾綣」條): the ones the dictionary has can be tapped
struct SeeText: View {
    let text: String
    /// the word of this entry (not a link to itself)
    var me = ""
    /// (台語: its explanations are in 華語: every word of them opens its 華語 entry)
    var mandarin = false
    var openMandarin: (String) -> Void = { _ in }
    /// the language its words in letters are in (6 英語, 5 瑞典語)
    var latin = 6
    /// (in an entry: every word opens its own entry, in its own language's dictionary)
    @Environment(\.defOpener) private var opener
    /// a word's key in the dictionary, or nil
    let find: (String) -> String?
    let open: (String) -> Void

    var body: some View {
        let l = linked
        Text(l.text).environment(\.openURL, OpenURLAction { url in
            if url.host == "def" {
                let q = url.lastPathComponent.split(separator: "-", maxSplits: 1)
                if q.count == 2, let i = Int(q[1]), let lang = Int(q[0]), l.keys.indices.contains(i) { opener?.word = DefWord(text: l.keys[i], lang: lang) }
            } else if let i = Int(url.lastPathComponent), l.keys.indices.contains(i) {
                if url.host == "zh" { openMandarin(l.keys[i]) } else { open(l.keys[i]) }
            }
            return .handled
        })
    }

    @MainActor private var linked: (text: AttributedString, keys: [String]) {
        let z = mandarin ? ZhSynonyms.dict : nil
        guard z != nil || opener != nil || text.contains("【") || text.contains("「") else { return (AttributedString(text), []) }
        var out = AttributedString(), keys: [String] = [], plain = ""
        let cs = Array(text)
        var i = 0
        while i < cs.count {
            plain.append(cs[i])
            let close: Character? = cs[i] == "【" ? "】" : cs[i] == "「" ? "」" : nil
            i += 1
            guard let close, let end = cs[i...].prefix(13).firstIndex(of: close), end > i else { continue }
            let word = String(cs[i..<end])
            guard word != me, let k = find(word) else { continue }
            add(plain, z, &out, &keys)
            plain = ""
            var a = AttributedString(word)
            a.link = URL(string: "ff://see/\(keys.count)")
            a.foregroundColor = T.linkInk
            out += a
            keys.append(k)
            i = end
        }
        add(plain, z, &out, &keys)
        return (out, keys)
    }

    /// the rest of the text: as it is, or (z) each 華語 word a link of its own, looking like the text around it
    @MainActor private func add(_ s: String, _ z: ZhDict?, _ out: inout AttributedString, _ keys: inout [String]) {
        // (every word a link: 華語 ones, and those in letters)
        if z == nil, opener != nil, !s.isEmpty {
            for p in DefWords.pieces(s, latin: latin) {
                var a = AttributedString(p.text)
                if let lang = p.lang, p.text != me {
                    a.link = URL(string: "ff://def/\(lang)-\(keys.count)")
                    a.foregroundColor = T.glyph.opacity(0.9)
                    keys.append(p.text)
                }
                out += a
            }
            return
        }
        guard let z, !s.isEmpty else { out += AttributedString(s); return }
        for line in s.components(separatedBy: "\n").enumerated() {
            if line.offset > 0 { out += AttributedString("\n") }
            for p in z.convertPieces(line.element) {
                var a = AttributedString(p.text.joined())
                if p.tw != nil, let k = z.entry(for: p)?.k {
                    a.link = URL(string: "ff://zh/\(keys.count)")
                    a.foregroundColor = T.glyph.opacity(0.9)
                    keys.append(k)
                }
                out += a
            }
        }
    }
}

extension ZhDict {
    func seeKey(_ w: String) -> String? { usual(w).map { entries[$0].k } }
}

extension Dict {
    func seeKey(_ w: String) -> String? {
        (hanMap[w] ?? []).map { w + "\t" + $0 }.first { raw.defs.m[$0] != nil }
    }
}

/// a blue square with a number, the shape of the 詞類 chips (the English meanings)
struct EnNum: View {
    let n: Int
    /// (台語: where this meaning's English is from: TwEnglish's letter)
    var from: Character = "w"
    var body: some View {
        let c = TwEnglish.colors(from)
        Chip(text: "\(n)", fill: c.fill, edge: c.edge, ink: c.ink).monospacedDigit()
    }
}

/// the English meanings (CC-CEDICT separates them with ;), numbered
/// a word's meanings at a glance: its own language's (numbered as its meanings below, whose example sentences go with
/// those numbers) beside the English ones; one under the other when there's no room
struct MeaningsOverview: View {
    let zh: [(n: Int, t: String)]
    /// 英語: each one's word class, a tag over it
    var zhPos: [String] = []
    var zhLabel: String = "華"
    /// 瑞典語: the 華語 words whose Swedish it is, under the numbered ones
    var zhAlso: [String] = []
    let en: [String]
    var enNote: String? = nil
    /// where the English is from (TwEnglish's letter)
    var enFrom: Character = "w"
    /// 英語: its Swedish words, a third column (numbered, one under the other, as the others)
    var sv: [String] = []
    var svLabel: String = trs("瑞")
    /// 華語: the Swedish words that mean it, under the numbered ones
    var svAlso: [String] = []
    /// (華語, Swedish and English with Swedish first)
    var svFirst = false
    /// (華語 with its other language first: 中文 on the right)
    var zhLast = false
    /// 瑞典語: more Chinese words, shown after 更多 is pressed
    var more: [String] = []
    /// (in an entry: the numbers of the boxes each meaning belongs to: MeaningLinks)
    var links = MeaningLinks.Links()
    @State private var expanded = false
    /// (in an entry: the words named in 【】 or 「」 can be tapped)
    var me = ""
    var find: ((String) -> String?)? = nil
    var open: (String) -> Void = { _ in }
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        // (the columns side by side, also on a phone: each column's label above it, so they have room. Three on a
        // phone: the first two side by side, the third under them)
        let n = (zh.isEmpty ? 0 : 1) + (en.isEmpty ? 0 : 1) + (sv.isEmpty ? 0 : 1)
        if n > 0 {
            Group { if n == 3 && hSize == .compact {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        zhPart.frame(maxWidth: .infinity, alignment: .leading)
                        svPart.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    enPart.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    if !zh.isEmpty && !zhLast { zhPart.frame(maxWidth: .infinity, alignment: .leading) }
                    if !sv.isEmpty && svFirst { svPart.frame(maxWidth: .infinity, alignment: .leading) }
                    if !en.isEmpty { enPart.frame(maxWidth: .infinity, alignment: .leading) }
                    if !sv.isEmpty && !svFirst { svPart.frame(maxWidth: .infinity, alignment: .leading) }
                    if !zh.isEmpty && zhLast { zhPart.frame(maxWidth: .infinity, alignment: .leading) }
                }
            } }
            .sourcesGoHere()
        }
    }

    private var svPart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Chip(text: svLabel, fill: T.fn, edge: T.fnEdge, ink: T.muted)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(sv.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Chip(text: "\(i + 1)", fill: T.svFill, edge: T.svEdge, ink: T.svInk).monospacedDigit()
                            .senseTap(links.sv.indices.contains(i) ? links.sv[i] : [])
                        SeeText(text: t, latin: 5, find: { _ in nil }, open: { _ in })
                            .ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9)).textSelection(.enabled)
                    }
                    .senseLit(links.sv.indices.contains(i) ? links.sv[i] : [], T.svEdge, from: "v")
                }
                if !svAlso.isEmpty {
                    SeeText(text: svAlso.joined(separator: ", "), latin: 5, find: { _ in nil }, open: { _ in })
                        .ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.75)).textSelection(.enabled)
                }
            }
        }
    }

    private var zhPart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Chip(text: zhLabel, fill: T.fn, edge: T.fnEdge, ink: T.muted)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(zh.enumerated()), id: \.element.n) { i, x in
                    let to = links.zh.indices.contains(i) ? links.zh[i] : []
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Chip(text: "\(x.n)", fill: T.olive, edge: T.oliveEdge, ink: T.oliveInk).monospacedDigit().senseTap(to)
                        VStack(alignment: .leading, spacing: 3) {
                            if zhPos.indices.contains(x.n - 1), !zhPos[x.n - 1].isEmpty {
                                Chip(text: zhPos[x.n - 1], fill: T.fn, edge: T.fnEdge, ink: T.muted)
                            }
                            SeeText(text: x.t, me: me, find: find ?? { _ in nil }, open: open)
                                .ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9)).textSelection(.enabled)
                        }
                    }
                    .senseLit(to, T.oliveEdge, from: "z")
                }
                if !zhAlso.isEmpty {
                    SeeText(text: zhAlso.joined(separator: "、"), find: { _ in nil }, open: { _ in })
                        .ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.75)).textSelection(.enabled)
                }
                if expanded {
                    SeeText(text: more.joined(separator: "、"), find: { _ in nil }, open: { _ in }).ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9)).textSelection(.enabled)
                }
            }
            if !more.isEmpty {
                Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                    Label(expanded ? tr("收起") : tr("更多"), systemImage: expanded ? "chevron.up" : "chevron.down").ffFont(.caption, .semibold)
                }.tip("收起")
                .softButton()
            }
        }
    }

    private var enPart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Chip(text: tr("英"), fill: T.fn, edge: T.fnEdge, ink: T.muted)
            VStack(alignment: .leading, spacing: 3) {
                ZhEnglishList(items: en, sources: Array(repeating: enFrom, count: en.count), links: links.en)
                if let enNote { Text(enNote).ffFont(.caption2).foregroundStyle(T.muted) }
            }
        }
    }
}

struct ZhEnglishList: View {
    let items: [String]
    /// (台語: the meaning each one is of, when not every one has English)
    var numbers: [Int]? = nil
    /// (台語: where each one is from, in its colour)
    var sources: [Character]? = nil
    /// (in an entry: the numbers of the boxes each one belongs to)
    var links: [[Int]] = []
    var max = 0                 // 0 = all of them
    var lineLimit: Int? = nil
    var font: FFStyle = .subheadline
    var body: some View {
        let shown = max > 0 ? Array(items.prefix(max)) : items
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(shown.enumerated()), id: \.offset) { i, t in
                let to = links.indices.contains(i) ? links[i] : []
                let from = sources.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? "w"
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    EnNum(n: numbers.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? i + 1,
                          from: from)
                        .senseTap(to)
                    SeeText(text: t, find: { _ in nil }, open: { _ in }).ffFont(font).foregroundStyle(T.glyph.opacity(0.9)).lineLimit(lineLimit).textSelection(.enabled)
                }
                .senseLit(to, TwEnglish.colors(from).edge, from: from)
            }
            if max > 0 && items.count > max {
                Text(tr("還有 \(items.count - max) 個意思")).ffFont(.caption).foregroundStyle(T.muted)
            }
        }
    }
}

extension ZhDict {
    /// the words of a 詞類 (the more common first)
    func wordsOfClass(_ c: String) -> [Int] {
        entries.indices.filter { entries[$0].pos.contains(c) }
    }
}

/// 依詞類列出 (華語): every word class with how many words it has (詞類 from the HSK / TOCFL lists)
struct ZhWordClassListPage: View {
    let dict: ZhDict
    struct ClassCount: Hashable { let c: String; let n: Int }
    @State private var counts: [ClassCount] = []
    var body: some View {
        List {
            Section {
                ForEach(counts, id: \.c) { x in
                    NavigationLink(value: ZhClassRef(cls: x.c)) {
                        HStack {
                            Text(x.c).foregroundStyle(T.glyph)
                            Spacer()
                            Text("\(x.n)").ffFont(.footnote, mono: true).foregroundStyle(T.muted)
                        }
                    }.tip("#詞類")
                }
            } footer: {
                HelpNote(tr("詞類來自 HSK 3.0 和 TOCFL 的詞表，所以只有詞表裡的詞有。"))
            }
            .listRowBackground(T.fn.opacity(0.7))
            // (not a word class: four-character expressions built of words woven together, 生龍活虎, 憑心藉筆)
            if !dict.isJa && !dict.isSv {
                Section {
                    ForEach(Interleave.lists, id: \.self) { k in
                        NavigationLink(value: ZhInterleaveRef(kind: k)) { Text(Interleave.title(k)).foregroundStyle(T.pinkInk) }.tip("#疊字")
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("依詞類列出"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard counts.isEmpty else { return }
            let d = dict
            // in the order of the 台語 dictionary's list, then any others
            let order = WordClassPage.classes
            counts = await Task.detached(priority: .userInitiated) { () -> [ClassCount] in
                var n: [String: Int] = [:]
                for e in d.entries { for p in e.pos { n[p, default: 0] += 1 } }
                return n.keys.sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
                    .map { ClassCount(c: $0, n: n[$0]!) }
            }.value
        }
    }
}

/// the words of one 詞類 (華語)
struct ZhWordClassPage: View {
    let dict: ZhDict
    let cls: String
    @EnvironmentObject var store: Store
    @State private var list: [Int]?
    var body: some View {
        List {
            if let list {
                Section(tr("\(list.count) 個詞")) {
                    EntryBoxes(items: list, value: { AnyHashable(ZhKey(k: dict.entries[$0].k)) }) { i in
                        ZhWordRow(dict: dict, entry: dict.entries[i])
                    } rows: {
                        LongRows(list, id: \.self) { i in
                            let e = dict.entries[i]
                            NavigationLink(value: ZhKey(k: e.k)) { ZhWordRow(dict: dict, entry: e) }.tip("#詞條")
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
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(cls)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        .task {
            guard list == nil else { return }
            let d = dict, c = cls
            list = await Task.detached(priority: .userInitiated) { d.wordsOfClass(c) }.value
        }
    }
}
