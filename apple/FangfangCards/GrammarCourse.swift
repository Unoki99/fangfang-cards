import Foundation

// MARK: - 語法課程 (華語): the course itself, and how far you are on it
//
// The course is the app's own (grammar_course.json): the points chosen, their order, the explanations, the sentences
// and the exercises were written for it. The dictionary's example sentences are found when they're needed, in the
// dictionary you have installed: none of them are in the app.
//
// A point is learned like a word: its lesson passed puts it on the ladder (level 1), and each review passed when it's
// due takes it up a step. From level 3 it's 熟悉; a review failed brings it back to 不熟.

struct CoursePoint: Identifiable, Hashable {
    /// a sentence with its parts in [ ], what it means, and three wrong ways to fill it
    struct Fill { let text: String; let en: String; let wrong: [String] }
    /// pieces to put in order (the first stays first), what it means, and other orders that are right too
    struct Order { let pieces: [String]; let en: String; let also: [String] }
    /// a wrong sentence, the right one, and why
    struct Pair { let wrong: String; let right: String; let zh: String; let en: String }

    let id: String
    let title: String
    let pattern: GrammarPattern
    /// (a dictionary sentence with one of these isn't this structure: 先生 for 先…再…)
    let not: [String]
    let zh: String
    let en: String
    let fills: [Fill]
    let orders: [Order]
    let pairs: [Pair]
    let level: Int
    let unit: Int

    var why: String { UILang.english ? en : zh }
    static func == (a: CoursePoint, b: CoursePoint) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// "我[是]瑞典人。" → the text around the blanks, and what goes in them
    static func cut(_ s: String) -> (around: [String], blanks: [String]) {
        var around = [""], blanks: [String] = [], inside = false
        for ch in s {
            if ch == "[" { inside = true; blanks.append("") }
            else if ch == "]" { inside = false; around.append("") }
            else if inside { blanks[blanks.count - 1].append(ch) }
            else { around[around.count - 1].append(ch) }
        }
        return (around, blanks)
    }
    static func plain(_ s: String) -> String { s.filter { $0 != "[" && $0 != "]" } }
}

struct CourseUnit: Identifiable, Hashable {
    let id: Int
    /// 0 A1 … 5 C2
    let level: Int
    let zh: String
    let en: String
    let points: [CoursePoint]
    var title: String { UILang.english ? en : zh }
    static func == (a: CourseUnit, b: CourseUnit) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum GrammarCourse {
    static let levels = ["A1", "A2", "B1", "B2", "C1", "C2"]
    /// days to the next review at each level, and the level a point is 熟悉 from
    static let steps: [Double] = [0, 1, 3, 7, 16, 35, 80]
    static let knownLevel = 3

    static let units: [CourseUnit] = load()
    static let points: [CoursePoint] = units.flatMap(\.points)
    static let byId: [String: CoursePoint] = Dictionary(points.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    private static func load() -> [CourseUnit] {
        guard let u = Bundle.main.url(forResource: "grammar_course", withExtension: "json"), let d = try? Data(contentsOf: u),
              let top = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let us = top["units"] as? [[String: Any]] else { return [] }
        return us.enumerated().map { n, u in
            let lv = levels.firstIndex(of: u["lv"] as? String ?? "") ?? 0
            let ps = (u["points"] as? [[String: Any]] ?? []).map { p -> CoursePoint in
                func text(_ k: String) -> String { p[k] as? String ?? "" }
                func rows(_ k: String) -> [[Any]] { p[k] as? [[Any]] ?? [] }
                return CoursePoint(
                    id: text("id"), title: text("t"), pattern: GrammarPattern(text("p")),
                    not: text("n").split(separator: "／").map(String.init), zh: text("zh"), en: text("en"),
                    fills: rows("s").compactMap { r in
                        guard r.count >= 3, let t = r[0] as? String, let e = r[1] as? String, let w = r[2] as? [String] else { return nil }
                        return .init(text: t, en: e, wrong: w)
                    },
                    orders: rows("o").compactMap { r in
                        guard r.count >= 3, let t = r[0] as? [String], let e = r[1] as? String, let a = r[2] as? [String] else { return nil }
                        return .init(pieces: t, en: e, also: a)
                    },
                    pairs: rows("x").compactMap { r in
                        guard let t = r as? [String], t.count >= 4 else { return nil }
                        return .init(wrong: t[0], right: t[1], zh: t[2], en: t[3])
                    },
                    level: lv, unit: n)
            }
            return CourseUnit(id: n, level: lv, zh: u["zh"] as? String ?? "", en: u["en"] as? String ?? "", points: ps)
        }
    }

    // ── the dictionary's sentences ──

    /// (kept until the app is closed: finding them goes through the whole dictionary)
    @MainActor private static var found: [String: [ZhEx]] = [:]

    /// example sentences of the dictionary with these points' structures, the easiest for you first
    @MainActor
    static func sentences(_ points: [CoursePoint], store: Store) async -> [String: [ZhEx]] {
        let want = points.filter { !$0.pattern.isEmpty && found[$0.id] == nil }
        if !want.isEmpty, let zh = store.zh, zh.lang == 1 {
            let known = store.zhCharSets().known
            let got = await Task.detached(priority: .utility) { search(want, zh, known) }.value
            for p in want { found[p.id] = got[p.id] ?? [] }
        }
        return Dictionary(points.map { ($0.id, found[$0.id] ?? []) }, uniquingKeysWith: { a, _ in a })
    }

    private static func search(_ want: [CoursePoint], _ zh: ZhDict, _ known: Set<String>) -> [String: [ZhEx]] {
        var out: [String: [ZhEx]] = [:], seen: [String: Set<String>] = [:]
        var left = want
        let n = zh.entries.count
        guard n > 0 else { return [:] }
        // (from anywhere in the dictionary, so it isn't always ㄅ's words)
        let start = Int.random(in: 0..<n)
        for i in 0..<n {
            if left.isEmpty { break }
            for s in zh.entries[(start + i) % n].senses {
                for x in s.ex where (6...28).contains(x.h.count) && !x.isQuote && !x.h.contains("∥") && !x.h.contains("《") {
                    for p in left where p.pattern.match(x.h) != nil && !p.not.contains(where: { x.h.contains($0) }) {
                        if seen[p.id, default: []].insert(x.h).inserted { out[p.id, default: []].append(x) }
                    }
                }
            }
            left.removeAll { (out[$0.id]?.count ?? 0) >= 50 }
        }
        // (few characters you don't know, then short)
        func hard(_ x: ZhEx) -> Int {
            x.h.unicodeScalars.reduce(0) { $0 + (Zhuyin.isHan($1) && !known.contains(String($1)) ? 1 : 0) } * 6 + x.h.count
        }
        return out.mapValues { xs in Array(xs.map { ($0, hard($0)) }.sorted { $0.1 < $1.1 }.prefix(12).map(\.0)) }
    }
}

/// where you are with one point
struct CourseState {
    /// 0–6 (3 and up: 熟悉)
    var level = 0
    var due = 0.0
    /// when it was last answered (0: never)
    var last = 0.0
    var right = 0
    var wrong = 0

    var tried: Bool { last > 0 }
    /// marked by hand, never answered
    var unproven: Bool { right == 0 }
    var known: Bool { level >= GrammarCourse.knownLevel }
    var isDue: Bool { tried && due <= Date().timeIntervalSince1970 }

    init(_ v: [Double]? = nil) {
        // (a level under 0: marked and taken back, the same as never begun; kept so that the other devices take it back too)
        guard let v, v.count >= 5, v[0] >= 0 else { return }
        level = Int(v[0]); due = v[1]; last = v[2]; right = Int(v[3]); wrong = Int(v[4])
    }
    var kept: [Double] { [Double(level), due, last, Double(right), Double(wrong)] }
}

extension Store {
    private static let courseKey = "華語|"

    func courseState(_ id: String) -> CourseState { CourseState(progress.course[Store.courseKey + id]) }

    /// a lesson or a review done (test: 測驗, passed at once; helped: right only after another try)
    func courseDone(_ id: String, right: Int, wrong: Int, test: Bool, helped: Bool = false) {
        var s = courseState(id)
        let now = Date().timeIntervalSince1970
        // (a review before it's due says little: it doesn't take the point up)
        let counts = !s.tried || s.due <= now
        s.right += right; s.wrong += wrong
        if wrong > 0 {
            s.level = s.known ? 1 : max(0, s.level - 1)
            s.due = now + 600
        } else if helped {
            // (typed wrong, then chosen right: it stays where it is, and comes back tomorrow)
            s.due = now + 86_400
        } else if test && s.level < GrammarCourse.knownLevel {
            s.level = GrammarCourse.knownLevel
            s.due = now + GrammarCourse.steps[s.level] * 86_400
        } else if counts {
            s.level = min(GrammarCourse.steps.count - 1, s.level + 1)
            s.due = now + GrammarCourse.steps[s.level] * 86_400
        }
        s.last = now
        keepCourse(Store.courseKey + id, s.kept)
    }

    /// moved by hand, as a word: to 熟悉, or back to 不熟
    func setCourse(_ id: String, known: Bool) {
        var s = courseState(id)
        let now = Date().timeIntervalSince1970
        s.level = known ? max(s.level, GrammarCourse.knownLevel) : min(s.level, 1)
        s.due = known ? now + GrammarCourse.steps[s.level] * 86_400 : now
        s.last = now
        keepCourse(Store.courseKey + id, s.kept)
    }

    /// a whole unit marked 熟悉, or back to 不熟; what they were before, for 復原
    @discardableResult
    func setCourse(_ points: [CoursePoint], known: Bool) -> [String: [Double]] {
        let now = Date().timeIntervalSince1970
        var before: [String: [Double]] = [:], after: [String: [Double]] = [:]
        let change = points.filter { courseState($0.id).known != known }
        for (i, p) in change.enumerated() {
            var s = courseState(p.id)
            before[p.id] = s.tried ? s.kept : [-1, 0, 0, 0, 0]
            s.level = known ? GrammarCourse.knownLevel : min(s.level, 1)
            // (their reviews spread over the two weeks after the first, not all on one day)
            s.due = known ? now + (GrammarCourse.steps[s.level] + Double(i) * 14 / Double(change.count)) * 86_400 : now
            s.last = now
            after[Store.courseKey + p.id] = s.kept
        }
        if !after.isEmpty { keepCourses(after) }
        return before
    }
    /// 復原 (as of now, so it's the newest on every device)
    func restoreCourse(_ before: [String: [Double]]) {
        let now = Date().timeIntervalSince1970
        keepCourses(Dictionary(uniqueKeysWithValues: before.map { id, v in
            (Store.courseKey + id, v.enumerated().map { $0.offset == 2 ? now : $0.element })
        }))
    }

    var courseKnown: [CoursePoint] { GrammarCourse.points.filter { courseState($0.id).known } }
    var courseLearning: [CoursePoint] { GrammarCourse.points.filter { let s = courseState($0.id); return s.tried && !s.known } }
    var courseDue: [CoursePoint] { GrammarCourse.points.filter { courseState($0.id).isDue }.sorted { courseState($0.id).due < courseState($1.id).due } }
    /// the next point of the course not begun yet
    var courseNext: CoursePoint? { GrammarCourse.points.first { !courseState($0.id).tried } }
}
