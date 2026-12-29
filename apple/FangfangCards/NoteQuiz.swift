import SwiftUI
import UIKit

// MARK: - 考考你: a test on what a note says
//
// The AI writes questions from the note (a few for each part: the diagram's parts, or the note's headings), each with
// its choices and why the answer is right. Answered one at a time; at the end, how well each part was known, kept
// with the note: the diagram's parts get a dot in that colour, and the next test can ask about the weak parts only.

struct NoteQuestion: Identifiable {
    let id = UUID()
    /// the part it's about (a part's id, or a heading's text)
    let part: String
    let q: String
    /// the choices, shuffled; which one is right
    let options: [String]
    let answer: Int
    let why: String
}

enum NoteQuiz {
    /// a note has enough written in it to be tested on
    static func canTest(_ n: Note) -> Bool {
        n.blocks.reduce(0) { $0 + $1.plain.count + $1.trans.count } >= 120
    }

    /// a part of a note: its key (a diagram part's id, or a heading's text), its title, what it says
    struct Part { var key: String; var title: String; var text: String }

    /// the note's parts, in order
    static func parts(_ n: Note) -> [Part] {
        var out: [Part] = []
        var cur = Part(key: "", title: n.title, text: "")
        func flush() { if !cur.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !cur.key.isEmpty { out.append(cur) } }
        for b in n.blocks {
            switch b.kind {
            case .heading where !(b.key.isEmpty && !n.tree.isEmpty):
                flush()
                cur = Part(key: b.key.isEmpty ? b.text : b.key, title: b.text, text: "")
            case .meaning:
                cur.text += "\(b.word): \(b.text)\n"
            default:
                if !b.plain.isEmpty { cur.text += b.plain + "\n" }
                if !b.trans.isEmpty { cur.text += "(" + b.trans + ")\n" }
                for e in b.examples { cur.text += e.text + (e.trans.isEmpty ? "" : " — " + e.trans) + "\n" }
            }
        }
        flush()
        return out
    }

    /// questions for the note (only: the parts asked about, when testing the weak ones again)
    static func make(_ n: Note, only: Set<String> = []) async throws -> [NoteQuestion] {
        let ps = parts(n).filter { only.isEmpty || only.contains($0.key) }
        let body = ps.map { "[part \($0.key)] \($0.title)\n\($0.text)" }.joined(separator: "\n")
        let count = min(14, max(4, ps.count * 2))
        let prompt = """
        Write a test of \(count) multiple-choice questions on these study notes, to check whether someone has learnt them.
        Cover every part (the [part …] markers) — more questions for the parts with more in them. Ask about understanding:
        what things mean, why, how they connect, what follows; not trivia about wording. Each question has 4 choices
        (or 2: "True" / "False" in the notes' language), exactly one right, the wrong ones believable but clearly wrong
        by the notes. Put the RIGHT choice FIRST in "options" (it gets shuffled later), and copy it into "answer" too.
        Write the questions in the same language as the notes.
        Answer with JSON: {"questions": [{"part": "<the part's key, exactly as in its marker>", "q": "...",
          "options": ["<the right choice>", "<wrong>", "<wrong>", "<wrong>"], "answer": "<the right choice, word for word>",
          "why": "one or two sentences on why it's right"}]}
        Notes titled "\(n.title)":
        \(body)
        """
        let j = try await Gemini.ask(prompt, think: true)
        let keys = Set(ps.map(\.key))
        var out: [NoteQuestion] = []
        for o in j["questions"] as? [[String: Any]] ?? [] {
            guard let q = o["q"] as? String, let opts = o["options"] as? [String], opts.count >= 2 else { continue }
            // which is right: the answer's text when it's one of the choices (an index the AI gives is often
            // counted wrong), else the first choice, where it was asked to put the right one
            let said = (o["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let a = said.flatMap { s in opts.firstIndex { $0.trimmingCharacters(in: .whitespacesAndNewlines) == s } } ?? 0
            var part = (o["part"] as? String) ?? (o["part"].map { "\($0)" } ?? "")
            if !keys.contains(part) { part = ps.first?.key ?? "" }
            // (the choices shuffled here: an AI likes to put the right one first)
            let order = Array(opts.indices).shuffled()
            out.append(NoteQuestion(part: part, q: q, options: order.map { opts[$0] }, answer: order.firstIndex(of: a) ?? 0,
                                    why: o["why"] as? String ?? ""))
        }
        guard !out.isEmpty else { throw Gemini.Failure.empty }
        return Array(out.prefix(count))
    }

    /// how well each part was known (right / asked); a part with parts under it: theirs counted in
    static func scores(_ qs: [NoteQuestion], picked: [UUID: Int], tree: [NoteTopic]) -> [String: Double] {
        var right: [String: Int] = [:], asked: [String: Int] = [:]
        for q in qs {
            asked[q.part, default: 0] += 1
            if picked[q.id] == q.answer { right[q.part, default: 0] += 1 }
        }
        func sum(_ t: NoteTopic) -> (Int, Int) {
            var r = right[t.id] ?? 0, a = asked[t.id] ?? 0
            for c in t.children { let (cr, ca) = sum(c); r += cr; a += ca }
            if a > 0 { right[t.id] = r; asked[t.id] = a }
            return (r, a)
        }
        for t in tree { _ = sum(t) }
        var out: [String: Double] = [:]
        for (k, a) in asked where a > 0 { out[k] = Double(right[k] ?? 0) / Double(a) }
        return out
    }
}

/// in a note: the test's card (what it is; the last result)
struct NoteQuizCard: View {
    let note: Note
    let onStart: () -> Void

    var body: some View {
        Button(action: onStart) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(T.btn.opacity(0.9))
                    if let s = overall {
                        Circle().trim(from: 0, to: s).stroke(NoteTreeView.scoreTint(s), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(3)
                        Text("\(Int((s * 100).rounded()))").font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(T.btnInk)
                    } else {
                        Image(systemName: "checklist").font(.system(size: 20, weight: .semibold)).foregroundStyle(T.btnInk)
                    }
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("考考你")).ffFont(.headline).foregroundStyle(T.glyph)
                    if let t = note.tested, let s = overall {
                        Text(tr("上次 \(Int((s * 100).rounded()))%・\(t.formatted(.relative(presentation: .named)))"))
                            .ffFont(.caption).foregroundStyle(T.muted)
                    } else {
                        Text(tr("AI 依筆記出題")).ffFont(.caption).foregroundStyle(T.muted)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").ffFont(.subheadline, .semibold).foregroundStyle(T.muted)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge.opacity(0.6), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }.tip("考考你")
        .buttonStyle(.fangPlain)
    }

    /// the last test's result over the whole note (the main parts', or every part's)
    private var overall: Double? {
        guard note.tested != nil, !note.scores.isEmpty else { return nil }
        let top = note.tree.map(\.id).compactMap { note.scores[$0] }
        let vs = top.isEmpty ? Array(note.scores.values) : top
        return vs.reduce(0, +) / Double(vs.count)
    }
}

/// the test: questions one at a time; the result at the end
struct NoteQuizView: View {
    let noteID: UUID
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var notes = Notes.shared
    @State private var questions: [NoteQuestion] = []
    @State private var picked: [UUID: Int] = [:]
    @State private var i = 0
    @State private var loading = false
    @State private var failed: String?
    @State private var done = false
    @State private var result: [String: Double] = [:]
    /// testing again: only these parts
    @State private var only: Set<String> = []
    /// first: which parts to be tested on (all, to start with)
    @State private var choosing = true
    @State private var chosen: Set<String> = []

    private var note: Note? { notes.note(noteID) }

    var body: some View {
        NavigationStack {
            ZStack {
                if choosing { chooseView }
                else if loading { loadingView }
                else if let failed { failView(failed) }
                else if done { resultView }
                else if i < questions.count { questionView(questions[i]).id(questions[i].id) }
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.86), value: i)
            .animation(.spring(response: 0.5, dampingFraction: 0.86), value: done)
            .animation(.snappy, value: loading)
            .animation(.spring(response: 0.5, dampingFraction: 0.86), value: choosing)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .appBackground()
            .navigationTitle(tr("考考你"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(done ? tr("完成") : tr("結束")) { dismiss() }.barTip("完成") } }
        }
        .onAppear { if chosen.isEmpty, let n = note { chosen = Set(NoteQuiz.parts(n).map(\.key)) } }
    }

    private func load() async {
        guard let n = note else { return }
        if !Gemini.on {
            failed = tr("請先開啟 AI 功能（設定 → 詞典）")
            return
        }
        withAnimation { loading = true; failed = nil; done = false; i = 0; picked = [:] }
        do {
            let qs = try await NoteQuiz.make(n, only: only)
            withAnimation { questions = qs; loading = false }
        } catch {
            withAnimation { loading = false; failed = Gemini.message(error) }
        }
    }

    // MARK: which parts

    /// the parts to choose from: (key, title, number, how deep, the keys under it); the diagram's parts as a tree,
    /// or the headings in a row
    struct Choice { let key: String; let title: String; let number: String; let depth: Int; let under: [String] }

    private var choices: [Choice] {
        guard let n = note else { return [] }
        let have = Set(NoteQuiz.parts(n).map(\.key))
        if !n.tree.isEmpty {
            let nums = NoteTreeView.numbers(n.tree)
            var out: [Choice] = []
            func walk(_ ts: [NoteTopic], _ d: Int) {
                for t in ts {
                    let under = t.all.map(\.id).filter { have.contains($0) }
                    if !under.isEmpty { out.append(Choice(key: t.id, title: t.title, number: nums[t.id] ?? "", depth: d, under: under)) }
                    walk(t.children, d + 1)
                }
            }
            walk(n.tree, 0)
            return out
        }
        return NoteQuiz.parts(n).map { Choice(key: $0.key, title: $0.key.isEmpty ? tr("開頭") : $0.title, number: "", depth: 0, under: [$0.key]) }
    }

    private var chooseView: some View {
        let cs = choices
        let all = Set(cs.flatMap(\.under))
        let weak = Set((note?.scores ?? [:]).filter { $0.value < 0.8 }.map { $0.key }).intersection(all)
        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("選擇範圍")).ffFont(.title3, .bold).foregroundStyle(T.glyph)
                Text(tr("包含下層的部分")).ffFont(.subheadline).foregroundStyle(T.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FitRow(spacing: 8) {
                quick(tr("全選")) { chosen = all }
                quick(tr("全不選")) { chosen = [] }
                if !weak.isEmpty { quick(tr("不熟的")) { chosen = weak } }
                Spacer()
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(cs, id: \.key) { c in choiceRow(c) }
                }
                .padding(.vertical, 2)
            }
            Button {
                only = chosen == all ? [] : chosen
                withAnimation { choosing = false }
                Task { await load() }
            } label: {
                Text(chosen.isEmpty ? tr("請選擇部分") : (chosen == all ? tr("考全部") : tr("開始測驗")))
                    .ffFont(.body, .semibold).frame(maxWidth: .infinity)
            }.tip("請選擇部分")
            .prominentButton()
            .disabled(chosen.isEmpty)
        }
        .transition(.opacity)
    }

    private func choiceRow(_ c: Choice) -> some View {
        let on = Set(c.under).isSubset(of: chosen)
        let some = !on && !Set(c.under).isDisjoint(with: chosen)
        let tint = c.number.isEmpty ? T.blueInk : NoteTreeView.tint(c.number)
        return Button {
            withAnimation(.snappy) {
                if on { chosen.subtract(c.under) } else { chosen.formUnion(c.under) }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : (some ? "minus.circle.fill" : "circle"))
                    .font(.system(size: 20)).foregroundStyle(on || some ? tint : T.muted.opacity(0.6))
                if !c.number.isEmpty {
                    Text(c.number).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(tint).monospacedDigit()
                }
                Text(c.title).ffFont(c.depth == 0 ? .body : .subheadline, c.depth == 0 ? .semibold : nil)
                    .foregroundStyle(T.glyph).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if let s = note?.scores[c.key] {
                    Text("\(Int((s * 100).rounded()))%").ffFont(.caption, .bold).monospacedDigit()
                        .foregroundStyle(NoteTreeView.scoreTint(s))
                }
            }
            .padding(.vertical, 9).padding(.horizontal, 12)
            .padding(.leading, CGFloat(c.depth) * 22)
            .background(RoundedRectangle(cornerRadius: 12).fill(on ? tint.opacity(0.12) : T.fn.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? tint.opacity(0.5) : T.fnEdge.opacity(0.5), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }.tip("#考試範圍")
        .buttonStyle(.fangPlain)
    }

    private func quick(_ t: String, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { act() } } label: { Text(t).ffFont(.caption, .semibold) }.tip(t)
            .softButton()
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(tr("出題中…")).ffFont(.headline).foregroundStyle(T.glyph)
            Text(tr("出題中…")).ffFont(.subheadline).foregroundStyle(T.muted)
                .multilineTextAlignment(.center)
        }
        .transition(.opacity)
    }

    private func failView(_ m: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.bubble").font(.system(size: 34)).foregroundStyle(T.muted)
            Text(m).ffFont(.subheadline).foregroundStyle(T.muted).multilineTextAlignment(.center)
            Button(tr("再試一次")) { Task { await load() } }.tip("再試一次").softButton()
        }
        .transition(.opacity)
    }

    // MARK: one question

    private func questionView(_ q: NoteQuestion) -> some View {
        let chosen = picked[q.id]
        let partTitle = title(of: q.part)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // where you are
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("第 \(i + 1)／\(questions.count) 題")).ffFont(.caption, .semibold).foregroundStyle(T.muted)
                        Spacer()
                        let right = questions.prefix(i + (chosen == nil ? 0 : 1)).filter { picked[$0.id] == $0.answer }.count
                        Text(tr("答對 \(right)")).ffFont(.caption, .semibold).foregroundStyle(T.greenInk)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(T.fn)
                            Capsule().fill(T.btn)
                                .frame(width: g.size.width * CGFloat(i + (chosen == nil ? 0 : 1)) / CGFloat(max(1, questions.count)))
                        }
                    }
                    .frame(height: 6)
                    .animation(.spring(response: 0.5, dampingFraction: 0.85), value: chosen)
                }
                if let partTitle {
                    Text(partTitle).ffFont(.caption, .bold).foregroundStyle(partTint(q.part))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(partTint(q.part).opacity(0.15)))
                }
                Text(q.q).scaledFont(21, weight: .semibold).foregroundStyle(T.glyph)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    ForEach(q.options.indices, id: \.self) { o in option(q, o, chosen: chosen) }
                }
                if let chosen {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(chosen == q.answer ? tr("答對了") : tr("不對"),
                              systemImage: chosen == q.answer ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .ffFont(.headline).foregroundStyle(chosen == q.answer ? T.greenInk : T.wrongInk)
                        if !q.why.isEmpty { Text(q.why).ffFont(.subheadline).foregroundStyle(T.glyph) }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    Button {
                        if i + 1 < questions.count { i += 1 } else { finish() }
                    } label: {
                        Text(i + 1 < questions.count ? tr("下一題") : tr("看結果")).ffFont(.body, .semibold).frame(maxWidth: .infinity)
                    }.tip("下一題")
                    .prominentButton()
                    .keyboardShortcut(.defaultAction)
                    .transition(.opacity)
                }
            }
            .padding(.vertical, 8)
        }
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)))
    }

    private func option(_ q: NoteQuestion, _ o: Int, chosen: Int?) -> some View {
        let answered = chosen != nil
        let isRight = o == q.answer, isMine = o == chosen
        let fill: Color = !answered ? T.fn.opacity(0.8) : (isRight ? T.greenInk.opacity(0.22) : (isMine ? T.wrongInk.opacity(0.22) : T.fn.opacity(0.5)))
        let edge: Color = !answered ? T.fnEdge : (isRight ? T.greenInk : (isMine ? T.wrongInk : T.fnEdge.opacity(0.4)))
        return Button {
            guard !answered else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { picked[q.id] = o }
            #if os(iOS)
            UINotificationFeedbackGenerator().notificationOccurred(o == q.answer ? .success : .error)
            #endif
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(["A", "B", "C", "D", "E", "F"][min(o, 5)])
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(answered && (isRight || isMine) ? edge : T.muted)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(T.fn))
                Text(q.options[o]).ffFont(.body).foregroundStyle(answered && !isRight && !isMine ? T.muted : T.glyph)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if answered && (isRight || isMine) {
                    Image(systemName: isRight ? "checkmark" : "xmark").ffFont(.subheadline, .bold).foregroundStyle(edge)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(edge, lineWidth: answered && (isRight || isMine) ? 1.6 : 1))
            .scaleEffect(answered && isMine && !isRight ? 0.98 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }.tip("#答案")
        .buttonStyle(.fangPlain)
        .disabled(answered)
    }

    // MARK: the result

    private func finish() {
        guard var n = note else { return }
        let s = NoteQuiz.scores(questions, picked: picked, tree: n.tree)
        result = s
        // (kept with the note: a part tested again only now keeps its new score, the others theirs)
        for (k, v) in s { n.scores[k] = v }
        n.tested = Date()
        notes.update(n)
        withAnimation { done = true }
    }

    private var resultView: some View {
        let right = questions.filter { picked[$0.id] == $0.answer }.count
        let total = max(1, questions.count)
        let frac = Double(right) / Double(total)
        let parts = (note.map { NoteQuiz.parts($0) } ?? []).filter { result[$0.key] != nil }
        let weak = Set(parts.filter { (result[$0.key] ?? 1) < 0.8 }.map(\.key))
        return ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    Circle().stroke(T.fn, lineWidth: 12)
                    Circle().trim(from: 0, to: frac)
                        .stroke(NoteTreeView.scoreTint(frac), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("\(Int((frac * 100).rounded()))%").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(T.glyph)
                        Text(tr("\(right) / \(total) 題")).ffFont(.caption).foregroundStyle(T.muted)
                    }
                }
                .frame(width: 150, height: 150)
                .padding(.top, 8)
                Text(frac >= 0.8 ? tr("記得很清楚！") : (frac >= 0.5 ? tr("請複習紅色與黃色部分") : tr("請重讀紅色部分")))
                    .ffFont(.headline).foregroundStyle(T.glyph).multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("各部分")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                    ForEach(parts, id: \.key) { p in
                        let v = result[p.key] ?? 0
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(p.title).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph).lineLimit(2)
                                Spacer()
                                Text("\(Int((v * 100).rounded()))%").ffFont(.subheadline, .bold).monospacedDigit()
                                    .foregroundStyle(NoteTreeView.scoreTint(v))
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(T.fn)
                                    Capsule().fill(NoteTreeView.scoreTint(v)).frame(width: max(6, g.size.width * v))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.55)))
                FitRow(spacing: 10) {
                    if !weak.isEmpty {
                        Button {
                            only = weak
                            Task { await load() }
                        } label: { Label(tr("重考較弱的部分"), systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity) }.tip("重考較弱的部分")
                        .prominentButton()
                    }
                    Button {
                        withAnimation { done = false; choosing = true }
                    } label: { Label(tr("選部分再考"), systemImage: "checklist").frame(maxWidth: .infinity) }.tip("選部分再考")
                    .softButton()
                }
            }
            .padding(.vertical, 8)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    // MARK: a part's name and colour

    private func title(of part: String) -> String? {
        guard let n = note else { return nil }
        if let t = n.tree.flatMap(\.all).first(where: { $0.id == part }) { return t.title }
        return n.blocks.contains { $0.kind == .heading && $0.text == part } ? part : nil
    }
    private func partTint(_ part: String) -> Color {
        guard let n = note, let num = NoteTreeView.numbers(n.tree)[part] else { return T.blueInk }
        return NoteTreeView.tint(num)
    }
}
