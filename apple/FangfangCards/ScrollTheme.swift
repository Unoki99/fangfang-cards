import SwiftUI
import UIKit

// MARK: - 卷軸 (the scroll theme)
//
// A handscroll: writing in columns, top to bottom, the columns from right to left. Its look (paper or ink stone, the
// colours) is a theme like the others (Theme.swift: P.scrollPaper, P.scrollInk). Here: its background, the pieces to
// write vertically with, and the word scroll that takes the cards' place when swiping.

/// the paper (亮) or the ink stone (暗): a faint grain, the ruled columns of a scroll, and its mounting at the top and
/// bottom
struct ScrollBackground: View {
    var body: some View {
        ZStack {
            T.bg
            Canvas { ctx, size in
                // (the grain: short fibres, the same every time)
                var seed: UInt64 = 0x5eed_c0de
                func rnd() -> Double {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return Double(seed >> 33) / Double(1 << 31)
                }
                let fibre = AppTheme.paper ? Color(hex: 0x8a7350).opacity(0.10) : Color(hex: 0xd8c8a8).opacity(0.05)
                let n = Int(size.width * size.height / 2600)
                for _ in 0..<min(n, 1400) {
                    let x = rnd() * size.width, y = rnd() * size.height
                    let a = rnd() * .pi, l = 4 + rnd() * 14
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l))
                    ctx.stroke(p, with: .color(fibre), lineWidth: 0.6)
                }
                // (the ruled columns, from the right)
                let rule = (AppTheme.paper ? Color(hex: 0xa8865a) : Color(hex: 0xa9893c)).opacity(AppTheme.paper ? 0.13 : 0.09)
                let step: CGFloat = 64
                var x = size.width - step / 2
                while x > 0 {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 0.8, height: size.height)), with: .color(rule))
                    x -= step
                }
                // (the mounting: a band of silk at the top and the bottom, edged with a thin line)
                let silk = AppTheme.paper ? Color(hex: 0x6f5a3e).opacity(0.16) : Color(hex: 0xa9893c).opacity(0.12)
                let edge = AppTheme.paper ? Color(hex: 0x6f5a3e).opacity(0.35) : Color(hex: 0xa9893c).opacity(0.3)
                for top in [true, false] {
                    let y: CGFloat = top ? 0 : size.height - 10
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 10)), with: .color(silk))
                    ctx.fill(Path(CGRect(x: 0, y: top ? 12 : size.height - 13, width: size.width, height: 1)), with: .color(edge))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// a view laid on its side (turned a quarter to the right), taking the room it takes on its side: Latin letters in a
/// column of vertical writing. `maxLength`: no longer than that (cut with …)
struct Sideways: Layout {
    var maxLength: CGFloat? = nil
    /// as long as the height there is (a long text wraps into more columns, the first on the right)
    var fill = false
    private func length(_ p: ProposedViewSize) -> CGFloat? { maxLength ?? (fill ? p.height : nil) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let sz = s.sizeThatFits(ProposedViewSize(width: length(proposal), height: nil))
        return CGSize(width: sz.height, height: sz.width)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let s = subviews.first else { return }
        let sz = s.sizeThatFits(ProposedViewSize(width: length(ProposedViewSize(width: proposal.width, height: proposal.height ?? bounds.height)), height: nil))
        s.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(sz))
    }
}

extension View {
    /// on its side, for vertical writing (see Sideways)
    func sideways(max: CGFloat? = nil, fill: Bool = false) -> some View {
        Sideways(maxLength: max, fill: fill) { self.rotationEffect(.degrees(90)) }
    }
}

enum VText {
    /// an attributed text cut into its characters, each with its own colours
    static func chars(_ a: AttributedString) -> [AttributedString] {
        var out: [AttributedString] = []
        var i = a.startIndex
        while i < a.endIndex {
            let j = a.characters.index(after: i)
            let piece = AttributedString(a[i..<j])
            if !String(piece.characters).trimmingCharacters(in: .whitespaces).isEmpty { out.append(piece) }
            i = j
        }
        return out
    }
    /// an attributed text cut into its syllables (at spaces and hyphens)
    static func syllables(_ a: AttributedString) -> [AttributedString] {
        var out: [AttributedString] = []
        var start = a.startIndex
        var i = a.startIndex
        while i < a.endIndex {
            let j = a.characters.index(after: i)
            let ch = a.characters[i]
            if ch == " " || ch == "-" || ch == "\u{2011}" {
                if start < i { out.append(AttributedString(a[start..<i])) }
                start = j
            }
            i = j
        }
        if start < a.endIndex { out.append(AttributedString(a[start..<a.endIndex])) }
        return out.filter { !String($0.characters).isEmpty }
    }
    /// written upright in a column (漢字, kana, 注音): not turned on its side
    static func upright(_ s: String) -> Bool {
        s.unicodeScalars.contains { u in
            let v = u.value
            return (0x2E80...0x9FFF).contains(v) || (0x3100...0x312F).contains(v) || (0x31A0...0x31BF).contains(v)
                || (0xF900...0xFAFF).contains(v) || (0x20000...0x3FFFF).contains(v) || (0x3040...0x30FF).contains(v)
        }
    }
}

/// a text written downwards: its characters one under the other (each keeping its colour)
struct VerticalText: View {
    let text: AttributedString
    let size: CGFloat
    var weight: Font.Weight = .regular
    var spacing: CGFloat = 0
    /// no more characters than this (the rest left out, with ⋮)
    var maxChars: Int = .max
    var body: some View {
        let cs = VText.chars(text)
        VStack(spacing: spacing) {
            ForEach(Array(cs.prefix(maxChars).enumerated()), id: \.offset) { _, c in
                Text(c).scaledFont(size, weight: weight).fixedSize()
            }
            if cs.count > maxChars { Text("⋮").scaledFont(size * 0.8).foregroundStyle(T.muted) }
        }
    }
}

// MARK: - the word scroll

/// In 卷軸, the cards are a scroll: each word a column, from right to left. The word to mark stands at the right,
/// the ones coming after it to its left (to be seen ahead), the ones marked to its right, in the colour of 認識 or
/// 不熟. Up marks it 認識, down 不熟 (or the buttons, or ← →). Sideways the scroll moves: back to the words marked
/// (a tap changes one, where that can be done) and ahead; it comes back by itself.
struct ScrollDeck: View {
    let cards: [Card]
    let onSwipe: (Card, Bool) -> Void
    var fling: SwipeStack.Fling? = nil
    /// a word marked before changed (nil: they can only be looked at)
    /// the 熟悉 button (nil: none)
    var onDown: ((Card) -> Void)? = nil
    var remark: ((Card, Int) -> Void)? = nil
    /// 復原 pressed: the last marked one goes back
    var undoTick = 0
    var upLabel = trs("認識")
    var downLabel = trs("不熟")
    @EnvironmentObject var store: Store

    struct Marked: Identifiable { let card: Card; var mark: Int; var id: String { card.k } }
    @State private var marked: [Marked] = []
    @State private var lift: CGFloat = 0
    @State private var pan: CGFloat = 0
    @State private var axis: Int = 0          // 0 not yet, 1 sideways, 2 up and down
    @State private var detail: Card?
    @State private var revealed: String?
    @State private var backJob: Task<Void, Never>?

    var body: some View {
        GeometryReader { g in
            let w = colWidth(g.size)
            let anchor = g.size.width - w * 1.4
            let ahead = Array(cards.dropFirst().prefix(max(2, Int(anchor / w) + 2)))
            ZStack(alignment: .topLeading) {
                // the ones to come: to the left, fainter the further
                ForEach(Array(ahead.enumerated()), id: \.element.k) { i, c in
                    ScrollColumn(card: c, state: .coming, height: g.size.height, width: w, revealed: false)
                        .opacity(max(0.28, 0.78 - Double(i) * 0.1))
                        .position(x: anchor - w * CGFloat(i + 1) + pan, y: g.size.height / 2)
                }
                // the one to mark
                if let top = cards.first {
                    ScrollColumn(card: top, state: .current, height: g.size.height, width: w, revealed: revealed == top.k,
                                 lift: lift, upLabel: upLabel, downLabel: downLabel, onDetail: { detail = top })
                        .offset(y: lift)
                        .position(x: anchor + pan, y: g.size.height / 2)
                        .onTapGesture { revealed = revealed == top.k ? nil : top.k }
                }
                // the ones marked: to the right, the latest nearest
                ForEach(Array(marked.reversed().prefix(30).enumerated()), id: \.element.id) { i, m in
                    ScrollColumn(card: m.card, state: m.mark == WordMark.known ? .known : m.mark == WordMark.familiar ? .familiar : .unknown, height: g.size.height, width: w, revealed: false)
                        .opacity(max(0.35, 0.95 - Double(i) * 0.08))
                        .position(x: anchor + w * CGFloat(i + 1) + pan, y: g.size.height / 2)
                        .onTapGesture { change(m) }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(drag(w: w, size: g.size))
            .animation(.spring(response: 0.38, dampingFraction: 0.86), value: cards.first?.k)
            .animation(.spring(response: 0.38, dampingFraction: 0.86), value: marked.map(\.mark))
        }
        .onChange(of: fling) { _, f in if let f { mark(f.way == .right ? WordMark.known : f.way == .down ? WordMark.familiar : WordMark.unknown) } }
        .onChange(of: undoTick) { _, _ in if !marked.isEmpty { withAnimation(.snappy) { _ = marked.removeLast() } } }
        .sheet(item: $detail) { c in CardSheet(card: c).environmentObject(store) }
    }

    /// a column's width: about five across a phone, more on a wide screen
    private func colWidth(_ s: CGSize) -> CGFloat { min(150, max(92, s.width / 4.6)) }

    private func drag(w: CGFloat, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in
                if axis == 0 { axis = abs(v.translation.width) > abs(v.translation.height) ? 1 : 2 }
                backJob?.cancel()
                if axis == 2 {
                    lift = v.translation.height
                } else {
                    // (no further than the ends)
                    let maxBack = -w * CGFloat(min(marked.count, 30))
                    let maxAhead = w * CGFloat(min(max(cards.count - 1, 0), 12))
                    pan = min(maxAhead, max(maxBack, v.translation.width + panBase))
                }
            }
            .onEnded { v in
                defer { axis = 0 }
                if axis == 2 {
                    let h = v.translation.height + v.predictedEndTranslation.height * 0.2
                    if abs(h) > 80 { mark(h < 0 ? WordMark.known : WordMark.unknown) }
                    else { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { lift = 0 } }
                } else {
                    panBase = pan
                    // (back to the word to mark after a while)
                    backJob = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { pan = 0 }
                        panBase = 0
                    }
                }
            }
    }
    @State private var panBase: CGFloat = 0

    private func mark(_ to: Int) {
        guard let top = cards.first else { return }
        backJob?.cancel()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            lift = 0; pan = 0
            marked.removeAll { $0.card.k == top.k }
            marked.append(Marked(card: top, mark: to))
            if marked.count > 60 { marked.removeFirst(marked.count - 60) }
        }
        panBase = 0
        revealed = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if to == WordMark.familiar { onDown?(top) } else { onSwipe(top, to == WordMark.known) }
    }

    private func change(_ m: Marked) {
        guard let remark, let i = marked.firstIndex(where: { $0.id == m.id }) else { return }
        withAnimation(.snappy) {
            // (認識 → 熟悉 → 不熟 → 認識; where there's no 熟悉, 認識 ⇄ 不熟)
            let m = marked[i].mark
            marked[i].mark = m == WordMark.known ? (onDown == nil ? WordMark.unknown : WordMark.familiar) : m == WordMark.familiar ? WordMark.unknown : WordMark.known
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        remark(m.card, marked[i].mark)
    }
}

/// one word of the scroll: its reading to the right of the characters, its meaning to the left (as a scroll's notes)
struct ScrollColumn: View {
    enum Kind { case current, coming, known, familiar, unknown }
    let card: Card
    let state: Kind
    let height: CGFloat
    let width: CGFloat
    var revealed = false
    var lift: CGFloat = 0
    var upLabel = ""
    var downLabel = ""
    var onDetail: (() -> Void)? = nil
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage("hideMeaning") private var hideMeaning = false
    @AppStorage(CardLook.hideReadingKey) private var hideReading = false
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(ZhMeaning.twKey) private var twEnglish = false
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @EnvironmentObject var store: Store

    private var marked: Bool { state == .known || state == .familiar || state == .unknown }
    private var ink: Color? { state == .known ? T.knownInk : state == .familiar ? T.familiarInk : state == .unknown ? T.unknownInk : nil }

    var body: some View {
        let hanA = store.cardHan(card, place, base: T.glyph)
        let han = marked ? AttributedString(String(hanA.characters)) : hanA
        let n = max(1, VText.chars(han).count)
        // (the characters as big as fit: the column's height, less room for the notes at the ends)
        let size = min(width * 0.5, max(22, (height - 150) / CGFloat(n) * 0.82), 92)
        VStack(spacing: 10) {
            // (the stamp while lifting: up 認識, down 不熟)
            if state == .current {
                Text(lift < 0 ? upLabel : downLabel)
                    .ffFont(.caption, .heavy)
                    .foregroundStyle(lift < 0 ? T.knownInk : T.unknownInk)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(lift < 0 ? T.knownEdge : T.unknownEdge, lineWidth: 1.5))
                    .opacity(min(1, abs(lift) / 80))
            }
            HStack(alignment: .top, spacing: 4) {
                meaning(size: size)
                word(han, size: size, count: n)
            }
            Spacer(minLength: 0)
            if state == .current {
                HStack(spacing: 10) {
                    if let a = card.audio { PlayButton(path: a, size: 34, onCard: true) }
                    if let onDetail {
                        Button(action: onDetail) {
                            Image(systemName: "text.book.closed").scaledFont(15, weight: .semibold)
                                .foregroundStyle(T.greenInk)
                                .frame(width: 34, height: 34)
                                .overlay(Circle().stroke(T.fnEdge, lineWidth: 1))
                        }.tip("詳細")
                        .buttonStyle(.fangPlain)
                        .accessibilityLabel(tr("詳細"))
                    }
                }
            }
        }
        .padding(.vertical, 26)
        .frame(width: width, height: height, alignment: .top)
        .background {
            // (the word to mark: a faint wash, as if under the brush)
            if state == .current {
                RoundedRectangle(cornerRadius: 6).fill(T.fn.opacity(AppTheme.paper ? 0.75 : 0.55))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.fnEdge.opacity(0.7), lineWidth: 1))
                    .padding(.vertical, 14)
            }
        }
        .overlay(alignment: .trailing) {
            // (the column's rule)
            Rectangle().fill(T.fnEdge.opacity(0.35)).frame(width: 0.8).padding(.vertical, 18)
        }
    }

    /// the characters downwards, and how they're read to their right: a syllable beside each character where they
    /// match (Latin letters on their side, 注音 and 方音 upright), else the whole reading beside the word
    @ViewBuilder private func word(_ han: AttributedString, size: CGFloat, count: Int) -> some View {
        let showReading = !(hideReading && !(revealed && state == .current) && !marked)
        let romA = store.cardRom(card, rom, place)
        let r = marked ? AttributedString(String(romA.characters)) : romA
        let syl = VText.syllables(r)
        let chars = VText.chars(han)
        let small = max(11, min(18, size * 0.28))
        if showReading && syl.count == chars.count {
            VStack(alignment: .leading, spacing: size * 0.06) {
                ForEach(Array(chars.enumerated()), id: \.offset) { i, c in
                    HStack(alignment: .center, spacing: 3) {
                        Text(c).scaledFont(size, weight: .medium).fixedSize()
                            .foregroundStyle(ink ?? T.glyph)
                        readingPiece(syl[i], small: small)
                            .foregroundStyle(ink ?? T.readingInk)
                    }
                }
            }
            .toneGlow()
        } else {
            HStack(alignment: .top, spacing: 3) {
                VerticalText(text: han, size: size, weight: .medium, spacing: size * 0.06)
                    .foregroundStyle(ink ?? T.glyph)
                if showReading {
                    readingPiece(r, small: small, max: height - 120)
                        .foregroundStyle(ink ?? T.readingInk)
                }
            }
            .toneGlow()
        }
    }

    @ViewBuilder private func readingPiece(_ a: AttributedString, small: CGFloat, max: CGFloat? = nil) -> some View {
        let s = String(a.characters)
        if VText.upright(s) {
            VerticalText(text: a, size: small * 0.9)
        } else {
            Text(a).latFont(small).lineLimit(1).sideways(max: max)
        }
    }

    /// the first meaning, small, to the left: Chinese downwards, English on its side
    @ViewBuilder private func meaning(size: CGFloat) -> some View {
        if hideMeaning && !(revealed && state == .current) && !marked {
            Color.clear.frame(width: 1)
        } else if let m = firstMeaning, !m.isEmpty {
            let small = max(11, min(15, size * 0.22))
            Group {
                if VText.upright(m) {
                    VerticalText(text: AttributedString(m), size: small, maxChars: Swift.max(3, Int((height - 140) / (small * 1.05))))
                } else {
                    Text(m).ffFont(.caption).lineLimit(1).truncationMode(.tail).sideways(max: height - 140)
                }
            }
            .foregroundStyle(ink.map { $0.opacity(0.8) } ?? T.muted)
        } else {
            Color.clear.frame(width: 1)
        }
    }

    private var firstMeaning: String? {
        _ = (zhEnglish, twEnglish, pair)
        if Lang.charOf(card.k) == nil || Lang.kind(card.k) == 1, let en = store.englishMeanings(card)?.first { return en }
        guard let d = card.d.first else { return nil }
        // (the first sense, without its numbering and the notes in brackets at its start)
        var t = shownDef(card.k, 0, d.t)
        if let r = t.range(of: "[。；;]", options: .regularExpression) { t = String(t[..<r.lowerBound]) }
        return t.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - dictionary entries, written as a scroll

/// what a dictionary entry shows on the scroll (made by DictEntryBody for 台語, ZhEntryBody for the 漢字 languages)
struct ScrollEntryModel {
    struct Ex { var text: String; var reading: AttributedString? = nil; var trans: String? = nil; var audio: String? = nil }
    struct Sense { var n: Int; var pos: String = ""; var text: String; var ex: [Ex] = [] }
    var head: AttributedString
    /// how it's read (one syllable a character where they match), and a second reading (方音) if there is one
    var reading: AttributedString
    var reading2: AttributedString? = nil
    var audio: String? = nil
    var tags: [String] = []
    var senses: [Sense] = []
    var english: [String] = []
    var source: String = ""
}

/// 設定: dictionary entries in 卷軸 written across as before (false: as a scroll)
enum ScrollEntry {
    static let acrossKey = "scrollEntryAcross"
}

/// an entry on a scroll: the word at the right in big characters with its reading beside them, then its kinds, then
/// each meaning (its number, the meaning written downwards, its example sentences with their readings and 華語), then
/// the English; the columns go on to the left as far as they need (slide to read on)
struct ScrollEntryView: View {
    let m: ScrollEntryModel
    var onSave: AnyView? = nil
    @AppStorage(ScrollEntry.acrossKey) private var across = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack {
                Button { across = true } label: {
                    Label(tr("橫寫"), systemImage: "text.alignleft").ffFont(.caption, .semibold)
                }.tip("橫寫")
                .buttonStyle(.fangPlain).foregroundStyle(T.muted)
                Spacer()
                Text(tr("往左滑繼續讀")).ffFont(.caption2).foregroundStyle(T.muted)
            }
            // (laid out from the left end, last first; it starts at the right end, with the word)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 18) {
                    if !m.source.isEmpty {
                        Text(m.source).ffFont(.caption2).foregroundStyle(T.muted).sideways(fill: true)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    if !m.english.isEmpty { englishColumn }
                    ForEach(Array(m.senses.enumerated().reversed()), id: \.offset) { _, s in senseColumns(s) }
                    if !m.tags.isEmpty { tagColumn }
                    headColumn
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .defaultScrollAnchor(.trailing)
            .containerRelativeFrame(.vertical) { h, _ in max(360, h * 0.86) }
        }
    }

    /// the word: big characters, a syllable beside each, 方音 beside that
    private var headColumn: some View {
        let cs = VText.chars(m.head)
        let syl = VText.syllables(m.reading)
        let syl2 = m.reading2.map { VText.syllables($0) } ?? []
        let size: CGFloat = cs.count <= 2 ? 64 : cs.count <= 4 ? 52 : 40
        return VStack(spacing: 14) {
            if syl.count == cs.count {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(cs.enumerated()), id: \.offset) { i, c in
                        HStack(alignment: .center, spacing: 4) {
                            Text(c).scaledFont(size, weight: .medium).fixedSize()
                            piece(syl[i], 17).foregroundStyle(T.readingInk)
                            if syl2.count == cs.count { piece(syl2[i], 15).foregroundStyle(T.purpleInk).hongimLine() }
                        }
                    }
                }
                .foregroundStyle(T.glyph).toneGlow()
            } else {
                HStack(alignment: .top, spacing: 6) {
                    VerticalText(text: m.head, size: size, weight: .medium, spacing: 4).foregroundStyle(T.glyph)
                    piece(m.reading, 17).foregroundStyle(T.readingInk)
                    if let r2 = m.reading2 { piece(r2, 15).foregroundStyle(T.purpleInk).hongimLine() }
                }
                .toneGlow()
            }
            if let a = m.audio { PlayButton(path: a, size: 34) }
            if let s = onSave { s }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.trailing, 4)
        .overlay(alignment: .leading) { Rectangle().fill(T.fnEdge.opacity(0.5)).frame(width: 1).offset(x: -9) }
    }

    @ViewBuilder private func piece(_ a: AttributedString, _ size: CGFloat) -> some View {
        if VText.upright(String(a.characters)) { VerticalText(text: a, size: size * 0.9) }
        else { Text(a).latFont(size).fixedSize().sideways() }
    }

    private var tagColumn: some View {
        VStack(spacing: 8) {
            ForEach(m.tags, id: \.self) { t in
                VerticalText(text: AttributedString(t), size: 13)
                    .padding(.vertical, 6).padding(.horizontal, 3)
                    .foregroundStyle(T.oliveInk)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(T.oliveEdge, lineWidth: 1))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// a meaning: its number (in a seal), the meaning, its sentences (each with how it's read and its 華語)
    @ViewBuilder private func senseColumns(_ s: ScrollEntryModel.Sense) -> some View {
        // (right to left: the meaning, then each sentence with its reading and its 華語 to its left)
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(s.ex.enumerated().reversed()), id: \.offset) { _, e in
                HStack(alignment: .top, spacing: 4) {
                    if let t = e.trans, !t.isEmpty {
                        VerticalFlow(spacing: 0, reserve: 0) { flowPieces(t, size: 13, ink: T.muted) }
                    }
                    if let r = e.reading, !r.characters.isEmpty {
                        Text(r).latFont(13).foregroundStyle(T.readingInk).toneGlow().sideways(fill: true)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    VStack(spacing: 6) {
                        if let a = e.audio { PlayButton(path: a, size: 26) }
                        VerticalFlow(spacing: 1, reserve: e.audio == nil ? 0 : 34) { flowPieces(e.text, size: 17, ink: T.linkInk) }
                    }
                }
            }
            VStack(spacing: 6) {
                Text(Self.number(s.n)).ffFont(.subheadline, .bold)
                    .foregroundStyle(T.unknownInk)
                    .frame(width: 26, height: 26)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(T.unknownEdge, lineWidth: 1.2))
                if !s.pos.isEmpty {
                    VerticalText(text: AttributedString(s.pos), size: 12).foregroundStyle(T.muted)
                }
                VerticalFlow(spacing: 1, reserve: 40 + (s.pos.isEmpty ? 0 : CGFloat(s.pos.count) * 16)) { flowPieces(s.text, size: 19, ink: T.glyph) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.trailing, 6)
        .overlay(alignment: .leading) { Rectangle().fill(T.fnEdge.opacity(0.3)).frame(width: 0.8).offset(x: -9) }
    }

    private var englishColumn: some View {
        VStack(spacing: 6) {
            Text(tr("英")).ffFont(.caption, .bold).foregroundStyle(T.muted)
            Text(m.english.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
                .ffFont(.subheadline).foregroundStyle(T.glyph)
                .sideways(fill: true)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// a text cut for writing downwards: each 漢字 (punctuation in its upright form) on its own, Latin words on their side
    @ViewBuilder private func flowPieces(_ text: String, size: CGFloat, ink: Color) -> some View {
        ForEach(Array(Self.tokens(text).enumerated()), id: \.offset) { _, t in
            if t.upright {
                Text(t.s).scaledFont(size).foregroundStyle(ink).fixedSize()
            } else {
                Text(t.s).latFont(size * 0.8).foregroundStyle(ink).fixedSize().sideways(max: nil)
            }
        }
    }

    static func tokens(_ text: String) -> [(s: String, upright: Bool)] {
        var out: [(s: String, upright: Bool)] = []
        var latin = ""
        func flush() { if !latin.trimmingCharacters(in: .whitespaces).isEmpty { out.append((latin.trimmingCharacters(in: .whitespaces), false)) }; latin = "" }
        for ch in text {
            if ch == "\n" { flush(); continue }
            let s = String(ch)
            if VText.upright(s) || vertical[s] != nil || ch.unicodeScalars.first.map({ $0.value >= 0x3000 && $0.value < 0x3040 || $0.value >= 0xFF00 && $0.value < 0xFFF0 }) == true {
                flush()
                out.append((vertical[s] ?? s, true))
            } else {
                latin.append(ch)
            }
        }
        flush()
        return out
    }
    /// punctuation in its form for vertical writing
    static let vertical: [String: String] = [
        "，": "︐", "。": "︒", "、": "︑", "：": "︓", "；": "︔", "！": "︕", "？": "︖",
        "「": "﹁", "」": "﹂", "『": "﹃", "』": "﹄", "（": "︵", "）": "︶", "《": "︽", "》": "︾",
        "〈": "︿", "〉": "﹀", "—": "︱", "…": "︙", "【": "︻", "】": "︼", "～": "≀",
    ]
    static func number(_ n: Int) -> String {
        let d = ["〇", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        if n < 10 { return d[n] }
        if n < 20 { return "十" + (n % 10 == 0 ? "" : d[n % 10]) }
        return d[n / 10] + "十" + (n % 10 == 0 ? "" : d[n % 10])
    }
}

/// pieces written downwards, a new column to the left when the height runs out
struct VerticalFlow: Layout {
    var spacing: CGFloat = 1
    /// room kept for what's above it in its column (a number, a button)
    var reserve: CGFloat = 0
    var columnGap: CGFloat = 6
    private func columns(_ subviews: Subviews, height: CGFloat) -> [[(Int, CGSize)]] {
        var cols: [[(Int, CGSize)]] = [[]]
        var y: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let sz = s.sizeThatFits(.unspecified)
            if y > 0 && y + sz.height > height { cols.append([]); y = 0 }
            cols[cols.count - 1].append((i, sz))
            y += sz.height + spacing
        }
        return cols
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let h = max(80, (proposal.height ?? 400) - reserve)
        let cols = columns(subviews, height: h)
        let w = cols.map { $0.map(\.1.width).max() ?? 0 }.reduce(0, +) + columnGap * CGFloat(max(0, cols.count - 1))
        let used = cols.map { c in c.map(\.1.height).reduce(0, +) + spacing * CGFloat(max(0, c.count - 1)) }.max() ?? 0
        return CGSize(width: w, height: min(h, used))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = columns(subviews, height: max(80, (proposal.height ?? bounds.height) - reserve))
        var x = bounds.maxX
        for c in cols {
            let cw = c.map(\.1.width).max() ?? 0
            var y = bounds.minY
            for (i, sz) in c {
                subviews[i].place(at: CGPoint(x: x - cw / 2, y: y), anchor: .top, proposal: ProposedViewSize(sz))
                y += sz.height + spacing
            }
            x -= cw + columnGap
        }
    }
}
