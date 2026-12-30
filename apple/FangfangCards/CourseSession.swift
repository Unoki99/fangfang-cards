import SwiftUI

// MARK: - 語法課程's exercises: fill in the structure (choose it, or type it), put a sentence in order, tell the right
// sentence from the wrong one

struct CourseRun: Identifiable {
    enum Kind { case lesson, review, test }
    let id = UUID()
    let kind: Kind
    let points: [CoursePoint]
}

struct CourseQuestion: Identifiable {
    enum Kind {
        /// the text around the blanks, what goes in them, the choices (the parts joined with …)
        case fill(around: [String], blanks: [String], options: [String])
        case order(first: String, pieces: [String], right: [String])
        case judge(options: [String], right: String, why: String)
    }
    let id = UUID()
    let point: CoursePoint
    var kind: Kind
    let full: String
    let en: String
    /// typed, not chosen
    var typed = false
    /// asked again after a mistake: practice only, it changes nothing
    var again = false
    /// from the dictionary (its reading comes with it)
    var source: ZhEx?

    static func fill(_ p: CoursePoint, _ f: CoursePoint.Fill, typed: Bool = false) -> CourseQuestion {
        let c = CoursePoint.cut(f.text)
        let short = c.blanks.count == 1 && c.blanks[0].count <= 4
        return .init(point: p, kind: .fill(around: c.around, blanks: c.blanks, options: (f.wrong + [c.blanks.joined(separator: "…")]).shuffled()),
                     full: CoursePoint.plain(f.text), en: f.en, typed: typed && short)
    }
    static func order(_ p: CoursePoint, _ o: CoursePoint.Order) -> CourseQuestion {
        let full = o.pieces.joined()
        var rest = Array(o.pieces.dropFirst())
        for _ in 0..<6 where rest == Array(o.pieces.dropFirst()) { rest.shuffle() }
        return .init(point: p, kind: .order(first: o.pieces.first ?? "", pieces: rest, right: [full] + o.also), full: full, en: o.en)
    }
    static func judge(_ p: CoursePoint, _ x: CoursePoint.Pair) -> CourseQuestion {
        .init(point: p, kind: .judge(options: [x.wrong, x.right].shuffled(), right: x.right, why: UILang.english ? x.en : x.zh),
              full: x.right, en: "")
    }
    /// a dictionary sentence with the structure's parts taken out. (Only a structure of two parts or more: its wrong
    /// choices are wrong in any sentence; one word's might fit another sentence as well.)
    static func dictionary(_ p: CoursePoint, _ x: ZhEx) -> CourseQuestion? {
        guard p.pattern.parts.count > 1, let rs = p.pattern.match(x.h) else { return nil }
        let blanks = rs.map { String(x.h[$0]) }
        var around: [String] = [], from = x.h.startIndex
        for r in rs { around.append(String(x.h[from..<r.lowerBound])); from = r.upperBound }
        around.append(String(x.h[from...]))
        let answer = blanks.joined(separator: "…")
        let wrong = Set(p.fills.flatMap(\.wrong).filter { $0.components(separatedBy: "…").count == blanks.count && $0 != answer })
        guard wrong.count >= 3 else { return nil }
        return .init(point: p, kind: .fill(around: around, blanks: blanks, options: (Array(wrong.shuffled().prefix(3)) + [answer]).shuffled()),
                     full: x.h, en: "", source: x)
    }

    /// a point's own questions, shuffled so that the kinds take turns
    static func own(_ p: CoursePoint, typed: Bool) -> [CourseQuestion] {
        var fills = p.fills.shuffled().map { fill(p, $0, typed: typed) }
        var rest = (p.orders.map { order(p, $0) } + p.pairs.map { judge(p, $0) }).shuffled()
        var out: [CourseQuestion] = []
        while !fills.isEmpty || !rest.isEmpty {
            if !fills.isEmpty { out.append(fills.removeFirst()) }
            if !rest.isEmpty { out.append(rest.removeFirst()) }
        }
        return out
    }
}

struct CourseSessionView: View {
    let run: CourseRun
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [CourseQuestion] = []
    @State private var at = 0
    /// nil: not answered yet
    @State private var result: Bool?
    @State private var picked: String?
    @State private var typed = ""
    /// typed wrong: the choices, to try once more (right then: not a mistake, but nothing gained)
    @State private var chances = false
    @State private var placed: [Int] = []
    @State private var tally: [String: (right: Int, wrong: Int)] = [:]
    @State private var finished: [String: Bool] = [:]
    /// right only with the choices, after typing it wrong
    @State private var helped: Set<String> = []
    @State private var tapped: PracticeWord?
    @State private var shown: CoursePoint?
    @State private var retry: CourseRun?
    @FocusState private var focus: Bool

    private var done: Bool { !questions.isEmpty && at >= questions.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if done { summary } else if at < questions.count { question(questions[at]) }
                }
                .padding()
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .appBackground()
            .navigationTitle(done || questions.isEmpty ? tr("語法課程") : "\(at + 1)／\(questions.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("結束")) { dismiss() }.barTip("結束").keyboardShortcut(.cancelAction) } }
        }
        .practicePage(store, $tapped)
        .sheet(item: $shown) { p in NavigationStack { CoursePointView(point: p, practise: false) }.environmentObject(store).macTextSize() }
        .fullScreenCover(item: $retry, onDismiss: { dismiss() }) { CourseSessionView(run: $0).environmentObject(store) }
        .task { await begin() }
    }

    // ── the questions ──

    private func begin() async {
        guard questions.isEmpty else { return }
        var qs: [CourseQuestion] = []
        for p in run.points {
            let own = CourseQuestion.own(p, typed: run.kind != .lesson && store.courseState(p.id).level >= 2)
            qs += run.kind == .lesson ? own.prefix(6) : own.prefix(2)
        }
        // (a lesson's in their order; a review's and a test's mixed)
        questions = run.kind == .lesson ? qs : qs.shuffled()
        reset()
        // the dictionary's own sentences take their places when they've been found, in the questions still to come
        let paired = run.points.filter { $0.pattern.parts.count > 1 }
        guard !paired.isEmpty else { return }
        let found = await GrammarCourse.sentences(paired, store: store)
        for p in paired {
            guard finished[p.id] == nil, let x = found[p.id]?.prefix(8).randomElement(), let q = CourseQuestion.dictionary(p, x) else { continue }
            if run.kind == .lesson {
                if at < questions.count { questions.append(q) }
            } else if let i = questions.indices.last(where: { $0 > at && questions[$0].point == p && !questions[$0].again }) {
                questions[i] = q
            }
        }
    }

    private func reset() {
        result = nil; picked = nil; typed = ""; chances = false; placed = []
        if at < questions.count, questions[at].typed { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { focus = true } }
    }

    private func answer(_ ok: Bool) {
        guard result == nil, at < questions.count else { return }
        let q = questions[at]
        result = ok
        focus = false
        guard !q.again else { return }
        store.tally(correct: ok)
        if ok && chances { helped.insert(q.point.id) }
        var t = tally[q.point.id] ?? (0, 0)
        if ok { t.right += 1 } else { t.wrong += 1 }
        tally[q.point.id] = t
        // (a mistake: the same one comes back at the end, not in a test)
        if !ok && run.kind != .test {
            let r = CourseQuestion(point: q.point, kind: q.kind, full: q.full, en: q.en, typed: false, again: true, source: q.source)
            questions.append(r)
        }
    }

    private func next() {
        guard at < questions.count else { return }
        let p = questions[at].point
        at += 1
        settle(p)
        reset()
    }

    /// a point's last question answered: where it stands now
    private func settle(_ p: CoursePoint) {
        guard finished[p.id] == nil, let t = tally[p.id],
              !(at..<max(at, questions.count)).contains(where: { questions[$0].point == p && !questions[$0].again }) else { return }
        finished[p.id] = t.wrong == 0
        store.courseDone(p.id, right: t.right, wrong: t.wrong, test: run.kind == .test, helped: helped.contains(p.id))
    }

    // ── a question ──

    @ViewBuilder private func question(_ q: CourseQuestion) -> some View {
        Capsule().fill(T.muted.opacity(0.2)).frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(T.btnInk).frame(width: g.size.width * CGFloat(at) / CGFloat(max(1, questions.count)))
                }
            }
            .animation(.easeOut, value: at)
        // (in a lesson you know which one it is; in a review and a test that's part of the question)
        if run.kind == .lesson || result != nil {
            Text(q.point.title).ffFont(.subheadline, .semibold).foregroundStyle(T.muted)
        }
        switch q.kind {
        case let .fill(around, blanks, options): fill(q, around, blanks, options)
        case let .order(first, pieces, right): order(q, first, pieces, right)
        case let .judge(options, right, _): judge(options, right)
        }
        if result != nil { after(q) }
    }

    private func prompt(_ s: String) -> some View { Text(s).ffFont(.subheadline).foregroundStyle(T.muted) }

    @ViewBuilder private func fill(_ q: CourseQuestion, _ around: [String], _ blanks: [String], _ options: [String]) -> some View {
        let typing = q.typed && !chances
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                prompt(typing ? tr("打出空格的詞") : tr("選出空格的詞"))
                sentence(around, blanks, open: result == nil).scaledFont(26).lineSpacing(8)
                if !q.en.isEmpty { Text(q.en).ffFont(.subheadline).foregroundStyle(T.muted) }
            }
        }
        if typing {
            HStack(spacing: 10) {
                TextField(tr("\(blanks[0].count) 個字"), text: $typed)
                    .scaledFont(22)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focus)
                    .submitLabel(.done)
                    .onSubmit { check(blanks[0]) }
                    .disabled(result != nil)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(T.fn))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(T.fnEdge, lineWidth: 1))
                if result == nil {
                    Button(tr("對答案")) { check(blanks[0]) }.tip("對答案").prominentButton()
                        .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        } else {
            choices(options, right: blanks.joined(separator: "…"), columns: 2)
        }
    }

    /// typed: right, or the choices to try once more
    private func check(_ right: String) {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, result == nil else { return }
        if t == right { answer(true) } else { focus = false; withAnimation { chances = true } }
    }

    private func sentence(_ around: [String], _ blanks: [String], open: Bool) -> Text {
        var a = AttributedString()
        for i in around.indices {
            var t = AttributedString(around[i]); t.foregroundColor = T.glyph
            a += t
            guard i < blanks.count else { continue }
            var b = AttributedString(open ? " ＿＿ " : blanks[i])
            b.foregroundColor = open ? T.muted : T.correctInk
            b.inlinePresentationIntent = .stronglyEmphasized
            a += b
        }
        return Text(a)
    }

    private func choices(_ options: [String], right: String, columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
            ForEach(options, id: \.self) { o in
                let good = result != nil && o == right, bad = result != nil && o == picked && o != right
                Button {
                    guard result == nil else { return }
                    picked = o
                    answer(o == right)
                } label: {
                    Text(o).scaledFont(20, weight: .medium).foregroundStyle(T.glyph).multilineTextAlignment(.center)
                        .answerOption(done: result != nil, good: good, bad: bad)
                }.tip("#選項")
                .buttonStyle(.fangPlain)
            }
        }
    }

    @ViewBuilder private func judge(_ options: [String], _ right: String) -> some View {
        prompt(tr("哪一句對？"))
        choices(options, right: right, columns: 1)
    }

    @ViewBuilder private func order(_ q: CourseQuestion, _ first: String, _ pieces: [String], _ right: [String]) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                prompt(tr("排成句子"))
                Text(q.en).ffFont(.body).foregroundStyle(T.glyph)
            }
        }
        FlowLayout(spacing: 8) {
            Text(first).scaledFont(20).foregroundStyle(T.muted).padding(.horizontal, 14).padding(.vertical, 10)
            ForEach(placed, id: \.self) { i in
                piece(pieces[i], ink: result == nil ? T.glyph : AnswerShine.colour(result == true)) { placed.removeAll { $0 == i } }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(T.fnEdge, lineWidth: 1))
        if result == nil {
            FlowLayout(spacing: 8) {
                ForEach(pieces.indices.filter { !placed.contains($0) }, id: \.self) { i in
                    piece(pieces[i], ink: T.btnInk) {
                        placed.append(i)
                        if placed.count == pieces.count { answer(right.contains(first + placed.map { pieces[$0] }.joined())) }
                    }
                }
            }
        }
    }

    private func piece(_ s: String, ink: Color, _ act: @escaping () -> Void) -> some View {
        Button { if result == nil { act() } } label: {
            Text(s).scaledFont(20).foregroundStyle(ink).padding(.horizontal, 6).padding(.vertical, 3)
        }.tip("#句子的一塊")
        .softButton()
    }

    // ── after the answer ──

    @ViewBuilder private func after(_ q: CourseQuestion) -> some View {
        let ok = result == true
        ShineBox(colour: AnswerShine.colour(ok)) {
            VStack(alignment: .leading, spacing: 10) {
                Label(ok ? tr("答對了") : tr("答錯了"), systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .ffFont(.headline).foregroundStyle(AnswerShine.colour(ok))
                // (its words open their entries)
                if let d = store.zh { ZhExampleBlock(dict: d, ex: q.source ?? ZhEx(h: q.full, src: "", code: "")) }
                else { Text(q.full).scaledFont(20).foregroundStyle(T.glyph) }
                if case let .judge(_, _, why) = q.kind { Text(why).ffFont(.subheadline).foregroundStyle(T.glyph) }
                else if !ok { Text(q.point.why).ffFont(.subheadline).foregroundStyle(T.glyph) }
            }
        }
        HStack(spacing: 12) {
            Button(tr("看說明")) { shown = q.point }.tip("看說明").softButton()
            Spacer()
            Button(tr("下一題")) { next() }.tip("下一題").prominentButton().keyboardShortcut(.defaultAction)
        }
    }

    private var summary: some View {
        let right = tally.values.reduce(0) { $0 + $1.right }, all = tally.values.reduce(0) { $0 + $1.right + $1.wrong }
        let missed = run.points.filter { finished[$0.id] == false }
        return VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 6) {
                Text("\(right)／\(all)").font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(T.btnInk).monospacedDigit()
                Text(tr("答對")).ffFont(.subheadline).foregroundStyle(T.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            VStack(spacing: 0) {
                ForEach(run.points) { p in
                    Button { shown = p } label: {
                        HStack(spacing: 12) {
                            Image(systemName: finished[p.id] == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(AnswerShine.colour(finished[p.id] == true))
                            Text(p.title).ffFont(.body).foregroundStyle(T.glyph).multilineTextAlignment(.leading)
                            Spacer()
                            CourseDots(state: store.courseState(p.id))
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }.tip("看說明")
                    .buttonStyle(.fangPlain)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
            HStack(spacing: 12) {
                if !missed.isEmpty {
                    Button(tr("再練錯的")) { retry = CourseRun(kind: .lesson, points: missed) }.tip("再練錯的").softButton()
                }
                Spacer()
                Button(tr("完成")) { dismiss() }.tip("完成").prominentButton().keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// how far a point is: three dots to 熟悉, then a check
struct CourseDots: View {
    let state: CourseState
    var body: some View {
        if state.known {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(T.knownInk).accessibilityLabel(tr("熟悉"))
        } else {
            HStack(spacing: 4) {
                ForEach(0..<GrammarCourse.knownLevel, id: \.self) { i in
                    Circle().fill(i < state.level ? T.unknownInk : T.muted.opacity(0.25)).frame(width: 7, height: 7)
                }
            }
            .accessibilityLabel("\(state.level)／\(GrammarCourse.knownLevel)")
        }
    }
}
