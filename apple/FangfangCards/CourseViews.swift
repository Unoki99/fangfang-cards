import SwiftUI

// MARK: - 語法課程: the course (from 不熟), a point's page, and the points in 不熟 and 認識

/// a level's colour, the same as the word lists' levels
private func cefrColour(_ level: Int) -> Color { levelColor(level + 1) }

struct LevelTag: View {
    let level: Int
    var body: some View {
        Text(GrammarCourse.levels[min(max(level, 0), 5)])
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .foregroundStyle(T.glyph)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(cefrColour(level).opacity(0.28)))
            .overlay(Capsule().stroke(cefrColour(level), lineWidth: 1.5))
    }
}

struct CourseView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var run: CourseRun?
    @State private var ultimate = false
    /// the units folded open (the one you're at, to begin with)
    @State private var open: Set<Int> = []
    @State private var placed = false
    /// the unit just marked, and what its points were: 復原
    @State private var undo: (unit: Int, before: [String: [Double]])?

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HelpNote(tr("從 A1 到 C2 一步一步學語法。每個語法點先看說明再練習，之後按時複習；過了兩次複習就到「認識」。已經會的單元，直接按「測驗」：全部答對的語法點馬上算認識。"))
                            .ffFont(.footnote).foregroundStyle(T.muted)
                        overview
                        actions
                        if store.lang == 1 {
                            Button { ultimate = true } label: {
                                Label(tr("終極測驗（\(store.ultimateDone)／\(Ultimate.all.count)）"), systemImage: "trophy").frame(maxWidth: .infinity)
                            }.tip("#終極測驗")
                            .softButton()
                        }
                        ForEach(GrammarCourse.units(store.lang)) { u in unit(u).id(u.id) }
                    }
                    .padding()
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .onAppear {
                    guard !placed else { return }
                    placed = true
                    if let n = store.courseNext?.unit {
                        open = [n]
                        if n > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { reader.scrollTo(n, anchor: .center) } } }
                    }
                }
            }
            .appBackground()
            .navigationTitle(tr("語法課程"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
            .navigationDestination(for: CoursePoint.self) { CoursePointView(point: $0) }
        }
        .fullScreenCover(item: $run) { CourseSessionView(run: $0).environmentObject(store) }
        .fullScreenCover(isPresented: $ultimate) { UltimateView().environmentObject(store) }
    }

    /// the six levels side by side, each as full as you know its points
    private var overview: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<6, id: \.self) { l in
                let ps = GrammarCourse.points(store.lang).filter { $0.level == l }
                let k = ps.filter { store.courseState($0.id).known }.count
                VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(cefrColour(l).opacity(0.22), lineWidth: 5)
                        Circle().trim(from: 0, to: CGFloat(k) / CGFloat(max(1, ps.count)))
                            .stroke(cefrColour(l), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(GrammarCourse.levels[l]).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(T.glyph)
                    }
                    .frame(width: 44, height: 44)
                    Text("\(k)／\(ps.count)").ffFont(.caption2, mono: true).foregroundStyle(T.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 22).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(T.fnEdge, lineWidth: 1))
    }

    private var actions: some View {
        let due = store.courseDue
        return HStack(spacing: 12) {
            if let p = store.courseNext {
                NavigationLink(value: p) {
                    Label(store.courseLearning.isEmpty && store.courseKnown.isEmpty ? tr("開始") : tr("繼續"), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }.tip("#繼續課程")
                .prominentButton()
            }
            Button { run = CourseRun(kind: .review, points: Array(due.prefix(12))) } label: {
                Label(tr("複習 \(due.count)"), systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity)
            }.tip("#複習語法")
            .softButton()
            .disabled(due.isEmpty)
        }
    }

    private func unit(_ u: CourseUnit) -> some View {
        let known = u.points.filter { store.courseState($0.id).known }.count
        let isOpen = open.contains(u.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { if isOpen { open.remove(u.id) } else { open.insert(u.id) } }
            } label: {
                HStack(spacing: 10) {
                    LevelTag(level: u.level)
                    Text(u.title).ffFont(.headline).foregroundStyle(T.glyph).multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    if known == u.points.count { Image(systemName: "checkmark.seal.fill").foregroundStyle(T.knownInk) }
                    else { Text("\(known)／\(u.points.count)").ffFont(.subheadline, mono: true).foregroundStyle(T.muted) }
                    Image(systemName: "chevron.down").ffFont(.caption).foregroundStyle(T.muted).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }.tip("#課程單元")
            .buttonStyle(.fangPlain)
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(u.points) { p in row(p, last: p == u.points.last) }
                }
                marking(u, all: known == u.points.count).padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 22).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(isOpen ? cefrColour(u.level).opacity(0.7) : T.fnEdge, lineWidth: isOpen ? 1.5 : 1))
    }

    /// under a unit's points: all of them 認識 at once (and taken back), or its test
    private func marking(_ u: CourseUnit, all: Bool) -> some View {
        HStack(spacing: 12) {
            if let undo, undo.unit == u.id {
                Button {
                    withAnimation { store.restoreCourse(undo.before); self.undo = nil }
                } label: {
                    Label(tr("復原"), systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                }.tip("復原")
                .softButton()
            } else {
                Button {
                    withAnimation { undo = (u.id, store.setCourse(u.points, known: !all)) }
                } label: {
                    Label(all ? tr("全部移回不熟") : tr("全部標為認識"), systemImage: all ? "xmark" : "checkmark")
                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }.tip(all ? "全部移回不熟" : "#單元標為認識")
                .softButton()
            }
            if !all {
                Button {
                    undo = nil
                    run = CourseRun(kind: .test, points: u.points.filter { !store.courseState($0.id).known })
                } label: {
                    Label(tr("測驗"), systemImage: "checklist").frame(maxWidth: .infinity)
                }.tip("#單元測驗")
                .softButton()
            }
        }
    }

    /// a point on the track: its place on the line, its name, its dots
    private func row(_ p: CoursePoint, last: Bool) -> some View {
        let s = store.courseState(p.id)
        let next = store.courseNext == p
        return NavigationLink(value: p) {
            HStack(spacing: 12) {
                ZStack {
                    VStack(spacing: 0) {
                        Rectangle().fill(p.unitFirst ? .clear : T.muted.opacity(0.3)).frame(width: 2)
                        Rectangle().fill(last ? .clear : T.muted.opacity(0.3)).frame(width: 2)
                    }
                    Circle().fill(s.known ? cefrColour(p.level) : T.fn).frame(width: 18, height: 18)
                    Circle().stroke(s.tried || next ? cefrColour(p.level) : T.muted.opacity(0.5), lineWidth: 2).frame(width: 18, height: 18)
                    if s.tried && !s.known { Circle().fill(cefrColour(p.level)).frame(width: 8, height: 8) }
                }
                .frame(width: 22)
                Text(p.title).ffFont(.body, next ? .bold : nil).foregroundStyle(T.glyph).multilineTextAlignment(.leading)
                    .padding(.vertical, 12)
                Spacer(minLength: 6)
                if s.isDue { Image(systemName: "clock.arrow.circlepath").ffFont(.caption).foregroundStyle(T.rustInk) }
                if s.tried { CourseDots(state: s) }
                Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
            }
            .contentShape(Rectangle())
        }.tip("#課程語法點")
        .buttonStyle(.fangPlain)
    }
}

extension CoursePoint {
    var unitFirst: Bool {
        let us = GrammarCourse.units(lang)
        return us.indices.contains(unit) && us[unit].points.first == self
    }
}

/// a point: what it means and how it's made, sentences with it, the mistakes to avoid, and its practice
struct CoursePointView: View {
    let point: CoursePoint
    /// (opened from a practice: only to read)
    var practise = true
    /// opened over another page: a button to close it
    var close = false
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var run: CourseRun?
    @State private var found: [ZhEx] = []
    @State private var tapped: PracticeWord?

    var body: some View {
        let s = store.courseState(point.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    LevelTag(level: point.level)
                    Spacer()
                    if s.tried { CourseDots(state: s) }
                }
                Text(point.title).scaledFont(28, weight: .bold).foregroundStyle(T.glyph)
                CourseExplanation(point: point)
                section(tr("例句")) {
                    ForEach(point.fills.indices, id: \.self) { i in
                        sentence(ZhEx(h: CoursePoint.plain(point.fills[i].text), src: "", code: ""), point.fills[i].en)
                    }
                    ForEach(point.orders.indices, id: \.self) { i in
                        sentence(ZhEx(h: point.orders[i].pieces.joined(separator: point.space), src: "", code: ""), point.orders[i].en)
                    }
                    ForEach(point.more.indices, id: \.self) { i in
                        sentence(ZhEx(h: point.more[i].text, src: "", code: ""), point.more[i].en)
                    }
                }
                if !found.isEmpty {
                    section(tr("詞典例句")) {
                        ForEach(found.indices, id: \.self) { i in sentence(found[i], "") }
                    }
                }
                if !point.pairs.isEmpty {
                    section(tr("常見錯誤")) {
                        ForEach(point.pairs.indices, id: \.self) { i in mistake(point.pairs[i]) }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("語法"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !practise || close { ToolbarItem(placement: .cancellationAction) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .safeAreaInset(edge: .bottom) {
            if practise {
                HStack(spacing: 12) {
                    Button { store.setCourse(point.id, known: !s.known) } label: {
                        Label(s.known ? tr("不熟") : tr("認識"), systemImage: s.known ? "arrow.uturn.backward" : "checkmark")
                    }.tip(s.known ? "不熟" : "認識")
                    .softButton()
                    Button { run = CourseRun(kind: .lesson, points: [point]) } label: {
                        Label(tr("練習"), systemImage: "graduationcap.fill").frame(maxWidth: .infinity)
                    }.tip("#練習語法點")
                    .prominentButton()
                }
                .padding(.horizontal).padding(.vertical, 10)
                .frame(maxWidth: 680)
            }
        }
        .environment(\.courseMarks, false)
        .practicePage(store, $tapped)
        .fullScreenCover(item: $run) { CourseSessionView(run: $0).environmentObject(store) }
        .task(id: point.id) { found = Array((await GrammarCourse.sentences([point], store: store)[point.id] ?? []).prefix(8)) }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).ffFont(.headline).foregroundStyle(T.btnInk)
            VStack(alignment: .leading, spacing: 14) { content() }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
        }
    }

    private func sentence(_ x: ZhEx, _ en: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let d = store.zh { ZhExampleBlock(dict: d, ex: x) } else { Text(x.h).ffFont(.body).foregroundStyle(T.glyph) }
            if !en.isEmpty { Text(en).ffFont(.footnote).foregroundStyle(T.muted) }
        }
    }

    private func mistake(_ x: CoursePoint.Pair) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label { Text(x.wrong).foregroundStyle(T.glyph) } icon: { Image(systemName: "xmark").foregroundStyle(AnswerShine.colour(false)) }
            Label { Text(x.right).foregroundStyle(T.glyph) } icon: { Image(systemName: "checkmark").foregroundStyle(AnswerShine.colour(true)) }
            Text(UILang.english ? x.en : UILang.zh(x.zh)).ffFont(.footnote).foregroundStyle(T.muted)
        }
        .ffFont(.body)
    }
}

/// what a point is, how, when and why it's used, and what it contrasts with: a rule a line, its examples under it
struct CourseExplanation: View {
    let point: CoursePoint

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if point.details.isEmpty { Text(point.why).ffFont(.body).foregroundStyle(T.glyph).lineSpacing(4) }
            ForEach(point.details.indices, id: \.self) { i in part(point.details[i]) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func part(_ d: CoursePoint.Detail) -> some View {
        let rows = d.rows
        return VStack(alignment: .leading, spacing: 10) {
            Text(label(d.kind)).ffFont(.headline).foregroundStyle(T.btnInk).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    if i > 0 { Rectangle().fill(T.fnEdge.opacity(0.7)).frame(height: 1) }
                    rule(rows[i]).padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
        }
    }

    private func rule(_ r: CoursePoint.Detail.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !r.head.isEmpty || !r.body.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if !r.head.isEmpty { line(r.head, .semibold) }
                    if !r.body.isEmpty { line(r.body, nil) }
                }
            }
            if !r.examples.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(r.examples.indices, id: \.self) { i in line(r.examples[i], nil) }
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Capsule().fill(T.correctInk.opacity(0.55)).frame(width: 3) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ s: String, _ weight: Font.Weight?) -> some View {
        Text(Self.inked(s)).ffFont(.body, weight).foregroundStyle(T.glyph).lineSpacing(3).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func label(_ k: CoursePoint.Detail.Kind) -> String {
        switch k {
        case .what: tr("是什麼")
        case .meaning: tr("意思怎麼來的")
        case .how: tr("怎麼用")
        case .when: tr("什麼時候用")
        case .place: tr("放在哪裡")
        case .why: tr("為什麼")
        case .contrast: tr("比較")
        case .careful: tr("小心")
        }
    }

    /// the words in ⟦ ⟧ in their own colour
    static func inked(_ s: String) -> AttributedString {
        var out = AttributedString()
        for (n, piece) in s.components(separatedBy: "⟦").enumerated() {
            guard n > 0, let end = piece.range(of: "⟧") else { out += AttributedString(piece); continue }
            var word = AttributedString(String(piece[..<end.lowerBound]))
            word.foregroundColor = T.correctInk
            out += word + AttributedString(String(piece[end.upperBound...]))
        }
        return out
    }
}

/// a course point in the lists of 不熟 and 認識
struct CourseRow: View {
    let point: CoursePoint
    @EnvironmentObject var store: Store
    var body: some View {
        let s = store.courseState(point.id)
        HStack(spacing: 10) {
            LevelTag(level: point.level)
            Text(point.title).ffFont(.body).foregroundStyle(T.glyph).multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            if s.known {
                let days = Int(((s.due - Date().timeIntervalSince1970) / 86_400).rounded(.up))
                Text(days <= 0 ? tr("今天複習") : tr("\(days) 天後複習")).ffFont(.caption).foregroundStyle(days <= 0 ? T.rustInk : T.muted)
            } else {
                CourseDots(state: s)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// 認識 → 語法: the course's points you know, by unit
struct CourseKnownList: View {
    @EnvironmentObject var store: Store
    @State private var shown: CoursePoint?

    var body: some View {
        let known = Set(store.courseKnown.map(\.id))
        List {
            if known.isEmpty { Text(tr("還沒有認識的語法")).foregroundStyle(T.muted) }
            ForEach(GrammarCourse.units(store.lang).filter { $0.points.contains { known.contains($0.id) } }) { u in
                let ps = u.points.filter { known.contains($0.id) }
                Section(tr("\(u.title)（\(ps.count)／\(u.points.count)）")) {
                    ForEach(ps) { p in
                        Button { shown = p } label: { CourseRow(point: p) }.tip("#課程語法點")
                            .buttonStyle(.fangPlain)
                            .swipeActions(edge: .trailing) {
                                Button { store.setCourse(p.id, known: false) } label: { Label(tr("不熟"), systemImage: "xmark") }
                                    .tint(T.rustEdge)
                            }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .sheet(item: $shown) { p in NavigationStack { CoursePointView(point: p) }.environmentObject(store).macTextSize() }
    }
}

/// 不熟: the course's points begun and not known yet, over the words
struct CourseLearningSection: View {
    @EnvironmentObject var store: Store
    @Binding var shown: CoursePoint?
    var body: some View {
        let ps = store.courseLearning
        if !ps.isEmpty {
            Section(tr("不熟的語法（\(ps.count)）")) {
                ForEach(ps) { p in
                    Button { shown = p } label: { CourseRow(point: p) }.tip("#課程語法點")
                        .buttonStyle(.fangPlain)
                        .swipeActions(edge: .leading) {
                            Button { store.setCourse(p.id, known: true) } label: { Label(tr("認識"), systemImage: "checkmark") }
                                .tint(T.btnEdge)
                        }
                }
            }
        }
    }
}

extension View {
    /// 不熟: the course, and a point of it opened from the list
    func coursePages(_ store: Store, course: Binding<Bool>, point: Binding<CoursePoint?>) -> some View {
        fullScreenCover(isPresented: course) { CourseView().environmentObject(store) }
            .sheet(item: point) { p in NavigationStack { CoursePointView(point: p) }.environmentObject(store).macTextSize() }
    }
}
