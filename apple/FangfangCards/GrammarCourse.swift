import Foundation

// MARK: - 語法課程 (華語, 日語, 瑞典語): the courses themselves, and how far you are on them
//
// The courses are the app's own (grammar_course.json, grammar_ja.json, grammar_sv.json): the points chosen, their order, the explanations, the sentences
// and the exercises were written for it. The dictionary's example sentences are found when they're needed, in the
// dictionary you have installed: none of them are in the app.
//
// A point is learned like a word: its lesson passed puts it on the ladder (level 1), and each review passed when it's
// due takes it up a step. From level 3 it's 認識; a review failed brings it back to 不熟.

struct CoursePoint: Identifiable, Hashable {
    struct Example { let text: String; let en: String }
    /// a sentence with its parts in [ ], what it means, and three wrong ways to fill it
    struct Fill { let text: String; let en: String; let wrong: [String] }
    /// pieces to put in order (the first stays first), what it means, and other orders that are right too
    struct Order { let pieces: [String]; let en: String; let also: [String] }
    /// a wrong sentence, the right one, and why
    struct Pair { let wrong: String; let right: String; let zh: String; let en: String }
    /// a part of the explanation: what it is, how its words give it its meaning, how it's formed, when it's used, where it goes, why it's so, what it
    /// contrasts with, and what to watch out for. The language's own words are in ⟦ ⟧.
    struct Detail {
        enum Kind: String, CaseIterable { case what = "w", meaning = "m", how = "h", when = "n", place = "r", why = "y", contrast = "c", careful = "e" }
        /// one rule: the form or the case, what it says, and its examples (any of them can be empty)
        struct Row { let head: String; let body: String; let examples: [String] }
        let kind: Kind; let zh: [Row]; let en: [Row]
        var rows: [Row] { UILang.english ? en : zh.map { Row(head: UILang.zh($0.head), body: UILang.zh($0.body), examples: $0.examples) } }
    }

    let id: String
    let titleZh: String
    let titleEn: String
    /// what to write when it's a sentence of your own (中文, English)
    let taskZh: String
    let taskEn: String
    let pattern: CoursePattern
    /// Lang: 1 華語, 4 日語, 5 瑞典語
    let lang: Int
    /// (a dictionary sentence with one of these isn't this structure: 先生 for 先…再…)
    let not: [String]
    let zh: String
    let en: String
    /// more sentences with it, and what they mean (only to read)
    let more: [Example]
    let fills: [Fill]
    let orders: [Order]
    /// a sentence to put together when the AI can't check one of your own (nil: one of the orders)
    let puzzle: Order?
    let pairs: [Pair]
    let details: [Detail]
    let level: Int
    let unit: Int

    var title: String { UILang.english && !titleEn.isEmpty ? titleEn : UILang.zh(titleZh) }
    var why: String { UILang.english ? en : UILang.zh(zh) }
    var task: String { UILang.english ? taskEn : UILang.zh(taskZh) }
    /// between the words of its sentences
    var space: String { lang == 5 ? " " : "" }
    /// where it is in a sentence (nil: it isn't, or it's a word that only looks like it)
    /// (readings: 華語, each character's reading there, when it's known: 將 read ㄑㄧㄤ isn't the 將 of the course)
    func find(_ s: String, _ readings: [String]? = nil) -> [Range<String.Index>]? {
        guard !pattern.isEmpty, !not.contains(where: { s.contains($0) }) else { return nil }
        return pattern.match(s, readings)
    }
    /// in one of the dictionary's sentences
    func find(_ x: ZhEx) -> [Range<String.Index>]? { find(x.h) == nil ? nil : find(x.h, lang == 1 ? CourseReading.of(x) : nil) }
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
    var title: String { UILang.english ? en : UILang.zh(zh) }
    static func == (a: CourseUnit, b: CourseUnit) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum GrammarCourse {
    static let levels = ["A1", "A2", "B1", "B2", "C1", "C2"]
    /// days to the next review at each level, and the level a point is 認識 from
    static let steps: [Double] = [0, 1, 3, 7, 16, 35, 80]
    static let knownLevel = 3

    private static let zhUnits = load("grammar_course", 1)
    private static let jaUnits = load("grammar_ja", 4)
    private static let svUnits = load("grammar_sv", 5)
    private static let zhPoints = zhUnits.flatMap(\.points)
    private static let jaPoints = jaUnits.flatMap(\.points)
    private static let svPoints = svUnits.flatMap(\.points)

    /// the languages with a course
    static func has(_ lang: Int) -> Bool { lang == 1 || lang == 4 || lang == 5 }
    static func units(_ lang: Int) -> [CourseUnit] { lang == 1 ? zhUnits : lang == 4 ? jaUnits : lang == 5 ? svUnits : [] }
    static func points(_ lang: Int) -> [CoursePoint] { lang == 1 ? zhPoints : lang == 4 ? jaPoints : lang == 5 ? svPoints : [] }

    private static func load(_ file: String, _ lang: Int) -> [CourseUnit] {
        guard let u = Bundle.main.url(forResource: file, withExtension: "json"), let d = try? Data(contentsOf: u),
              let top = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let us = top["units"] as? [[String: Any]] else { return [] }
        return us.enumerated().map { n, u in
            let lv = levels.firstIndex(of: u["lv"] as? String ?? "") ?? 0
            let ps = (u["points"] as? [[String: Any]] ?? []).map { p -> CoursePoint in
                func text(_ k: String) -> String { p[k] as? String ?? "" }
                func rows(_ k: String) -> [[Any]] { p[k] as? [[Any]] ?? [] }
                return CoursePoint(
                    id: text("id"), titleZh: text("t"), titleEn: text("te"),
                    taskZh: (p["wt"] as? [String])?.first ?? "", taskEn: (p["wt"] as? [String])?.last ?? "", pattern: CoursePattern(text("p"), words: lang == 5), lang: lang,
                    not: text("n").split(separator: "／").map(String.init), zh: text("zh"), en: text("en"),
                    more: (p["e"] as? [[String]] ?? []).compactMap { $0.count == 2 ? .init(text: $0[0], en: $0[1]) : nil },
                    fills: rows("s").compactMap { r in
                        guard r.count >= 3, let t = r[0] as? String, let e = r[1] as? String, let w = r[2] as? [String] else { return nil }
                        return .init(text: t, en: e, wrong: w)
                    },
                    orders: rows("o").compactMap { r in
                        guard r.count >= 3, let t = r[0] as? [String], let e = r[1] as? String, let a = r[2] as? [String] else { return nil }
                        return .init(pieces: t, en: e, also: a)
                    },
                    puzzle: {
                        guard let r = p["pz"] as? [Any], r.count >= 3, let t = r[0] as? [String], let e = r[1] as? String, let a = r[2] as? [String] else { return nil }
                        return .init(pieces: t, en: e, also: a)
                    }(),
                    pairs: rows("x").compactMap { r in
                        guard let t = r as? [String], t.count >= 4 else { return nil }
                        return .init(wrong: t[0], right: t[1], zh: t[2], en: t[3])
                    },
                    details: rows("d").compactMap { r in
                        guard r.count >= 3, let t = r[0] as? String, let k = CoursePoint.Detail.Kind(rawValue: t) else { return nil }
                        func lines(_ x: Any) -> [CoursePoint.Detail.Row] {
                            (x as? [[Any]] ?? []).compactMap { l in
                                guard l.count >= 3, let h = l[0] as? String, let b = l[1] as? String, let e = l[2] as? [String] else { return nil }
                                return .init(head: h, body: b, examples: e)
                            }
                        }
                        return .init(kind: k, zh: lines(r[1]), en: lines(r[2]))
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
        if let l = want.first?.lang, let zh = store.zh, zh.lang == l {
            let known = l == 1 ? store.zhCharSets().known : []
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
        let sizes = zh.lang == 5 ? 12...90 : zh.lang == 4 ? 6...40 : 6...28
        for i in 0..<n {
            if left.isEmpty { break }
            for s in zh.entries[(start + i) % n].senses {
                for x in s.ex where sizes.contains(x.h.count) && !x.isQuote && !x.h.contains("∥") && !x.h.contains("《") {
                    for p in left where p.find(x) != nil {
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

/// a structure's written parts, to find it in a sentence: "雖然…但是／可是". words (瑞典語): each part is whole words, with a
/// space at both ends of it
struct CoursePattern {
    let parts: [[String]]
    let words: Bool

    init(_ s: String, words: Bool) {
        self.words = words
        parts = s.split(separator: "…").map { $0.split(separator: "／").map(String.init) }.filter { !$0.isEmpty }
    }

    var isEmpty: Bool { parts.isEmpty }

    /// where each part is, one after the other (nil: not all there)
    func match(_ text: String, _ readings: [String]? = nil) -> [Range<String.Index>]? {
        guard !parts.isEmpty else { return nil }
        // (in Swedish: small letters, and a space for whatever isn't a letter, one for one, so the places stay the same)
        let t = words ? " " + String(text.map { c -> Character in
            guard c.isLetter || c.isNumber else { return " " }
            let l = c.lowercased()
            return l.count == 1 ? Character(l) : c
        }) + " " : text
        var out: [Range<String.Index>] = []
        var from = t.startIndex
        for alts in parts {
            var best: Range<String.Index>?
            for a in alts {
                var here = t.range(of: a, range: from..<t.endIndex)
                if let readings, !words {
                    // (read another way there: the next place)
                    while let h = here, !CourseReading.fits(a, t.distance(from: t.startIndex, to: h.lowerBound), readings) {
                        here = t.range(of: a, range: t.index(after: h.lowerBound)..<t.endIndex)
                    }
                }
                guard let r = here else { continue }
                if let b = best, b.lowerBound < r.lowerBound || (b.lowerBound == r.lowerBound && b.upperBound >= r.upperBound) { continue }
                best = r
            }
            guard let b = best else { return nil }
            if words {
                // (without the spaces around it; the text itself has none before it)
                let a = t.distance(from: t.startIndex, to: b.lowerBound), z = t.distance(from: t.startIndex, to: b.upperBound)
                out.append(text.index(text.startIndex, offsetBy: a)..<text.index(text.startIndex, offsetBy: z - 2))
                // (the space after it may be the next one's space before)
                from = t.index(before: b.upperBound)
            } else {
                out.append(b)
                from = b.upperBound
            }
        }
        return out
    }
}

/// 華語: how a structure's characters are read when they are that structure (將 ㄐㄧㄤ, not ㄐㄧㄤˋ or ㄑㄧㄤ; 得 ˙ㄉㄜ, not
/// ㄉㄜˊ or ㄉㄟˇ). Only the characters with more than one reading; 一 and 不 change their tones by the next one
enum CourseReading {
    private static let one: [Character: Set<String>] = [
        "將": ["ㄐㄧㄤ"], "更": ["ㄍㄥˋ"], "了": ["˙ㄌㄜ"], "都": ["ㄉㄡ"], "還": ["ㄏㄞˊ"], "比": ["ㄅㄧˇ"], "使": ["ㄕˇ"],
        "於": ["ㄩˊ"], "其": ["ㄑㄧˊ"], "當": ["ㄉㄤ"], "差": ["ㄔㄚ", "ㄔㄚˋ"], "相": ["ㄒㄧㄤ"], "禁": ["ㄐㄧㄣ"],
        "便": ["ㄅㄧㄢˋ"], "只": ["ㄓˇ"], "難": ["ㄋㄢˊ"], "與": ["ㄩˇ"], "好": ["ㄏㄠˇ"], "地": ["˙ㄉㄜ"], "嗎": ["˙ㄇㄚ"],
        "幾": ["ㄐㄧ"], "否": ["ㄈㄡˇ"], "著": ["˙ㄓㄜ"], "為": ["ㄨㄟˋ", "ㄨㄟˊ"], "要": ["ㄧㄠˋ"], "說": ["ㄕㄨㄛ"],
        "看": ["ㄎㄢˋ"], "從": ["ㄘㄨㄥˊ"], "的": ["˙ㄉㄜ"], "過": ["ㄍㄨㄛˋ"], "會": ["ㄏㄨㄟˋ"], "乾": ["ㄍㄢ"],
        "論": ["ㄌㄨㄣˋ"], "既": ["ㄐㄧˋ"],
    ]
    /// 得: by the word it's in
    private static let de = ["得": "˙ㄉㄜ", "免得": "˙ㄉㄜ", "得以": "ㄉㄜˊ", "不得不": "ㄉㄜˊ", "難得": "ㄉㄜˊ"]

    /// a sentence's readings, one for each character ("": none known); nil when it has none
    static func of(_ x: ZhEx) -> [String]? {
        guard !x.code.isEmpty else { return nil }
        var out: [String] = []
        for p in ZhDict.pieces(x) { for i in p.text.indices { out.append(p.tw.flatMap { i < $0.count ? $0[i] : nil } ?? "") } }
        return out.count == x.h.count ? out : nil
    }

    static func fits(_ part: String, _ at: Int, _ readings: [String]) -> Bool {
        for (i, c) in part.enumerated() where at + i < readings.count {
            let r = readings[at + i]
            guard !r.isEmpty, r != "_", r != "-" else { continue }
            if c == "得" { if let want = de[part], want != r { return false } }
            else if let want = one[c], !want.contains(r) { return false }
        }
        return true
    }
}

/// the course's points in the dictionary's sentences that you don't know yet
enum CourseMarks {
    static let key = "courseMarks"
    @MainActor private static var kept: [String: [String]] = [:]
    @MainActor private static var byId: [String: CoursePoint] = [:]

    /// (what's in a sentence is looked for once; which of them you don't know, each time)
    @MainActor
    static func unknown(_ x: ZhEx, _ store: Store) -> [CoursePoint] {
        let l = store.lang, text = x.h
        guard GrammarCourse.has(l), text.count <= 200 else { return [] }
        let k = "\(l)|" + text + "|" + x.code
        let ids: [String]
        if let had = kept[k] { ids = had } else {
            let found = GrammarCourse.points(l).filter { $0.find(x) != nil }
            for p in found { byId[p.id] = p }
            ids = found.map(\.id)
            if kept.count > 3000 { kept = [:] }
            kept[k] = ids
        }
        return ids.compactMap { store.courseState($0).known ? nil : byId[$0] }
    }
    /// a word that is a grammar point's (雖然, 把, trots), read as the point is: the points you don't know
    @MainActor
    static func ofWord(_ word: String, _ reading: [String], _ store: Store) -> [CoursePoint] {
        guard GrammarCourse.has(store.lang), !word.isEmpty, store.lang != 1 || CourseReading.fits(word, 0, reading) else { return [] }
        let w = store.lang == 5 ? word.lowercased() : word
        return GrammarCourse.points(store.lang).filter { p in
            !store.courseState(p.id).known
                && p.pattern.parts.contains { $0.contains { $0.trimmingCharacters(in: .whitespaces) == w } }
        }
    }
    /// how many characters into the text each marked part is
    static func places(_ x: ZhEx, _ points: [CoursePoint]) -> [Range<Int>] {
        let text = x.h
        return points.flatMap { p in
            (p.find(x) ?? []).map { r in
                text.distance(from: text.startIndex, to: r.lowerBound)..<text.distance(from: text.startIndex, to: r.upperBound)
            }
        }
    }
}

/// where you are with one point
struct CourseState {
    /// 0–6 (3 and up: 認識)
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
    /// "華語|<id>"; a 日語 or 瑞典語 point's id says its language
    private static func courseKey(_ id: String) -> String { (id.hasPrefix("ja_") ? "日語|" : id.hasPrefix("sv_") ? "瑞典語|" : "華語|") + id }

    func courseState(_ id: String) -> CourseState { CourseState(progress.course[Store.courseKey(id)]) }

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
        keepCourse(Store.courseKey(id), s.kept)
    }

    /// moved by hand, as a word: to 認識, or back to 不熟
    func setCourse(_ id: String, known: Bool) {
        var s = courseState(id)
        let now = Date().timeIntervalSince1970
        s.level = known ? max(s.level, GrammarCourse.knownLevel) : min(s.level, 1)
        s.due = known ? now + GrammarCourse.steps[s.level] * 86_400 : now
        s.last = now
        keepCourse(Store.courseKey(id), s.kept)
    }

    /// a whole unit marked 認識, or back to 不熟; what they were before, for 復原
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
            after[Store.courseKey(p.id)] = s.kept
        }
        if !after.isEmpty { keepCourses(after) }
        return before
    }
    /// 復原 (as of now, so it's the newest on every device)
    func restoreCourse(_ before: [String: [Double]]) {
        let now = Date().timeIntervalSince1970
        keepCourses(Dictionary(uniqueKeysWithValues: before.map { id, v in
            (Store.courseKey(id), v.enumerated().map { $0.offset == 2 ? now : $0.element })
        }))
    }

    /// (of the language open)
    var courseKnown: [CoursePoint] { GrammarCourse.points(lang).filter { courseState($0.id).known } }
    var courseLearning: [CoursePoint] { GrammarCourse.points(lang).filter { let s = courseState($0.id); return s.tried && !s.known } }
    var courseDue: [CoursePoint] { GrammarCourse.points(lang).filter { courseState($0.id).isDue }.sorted { courseState($0.id).due < courseState($1.id).due } }
    /// the next point of the course not begun yet
    var courseNext: CoursePoint? { GrammarCourse.points(lang).first { !courseState($0.id).tried } }
}
