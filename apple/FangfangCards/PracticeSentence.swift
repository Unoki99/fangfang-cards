import SwiftUI

// MARK: - the example sentences practice shows, in every language: tap a word to open its entry

/// a word tapped in a practice sentence, opened from the bottom (the dictionary of the language shown)
struct PracticeWord: Identifiable, Hashable { let id: String }

/// how a practice page opens a word tapped in one of its sentences: the page itself holds the sheet, not the sentence (a
/// sentence is on the page only while its question is answered)
struct PracticeOpener { let open: (String) -> Void }
private struct PracticeOpenerKey: EnvironmentKey { static let defaultValue: PracticeOpener? = nil }
extension EnvironmentValues {
    var practiceOpener: PracticeOpener? {
        get { self[PracticeOpenerKey.self] }
        set { self[PracticeOpenerKey.self] = newValue }
    }
}

extension View {
    /// a practice page: the words of every sentence on it open from here
    func practicePage(_ store: Store, _ item: Binding<PracticeWord?>) -> some View {
        environment(\.practiceOpener, PracticeOpener { item.wrappedValue = PracticeWord(id: $0) })
            .practiceWordOpener(store, item)
    }

    func practiceWordOpener(_ store: Store, _ item: Binding<PracticeWord?>) -> some View {
        sheet(item: item) { w in
            Group {
                if Lang.kind(w.id) != 0, let z = store.zh { ZhEntrySheet(dict: z, key: w.id).environmentObject(store) }
                else if let d = store.dict { WordEntrySheet(dict: d, key: w.id).environmentObject(store) }
            }
            // (the entry's own sentences open their words over it)
            .environment(\.practiceOpener, nil)
        }
    }
}

/// an example sentence of a card, the same as in the dictionary's entries: its words (tap one), its reading, what it
/// means, ▶
struct PracticeExample: View {
    let card: Card
    let x: Example
    /// the word the sentence is shown for, when it's another entry's sentence
    var own: String? = nil
    @EnvironmentObject var store: Store
    @Environment(\.practiceOpener) private var opener
    @State private var tapped: PracticeWord?

    private func open(_ k: String) { if let opener { opener.open(k) } else { tapped = PracticeWord(id: k) } }

    var body: some View {
        Group {
            if card.isZh, let d = store.zh {
                ZhExampleBlock(dict: d, ex: ZhEx(h: x.h, src: x.z, code: x.w ?? ""))
            } else if let d = store.dict, let e = store.dictExample(d, card, x) {
                ExampleBlock(dict: d, ex: e, own: own ?? card.k) { open($0) }
            } else if !card.isZh, store.dict != nil {
                // (台語, a sentence you saved the word from: read the way 轉換 reads it)
                let ink = GrammarInk.pieces(x.h, store: store, base: T.linkInk)
                HStack(alignment: .top, spacing: 10) {
                    if !x.n.isEmpty { PlayButton(path: Audio.examplePath(x.n), size: 28) }
                    VStack(alignment: .leading, spacing: 3) {
                        SwellWords(pieces: ink.pieces.indices.map { i in (ink.pieces[i], ink.keys[i] != nil, false, 0) },
                                   lineSpacing: -4, vPad: 7, hPad: 2) { i in
                            if let k = ink.keys[i] { open(k) }
                        }
                        .ffFont(.body)
                        if let r = ink.reading, !r.characters.isEmpty { Text(r).latFont(15).toneGlow().foregroundStyle(T.readingInk) }
                        if !x.z.isEmpty { Text(x.z).ffFont(.footnote).foregroundStyle(T.muted) }
                    }
                }
            } else {
                Text(x.h).foregroundStyle(T.glyph)
            }
        }
        .practiceWordOpener(store, $tapped)
    }
}

/// 例句填空: the sentence with its word left out; the other words open their entries
struct PracticeBlank: View {
    let card: Card
    let x: Example
    @EnvironmentObject var store: Store
    @AppStorage("place") private var place = -1
    @Environment(\.practiceOpener) private var opener
    @State private var tapped: PracticeWord?

    var body: some View {
        let ps = pieces()
        SwellWords(pieces: ps.map { p in (p.text, p.key != nil, false, 0) }, lineSpacing: -2, vPad: 5, hPad: spaced ? 3 : 0) { i in
            if let k = ps[i].key { if let opener { opener.open(k) } else { tapped = PracticeWord(id: k) } }
        }
        .ffFont(.title3)
        .practiceWordOpener(store, $tapped)
    }

    /// (written with spaces between its words)
    private var spaced: Bool { card.isZh && store.isSv }

    private func blank() -> (text: AttributedString, key: String?) {
        var a = AttributedString("＿＿"); a.foregroundColor = T.blueInk
        return (a, nil)
    }
    private func plain(_ s: String) -> AttributedString { var a = AttributedString(s); a.foregroundColor = T.blueInk; return a }

    private func pieces() -> [(text: AttributedString, key: String?)] {
        let shown = x.bh ?? x.h
        if spaced, let d = store.zh {
            return SvDrill.tokens(shown).map { t in
                let whole = t.lead + t.core + t.tail
                return (plain(whole), whole.contains("＿") || t.core.isEmpty ? nil : d.svKey(t.core))
            }
        }
        if card.isZh, let d = store.zh {
            var ps = x.w.map { ZhDict.pieces(x.h, $0) } ?? store.examplePieces(d, card, x.h)
            if !ps.contains(where: { $0.text.joined() == card.h }) { ps = store.examplePieces(d, card, x.h) }
            guard ps.contains(where: { $0.text.joined() == card.h }) else { return [(plain(shown), nil)] }
            return ps.map { p in
                if p.text.joined() == card.h { return blank() }
                return (d.sentenceHan([p], store.zhPlace, base: T.blueInk), p.tw != nil ? d.entry(for: p)?.k : nil)
            }
        }
        guard let d = store.dict else { return [(plain(shown), nil)] }
        if let e = store.dictExample(d, card, x), e.count > 1 {
            let ws = d.exampleWords(e[0], e[1])
            if ws.contains(where: { $0.text == card.h }) {
                return ws.map { w in w.text == card.h ? blank() : (plain(w.text), w.key) }
            }
        }
        // (the word isn't a piece of its own: what's before and after it, each read by itself)
        var out: [(text: AttributedString, key: String?)] = []
        for (n, part) in shown.components(separatedBy: "＿＿").enumerated() {
            if n > 0 { out.append(blank()) }
            guard !part.isEmpty else { continue }
            let ink = GrammarInk.pieces(part, store: store, base: T.blueInk)
            for i in ink.pieces.indices { out.append((ink.pieces[i], ink.keys[i])) }
        }
        return out
    }
}
