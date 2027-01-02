import SwiftUI

/// 詞典's first page (nothing searched): a word you haven't seen yet, as a card under the tiles, swiped like 新詞's
/// (right 認識, left 不熟). A new word after each search, and every ten minutes. Only where there's room for it: it's
/// never bigger than the space left under the tiles.
struct HomeWordCard: View {
    let height: CGFloat
    @EnvironmentObject var store: Store
    @State private var keys: [String] = []

    /// the smallest the card is shown at (less room: no card)
    static let least: CGFloat = 240
    /// a new word this often (seconds)
    static let every: TimeInterval = 600
    /// each language's words on the card, and when they were picked (kept while you're on other pages)
    private static var kept: [Int: (keys: [String], at: Date)] = [:]
    /// the languages searched in since their card was picked: a new word the next time it's shown
    private static var searchedIn = Set<Int>()

    /// a search was made: the card has a new word when it's back
    static func searched(_ lang: Int) { searchedIn.insert(lang) }

    var body: some View {
        let cards = keys.compactMap { store.card(for: $0) }
        ZStack {
            if !cards.isEmpty {
                // (one card: none showing behind it)
                SwipeStack(cards: Array(cards.prefix(1)), onSwipe: { swiped($0, $1 ? WordMark.known : WordMark.unknown) },
                           onDown: { swiped($0, WordMark.familiar) }, face: { AnyView(HomeCardFace(card: $0, height: height)) })
            }
        }
        .frame(height: max(0, height))
        .onAppear { refresh() }
        .onChange(of: store.lang) { refresh() }
        // (every ten minutes while it's showing)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { return }
                refresh()
            }
        }
    }

    /// the words kept (still new) when they're fresh enough, else new ones
    private func refresh() {
        let l = store.lang
        if let k = Self.kept[l], !Self.searchedIn.contains(l), Date().timeIntervalSince(k.at) < Self.every {
            let next = topUp(k.keys.filter { store.isNewWord($0) })
            if next != keys { keys = next }
            Self.kept[l] = (next, k.at)
            return
        }
        Self.searchedIn.remove(l)
        // (not the word that was on the card)
        var avoid = Set(keys)
        if let k = Self.kept[l] { avoid.formUnion(k.keys) }
        var next: [String] = []
        for _ in 0..<3 {
            guard let k = store.randomNewWord(avoid: avoid.union(next)) else { break }
            next.append(k)
        }
        if next.isEmpty { next = topUp([]) }
        keys = next
        Self.kept[l] = (next, Date())
    }

    /// three words (the next ones under the top card)
    private func topUp(_ ks: [String]) -> [String] {
        var out = ks
        while out.count < 3, let k = store.randomNewWord(avoid: Set(out)) { out.append(k) }
        return out
    }

    private func swiped(_ card: Card, _ to: Int) {
        store.mark(card, to)
        let next = topUp(keys.filter { $0 != card.k })
        keys = next
        Self.kept[store.lang] = (next, Self.kept[store.lang]?.at ?? Date())
    }
}

/// where the tiles are on the screen. In an object of its own, which only the card's place watches: kept in the page, the
/// whole page (every result in it) was made again at each step of a scroll for as long as the tiles were on the screen
final class TilesBox: ObservableObject {
    @Published var frame: CGRect = .zero
}

/// where the card goes: under the tiles (their place on the screen), as wide as they are, down to the tab bar —
/// what's left of the screen, never more (the keyboard coming up doesn't change it: it goes over the card)
struct HomeCardArea: View {
    @ObservedObject var box: TilesBox
    var body: some View {
        GeometryReader { g in
            let tiles = box.frame
            let f = g.frame(in: .global)
            let top = tiles.maxY - f.minY + 14
            // (the reader stops above the tab bar already)
            let h = f.height - top - 12
            if tiles.height > 0 && h >= HomeWordCard.least {
                HomeWordCard(height: h)
                    .frame(width: tiles.width)
                    .offset(x: tiles.minX - f.minX, y: top)
            }
        }
        .ignoresSafeArea(.keyboard)
    }
}

/// a 華語 card's meanings side by side, in the two languages chosen in 設定 (nil: not a 華語 card)
struct ZhCardMeanings: View {
    private let zh: [(n: Int, t: String)], en: [String], sv: [String], svLabel: String, own: Bool, svFirst: Bool, zhLast: Bool, zhPos: [String]
    /// (zhSecond, pair: 設定's, read where the card is, so it's drawn again when they change)
    @MainActor init?(card: Card, n: Int, zhSecond: Bool, pair: Int, store: Store) {
        guard let c = store.zhColumns(card) else { return nil }
        zh = c.zh.prefix(n).enumerated().map { (n: $0.offset + 1, t: shownDef(card.k, $0.offset, $0.element)) }
        en = Array(c.en.prefix(n)); sv = Array(c.sv.prefix(n)); svLabel = c.svLabel; own = c.own
        svFirst = pair == 2 && !zhSecond
        zhLast = pair != 2 && zhSecond
        zhPos = card.d.prefix(n).map(\.p)
    }
    var body: some View {
        MeaningsOverview(zh: zh, zhPos: zhPos, en: en, enFrom: own ? "h" : "w", sv: sv, svLabel: svLabel, svFirst: svFirst, zhLast: zhLast)
    }
}

/// the card's face: the word and how it's read, then its meanings, in Chinese and in English (when there are)
struct HomeCardFace: View {
    let card: Card
    let height: CGFloat
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ZhMeaning.key) private var zhSecond = false
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @State private var showDetail = false
    @EnvironmentObject var store: Store

    /// (a short card: smaller word, fewer meanings)
    private var short: Bool { height < 360 }
    private var hanSize: CGFloat {
        let s: CGFloat = switch card.h.count { case 1: 96; case 2: 80; case 3: 64; case 4: 54; default: 44 }
        return short ? s * 0.72 : s
    }
    private var english: [String] {
        guard let en = store.allEnglish(card), !en.isEmpty else { return [] }
        let zh = Set(card.d.map(\.t))
        return en.filter { !zh.contains($0) }
    }

    /// the meanings' columns
    private var columns: (zh: [String], zhLabel: String, en: [String], sv: [String]) {
        // 瑞典語 / 英語: the card's own meanings are in two or three languages: each in its column (the English ones
        // the short ones the entry shows, unless 設定 leaves them out)
        // (日語 with Chinese or Swedish meanings too)
        if (store.isSv || (store.isJa && card.d.contains { $0.p == "中" || $0.p == "瑞" })) && Lang.charOf(card.k) == nil {
            var m = card.svColumns
            if store.isSv, !m.en.isEmpty, let short = store.allEnglish(card) { m.en = short }
            return m
        }
        // (a word only the English dictionary has: its "Chinese" meanings are that English again, shown once, on
        // the right)
        let hasHan = card.d.contains { $0.t.unicodeScalars.contains { Zhuyin.isHan($0) } }
        let en = hasHan ? english : (english.isEmpty ? card.d.map(\.t) : english)
        let zh = hasHan ? card.d.enumerated().map { shownDef(card.k, $0.offset, $0.element.t) } : []
        return (zh, "華", en, [])
    }

    var body: some View {
        let m = columns
        let n = short ? 2 : 4
        VStack(alignment: .leading, spacing: short ? 8 : 12) {
            // the word and its reading
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.cardHan(card, place, base: T.linkInk)).toneGlow()
                        .scaledFont(hanSize, weight: .medium)
                        .lineLimit(1).minimumScaleFactor(0.4)
                    Text(store.cardRom(card, rom, place)).latFont(short ? 20 : 26).toneGlow().foregroundStyle(T.readingInk)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    if !card.isZh {
                        Text(store.cardZy(card, place)).scaledFont(short ? 15 : 18).toneGlow().foregroundStyle(T.purpleInk).hongimLine()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let a = card.audio { PlayButton(path: a, size: 44, onCard: true) }
            }
            Rectangle().fill(T.fnEdge).frame(height: 2)
            // the meanings: Chinese on the left, English on the right (as in the dictionary's entries)
            // (華語: in the two languages 設定 says)
            Group {
                if let z = ZhCardMeanings(card: card, n: n, zhSecond: zhSecond, pair: pair, store: store) { z } else {
                    MeaningsOverview(zh: m.zh.prefix(n).enumerated().map { (n: $0.offset + 1, t: $0.element) },
                                     zhLabel: m.zhLabel, en: Array(m.en.prefix(n)), sv: Array(m.sv.prefix(n)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // (cut a little outside its place: the tags' rims are drawn over their edges)
            .padding(4)
            .clipped()
            .padding(-4)
            HStack {
                CardChips(card: card, place: place)
                Spacer()
                Button { showDetail = true } label: {
                    Label(tr("詳細"), systemImage: "text.book.closed")
                        .ffFont(.footnote, .semibold)
                        .foregroundStyle(T.greenInk)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                }.tip("詳細")
                .buttonStyle(.fangPlain)
            }
        }
        .padding(short ? 14 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // (its rim as the tiles' above it: the colour the theme gives them)
        .modifier(CardSurface(frosted: true, edge: T.fnEdge, edgeWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 28))
        .sheet(isPresented: $showDetail) { CardSheet(card: card).environmentObject(store) }
    }
}

extension Store {
    /// a word of the language not seen yet, picked at random (the more common ones more often)
    func randomNewWord(avoid: Set<String>) -> String? {
        let n = cards.count
        guard n > 0 else { return nil }
        for _ in 0..<400 {
            let x = Double.random(in: 0..<1)
            let k = cards[min(n - 1, Int(x * x * Double(n)))].k
            if !avoid.contains(k) && isNewWord(k) { return k }
        }
        return nil
    }

    /// the English meanings, whichever language 設定 shows them in (台語: Wiktionary's; 華語, 客語: the dictionary's)
    func allEnglish(_ c: Card) -> [String]? {
        let kind = Lang.kind(c.k)
        if kind == 0 {
            let l = TwEnglish.meanings(c.k)
            return l.isEmpty ? nil : l
        }
        guard let d = zh, !d.isYue, d.lang == kind else { return nil }
        let l = (Lang.charOf(c.k).flatMap { d.entry(char: $0, zy: "") } ?? d.entry(c.k))?.enList ?? []
        return l.isEmpty ? nil : l
    }
}
