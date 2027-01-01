import SwiftUI
import Charts

// MARK: - 程度 (華語): an estimate of your level, A1 to C2, from what the app has seen
//
// It's meant to be strict. The words, the characters and the grammar are each measured, and the weakest weighs most.
// What hasn't been seen isn't given: without tested grammar, listening and recent answers it stops at B1, and the page
// says what it needs to see to go on. A word only swiped to 認識 counts for less than one that has held in reviews.
// Listening counts by 聽力測驗 (ListeningTest.swift): hours only say how far it may go, not what was understood.
// Speaking and writing aren't measured at all.
//
// The scale is the CEFR's names on the app's own measure, not an exam's result: the words by the word lists' levels
// (TOCFL 入門級 A1, 基礎級 A2, 進階級 B1, 高階級 B2, 流利級 C1), the characters by how many, the grammar by 語法課程.

struct Proficiency {
    /// something it needs to see more of, for the next level
    struct Need: Identifiable {
        enum Kind { case words, verify, chars, grammar, prove, listening, hours, videos, answers, accuracy }
        let kind: Kind
        /// the level's name in it, or the unit
        let text: String
        let have: Double
        let goal: Double
        /// it alone keeps the estimate where it is
        let blocks: Bool
        var id: String { "\(kind)" + text }
    }

    /// 0–6: below A1, A1 reached (1) … C2 reached (6)
    var overall = 0.0
    var words = 0.0
    var chars = 0.0
    /// nil: not tested yet
    var grammar: Double?
    /// 聽力測驗's level (nil: not tested)
    var listening: Double?
    /// how far listening and watching lets it go
    var media = 0.0
    var knownWords = 0
    var knownChars = 0
    var hours = 0.0
    /// 0–3: how much there is to judge by (grammar, listening, answers)
    var evidence = 0
    var needs: [Need] = []
    /// the level the grammar's marks say, when it's higher than what has been answered right
    var claimed = 0.0

    static func name(_ v: Double) -> String { v < 1 ? trs("A1 以下") : GrammarCourse.levels[min(5, Int(v) - 1)] }
    static func next(_ v: Double) -> String? { v >= 6 ? nil : GrammarCourse.levels[min(5, Int(v))] }
    static func part(_ v: Double) -> Double { v >= 6 ? 1 : v - Double(Int(v)) }

    /// a level is reached with this much of its words, and of every level's before it (weighed: with all of them only
    /// swiped, that's nine in ten), and this much of its grammar
    static let wordShare = 0.65
    static let grammarShare = 0.8
    static let charGoals: [Double] = [300, 700, 1300, 2000, 2800, 3800]
    /// (C2 has no word list: this many words)
    static let c2Words = 14_000.0
    static let days = 60.0
    static let enoughAnswers = 200

    @MainActor
    static func estimate(_ store: Store) async -> Proficiency? {
        guard store.lang == 1, let zh = store.zh, zh.lang == 1 else { return nil }
        let p = store.progress
        // the grammar: how many of each level's points are known, begun, and tried but got wrong
        var points = Array(repeating: (known: 0.0, claimed: 0, proven: 0, tried: 0, failed: 0, all: 0), count: 6)
        for q in GrammarCourse.points(1) {
            let s = store.courseState(q.id)
            points[q.level].all += 1
            if s.tried { points[q.level].tried += 1 }
            if s.known { points[q.level].claimed += 1 }
            if s.known && !s.unproven { points[q.level].proven += 1 }
            if s.tried && s.level == 0 { points[q.level].failed += 1 }
            // (marked by hand and never answered: a little less, so a level isn't passed on that alone)
            points[q.level].known += s.known ? (s.unproven ? 0.75 : 1) : s.level > 0 ? 0.5 : 0
        }
        // the videos in 華語, the newest 20
        let videos = p.seen.filter { $0.value.count >= 2 && $0.value[0] > 0 && store.seenLang($0.key) == "zh" }.values
            .sorted { $0[1] > $1[1] }.prefix(20).map { $0[0] }
        let counted = points, listen = store.listenLevel
        return await Task.detached(priority: .userInitiated) { work(p, zh, counted, Array(videos), listen) }.value
    }

    private static func work(_ p: Progress, _ zh: ZhDict, _ points: [(known: Double, claimed: Int, proven: Int, tried: Int, failed: Int, all: Int)], _ videos: [Double], _ listen: ListenLevel) -> Proficiency {
        var out = Proficiency()
        let prefix = "華語|"

        // ── the answers of the last 60 days: how far a word only swiped can be believed ──
        let from = PracticeDay.string(Date().addingTimeInterval(-days * 86_400))
        var right = 0, answers = 0
        for (k, v) in p.log where k.hasPrefix(prefix) && String(k.dropFirst(prefix.count)) >= from {
            right += v.first ?? 0
            answers += (v.first ?? 0) + (v.count > 1 ? v[1] : 0)
        }
        let accuracy = answers > 0 ? Double(right) / Double(answers) : 0
        let sure = min(1, Double(answers) / Double(enoughAnswers))
        let trust = 0.7 + (min(0.95, max(0.6, accuracy - 0.05)) - 0.7) * sure

        // ── the words ──
        var weight: [String: Double] = [:]           // word key → how sure it's known
        var solidChars = Set<String>(), otherChars = Set<String>(), notChars = Set<String>()
        var swiped = 0, held = 0
        for (k, st) in p.status where st != 0 && Lang.kind(k) == 1 {
            let charCard = Lang.charOf(k)
            if st == 2 { if let c = charCard { notChars.insert(c) }; continue }
            var w = trust, practised = false
            if let s = p.srs[k], s.count >= 2, s[1] >= 1 { w = s[1] >= SRS.matureDays ? 1 : 0.85; practised = true }
            // (熟悉: only understood, so it says less)
            if st == WordMark.familiar { w *= 0.8; practised = false }
            if charCard == nil {
                weight[k] = w
                if practised { held += 1 } else { swiped += 1 }
            }
            for u in (k.split(separator: "\t", maxSplits: 1).first ?? "").unicodeScalars where Zhuyin.isHan(u) {
                if practised { solidChars.insert(String(u)) } else { otherChars.insert(String(u)) }
            }
        }
        out.knownWords = weight.count
        let allKnown = weight.values.reduce(0, +)

        // the word lists' levels as CEFR's (TOCFL; without it, HSK)
        let tocfl = [0, 1, 1, 1, 2, 3, 4, 5], hsk = [0, 1, 1, 2, 3, 3, 4, 5]
        let useTocfl = zh.entries.reduce(0) { $0 + ($1.tocfl > 0 ? 1 : 0) } > 1000
        var have = Array(repeating: 0.0, count: 6), total = Array(repeating: 0.0, count: 6)
        for e in zh.entries {
            let l = useTocfl ? e.tocfl : e.hsk
            guard l > 0, l < 8 else { continue }
            let c = useTocfl ? tocfl[l] : hsk[l]
            total[c] += 1
            have[c] += weight[e.k] ?? 0
        }
        var haveSum = 0.0, totalSum = 0.0, wordNeed: (Double, Double)?
        out.words = 5
        for l in 1...5 {
            haveSum += have[l]; totalSum += total[l]
            guard total[l] > 0 else { continue }
            if haveSum < wordShare * totalSum {
                out.words = Double(l - 1) + min(0.99, haveSum / (wordShare * totalSum))
                wordNeed = (haveSum, wordShare * totalSum)
                break
            }
        }
        if out.words >= 5 {
            out.words = allKnown >= c2Words ? 6 : 5 + min(0.99, allKnown / c2Words)
            wordNeed = (allKnown, c2Words)
        }

        // ── the characters ──
        otherChars.subtract(solidChars)
        otherChars.subtract(notChars); solidChars.subtract(notChars)
        out.knownChars = solidChars.count + otherChars.count
        let chars = Double(solidChars.count) + Double(otherChars.count) * trust
        out.chars = 6
        for (i, g) in charGoals.enumerated() where chars < g {
            let before = i == 0 ? 0 : charGoals[i - 1]
            out.chars = Double(i) + min(0.99, (chars - before) / (g - before))
            break
        }

        // ── the grammar: the first level not passed. Not learned yet, it's only a limit; much of it tried and got wrong,
        //    it counts as the weakest ──
        var limit = 6.0, grammarLevel = 6, failing = false
        for l in 0..<6 {
            let g = points[l]
            guard g.all > 0, g.known < grammarShare * Double(g.all) else { continue }
            grammarLevel = l
            if l > 0 || g.tried > 0 { out.grammar = Double(l) + min(0.99, g.known / (grammarShare * Double(g.all))) }
            failing = g.tried * 2 >= g.all && Double(g.failed) >= 0.4 * Double(g.all)
            limit = max(Double(l), 3) + 0.99
            break
        }
        if grammarLevel == 6 { out.grammar = 6 }
        // (what the points marked 認識 come to, answered or not: shown, while the estimate waits for some answers)
        out.claimed = 6
        for l in 0..<6 where points[l].all > 0 {
            let part = Double(points[l].claimed) / (grammarShare * Double(points[l].all))
            if part < 1 { out.claimed = Double(l) + min(0.99, part); break }
        }

        // ── listening and watching ──
        for (k, v) in p.heard where k.hasPrefix(prefix) { out.hours += v.reduce(0, +) / 60 }
        let understood = videos.isEmpty ? 0 : videos.reduce(0, +) / Double(videos.count)
        let hourGoals: [(level: Double, hours: Double, pct: Double)] = [(4, 5, 85), (5, 20, 92), (6, 60, 97)]
        out.media = 6
        for g in hourGoals where out.hours < g.hours || (videos.count >= 5 && understood < g.pct) { out.media = g.level - 0.01; break }

        // (what was heard has to have been understood: without the test it stops at B1, like the rest)
        out.listening = listen.value
        let listenLimit = listen.value == nil ? 3.99 : 6

        // ── together: the weakest weighs most, and nothing goes past what has been seen ──
        var parts = [out.words, out.chars]
        if failing || grammarLevel == 6, let g = out.grammar { parts.append(g) }
        if let l = listen.value { parts.append(l) }
        let weakest = parts.min() ?? 0
        let core = 0.7 * weakest + 0.3 * parts.reduce(0, +) / Double(parts.count)
        let answerLimit = answers >= enoughAnswers ? (accuracy >= 0.7 ? 6 : 3.99) : 3.99
        out.overall = max(0, min(core, limit, out.media, answerLimit, listenLimit))
        out.evidence = (grammarLevel >= 3 ? 1 : 0) + (out.hours >= 5 && listen.value != nil ? 1 : 0) + (answers >= enoughAnswers ? 1 : 0)

        // ── what the next level needs ──
        let goal = Double(Int(out.overall)) + 1
        guard goal <= 6 else { return out }
        let level = GrammarCourse.levels[Int(goal) - 1]
        let stop = min(limit, out.media, answerLimit, listenLimit)
        let stopped = stop < core
        if grammarLevel < 6, limit < goal || (out.grammar ?? 0) < goal {
            let g = points[grammarLevel], name = GrammarCourse.levels[grammarLevel], blocks = failing || (stopped && limit < goal)
            if Double(g.claimed) >= grammarShare * Double(g.all) {
                // (marked, enough of them: only not shown yet. Each one answered right adds the quarter its mark lacks)
                let more = max(1, ((grammarShare * Double(g.all) - g.known) / 0.25).rounded(.up))
                out.needs.append(.init(kind: .prove, text: name, have: Double(g.proven), goal: Double(g.proven) + more, blocks: blocks))
            } else {
                out.needs.append(.init(kind: .grammar, text: name, have: Double(g.claimed), goal: (grammarShare * Double(g.all)).rounded(.up), blocks: blocks))
            }
        }
        if answers < enoughAnswers, answerLimit < goal || answers < enoughAnswers / 2 {
            out.needs.append(.init(kind: .answers, text: "", have: Double(answers), goal: Double(enoughAnswers), blocks: stopped && answerLimit < goal))
        } else if accuracy < 0.7 {
            out.needs.append(.init(kind: .accuracy, text: "", have: (accuracy * 100).rounded(), goal: 70, blocks: stopped && answerLimit < goal))
        }
        if (listen.value ?? 0) < goal {
            if listen.value == nil {
                out.needs.append(.init(kind: .listening, text: "", have: Double(listen.answered), goal: Double(ListenLevel.enough), blocks: stopped && listenLimit < goal))
            } else {
                out.needs.append(.init(kind: .listening, text: level, have: ((listen.value ?? 0) * 10).rounded(.down) / 10, goal: goal, blocks: false))
            }
        }
        if out.media < goal, let g = hourGoals.first(where: { $0.level == goal }) {
            if out.hours < g.hours { out.needs.append(.init(kind: .hours, text: level, have: out.hours, goal: g.hours, blocks: stopped)) }
            if videos.count >= 5, understood < g.pct {
                out.needs.append(.init(kind: .videos, text: level, have: understood.rounded(), goal: g.pct, blocks: stopped))
            }
        }
        if out.words < goal, let n = wordNeed {
            out.needs.append(.init(kind: .words, text: GrammarCourse.levels[min(5, Int(out.words))], have: n.0.rounded(.down), goal: n.1.rounded(.up), blocks: false))
        }
        if swiped > held, out.words < goal || out.chars < goal {
            out.needs.append(.init(kind: .verify, text: "\(Int((trust * 100).rounded()))%", have: Double(held), goal: Double(held + swiped), blocks: false))
        }
        if out.chars < goal {
            let i = min(5, Int(out.chars))
            out.needs.append(.init(kind: .chars, text: GrammarCourse.levels[i], have: chars.rounded(.down), goal: charGoals[i], blocks: false))
        }
        // (what holds it back first, then the furthest from done)
        out.needs = out.needs.enumerated().sorted { a, b in
            a.element.blocks != b.element.blocks ? a.element.blocks : a.offset < b.offset
        }.map(\.element)
        return out
    }
}

/// a day as the progress keeps it, from any thread
enum PracticeDay {
    static func string(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// the levels' colours along the scale
private func scaleColour(_ v: Double) -> Color { levelColor(max(1, min(6, Int(v)))) }

/// A1 … C2 in a row, filled as far as you are
private struct LevelScale: View {
    let value: Double
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                ForEach(0..<6, id: \.self) { i in
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(levelColor(i + 1).opacity(0.2))
                            // (a level's own piece fills on the way to it)
                            Capsule().fill(levelColor(i + 1)).frame(width: g.size.width * CGFloat(min(1, max(0, value - Double(i)))))
                        }
                    }
                    .frame(height: 10)
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<6, id: \.self) { i in
                    Text(GrammarCourse.levels[i]).font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(value >= Double(i + 1) ? T.glyph : T.muted).frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// 我的進度: the level, and the way to its page
struct ProficiencyCard: View {
    @EnvironmentObject var store: Store
    @State private var est: Proficiency?

    var body: some View {
        NavigationLink { ProficiencyView().environmentObject(store) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(tr("程度"), systemImage: "chart.line.uptrend.xyaxis").ffFont(.headline).foregroundStyle(T.glyph)
                    Text(trs(Lang.names[1])).ffFont(.subheadline).foregroundStyle(T.muted)
                    Spacer()
                    Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                }
                if let est {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Proficiency.name(est.overall)).font(.system(size: 38, weight: .heavy, design: .rounded)).foregroundStyle(T.btnInk)
                        if let n = Proficiency.next(est.overall) {
                            Text(tr("往 \(n)：\(Int(Proficiency.part(est.overall) * 100))%")).ffFont(.subheadline).foregroundStyle(T.muted)
                        }
                    }
                    LevelScale(value: est.overall)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
            }
            .contentShape(Rectangle())
        }.tip("程度")
        .buttonStyle(.fangPlain)
        .task(id: store.zh == nil) {
            await Task.yield()
            guard let e = await Proficiency.estimate(store) else { return }
            est = e
            store.keepLevels("華語|" + PracticeNumbers.dayString(Date()), ProficiencyView.kept(e))
        }
    }
}

struct ProficiencyView: View {
    @EnvironmentObject var store: Store
    @State private var est: Proficiency?
    @State private var course = false
    @State private var run: CourseRun?
    @State private var listen = false

    static func kept(_ e: Proficiency) -> [Double] {
        [e.overall, e.words, e.chars, e.grammar ?? 0].map { ($0 * 100).rounded() / 100 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HelpNote(tr("用這個 App 看得到的來估計，故意估得很嚴：詞彙、漢字、語法、聽力裡最弱的一項影響最大；語法或聽力沒測過、聽得不夠或最近答題太少，最高只給到 B1。只滑過、沒練過的詞也打折。詞彙看詞表的等級，漢字看數量，語法看語法課程。這不是考試成績，口說和寫作完全沒有算進去。"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
                if let est {
                    head(est)
                    parts(est)
                    if !est.needs.isEmpty { needs(est) }
                    if history.count > 1 { chart }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("程度"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .fullScreenCover(isPresented: $course, onDismiss: { Task { await refresh() } }) { CourseView().environmentObject(store) }
        .fullScreenCover(item: $run, onDismiss: { Task { await refresh() } }) { CourseSessionView(run: $0).environmentObject(store) }
        .fullScreenCover(isPresented: $listen, onDismiss: { Task { await refresh() } }) { ListeningTestView().environmentObject(store) }
    }

    /// a level's points marked 認識 but never answered: tested
    private func prove(_ n: Proficiency.Need) {
        let l = GrammarCourse.levels.firstIndex(of: n.text) ?? 0
        let ps = GrammarCourse.points(1).filter { p in let s = store.courseState(p.id); return p.level == l && s.known && s.unproven }.shuffled()
        guard !ps.isEmpty else { return }
        run = CourseRun(kind: .test, points: Array(ps.prefix(max(5, min(12, Int(n.goal - n.have))))))
    }

    private func refresh() async {
        guard let e = await Proficiency.estimate(store) else { return }
        est = e
        store.keepLevels("華語|" + PracticeNumbers.dayString(Date()), Self.kept(e))
    }

    private func box<C: View>(_ title: String?, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title { Text(title).ffFont(.headline).foregroundStyle(T.glyph) }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(T.fnEdge, lineWidth: 1))
    }

    private func head(_ e: Proficiency) -> some View {
        box(nil) {
            VStack(spacing: 4) {
                Text(Proficiency.name(e.overall)).font(.system(size: 64, weight: .heavy, design: .rounded)).foregroundStyle(T.btnInk)
                    .shadow(color: scaleColour(e.overall).opacity(0.6), radius: 14)
                if let n = Proficiency.next(e.overall) {
                    Text(tr("往 \(n)：\(Int(Proficiency.part(e.overall) * 100))%")).ffFont(.title3, .semibold).foregroundStyle(T.muted)
                }
            }
            .frame(maxWidth: .infinity)
            LevelScale(value: e.overall)
            HStack {
                Text(tr("可信度")).ffFont(.subheadline).foregroundStyle(T.muted)
                Spacer()
                Text([tr("低"), tr("偏低"), tr("中等"), tr("高")][min(3, e.evidence)]).ffFont(.subheadline, .bold)
                    .foregroundStyle([T.rustInk, T.oliveInk, T.blueInk, T.greenInk][min(3, e.evidence)])
            }
        }
    }

    private func parts(_ e: Proficiency) -> some View {
        box(nil) {
            part(tr("詞彙"), "text.book.closed", e.words, tr("\(e.knownWords) 個詞"))
            part(tr("漢字"), "character.book.closed", e.chars, tr("\(e.knownChars) 個字"))
            part(tr("語法"), "map", max(e.claimed, e.grammar ?? 0) > 0 ? max(e.claimed, e.grammar ?? 0) : nil,
                 tr("\(store.courseKnown.count)／\(GrammarCourse.points(1).count) 個語法點"),
                 // (marked further than what has been answered right)
                 waiting: Int(e.claimed) > Int(e.grammar ?? 0))
            part(tr("聽力"), "headphones", e.listening, tr("\(String(format: "%.1f", e.hours)) 小時"))
            HStack {
                Spacer()
                Button { listen = true } label: { Label(tr("聽力測驗"), systemImage: "headphones") }.tip("聽力測驗").softButton()
            }
            HStack(spacing: 12) {
                Image(systemName: "mic.slash").frame(width: 24).foregroundStyle(T.muted)
                Text(tr("口說、寫作")).ffFont(.body, .semibold).foregroundStyle(T.muted)
                Spacer()
                Text(tr("沒有測")).ffFont(.subheadline).foregroundStyle(T.muted)
            }
        }
    }

    private func part(_ name: String, _ icon: String, _ v: Double?, _ note: String, waiting: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24).foregroundStyle(T.btnInk)
                Text(name).ffFont(.body, .semibold).foregroundStyle(T.glyph)
                Text(note).ffFont(.caption).foregroundStyle(T.muted)
                Spacer()
                if waiting { Text(tr("待驗證")).ffFont(.caption, .semibold).foregroundStyle(T.rustInk) }
                Text(v.map { Proficiency.name($0) } ?? tr("沒有測")).ffFont(.headline).foregroundStyle(v == nil ? T.muted : T.glyph)
            }
            bar((v ?? 0) / 6, v.map { scaleColour($0) } ?? T.muted).padding(.leading, 36)
        }
    }

    private func bar(_ f: Double, _ c: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(T.muted.opacity(0.18))
                Capsule().fill(c).frame(width: g.size.width * CGFloat(min(1, max(0, f))))
            }
        }
        .frame(height: 7)
    }

    // ── what it needs to see ──

    private func needs(_ e: Proficiency) -> some View {
        box(tr("往 \(Proficiency.next(e.overall) ?? "C2")，還要看到")) {
            ForEach(e.needs) { n in
                let row = VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: icon(n.kind)).frame(width: 24).foregroundStyle(n.blocks ? T.rustInk : T.btnInk)
                        Text(text(n)).ffFont(.body, n.blocks ? .bold : nil).foregroundStyle(T.glyph)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(amount(n)).ffFont(.caption, mono: true).foregroundStyle(T.muted).lineLimit(1).fixedSize()
                        if n.kind == .grammar || n.kind == .prove || n.kind == .listening { Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted) }
                    }
                    bar(n.have / max(1, n.goal), n.blocks ? T.rustInk : T.btnInk).padding(.leading, 34)
                }
                .contentShape(Rectangle())
                if n.kind == .grammar {
                    Button { course = true } label: { row }.tip("語法課程").buttonStyle(.fangPlain)
                } else if n.kind == .prove {
                    Button { prove(n) } label: { row }.tip("#驗證語法").buttonStyle(.fangPlain)
                } else if n.kind == .listening {
                    Button { listen = true } label: { row }.tip("聽力測驗").buttonStyle(.fangPlain)
                } else { row }
            }
        }
    }

    private func icon(_ k: Proficiency.Need.Kind) -> String {
        switch k {
        case .words: return "text.book.closed"
        case .verify: return "checkmark.seal"
        case .chars: return "character.book.closed"
        case .grammar: return "map"
        case .prove: return "checklist"
        case .listening: return "ear"
        case .hours: return "headphones"
        case .videos: return "play.rectangle"
        case .answers: return "pencil.line"
        case .accuracy: return "target"
        }
    }

    private func text(_ n: Proficiency.Need) -> String {
        let more = Int(max(1, (n.goal - n.have).rounded(.up)))
        switch n.kind {
        case .words: return tr("再學會約 \(more) 個 \(n.text) 的詞")
        case .verify: return tr("練習只滑過的詞（現在只算 \(n.text)）")
        case .chars: return tr("再認識約 \(more) 個漢字")
        case .grammar: return tr("學會 \(n.text) 的語法")
        case .prove: return tr("答對標為認識的 \(n.text) 語法題")
        case .listening: return n.text.isEmpty ? tr("做一輪聽力測驗") : tr("聽力測驗達到 \(n.text)")
        case .hours: return tr("多聽、多看華語")
        case .videos: return tr("看得懂更多影片裡的詞")
        case .answers: return tr("多做練習（最近 60 天）")
        case .accuracy: return tr("提高答對率（最近 60 天）")
        }
    }

    private func amount(_ n: Proficiency.Need) -> String {
        switch n.kind {
        case .hours: return tr("\(String(format: "%.1f", n.have))／\(Int(n.goal)) 小時")
        case .listening: return n.text.isEmpty ? "\(Int(n.have))／\(Int(n.goal))" : Proficiency.name(n.have)
        case .videos, .accuracy: return "\(Int(n.have))%／\(Int(n.goal))%"
        default: return "\(Int(n.have))／\(Int(n.goal))"
        }
    }

    // ── how it has changed ──

    private struct Day: Identifiable { let day: Date; let value: Double; var id: Date { day } }
    private var history: [Day] {
        store.progress.levels.compactMap { k, v in
            guard k.hasPrefix("華語|"), let first = v.first else { return nil }
            let n = k.dropFirst(3).split(separator: "-").compactMap { Int($0) }
            guard n.count == 3, let d = Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: 12)) else { return nil }
            return Day(day: d, value: first)
        }.sorted { $0.day < $1.day }
    }

    private var chart: some View {
        let h = history
        let low = max(0, (h.map(\.value).min() ?? 0).rounded(.down)), high = min(6, max(low + 1, (h.map(\.value).max() ?? 1).rounded(.up)))
        return box(tr("變化")) {
            Chart(h) { x in
                LineMark(x: .value("day", x.day), y: .value("level", x.value)).interpolationMethod(.monotone).foregroundStyle(T.btnInk)
                PointMark(x: .value("day", x.day), y: .value("level", x.value)).symbolSize(24).foregroundStyle(T.btnInk)
            }
            .chartYScale(domain: low...high)
            .chartYAxis {
                AxisMarks(values: Array(stride(from: low, through: high, by: 1))) { v in
                    AxisGridLine().foregroundStyle(T.muted.opacity(0.3))
                    AxisValueLabel {
                        if let d = v.as(Double.self) { Text(d < 1 ? "0" : GrammarCourse.levels[min(5, Int(d) - 1)]).foregroundStyle(T.muted) }
                    }
                }
            }
            .frame(height: 180)
        }
    }
}
