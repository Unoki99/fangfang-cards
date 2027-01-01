import SwiftUI

// 依常用度列出: a dictionary's words by how common they are, in five steps by how full the ring beside each word is
// (很常用, 常用, 一般, 不常用, 少見), like 依詞類列出. Each step shows how many of its words are 認識 / 不熟; inside,
// the words, the most common first, and 全部 / 新詞 / 不熟 / 認識 to see only some.

/// the bars' five steps (FrequencyBadge.level): 5 很常用 … 1 少見
enum FreqLevels {
    static let names = [5: "很常用", 4: "常用", 3: "一般", 2: "不常用", 1: "少見"]
    static func name(_ l: Int) -> String { trs(names[l] ?? "") }
    /// the steps by how full the 常用度 ring is: 80–100 %, 60–80 %, 40–60 %, 20–40 %, under 20 % (FrequencyRing.fill);
    /// the places where the ring crosses 80, 60, 40 and 20 % (about 136, 1046, 5029, 18 800)
    static let cuts: [Int] = [0.8, 0.6, 0.4, 0.2].map { f in max(1, Int(pow(60000.0, (1 - f).squareRoot())) - 1) }
    static func range(_ l: Int) -> String {
        let pc = ["", "0–20%", "20–40%", "40–60%", "60–80%", "80–100%"][min(max(l, 1), 5)]
        let (lo, hi) = bounds(l)
        let at = hi == Int.max ? tr("\(lo) 以後") : (lo == 0 ? tr("前 \(hi) 個") : "\(lo + 1)–\(hi)")
        return tr("圓圈 \(pc)・") + at
    }
    /// the places (from 0, the most common) of a step's words: the same steps as FrequencyBadge.level
    static func bounds(_ l: Int) -> (Int, Int) {
        let c = cuts
        switch l {
        case 5: return (0, c[0])
        case 4: return (c[0], c[1])
        case 3: return (c[1], c[2])
        case 2: return (c[2], c[3])
        default: return (c[3], Int.max)
        }
    }
    /// 新詞's topic for a step: -105 很常用 … -101 少見
    static func topic(_ l: Int) -> Int { -100 - l }
    static func level(ofTopic t: Int) -> Int? { (-105 ... -101).contains(t) ? -100 - t : nil }
    /// the step a place is in (as FrequencyBadge.level; here for work away from the screen)
    nonisolated static func level(_ rank: Int) -> Int {
        let c = cuts
        if rank < c[0] { return 5 }
        if rank < c[1] { return 4 }
        if rank < c[2] { return 3 }
        if rank < c[3] { return 2 }
        return 1
    }
}

/// the bars of a step, in the language's colour
struct FreqLevelBars: View {
    let level: Int
    let kind: Int
    var body: some View {
        // (the ring as full as the step's middle: like the ring beside each word)
        FrequencyRingView(size: 20, line: 3.5, fill: [0, 0.1, 0.3, 0.5, 0.7, 0.92][min(max(level, 0), 5)])
            .fixedSize()
    }
}

/// the steps' words and their 認識 / 不熟 counts, worked out away from the screen: the 華語 dictionary has 190 000 words
/// to sort, and a page waiting for that opened a second late. Worked out again each time the list of steps comes back
/// (the counts change as words are learnt), the last ones shown meanwhile
@MainActor final class FreqCache: ObservableObject {
    static let shared = FreqCache()
    struct Bands { var words: [Int: [String]] = [:]; var known: [Int: Int] = [:]; var unknown: [Int: Int] = [:]; var familiar: [Int: Int] = [:] }
    @Published private(set) var bands: [String: Bands] = [:]
    private var running: Set<String> = []

    /// works out the steps of the words `keys()` gives (called away from the screen), under the name `id`
    func load(_ id: String, _ store: Store, keys: @escaping @Sendable () -> [String]) {
        guard running.insert(id).inserted else { return }
        let zh = store.zh, rank = store.rankSnapshot(), status = store.progress.status
        Task.detached(priority: .userInitiated) {
            let b = FreqCache.work(keys(), zh, rank, status)
            await MainActor.run {
                // (one list per kind kept: a dictionary loaded again leaves its old words behind)
                let kind = id.prefix(3)
                FreqCache.shared.bands = FreqCache.shared.bands.filter { !$0.key.hasPrefix(kind) || $0.key == id }
                FreqCache.shared.bands[id] = b
                FreqCache.shared.running.remove(id)
            }
        }
    }

    nonisolated static func work(_ keys: [String], _ zh: ZhDict?, _ rank: [String: Int], _ status: [String: Int]) -> Bands {
        var out: [Int: [(Int, String)]] = [:]
        var b = Bands()
        for k in keys {
            let kind = Lang.kind(k)
            let r: Int
            if let d = zh, kind == d.lang, let i = d.index[k] { r = i }
            else if kind == 0, let i = rank[k] { r = i }
            else { continue }
            let l = FreqLevels.level(r)
            out[l, default: []].append((r, k))
            switch status[k] ?? 0 {
            case 1: b.known[l, default: 0] += 1
            case 2: b.unknown[l, default: 0] += 1
            case WordMark.familiar: b.familiar[l, default: 0] += 1
            default: break
            }
        }
        b.words = out.mapValues { $0.sorted { $0.0 < $1.0 }.map(\.1) }
        return b
    }
}

/// the list of steps; `id` names the list of words (FreqCache), `keys` gives them; `row` how a word is shown (and
/// opened)
struct FreqBandsPage: View {
    let id: String
    let keys: @Sendable () -> [String]
    let kind: Int
    let row: (String) -> AnyView
    /// (as a box: what it opens, and the word itself)
    let value: (String) -> AnyHashable
    let face: (String) -> AnyView
    /// where a step opens: a value for the stack's own navigationDestination (a page pushed by a closure was thrown
    /// away when a word in it was opened by value: you saw the list again instead of the word)
    /// (0: by a closure, 1: TwFreqRef, 2: ZhFreqRef. The value's own type, not AnyHashable: a link whose value
    /// is an AnyHashable found no navigationDestination and did nothing)
    var link = 0
    @EnvironmentObject var store: Store
    @ObservedObject private var cache = FreqCache.shared

    var body: some View {
        let bands = cache.bands[id]
        List {
            Section {
                if let bands {
                    ForEach([5, 4, 3, 2, 1], id: \.self) { l in
                        let ks = bands.words[l] ?? []
                        if !ks.isEmpty {
                            if link == 1 {
                                NavigationLink(value: TwFreqRef(level: l)) { label(l, ks.count, bands) }.tip("#常用度")
                            } else if link == 2 {
                                NavigationLink(value: ZhFreqRef(level: l)) { label(l, ks.count, bands) }.tip("#常用度")
                            } else {
                                NavigationLink {
                                    FreqBandPage(id: id, keys: keys, level: l, kind: kind, row: row, value: value, face: face)
                                } label: {
                                    label(l, ks.count, bands)
                                }.tip("#常用度")
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20)
                }
            } footer: {
                HelpNote(tr("照每個詞旁邊常用度圓圈有多滿分五級。綠色是認識的詞，黃色是熟悉的詞，紅色是不熟的詞。"))
            }
            .listRowBackground(T.fn.opacity(0.7))
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("依常用度列出"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { cache.load(id, store, keys: keys) }
    }

    private func label(_ l: Int, _ count: Int, _ bands: FreqCache.Bands) -> some View {
        let known = bands.known[l] ?? 0, unknown = bands.unknown[l] ?? 0, familiar = bands.familiar[l] ?? 0
        let n = max(count, 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                FreqLevelBars(level: l, kind: kind)
                Text(FreqLevels.name(l)).ffFont(.body, .semibold).foregroundStyle(T.glyph)
                Text(FreqLevels.range(l)).ffFont(.caption).foregroundStyle(T.muted)
                Spacer()
                Text(tr("\(count) 個詞")).ffFont(.caption).foregroundStyle(T.muted)
            }
            GeometryReader { g in
                HStack(spacing: 0) {
                    Rectangle().fill(T.knownEdge).frame(width: g.size.width * CGFloat(known) / CGFloat(n))
                    Rectangle().fill(T.familiarEdge).frame(width: g.size.width * CGFloat(familiar) / CGFloat(n))
                    Rectangle().fill(T.unknownEdge).frame(width: g.size.width * CGFloat(unknown) / CGFloat(n))
                    Rectangle().fill(T.fnEdge.opacity(0.5))
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)
            Text(tr("認識 \(known)・熟悉 \(familiar)・不熟 \(unknown)")).ffFont(.caption2).foregroundStyle(T.muted)
        }
        .padding(.vertical, 4)
    }
}

/// one step's words
struct FreqBandPage: View {
    let id: String
    let keys: @Sendable () -> [String]
    let level: Int
    let kind: Int
    let row: (String) -> AnyView
    /// (as a box: what it opens, and the word itself)
    let value: (String) -> AnyHashable
    let face: (String) -> AnyView
    @EnvironmentObject var store: Store
    @ObservedObject private var cache = FreqCache.shared
    /// -1 全部, 0 新詞, 2 不熟, 3 熟悉, 1 認識
    @State private var show = -1
    /// the words of 新詞 / 不熟 / 認識, picked out away from the screen
    @State private var only: [String]?

    var body: some View {
        let all = cache.bands[id]?.words[level]
        let list = show < 0 ? all : only
        List {
            Section {
                Picker(tr("顯示"), selection: $show) {
                    Text(tr("全部")).tag(-1)
                    Text(tr("新詞", en: "New")).tag(0)
                    Text(tr("不熟")).tag(2)
                    Text(tr("熟悉")).tag(WordMark.familiar)
                    Text(tr("認識")).tag(1)
                }.tip("顯示")
                .fitSegments()
            }
            .listRowBackground(Color.clear)
            if let list {
                Section(tr("\(list.count) 個詞")) {
                    EntryBoxes(items: list, value: value) { k in face(k) } rows: { LongRows(list, id: \.self) { k in row(k) } }
                }
                .listRowBackground(T.fn.opacity(0.7))
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(FreqLevels.name(level))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FreqLevelBars(level: level, kind: kind) } }
        .onAppear { if all == nil { cache.load(id, store, keys: keys) } }
        .task(id: "\(show) \(all?.count ?? -1)") {
            guard show >= 0, let all else { only = nil; return }
            only = nil
            let status = store.progress.status, want = show
            only = await Task.detached(priority: .userInitiated) { all.filter { (status[$0] ?? 0) == want } }.value
        }
    }
}

/// 依常用度列出, opened by value (nil: the list of steps; else one step's words), so the words opened from it (by
/// value too) come on top of it instead of taking it away
struct TwFreqRef: Hashable { var level: Int? = nil }
struct ZhFreqRef: Hashable { var level: Int? = nil }

/// 台語: the 台語 cards by how common they are
struct TwFreqDestination: View {
    let dict: Dict
    let level: Int?
    @EnvironmentObject var store: Store
    var body: some View {
        let ks = store.lang == 0 ? store.cards.map(\.k) : []
        let keys: @Sendable () -> [String] = { ks }
        let id = "tw:\(ks.count):\(ks.first ?? "")"
        let kind = ks.first.map(Lang.kind) ?? store.lang
        let row: (String) -> AnyView = { k in AnyView(EntryLink(value: DictKey(k: k)) { DictRow(dict: dict, key: k) }) }
        let value: (String) -> AnyHashable = { AnyHashable(DictKey(k: $0)) }
        let face: (String) -> AnyView = { k in AnyView(DictRow(dict: dict, key: k)) }
        if let l = level {
            FreqBandPage(id: id, keys: keys, level: l, kind: kind, row: row, value: value, face: face)
        } else {
            FreqBandsPage(id: id, keys: keys, kind: kind, row: row, value: value, face: face, link: 1)
        }
    }
}

/// 華語 (and the other dictionaries): the dictionary's words by how common they are
struct ZhFreqDestination: View {
    let dict: ZhDict
    let level: Int?
    @EnvironmentObject var store: Store
    var body: some View {
        // (the dictionary's 190 000 words listed away from the screen too)
        let d = dict
        let keys: @Sendable () -> [String] = { d.entries.map(\.k) }
        let id = "zh:\(ObjectIdentifier(dict).hashValue)"
        let kind = dict.lang
        let row: (String) -> AnyView = { k in
            AnyView(Group {
                if let e = dict.entry(k) { NavigationLink(value: ZhKey(k: k)) { ZhWordRow(dict: dict, entry: e) }.tip("#詞條") }
            })
        }
        let value: (String) -> AnyHashable = { AnyHashable(ZhKey(k: $0)) }
        let face: (String) -> AnyView = { k in AnyView(Group { if let e = dict.entry(k) { ZhWordRow(dict: dict, entry: e) } }) }
        if let l = level {
            FreqBandPage(id: id, keys: keys, level: l, kind: kind, row: row, value: value, face: face)
        } else {
            FreqBandsPage(id: id, keys: keys, kind: kind, row: row, value: value, face: face, link: 2)
        }
    }
}
