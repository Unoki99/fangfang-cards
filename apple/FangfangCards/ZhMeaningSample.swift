import SwiftUI

// 設定 → 語言與讀音 → 華語: a card of a word as the settings under it make it look (字形, 拼寫, 讀音, 詞表), with its two
// languages' names over their meanings: tap one to choose another, or swap them. The first is on the left on the cards and
// in the entries, and the only one in lists and practice, as in the row at the bottom.

struct ZhMeaningSample: View {
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @AppStorage(ZhMeaning.key) private var second = false
    @AppStorage("zhRom") private var zhRom = 0
    @AppStorage(Simp.key) private var simplified = false
    @AppStorage(ToneColors.key) private var toneSys = 0

    /// 0 中文, 1 瑞典文, 2 英文
    private static let pairs = [[0, 2], [0, 1], [1, 2]]
    private var langs: [Int] {
        let p = Self.pairs[min(max(pair, 0), 2)]
        return second ? [p[1], p[0]] : p
    }
    private func choose(_ l: [Int]) {
        guard let p = Self.pairs.firstIndex(where: { Set($0) == Set(l) }) else { return }
        withAnimation(.snappy) { pair = p; second = Self.pairs[p][1] == l[0] }
        store.objectWillChange.send()
    }
    /// another language in a place; the one in the other place already: they change places
    private func put(_ lang: Int, _ place: Int) {
        var l = langs
        guard l[place] != lang else { return }
        if l[1 - place] == lang { l.swapAt(0, 1) } else { l[place] = lang }
        choose(l)
    }
    private func name(_ l: Int) -> String { [trs("中文"), trs("瑞典文"), trs("英文")][l] }

    // (written for the sample, so it's there whichever language is open)
    private static let key = "研究\tㄧㄢˊ ㄐㄧㄡˋ"
    private static let meanings = [["仔細探求事物的道理。", "商量、考慮。"], ["studera, forska", "forskning"], ["to study, to research", "research"]]
    private func han(_ s: String) -> String { simplified ? UILang.toHans(s) : s }
    private func meaning(_ l: Int) -> [String] { Self.meanings[l].map { l == 0 ? han($0) : $0 } }
    private var card: Card? { store.lang == 1 ? store.card(for: Self.key) : nil }
    private var word: AttributedString {
        if let card { return store.cardHan(card, -1, base: T.linkInk) }
        var a = AttributedString(han("研究"))
        a.foregroundColor = T.linkInk
        return a
    }
    private var reading: AttributedString {
        if let card { return store.cardRom(card, 0, -1) }
        let tw = store.zhPlace == 0
        return AttributedString(zhRom == 1 ? (tw ? "ㄧㄢˊ ㄐㄧㄡˋ" : "ㄧㄢˊ ㄐㄧㄡ") : (tw ? "yánjiù" : "yánjiū"))
    }
    private var level: String? {
        guard store.lang == 1, let e = store.zh?.entry(Self.key), e.level(store.zhList) > 0 else { return nil }
        return UILang.label(Lang.levelName(store.zhList, e.level(store.zhList)))
    }

    var body: some View {
        let l = langs
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(word).toneGlow().scaledFont(46, weight: .medium)
                    Text(reading).latFont(20).toneGlow().foregroundStyle(T.readingInk)
                }
                Spacer(minLength: 0)
                if let level { Chip(text: level, fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
            }
            Rectangle().fill(T.fnEdge).frame(height: 2)
            // the two languages: the buttons over their columns
            HStack(spacing: 8) {
                picker(0, l).frame(maxWidth: .infinity)
                Button { choose([l[1], l[0]]) } label: {
                    Image(systemName: "arrow.left.arrow.right").ffFont(.footnote, .semibold).frame(width: 24, height: 24)
                }.tip("對調")
                .softButton().buttonBorderShape(.circle)
                .accessibilityLabel(tr("對調"))
                picker(1, l).frame(maxWidth: .infinity)
            }
            HStack(alignment: .top, spacing: 16) {
                column(l[0])
                column(l[1])
            }
            Rectangle().fill(T.fnEdge).frame(height: 1)
            // a list's row: only the first language
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("列表與練習")).ffFont(.caption2).foregroundStyle(T.muted)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(word).ffFont(.body, .semibold)
                    Text(meaning(l[0]).joined(separator: l[0] == 0 ? "" : "; ")).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.fnEdge, lineWidth: 1.5))
        .padding(.vertical, 6)
    }

    private func picker(_ place: Int, _ l: [Int]) -> some View {
        Menu {
            ForEach(0..<3, id: \.self) { i in
                Button { put(i, place) } label: {
                    if l[place] == i { Label(name(i), systemImage: "checkmark") } else { Text(name(i)) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(name(l[place])).lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName: "chevron.down").ffFont(.caption2, .semibold)
            }
            .ffFont(.subheadline, .semibold)
            .frame(maxWidth: .infinity, minHeight: 24)
        }.tip(place == 0 ? "優先顯示" : "解釋語言")
        .softButton()
    }

    private func column(_ lang: Int) -> some View {
        let c: (fill: Color, edge: Color, ink: Color) = lang == 0 ? (T.olive, T.oliveEdge, T.oliveInk) : lang == 1 ? (T.svFill, T.svEdge, T.svInk) : (T.blue, T.blueEdge, T.blueInk)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(meaning(lang).enumerated()), id: \.offset) { i, t in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Chip(text: "\(i + 1)", fill: c.fill, edge: c.edge, ink: c.ink).monospacedDigit()
                    Text(t).ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
