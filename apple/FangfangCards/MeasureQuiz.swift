import SwiftUI

// MARK: - 華語 量詞練習: a sentence without its measure word, tap the one that fits
//
// The sentences (measure_zh.txt) were written for this app. The wrong answers are ones that can't stand there: where two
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
}

struct MeasureQuiz: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    /// what's still to come, as places in Measures.all: every sentence once before one comes again; one answered wrong
    /// comes back a few questions later
    @State private var queue: [Int] = []
    @State private var at: Int?
    @State private var choices: [String] = []
    @State private var picked: String?
    @State private var right = 0
    @State private var done = 0
    @State private var word: PracticeWord?

    private var q: MeasureItem? { at.map { Measures.all[$0] } }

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
            Text(q.english).ffFont(.subheadline).foregroundStyle(T.muted).multilineTextAlignment(.center)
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
        let all = Measures.all
        guard !all.isEmpty else { return }
        if queue.isEmpty { queue = Array(all.indices).shuffled() }
        // (not the measure word just asked for, when another can come first)
        if let q, let i = queue.firstIndex(where: { all[$0].measure != q.measure }), i > 0, i < 8 { queue.swapAt(0, i) }
        let n = queue.removeFirst()
        picked = nil
        at = n
        choices = ([all[n].measure] + all[n].wrong).shuffled()
    }
}
