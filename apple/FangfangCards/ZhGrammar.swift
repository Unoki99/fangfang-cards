import SwiftUI

// MARK: - 華語 語法檢查 (轉換 → 語法)
//
// Checked by the AI (Gemini with your key, or Apple 智慧), thinking it through: your text comes back with each
// mistake crossed out and the right wording put in (grammar: red, then green; a word that doesn't suit: pink, then
// blue), and a card for each correction: why yours was wrong, and why the correction is right.

struct GrammarAIResult: Equatable {
    struct Point: Equatable, Hashable, Codable {
        let wrong: String; let right: String; let whyWrong: String; let whyRight: String
        /// a word that doesn't suit (its meaning, what it goes with, how formal it is), not grammar
        var word = false
    }
    /// a piece of your text: kept as it is, or a mistake (what's written, what it becomes, and which kind)
    struct Seg: Equatable { let keep: String; let wrong: String; let right: String; let word: Bool }
    let good: Bool
    let corrected: String
    let points: [Point]
    /// your whole text in pieces, as the AI marked it (nil: it didn't add up to your text; then compared by character)
    var segs: [Seg]? = nil
}

extension Gemini {
    /// the text checked by the AI (thinking it through)
    static func grammar(_ text: String) async throws -> GrammarAIResult {
        let explain = UILang.english ? "English" : (Simp.on ? "Simplified Chinese" : "Traditional Chinese (Taiwan)")
        let p = """
        A learner of Mandarin Chinese wrote this text. Check it in two ways: its grammar (word order, missing or extra \
        words, particles, measure words, aspect, characters written wrong), and whether each word suits (word choice: \
        a word used with the wrong meaning, near-synonyms mixed up such as 知道/認識, 會/能/可以, 看/見/看到, \
        幫/幫忙; a verb that doesn't go with its object, such as 做/打/玩 or 穿/戴; a word too formal or too casual \
        for the rest; a word or phrasing that isn't natural, or isn't how it's said in \(Simp.on ? "Mandarin" : "Taiwan Mandarin")).
        Text: "\(text)"
        Reply with JSON only:
        {"good": true or false, "corrected": "...", "issues": [{"kind": "grammar" or "word", "wrong": "...", "right": "...", "whyWrong": "...", "whyRight": "..."}], "marked": [{"keep": "..."} or {"wrong": "...", "right": "...", "issue": 1}]}
        "good": whether the text is already correct and natural.
        "corrected": the whole text corrected, in the same characters (Traditional or Simplified) as the learner's, \
        keeping what the learner meant; the same text if it's right.
        "issues": each mistake, in the order it comes in the text: "kind", "grammar" or "word" (word choice); "wrong", \
        the wrong part exactly as written (empty if something is missing); "right", what it becomes in "corrected" \
        (empty if it's taken away); "whyWrong", why the learner's version is wrong or unnatural; "whyRight", why the \
        correction is right, with the rule, the word's meaning or how it's used, and, if it helps, a short example. \
        Both in \(explain), one to three short sentences each, that a learner can understand. Only real mistakes; \
        none if there are none. Keep each issue as small as it can be (the word or words that change).
        "marked": the learner's whole text, in order, cut into pieces: {"keep": text kept as it is} or {"wrong": the \
        part as written (empty where something is put in), "right": what goes there, "issue": the issue's number, \
        counting from 1}. All the "keep" and "wrong" parts together must be exactly the learner's text.
        """
        let j = try await ask(p, think: true)
        func str(_ d: [String: Any], _ k: String) -> String { (d[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let pts = (j["issues"] as? [[String: Any]] ?? []).compactMap { d -> GrammarAIResult.Point? in
            let w = str(d, "wrong"), r = str(d, "right")
            let ww = str(d, "whyWrong").isEmpty ? str(d, "why") : str(d, "whyWrong")
            return w.isEmpty && r.isEmpty ? nil : .init(wrong: w, right: r, whyWrong: ww, whyRight: str(d, "whyRight"),
                                                        word: (d["kind"] as? String ?? "").lowercased().hasPrefix("word"))
        }
        let c = (j["corrected"] as? String ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        // (the pieces: only when they add up to your text)
        var segs: [GrammarAIResult.Seg] = []
        for d in j["marked"] as? [[String: Any]] ?? [] {
            if let k = d["keep"] as? String {
                segs.append(.init(keep: k, wrong: "", right: "", word: false))
            } else {
                let n = (d["issue"] as? Int) ?? Int(d["issue"] as? String ?? "") ?? 0
                let w = d["wrong"] as? String ?? "", r = d["right"] as? String ?? ""
                let word = n >= 1 && n <= pts.count ? pts[n - 1].word : pts.first(where: { $0.wrong == w.trimmingCharacters(in: .whitespaces) })?.word ?? false
                segs.append(.init(keep: "", wrong: w, right: r, word: word))
            }
        }
        func bare(_ x: String) -> String { x.filter { !$0.isWhitespace } }
        let adds = !segs.isEmpty && bare(segs.map { $0.keep + $0.wrong }.joined()) == bare(text)
        return GrammarAIResult(good: (j["good"] as? Bool ?? false) && pts.isEmpty, corrected: c.isEmpty ? text : c,
                               points: pts, segs: adds ? segs : nil)
    }
}

// MARK: - the page

struct GrammarPane: View {
    @AppStorage("zhGrammarText") private var text = ""
    @AppStorage(Gemini.onKey) private var on = false
    @AppStorage(Gemini.keyKey) private var key = ""
    @AppStorage(Gemini.sourceKey) private var source = 0
    @State private var ai: GrammarAIResult?
    /// the text the result is for
    @State private var aiFor: String?
    @State private var aiBusy = false
    @State private var aiError: String?
    @State private var historyOpen = false
    @ObservedObject private var history = GrammarHistory.shared
    @FocusState private var focused: Bool

    private var ready: Bool { on && Gemini.ready(apple: source == 1, key: key) }
    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Text(tr("華語語法和用詞檢查：AI 會仔細看你寫的句子，把錯的地方和不合適的詞劃掉、補上對的，再說明為什麼。"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                    Spacer(minLength: 0)
                    // (錯誤紀錄: the mistakes found before)
                    Button { historyOpen = true } label: {
                        Label(tr("錯誤紀錄"), systemImage: "clock.arrow.circlepath")
                    }
                    .softButton()
                    .disabled(history.items.isEmpty)
                }
                // 語法點: the structures you're learning, their explanations, sentences and practice
                NavigationLink { GrammarPointsView() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "square.stack.3d.up").scaledFont(18).foregroundStyle(T.purpleInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("語法點")).ffFont(.body, .semibold).foregroundStyle(T.glyph)
                            Text(tr("你在學的語法結構：說明、詞典裡的例句、要分清楚的、練習")).ffFont(.caption).foregroundStyle(T.muted)
                        }
                        Spacer()
                        let due = GrammarPoints.shared.of(Lang.current).filter { $0.due <= Date() }.count
                        if due > 0 {
                            Text("\(due)").ffFont(.caption, .bold).foregroundStyle(T.unknownInk)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .overlay(Capsule().stroke(T.unknownEdge, lineWidth: 1))
                        }
                        Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.fnEdge, lineWidth: 1.2))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.fangPlain)
                .keyboardShortcut("g", modifiers: [.command, .shift])
                input
                Button { check() } label: {
                    HStack(spacing: 8) {
                        if aiBusy { ProgressView() } else { Image(systemName: "sparkles") }
                        Text(aiBusy ? tr("AI 檢查中…") : tr("檢查")).ffFont(.body, .semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .prominentButton()
                .disabled(aiBusy || !ready || empty)
                if !ready {
                    Text(tr("要先在 設定 → AI 查詞 打開「用 AI 幫忙」。")).ffFont(.caption).foregroundStyle(T.muted)
                }
                if let aiError { Text(aiError).ffFont(.footnote).foregroundStyle(T.rustInk) }
                if let ai, aiFor == text {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(Gemini.name, systemImage: "sparkles").ffFont(.caption, .bold).foregroundStyle(T.muted)
                            Spacer()
                            if !ai.good, ai.corrected != text {
                                Button(tr("用這個句子")) { text = ai.corrected }.softButton()
                            }
                        }
                        if ai.good {
                            Label(tr("AI 覺得沒有問題"), systemImage: "checkmark.circle").foregroundStyle(T.correctInk)
                        } else {
                            // your text: grammar crossed out in red and put right in green, words that don't suit
                            // crossed out in pink and the better word in blue
                            Text(GrammarDiff.marked(text, ai)).scaledFont(20).lineSpacing(6)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 14) {
                                if ai.points.contains(where: { !$0.word }) { legend(tr("語法"), T.wrongInk, T.correctInk) }
                                if ai.points.contains(where: { $0.word }) { legend(tr("用詞"), T.pinkInk, T.blueInk) }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
                    if !ai.good {
                        ForEach(Array(ai.points.enumerated()), id: \.offset) { k, p in aiCard(k + 1, p) }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("完成")) { focused = false }
            }
        }
        .sheet(isPresented: $historyOpen) { GrammarHistoryView() }
    }

    /// how long the text is: its characters (漢字 and other letters; not spaces or punctuation), and its words of
    /// letters (English and such) as one each
    private var count: Int {
        var n = 0, inWord = false
        for ch in text {
            if ch.unicodeScalars.contains(where: { Zhuyin.isHan($0) }) { n += 1; inWord = false }
            else if ch.isLetter || ch.isNumber { if !inWord { n += 1 }; inWord = true }
            else { inWord = false }
        }
        return n
    }

    private var input: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(tr("輸入或貼上華語句子（正體或簡體都可以）…")).foregroundStyle(T.muted).padding(.horizontal, 5).padding(.vertical, 8)
            }
            TextEditor(text: $text)
                .scaledFont(18)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 120)
        }
        .padding(8)
        // (room under the text for 字數 and the buttons)
        .padding(.bottom, 30)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 6) {
                Button {
                    if let s = UIPasteboard.general.string { text = s }
                } label: { Image(systemName: "doc.on.clipboard") }
                if !text.isEmpty {
                    Button { text = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(tr("清除"))
                }
            }
            .scaledFont(18)
            .foregroundStyle(T.muted)
            .padding(10)
        }
        // (字數, at the bottom)
        .overlay(alignment: .bottomLeading) {
            Text(tr("\(count) 字")).ffFont(.caption).monospacedDigit().foregroundStyle(T.muted)
                .padding(.horizontal, 14).padding(.vertical, 12)
        }
    }

    /// (what the colours mean: crossed out, then put in)
    private func legend(_ title: String, _ out: Color, _ put: Color) -> some View {
        HStack(spacing: 5) {
            Text("字").strikethrough(color: out).foregroundStyle(out)
            Image(systemName: "arrow.right").ffFont(.caption2).foregroundStyle(T.muted)
            Text("字").foregroundStyle(put)
            Text(title).ffFont(.caption, .bold).foregroundStyle(T.muted)
        }
        .ffFont(.caption)
    }

    private func aiCard(_ n: Int, _ p: GrammarAIResult.Point) -> some View { GrammarPointCard(n: n, p: p) }

    private func check() {
        let t = text
        focused = false
        aiBusy = true; aiError = nil
        Task {
            do {
                let r = try await Gemini.grammar(t)
                ai = r; aiFor = t
                // (錯誤紀錄)
                if !r.good { GrammarHistory.shared.add(t, r.points) }
            } catch {
                aiError = Gemini.message(error)
            }
            aiBusy = false
        }
    }
}

// MARK: - your text against the corrected one

enum GrammarDiff {
    /// a piece: kept (0), crossed out (1) or put in (2); word: a word that doesn't suit (pink, then blue) rather than
    /// grammar (red, then green)
    private static func piece(_ s: String, _ kind: Int, word: Bool) -> AttributedString {
        var p = AttributedString(s)
        switch kind {
        case 1:
            let ink = word ? T.pinkInk : T.wrongInk
            p.foregroundColor = ink
            p.backgroundColor = word ? T.pink : T.wrongFill
            p.strikethroughStyle = Text.LineStyle(pattern: .solid, color: ink)
        case 2:
            p.foregroundColor = word ? T.blueInk : T.correctInk
            p.backgroundColor = word ? T.blue : T.correctFill
            p.inlinePresentationIntent = .stronglyEmphasized
        default:
            p.foregroundColor = T.glyph
        }
        return p
    }

    /// your text marked: as the AI cut it into pieces, or else compared with the corrected text character by
    /// character (a change that's one of the word issues' then pink and blue)
    static func marked(_ text: String, _ r: GrammarAIResult) -> AttributedString {
        var out = AttributedString()
        if let segs = r.segs {
            for g in segs {
                if !g.keep.isEmpty { out += piece(g.keep, 0, word: false) }
                if !g.wrong.isEmpty { out += piece(g.wrong, 1, word: g.word) }
                if !g.right.isEmpty { out += piece(g.right, 2, word: g.word) }
            }
            return out
        }
        let words = r.points.filter(\.word)
        func isWord(_ gone: String, _ new: String) -> Bool {
            words.contains { p in
                (!gone.isEmpty && !p.wrong.isEmpty && (p.wrong.contains(gone) || gone.contains(p.wrong)))
                    || (!new.isEmpty && !p.right.isEmpty && (p.right.contains(new) || new.contains(p.right)))
            }
        }
        let a = Array(text), b = Array(r.corrected)
        // (too long to compare: all of yours crossed out, then the corrected one)
        guard a.count * b.count <= 4_000_000 else { return piece(text, 1, word: false) + piece(r.corrected, 2, word: false) }
        let n = a.count, m = b.count
        var L = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    L[i][j] = a[i] == b[j] ? L[i + 1][j + 1] + 1 : max(L[i + 1][j], L[i][j + 1])
                }
            }
        }
        var i = 0, j = 0
        var same: [Character] = [], gone: [Character] = [], new: [Character] = []
        func keep() { if !same.isEmpty { out += piece(String(same), 0, word: false); same = [] } }
        func flush() {
            guard !gone.isEmpty || !new.isEmpty else { return }
            let w = isWord(String(gone), String(new))
            if !gone.isEmpty { out += piece(String(gone), 1, word: w) }
            if !new.isEmpty { out += piece(String(new), 2, word: w) }
            gone = []; new = []
        }
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                flush()
                same.append(a[i]); i += 1; j += 1
            } else {
                keep()
                if j < m, i == n || L[i][j + 1] >= L[i + 1][j] { new.append(b[j]); j += 1 } else { gone.append(a[i]); i += 1 }
            }
        }
        keep(); flush()
        return out
    }
}


// MARK: - one correction, and the past ones

/// one correction: what was written and what's right, why it was wrong and why this is right (grammar: red and green;
/// a word that doesn't suit: pink and blue)
struct GrammarPointCard: View {
    var n: Int? = nil
    let p: GrammarAIResult.Point
    var context: String? = nil

    /// one correction: what was written and what's right, why it was wrong and why this is right (grammar: red and
    /// green; a word that doesn't suit: pink and blue)
    var body: some View {
        let outInk = p.word ? T.pinkInk : T.wrongInk, outFill = p.word ? T.pink : T.wrongFill
        let putInk = p.word ? T.blueInk : T.correctInk, putFill = p.word ? T.blue : T.correctFill
        let edge = p.word ? T.blueEdge : T.correctEdge
        return VStack(alignment: .leading, spacing: 8) {
            // (in 錯誤紀錄: the sentence it was in, and when)
            if let context {
                Text(context).ffFont(.caption).foregroundStyle(T.muted).lineLimit(3)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let n {
                    Text("\(n)").ffFont(.caption, .bold).foregroundStyle(putInk)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(putFill))
                        .overlay(Circle().stroke(edge, lineWidth: 1))
                }
                if !p.wrong.isEmpty {
                    Text(p.wrong).strikethrough(color: outInk).foregroundStyle(outInk)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(outFill))
                }
                Image(systemName: "arrow.right").ffFont(.caption).foregroundStyle(T.muted)
                Text(p.right.isEmpty ? tr("（拿掉）") : p.right).foregroundStyle(putInk)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6).fill(putFill))
                Spacer(minLength: 0)
                Text(p.word ? tr("用詞") : tr("語法")).ffFont(.caption2, .bold).foregroundStyle(putInk)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(putFill.opacity(0.7)))
            }
            .scaledFont(18)
            if !p.whyWrong.isEmpty {
                whyLine(tr("為什麼不對"), p.whyWrong, outInk)
            }
            if !p.whyRight.isEmpty {
                whyLine(tr("為什麼這樣才對"), p.whyRight, putInk)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(edge.opacity(0.5), lineWidth: 1))
    }

    private func whyLine(_ title: String, _ body: String, _ ink: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.7)).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).ffFont(.caption, .bold).foregroundStyle(ink)
                Text(body).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 錯誤紀錄: every mistake the AI found, kept on this device, grammar and wording apart
@MainActor
final class GrammarHistory: ObservableObject {
    static let shared = GrammarHistory()
    private static let key = "zhGrammarHistory"

    struct Item: Codable, Identifiable, Equatable {
        var id = UUID()
        var date = Date()
        /// the text it was found in
        let text: String
        let p: GrammarAIResult.Point
    }
    @Published private(set) var items: [Item]

    private init() {
        items = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    /// a check's mistakes (the same one in the same text again: kept once)
    func add(_ text: String, _ ps: [GrammarAIResult.Point]) {
        for p in ps where !items.contains(where: { $0.text == text && $0.p.wrong == p.wrong && $0.p.right == p.right }) {
            items.insert(Item(text: text, p: p), at: 0)
        }
        if items.count > 2000 { items = Array(items.prefix(2000)) }
        save()
    }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; save() }
    func clear(word: Bool) { items.removeAll { $0.p.word == word }; save() }
    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

/// the 錯誤紀錄 sheet: grammar mistakes and word choices on two pages, newest first
struct GrammarHistoryView: View {
    @ObservedObject private var h = GrammarHistory.shared
    @Environment(\.dismiss) private var dismiss
    @State private var word = false
    @State private var asking = false

    var body: some View {
        let list = h.items.filter { $0.p.word == word }
        VStack(spacing: 12) {
            HStack {
                Text(tr("錯誤紀錄")).ffFont(.headline).foregroundStyle(T.glyph)
                Spacer()
                Button(tr("完成")) { dismiss() }.softButton()
            }
            Picker("", selection: $word) {
                Text(tr("語法（\(h.items.filter { !$0.p.word }.count)）")).tag(false)
                Text(tr("用詞（\(h.items.filter { $0.p.word }.count)）")).tag(true)
            }
            .pickerStyle(.segmented)
            if list.isEmpty {
                Spacer()
                Text(word ? tr("還沒有用詞的錯誤。") : tr("還沒有語法的錯誤。")).ffFont(.subheadline).foregroundStyle(T.muted)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(list) { it in
                            GrammarPointCard(p: it.p, context: it.date.formatted(date: .abbreviated, time: .omitted) + "・" + it.text)
                                .contextMenu {
                                    Button(role: .destructive) { h.remove(it.id) } label: { Label(tr("刪掉"), systemImage: "trash") }
                                }
                        }
                    }
                }
                Button(role: .destructive) { asking = true } label: {
                    Text(word ? tr("清除用詞的紀錄") : tr("清除語法的紀錄"))
                }
                .softButton()
                .confirmationDialog(word ? tr("清除用詞的紀錄") : tr("清除語法的紀錄"), isPresented: $asking) {
                    Button(tr("清除"), role: .destructive) { h.clear(word: word) }
                }
            }
        }
        .padding()
        .frame(maxWidth: 760)
        .presentationDetents([.large])
    }
}
