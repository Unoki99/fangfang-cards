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
    /// (the cards below the top one stick out under it this much)
    private static let under: CGFloat = 28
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
                SwipeStack(cards: cards, onSwipe: swiped, face: { AnyView(HomeCardFace(card: $0, height: height - Self.under)) })
            }
        }
        .frame(height: max(0, height - Self.under))
        .padding(.bottom, Self.under)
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

    private func swiped(_ card: Card, _ right: Bool) {
        store.mark(card, known: right)
        let next = topUp(keys.filter { $0 != card.k })
        keys = next
        Self.kept[store.lang] = (next, Self.kept[store.lang]?.at ?? Date())
    }
}

/// where the card goes: under the tiles (their place on the screen), as wide as they are, down to the tab bar —
/// what's left of the screen, never more (the keyboard coming up doesn't change it: it goes over the card)
struct HomeCardArea: View {
    let tiles: CGRect
    var body: some View {
        GeometryReader { g in
            let f = g.frame(in: .global)
            let top = tiles.maxY - f.minY + 14
            // (the tab bar: when the list goes on under it, the room stops above it)
            let h = f.height - g.safeAreaInsets.bottom - top - 12
            if tiles.height > 0 && h >= HomeWordCard.least {
                HomeWordCard(height: h)
                    .frame(width: tiles.width)
                    .offset(x: tiles.minX - f.minX, y: top)
            }
        }
        .ignoresSafeArea(.keyboard)
    }
}

/// the card's face: the word and how it's read, then its meanings, in Chinese and in English (when there are)
struct HomeCardFace: View {
    let card: Card
    let height: CGFloat
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(ToneColors.key) private var toneSys = 0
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

    var body: some View {
        let en = english
        let defs = Array(card.d.prefix(short ? 1 : 2))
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
            // the meanings: Chinese, then English
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(defs.enumerated()), id: \.offset) { i, d in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        NumBadge(n: i + 1)
                        if !d.p.isEmpty { Chip(text: d.p) }
                        Text(shownDef(card.k, i, d.t)).foregroundStyle(T.glyph).lineLimit(2)
                    }
                }
                if !en.isEmpty {
                    ZhEnglishList(items: en, max: short ? 1 : 2, lineLimit: short ? 1 : 2, font: .subheadline)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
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
                }
                .buttonStyle(.fangPlain)
            }
        }
        .padding(short ? 14 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(CardSurface(frosted: true))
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
