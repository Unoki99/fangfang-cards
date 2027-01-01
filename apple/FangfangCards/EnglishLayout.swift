import SwiftUI

// The app in English. A word that's two characters in 中文 is often ten letters in English, so what fits on one line in
// 中文 doesn't there. Everything here does something only when the app's language is English (設定 → 介面語言): in 中文
// each of these is exactly what it stands for (an HStack, a segmented picker, one line of text).

/// a text with its own, shorter English for a tight place (a tab, a button in a bar): the usual translation is long there
func tr(_ t: TR, en: @autoclosure () -> String) -> String { UILang.english ? en() : t.text }

// MARK: - a row that goes on to a second line

/// an HStack; in English, what doesn't fit side by side goes on to the next line instead of being squeezed or cut off
struct FitRow<C: View>: View {
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat? = nil
    @ViewBuilder let content: () -> C

    var body: some View {
        if UILang.english {
            FitRowLayout(gap: spacing ?? 8, baseline: alignment == .firstTextBaseline, top: alignment == .top) { content() }
        } else {
            HStack(alignment: alignment, spacing: spacing) { content() }
        }
    }
}

/// which pieces go on which line, and how wide each is (only numbers: no views)
enum RowFit {
    struct Piece {
        /// its width on one line
        var ideal: CGFloat
        /// it takes the room that's left (a button as wide as its half)
        var grows = false
        var spacer = false
        /// text of one line that can wrap beside small things (not a button)
        var wraps = false
    }
    struct Slot: Equatable { var piece: Int; var width: CGFloat }

    static func lines(_ ps: [Piece], width w: CGFloat, gap: CGFloat) -> [[Slot]] {
        guard !ps.isEmpty else { return [] }
        let all = Array(ps.indices)
        let sum = ps.reduce(0) { $0 + $1.ideal } + gap * CGFloat(ps.count - 1)
        if sum <= w + 0.5 { return [share(all, ps, w, gap)] }
        // one long text beside small things: it wraps in the room they leave
        let real = all.filter { !ps[$0].spacer }
        if let long = real.max(by: { ps[$0].ideal < ps[$1].ideal }), ps[long].wraps, real.count > 1 {
            let others = real.filter { $0 != long }.reduce(0) { $0 + ps[$1].ideal } + gap * CGFloat(real.count - 1)
            if others <= w * 0.45 {
                return [real.map { Slot(piece: $0, width: $0 == long ? w - others : ps[$0].ideal) }]
            }
        }
        // line by line
        var rows: [[Int]] = [], row: [Int] = [], x: CGFloat = 0
        for i in real {
            let one = min(ps[i].ideal, w)
            if !row.isEmpty && x + gap + one > w + 0.5 { rows.append(row); row = []; x = 0 }
            x += (row.isEmpty ? 0 : gap) + one
            row.append(i)
        }
        if !row.isEmpty { rows.append(row) }
        return rows.map { share($0, ps, w, gap) }
    }

    /// one line's pieces that fit: the room left shared by the growing ones (equal widths when each fits in its share),
    /// or else by the spacers
    private static func share(_ row: [Int], _ ps: [Piece], _ w: CGFloat, _ gap: CGFloat) -> [Slot] {
        let grow = row.filter { ps[$0].grows && !ps[$0].spacer }
        let gaps = gap * CGFloat(row.count - 1)
        let used = row.reduce(0) { $0 + min(ps[$1].ideal, w) } + gaps
        let left = max(0, w - used)
        if !grow.isEmpty, w < 100_000 {
            let room = w - gaps - row.filter { !grow.contains($0) }.reduce(0) { $0 + min(ps[$1].ideal, w) }
            let equal = room / CGFloat(grow.count)
            let fits = grow.allSatisfy { ps[$0].ideal <= equal + 0.5 }
            return row.map { i in
                let own = min(ps[i].ideal, w)
                return Slot(piece: i, width: !grow.contains(i) ? own : (fits ? equal : own + left / CGFloat(grow.count)))
            }
        }
        let spacers = row.filter { ps[$0].spacer }
        return row.map { i in
            let own = min(ps[i].ideal, w)
            return Slot(piece: i, width: ps[i].spacer && w < 100_000 ? own + left / CGFloat(spacers.count) : own)
        }
    }
}

struct FitRowLayout: Layout {
    var gap: CGFloat
    var baseline = false
    var top = false

    private func pieces(_ subviews: Subviews) -> [RowFit.Piece] {
        subviews.map { s in
            let one = s.sizeThatFits(.unspecified)
            let much = s.sizeThatFits(ProposedViewSize(width: 5000, height: 5000))
            if much.width >= 4999 && much.height >= 4999 {
                return .init(ideal: s.sizeThatFits(.zero).width, spacer: true)
            }
            let grows = much.width > one.width + 1
            return .init(ideal: one.width.rounded(.up), grows: grows, wraps: !grows && one.height < 30)
        }
    }
    private func lines(_ width: CGFloat?, _ subviews: Subviews) -> [[RowFit.Slot]] {
        RowFit.lines(pieces(subviews), width: max(1, width ?? 100_000), gap: gap)
    }
    private func height(_ row: [RowFit.Slot], _ subviews: Subviews, _ ps: [RowFit.Piece]) -> (up: CGFloat, all: CGFloat) {
        var up: CGFloat = 0, down: CGFloat = 0, tall: CGFloat = 0
        for s in row where !ps[s.piece].spacer {
            let d = subviews[s.piece].dimensions(in: ProposedViewSize(width: s.width, height: nil))
            tall = max(tall, d.height)
            up = max(up, d[.firstTextBaseline]); down = max(down, d.height - d[.firstTextBaseline])
        }
        return (up, baseline ? up + down : tall)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ps = pieces(subviews), rows = lines(proposal.width, subviews)
        var h: CGFloat = 0, w: CGFloat = 0
        for (i, r) in rows.enumerated() {
            h += height(r, subviews, ps).all + (i > 0 ? gap : 0)
            w = max(w, r.reduce(0) { $0 + $1.width } + gap * CGFloat(max(0, r.count - 1)))
        }
        if proposal.width == .infinity, ps.contains(where: { $0.grows || $0.spacer }) { w = .infinity }
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ps = pieces(subviews)
        var y = bounds.minY, placed = Set<Int>()
        for r in lines(bounds.width, subviews) {
            let h = height(r, subviews, ps)
            var x = bounds.minX
            for s in r {
                placed.insert(s.piece)
                if ps[s.piece].spacer {
                    subviews[s.piece].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: s.width, height: 0))
                } else {
                    let p = ProposedViewSize(width: s.width, height: nil)
                    let d = subviews[s.piece].dimensions(in: p)
                    let dy = baseline ? h.up - d[.firstTextBaseline] : (top ? 0 : (h.all - d.height) / 2)
                    subviews[s.piece].place(at: CGPoint(x: x, y: y + dy), proposal: p)
                }
                x += s.width + gap
            }
            y += h.all + gap
        }
        // (a spacer left out where the line was broken)
        for i in subviews.indices where !placed.contains(i) {
            subviews[i].place(at: bounds.origin, proposal: .zero)
        }
    }
}

// MARK: - one modifier each

extension View {
    /// a segmented picker; in English, one whose names don't all fit is a menu showing the one chosen
    @ViewBuilder func fitSegments() -> some View {
        if UILang.english {
            ViewThatFits(in: .horizontal) {
                pickerStyle(.segmented)
                pickerStyle(.menu)
            }
        } else {
            pickerStyle(.segmented)
        }
    }

    /// a name under or in a button: one line (made smaller down to `scale`); in English two lines when it needs them
    @ViewBuilder func buttonName(_ scale: CGFloat = 1, center: Bool = true) -> some View {
        if UILang.english {
            lineLimit(2).minimumScaleFactor(min(scale, 0.8)).multilineTextAlignment(center ? .center : .leading)
        } else {
            lineLimit(1).minimumScaleFactor(scale)
        }
    }
}

// MARK: - the dictionaries' names for the kinds of words

extension UILang {
    private static let kinds: [String: String] = [
        "名詞": "noun", "動詞": "verb", "形容詞": "adjective", "副詞": "adverb", "量詞": "measure word", "代詞": "pronoun",
        "代名詞": "pronoun", "介詞": "preposition", "連詞": "conjunction", "連接詞": "conjunction", "助詞": "particle",
        "助動詞": "auxiliary verb", "嘆詞": "interjection", "感嘆詞": "interjection", "感歎詞": "interjection",
        "擬聲詞": "onomatopoeia", "擬態詞": "mimetic word", "狀聲詞": "onomatopoeia", "數詞": "numeral", "時間詞": "time word",
        "方位詞": "location word", "疑問詞": "question word", "離合詞": "separable verb", "熟語": "idiom", "成語": "idiom",
        "慣用語": "set phrase", "片語": "phrase", "專有名詞": "proper noun", "縮寫": "abbreviation", "冠詞": "article",
        "不定式標記": "infinitive marker", "物主代名詞": "possessive pronoun", "從屬連詞": "subordinating conjunction",
        "臺華共同": "same as Mandarin", "前綴": "prefix", "後綴": "suffix",
    ]
    /// 名詞 → noun, in English; anything else as it is
    static func kind(_ s: String) -> String { english ? (kinds[s] ?? s) : zh(s) }
}
