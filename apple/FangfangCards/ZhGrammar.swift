import SwiftUI

// MARK: - 華語 語法檢查 (轉換 → 語法)
//
// Checked by the AI (Gemini with your key, or Apple 智慧), thinking it through: your text comes back with what's wrong
// crossed out in red and what's right put in, in green, and a card for each correction: why yours was wrong, and
// why the correction is right.

struct GrammarAIResult: Equatable {
    struct Point: Equatable, Hashable { let wrong: String; let right: String; let whyWrong: String; let whyRight: String }
    let good: Bool
    let corrected: String
    let points: [Point]
}

extension Gemini {
    /// the text checked by the AI (thinking it through)
    static func grammar(_ text: String) async throws -> GrammarAIResult {
        let explain = UILang.english ? "English" : (Simp.on ? "Simplified Chinese" : "Traditional Chinese (Taiwan)")
        let p = """
        A learner of Mandarin Chinese wrote this text. Check its grammar, word choice and characters.
        Text: "\(text)"
        Reply with JSON only: {"good": true or false, "corrected": "...", "issues": [{"wrong": "...", "right": "...", "whyWrong": "...", "whyRight": "..."}]}
        "good": whether the text is already correct and natural.
        "corrected": the whole text corrected, in the same characters (Traditional or Simplified) as the learner's, \
        keeping what the learner meant; the same text if it's right.
        "issues": each mistake, in the order it comes in the text: "wrong", the wrong part exactly as written (empty if \
        something is missing); "right", what it becomes in "corrected" (empty if it's taken away); "whyWrong", why the \
        learner's version is wrong or unnatural; "whyRight", why the correction is right, with the rule or pattern \
        behind it and, if it helps, a short example. Both in \(explain), one to three short sentences each, that a \
        learner can understand. Only real mistakes (an unnatural word choice counts); none if there are none.
        """
        let j = try await ask(p, think: true)
        let pts = (j["issues"] as? [[String: Any]] ?? []).compactMap { d -> GrammarAIResult.Point? in
            let w = (d["wrong"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let r = (d["right"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ww = (d["whyWrong"] as? String ?? d["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let wr = (d["whyRight"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return w.isEmpty && r.isEmpty ? nil : .init(wrong: w, right: r, whyWrong: ww, whyRight: wr)
        }
        let c = (j["corrected"] as? String ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        return GrammarAIResult(good: (j["good"] as? Bool ?? false) && pts.isEmpty, corrected: c.isEmpty ? text : c, points: pts)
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
    @FocusState private var focused: Bool

    private var ready: Bool { on && Gemini.ready(apple: source == 1, key: key) }
    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("華語語法檢查：AI 會仔細看你寫的句子，把錯的地方劃掉、補上對的，再說明為什麼。"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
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
                            // your text, what's wrong crossed out in red and what's right put in, in green
                            Text(GrammarDiff.marked(text, ai.corrected)).scaledFont(20).lineSpacing(6)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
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
    }

    /// one correction: what was written and what's right, why it was wrong and why this is right
    private func aiCard(_ n: Int, _ p: GrammarAIResult.Point) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(n)").ffFont(.caption, .bold).foregroundStyle(T.correctInk)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(T.correctFill))
                    .overlay(Circle().stroke(T.correctEdge, lineWidth: 1))
                if !p.wrong.isEmpty {
                    Text(p.wrong).strikethrough(color: T.wrongInk).foregroundStyle(T.wrongInk)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(T.wrongFill))
                }
                Image(systemName: "arrow.right").ffFont(.caption).foregroundStyle(T.muted)
                Text(p.right.isEmpty ? tr("（拿掉）") : p.right).foregroundStyle(T.correctInk)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6).fill(T.correctFill))
                Spacer(minLength: 0)
            }
            .scaledFont(18)
            if !p.whyWrong.isEmpty {
                whyLine(tr("為什麼不對"), p.whyWrong, T.wrongInk)
            }
            if !p.whyRight.isEmpty {
                whyLine(tr("為什麼這樣才對"), p.whyRight, T.correctInk)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.correctEdge.opacity(0.5), lineWidth: 1))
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

    private func check() {
        let t = text
        focused = false
        aiBusy = true; aiError = nil
        Task {
            do {
                let r = try await Gemini.grammar(t)
                ai = r; aiFor = t
            } catch {
                aiError = Gemini.message(error)
            }
            aiBusy = false
        }
    }
}

// MARK: - your text against the corrected one

enum GrammarDiff {
    /// your text with what the corrected one takes away crossed out in red, and what it puts in, in green: the
    /// characters both have, in the same order, are kept as they are (the longest such run)
    static func marked(_ a0: String, _ b0: String) -> AttributedString {
        let a = Array(a0), b = Array(b0)
        var out = AttributedString()
        func piece(_ s: [Character], _ kind: Int) {
            guard !s.isEmpty else { return }
            var p = AttributedString(String(s))
            switch kind {
            case 1:
                p.foregroundColor = T.wrongInk
                p.backgroundColor = T.wrongFill
                p.strikethroughStyle = Text.LineStyle(pattern: .solid, color: T.wrongInk)
            case 2:
                p.foregroundColor = T.correctInk
                p.backgroundColor = T.correctFill
                p.inlinePresentationIntent = .stronglyEmphasized
            default:
                p.foregroundColor = T.glyph
            }
            out += p
        }
        // (too long to compare: all of yours crossed out, then the corrected one)
        guard a.count * b.count <= 4_000_000 else { piece(a, 1); piece(b, 2); return out }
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
        func flush() { piece(gone, 1); piece(new, 2); gone = []; new = [] }
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                if !gone.isEmpty || !new.isEmpty { piece(same, 0); same = []; flush() }
                same.append(a[i]); i += 1; j += 1
            } else {
                if !same.isEmpty { piece(same, 0); same = [] }
                if j < m, i == n || L[i][j + 1] >= L[i + 1][j] { new.append(b[j]); j += 1 } else { gone.append(a[i]); i += 1 }
            }
        }
        piece(same, 0); flush()
        return out
    }
}
