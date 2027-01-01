import SwiftUI

// MARK: - 華語 量詞練習: a sentence without its measure word, tap the one that fits
//
// Sentences written for this app (measure_zh.txt, with their English), and the dictionary's own example sentences: which
// ones, and what not to offer with them, is in measure_dict.txt (the sentences themselves are read from the dictionary on
// the device; one this dictionary doesn't have is passed over). The wrong answers are ones that can't stand there: where two
// measure words are both said (一棟 / 一座 大樓), or 個 would do, the other isn't among the choices.

struct MeasureItem {
    let measure: String
    let before: String
    let after: String
    let wrong: [String]
    let english: String
    var whole: String { before + measure + after }
}

@MainActor
enum Measures {
    /// what each measure word counts
    private(set) static var notes: [String: (zh: String, en: String)] = [:]
    static let all: [MeasureItem] = {
        guard let u = Bundle.main.url(forResource: "measure_zh", withExtension: "txt"), let t = try? String(contentsOf: u, encoding: .utf8) else { return [] }
        var out: [MeasureItem] = []
        for line in t.components(separatedBy: "\n") where !line.isEmpty && !line.hasPrefix("# ") {
            let p = line.components(separatedBy: "|")
            guard p.count == 3 else { continue }
            if line.hasPrefix("#") { notes[String(p[0].dropFirst())] = (p[1], p[2]); continue }
            guard let a = p[0].firstIndex(of: "["), let b = p[0].firstIndex(of: "]"), a < b else { continue }
            out.append(MeasureItem(measure: String(p[0][p[0].index(after: a)..<b]), before: String(p[0][..<a]),
                                   after: String(p[0][p[0].index(after: b)...]), wrong: p[1].components(separatedBy: ","), english: p[2]))
        }
        return out
    }()

    /// a sentence of the dictionary's: the word whose entry has it, its checksum, where its measure word is
    struct Ref { let h: String; let sum: String; let at: Int; let measure: String; let wrong: [String] }
    static let refs: [Ref] = {
        guard let u = Bundle.main.url(forResource: "measure_dict", withExtension: "txt"), let t = try? String(contentsOf: u, encoding: .utf8) else { return [] }
        return t.components(separatedBy: "\n").compactMap { line in
            let p = line.components(separatedBy: "\t")
            guard p.count == 5, let at = Int(p[2]) else { return nil }
            return Ref(h: p[0], sum: p[1], at: at, measure: p[3], wrong: p[4].map { String($0) })
        }
    }()

    /// question n: the app's own sentences first, then the dictionary's
    static func item(_ n: Int, _ dict: ZhDict?) -> MeasureItem? {
        if n < all.count { return all[n] }
        guard let dict, refs.indices.contains(n - all.count) else { return nil }
        let r = refs[n - all.count]
        for i in dict.byHan[r.h] ?? [] {
            for s in dict.entries[i].senses {
                for x in s.ex where sum(x.h) == r.sum {
                    let cs = Array(x.h)
                    guard r.at < cs.count, String(cs[r.at]) == r.measure else { continue }
                    return MeasureItem(measure: r.measure, before: String(cs[..<r.at]), after: String(cs[(r.at + 1)...]), wrong: r.wrong, english: "")
                }
            }
        }
        return nil
    }

    /// every question once, mixed: one of the app's own, then two of the dictionary's
    static func round() -> [Int] {
        var own = Array(all.indices).shuffled(), theirs = refs.indices.map { $0 + all.count }.shuffled()
        var out: [Int] = []
        while !own.isEmpty || !theirs.isEmpty {
            if let x = own.popLast() { out.append(x) }
            for _ in 0..<2 { if let x = theirs.popLast() { out.append(x) } }
        }
        return out
    }

    /// FNV-1a of the sentence's UTF-8
    private static func sum(_ s: String) -> String {
        var h: UInt32 = 0x811c9dc5
        for b in s.utf8 { h = (h ^ UInt32(b)) &* 0x01000193 }
        let x = String(h, radix: 16)
        return String(repeating: "0", count: 8 - x.count) + x
    }
}

struct MeasureQuiz: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    /// what's still to come (Measures.item's numbers): every sentence once before one comes again; one answered wrong
    /// comes back a few questions later
    @State private var queue: [Int] = []
    @State private var at: Int?
    @State private var q: MeasureItem?
    @State private var choices: [String] = []
    @State private var picked: String?
    @State private var right = 0
    @State private var done = 0
    @State private var word: PracticeWord?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let q {
                        sentence(q)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(choices, id: \.self) { c in
                                Button { answer(c) } label: {
                                    Text(Simp.show(c)).scaledFont(28, weight: .semibold).foregroundStyle(ink(c))
                                        .frame(maxWidth: .infinity, minHeight: 66)
                                        .background(RoundedRectangle(cornerRadius: 16).fill(fill(c)))
                                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(edge(c), lineWidth: 1.5))
                                        .contentShape(RoundedRectangle(cornerRadius: 16))
                                }.tip("#答案")
                                .buttonStyle(SwellButtonStyle())
                                .disabled(picked != nil)
                            }
                        }
                        .frame(maxWidth: 480)
                        if picked != nil {
                            if let n = Measures.notes[q.measure] {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(Simp.show(q.measure)).ffFont(.title3, .bold).foregroundStyle(T.greenInk)
                                    Text(UILang.english ? n.en : trs(n.zh)).ffFont(.subheadline).foregroundStyle(T.glyph)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: 480)
                            }
                            Button { next() } label: { Text(tr("下一題")).ffFont(.headline).frame(maxWidth: 260, minHeight: 30) }.tip("下一題")
                                .prominentButton(T.btnEdge)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(tr("量詞練習"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束")) }
                ToolbarItem(placement: .topBarTrailing) { Text("\(right) / \(done)").ffFont(.subheadline, mono: true).foregroundStyle(T.muted) }
            }
        }
        .practicePage(store, $word)
        .onAppear { if at == nil { next() } }
    }

    /// the sentence, its words in their tone colours and open to a tap; the place left open filled in once it's answered,
    /// and how it's read under it
    private func sentence(_ q: MeasureItem) -> some View {
        let ps = pieces(q)
        return VStack(spacing: 8) {
            SwellWords(pieces: ps.map { p in (p.text, p.key != nil, false, 0) }, lineSpacing: 0, vPad: 5, hPad: 1) { i in
                if let k = ps[i].key { word = PracticeWord(id: k) }
            }
            .scaledFont(27)
            .toneGlow()
            if picked != nil, let r = GrammarInk.pieces(q.whole, store: store).reading {
                Text(r).latFont(16).toneGlow().foregroundStyle(T.readingInk).multilineTextAlignment(.center)
            }
            if picked != nil {
                HStack(spacing: 12) {
                    PlayButton(path: "tts:" + q.whole, size: 30)
                    if q.english.isEmpty { TranslateButton(sentence: q.whole, lang: 1) }
                }
                if q.english.isEmpty { TranslationLine(sentence: q.whole) }
            }
            if !q.english.isEmpty { Text(q.english).ffFont(.subheadline).foregroundStyle(T.muted).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: 620)
        .padding(.top, 24)
    }

    private func pieces(_ q: MeasureItem) -> [(text: AttributedString, key: String?)] {
        if picked != nil {
            // (answered: the whole sentence read as one, so 一 and 不 get the tones they have there)
            let x = GrammarInk.pieces(q.whole, store: store)
            return x.pieces.indices.map { (x.pieces[$0], x.keys[$0]) }
        }
        var gap = AttributedString("（　）"); gap.foregroundColor = T.blueInk
        func part(_ s: String) -> [(text: AttributedString, key: String?)] {
            guard !s.isEmpty else { return [] }
            let x = GrammarInk.pieces(s, store: store)
            return x.pieces.indices.map { (x.pieces[$0], x.keys[$0]) }
        }
        return part(q.before) + [(gap, nil)] + part(q.after)
    }

    private func fill(_ c: String) -> Color {
        guard let p = picked, let q else { return T.fn.opacity(0.85) }
        if c == q.measure { return T.green }
        return c == p ? T.rust : T.fn.opacity(0.6)
    }
    private func edge(_ c: String) -> Color {
        guard let p = picked, let q else { return T.fnEdge }
        if c == q.measure { return T.greenEdge }
        return c == p ? T.rustEdge : T.fnEdge.opacity(0.5)
    }
    private func ink(_ c: String) -> Color {
        guard let p = picked, let q else { return T.glyph }
        if c == q.measure { return T.greenInk }
        return c == p ? T.rustInk : T.muted
    }

    private func answer(_ c: String) {
        guard picked == nil, let q, let at else { return }
        withAnimation(.snappy) { picked = c }
        done += 1
        if c == q.measure { right += 1 } else { queue.insert(at, at: min(4, queue.count)) }
    }

    private func next() {
        // (a few tries: a sentence this dictionary doesn't have is passed over)
        for _ in 0..<2000 {
            if queue.isEmpty { queue = Measures.round() }
            guard !queue.isEmpty else { return }
            let n = queue.removeFirst()
            guard let x = Measures.item(n, store.zh) else { continue }
            // (the same measure word twice in a row: later, when there's something else to ask)
            if x.measure == q?.measure, queue.count > 6 { queue.insert(n, at: Int.random(in: 3...6)); continue }
            picked = nil
            at = n; q = x
            choices = ([x.measure] + x.wrong).shuffled()
            return
        }
    }
}
