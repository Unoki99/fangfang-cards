import SwiftUI

// MARK: - 語法點 (轉換 → 語法 → 語法點)
//
// The grammar structures you're learning, kept: each with your own explanation and/or one the AI wrote, example
// sentences found in the dictionary (sorted by the AI, so they really use the structure), the points it must be told
// apart from (with what tells them apart), and practice: filling in the structure in a sentence, and writing your own
// sentences with it (the AI corrects them). Practice moves a point up or down a ladder of levels, and comes back when
// it's due.
//
// A structure is written as its parts with … between them: 連…都…, 一…就…, 固然…可是… A part can have alternatives,
// with ／: 固然…可是／也…. A sentence has the structure when it has all the parts, in that order.

struct GrammarPattern {
    /// the parts, in order; each with its alternatives
    let parts: [[String]]

    init(_ s: String) {
        // (… ... ⋯ * ～ ~ ＋ + _ ＿ and Latin letters (V, N, sb, sth) are gaps; ／ / | ｜ separate alternatives)
        var parts: [[String]] = []
        var cur = ""
        func flush() {
            let alts = cur.split(whereSeparator: { "／/|｜".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !alts.isEmpty { parts.append(alts) }
            cur = ""
        }
        for ch in s {
            if "…⋯*～~＋+_＿.。，, 　()（）[]【】「」".contains(ch) || (ch.isASCII && ch.isLetter) || ch.isNumber {
                flush()
            } else {
                cur.append(ch)
            }
        }
        flush()
        self.parts = parts
    }

    var isEmpty: Bool { parts.isEmpty }

    /// where each part is in the sentence (one alternative each, in order, each after the one before; nil: not all
    /// there)
    func match(_ text: String) -> [Range<String.Index>]? {
        guard !parts.isEmpty else { return nil }
        var out: [Range<String.Index>] = []
        var from = text.startIndex
        for alts in parts {
            var best: Range<String.Index>?
            for a in alts {
                if let r = text.range(of: a, range: from..<text.endIndex), best == nil || r.lowerBound < best!.lowerBound { best = r }
            }
            guard let b = best else { return nil }
            out.append(b)
            from = b.upperBound
        }
        return out
    }

    /// how it's said to the AI: 固然…可是／也
    var shown: String { parts.map { $0.joined(separator: "／") }.joined(separator: "…") }
}

/// one grammar point, kept
struct GrammarPoint: Codable, Identifiable, Equatable {
    struct Example: Codable, Identifiable, Equatable {
        var id = UUID()
        var text: String
        var trans: String = ""
        /// the dictionary word it was found under
        var entry: String = ""
        /// 台語: its reading's codes (to show how it's read)
        var codes: String = ""
        /// the AI looked: it really is this structure (nil: not looked at)
        var ai: Bool? = nil
        /// what the AI said about how it's used here
        var note: String = ""
    }
    struct Attempt: Codable, Equatable {
        var date: Date
        var right: Bool
        /// 0 fill in, 1 your own sentence
        var kind: Int
    }
    var id = UUID()
    var lang: Int
    var title: String
    /// your own explanation: its 概要 box (mine) and the other boxes (parts, by GrammarRubric id)
    var mine: String = ""
    var parts: [String: String] = [:]
    /// the AI's explanation, a box each (aiText: one from before it was cut into boxes)
    var aiText: String = ""
    var aiParts: [String: String] = [:]
    var examples: [Example] = []
    /// not this structure (the AI said, or you took it out): not offered again
    var rejected: [String] = []
    /// found in the dictionary, not looked at yet (swiped: kept as examples, or not this structure)
    var pending: [Example] = []
    var links: [UUID] = []
    /// what tells this one and a linked one apart (the AI), by the other's id
    var compare: [String: String] = [:]
    /// the ladder: 0 new … 7 known well; due: when it's practised again
    var level = 0
    var due = Date()
    var attempts: [Attempt] = []
    var made = Date()
    /// last changed (備份與同步: of two devices' copies, the newer is kept)
    var edited = Date()

    init(lang: Int, title: String) { self.lang = lang; self.title = title }

    // (read with everything but its name and language optional: a point kept by an older version, or sent by
    // another device's, is read all the same)
    enum CodingKeys: String, CodingKey {
        case id, lang, title, mine, parts, aiText, aiParts, examples, rejected, pending, links, compare, level, due, attempts, made, edited
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        lang = try c.decode(Int.self, forKey: .lang)
        title = try c.decode(String.self, forKey: .title)
        mine = try c.decodeIfPresent(String.self, forKey: .mine) ?? ""
        aiText = try c.decodeIfPresent(String.self, forKey: .aiText) ?? ""
        parts = try c.decodeIfPresent([String: String].self, forKey: .parts) ?? [:]
        aiParts = try c.decodeIfPresent([String: String].self, forKey: .aiParts) ?? [:]
        examples = try c.decodeIfPresent([Example].self, forKey: .examples) ?? []
        rejected = try c.decodeIfPresent([String].self, forKey: .rejected) ?? []
        pending = try c.decodeIfPresent([Example].self, forKey: .pending) ?? []
        links = try c.decodeIfPresent([UUID].self, forKey: .links) ?? []
        compare = try c.decodeIfPresent([String: String].self, forKey: .compare) ?? [:]
        level = try c.decodeIfPresent(Int.self, forKey: .level) ?? 0
        due = try c.decodeIfPresent(Date.self, forKey: .due) ?? Date()
        attempts = try c.decodeIfPresent([Attempt].self, forKey: .attempts) ?? []
        made = try c.decodeIfPresent(Date.self, forKey: .made) ?? Date()
        edited = try c.decodeIfPresent(Date.self, forKey: .edited) ?? made
    }

    /// your own text for a box
    func own(_ r: String) -> String { r == "summary" ? mine : parts[r] ?? "" }
    /// the AI's text for a box (one written before the boxes: cut at its headings)
    var aiSections: [String: String] { aiParts.isEmpty ? GrammarRubric.split(aiText) : aiParts }
    var hasExplanation: Bool { !mine.isEmpty || parts.values.contains { !$0.isEmpty } || !aiText.isEmpty || !aiParts.isEmpty }
    /// your own explanation, the boxes one after another (for the AI)
    var ownText: String {
        GrammarRubric.all.compactMap { r in let t = own(r.id); return t.isEmpty ? nil : r.en + ": " + t }.joined(separator: "\n")
    }

    /// the ladder worked out again from the answers (two devices' answers put together)
    mutating func replay() {
        guard !attempts.isEmpty else { return }
        var l = 0, d = made
        for a in attempts.sorted(by: { $0.date < $1.date }) {
            if a.right { l = min(Self.steps.count - 1, l + 1); d = a.date.addingTimeInterval(Self.steps[l] * 86400) }
            else { l = max(0, l - 1); d = a.date.addingTimeInterval(10 * 60) }
        }
        level = l; due = d
    }

    var pattern: GrammarPattern { GrammarPattern(title) }
    var good: [Example] { examples.filter { $0.ai != false } }
    var accuracy: Double? {
        let last = attempts.suffix(20)
        guard !last.isEmpty else { return nil }
        return Double(last.filter(\.right).count) / Double(last.count)
    }
    /// days to the next practice at each level
    static let steps: [Double] = [0, 1, 2, 4, 8, 16, 35, 80]
}

@MainActor
final class GrammarPoints: ObservableObject {
    static let shared = GrammarPoints()
    @Published private(set) var all: [GrammarPoint] = []
    /// points deleted, and when (備份與同步: so another device's copy doesn't bring them back)
    private var deleted: [String: Date] = [:]

    private static var dir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private static var file: URL { dir.appendingPathComponent("grammarPoints.json") }
    private static var deletedFile: URL { dir.appendingPathComponent("grammarPointsDeleted.json") }

    init() {
        if let d = try? Data(contentsOf: Self.file), let a = try? JSONDecoder().decode([GrammarPoint].self, from: d) { all = a }
        if let d = try? Data(contentsOf: Self.deletedFile), let a = try? JSONDecoder().decode([String: Date].self, from: d) { deleted = a }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: Self.file, options: .atomic) }
        if let d = try? JSONEncoder().encode(deleted) { try? d.write(to: Self.deletedFile, options: .atomic) }
    }

    /// another user: their 語法點 read
    func reload() {
        all = []; deleted = [:]
        if let d = try? Data(contentsOf: Self.file), let a = try? JSONDecoder().decode([GrammarPoint].self, from: d) { all = a }
        if let d = try? Data(contentsOf: Self.deletedFile), let a = try? JSONDecoder().decode([String: Date].self, from: d) { deleted = a }
    }

    // MARK: 備份與同步

    /// what goes into this device's file in the sync folder
    func syncObject() -> [String: Any] {
        let pts = (try? JSONEncoder().encode(all)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? []
        return ["points": pts, "deleted": deleted.mapValues { $0.timeIntervalSinceReferenceDate }]
    }

    /// another device's points put together with these: the newer copy of each point kept, both devices' answers
    /// put together (its level and next practice worked out from all of them), the deleted ones deleted here too
    func merge(_ any: Any?) {
        guard let o = any as? [String: Any] else { return }
        var changed = false
        for (k, t) in o["deleted"] as? [String: Double] ?? [:] {
            let d = Date(timeIntervalSinceReferenceDate: t)
            if (deleted[k] ?? .distantPast) < d { deleted[k] = d; changed = true }
        }
        let before = all.count
        all.removeAll { p in (deleted[p.id.uuidString]).map { $0 >= p.edited } ?? false }
        if all.count != before { changed = true }
        let theirs: [GrammarPoint] = (o["points"]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { try? JSONDecoder().decode([GrammarPoint].self, from: $0) } ?? []
        func key(_ a: GrammarPoint.Attempt) -> String { "\(Int(a.date.timeIntervalSince1970 * 1000))|\(a.kind)|\(a.right)" }
        for q in theirs {
            if let d = deleted[q.id.uuidString], d >= q.edited { continue }
            guard let i = all.firstIndex(where: { $0.id == q.id }) else { all.append(q); changed = true; continue }
            let mine = all[i]
            var m = mine.edited >= q.edited ? mine : q
            var seen = Set(mine.attempts.map(key))
            var att = mine.attempts
            for a in q.attempts where seen.insert(key(a)).inserted { att.append(a) }
            att.sort { $0.date < $1.date }
            m.attempts = att
            m.rejected = Array(Set(mine.rejected + q.rejected))
            if att.count != mine.attempts.count { m.replay() }
            if m != mine { all[i] = m; changed = true }
        }
        if changed { save() }
    }

    func of(_ lang: Int) -> [GrammarPoint] { all.filter { $0.lang == lang } }
    func point(_ id: UUID) -> GrammarPoint? { all.first { $0.id == id } }

    @discardableResult
    func add(_ title: String, lang: Int) -> GrammarPoint {
        let p = GrammarPoint(lang: lang, title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        all.append(p)
        save()
        return p
    }

    func update(_ p: GrammarPoint) {
        guard let i = all.firstIndex(where: { $0.id == p.id }) else { return }
        var q = p
        q.edited = Date()
        all[i] = q
        save()
    }

    func remove(_ id: UUID) {
        all.removeAll { $0.id == id }
        deleted[id.uuidString] = Date()
        for i in all.indices { all[i].links.removeAll { $0 == id }; all[i].compare[id.uuidString] = nil }
        save()
    }

    /// two points linked (both ways), to be told apart
    func link(_ a: UUID, _ b: UUID, on: Bool) {
        guard a != b else { return }
        for i in all.indices where all[i].id == a || all[i].id == b { all[i].edited = Date() }
        for i in all.indices {
            if all[i].id == a { if on { if !all[i].links.contains(b) { all[i].links.append(b) } } else { all[i].links.removeAll { $0 == b } } }
            if all[i].id == b { if on { if !all[i].links.contains(a) { all[i].links.append(a) } } else { all[i].links.removeAll { $0 == a } } }
        }
        save()
    }

    /// practised: up the ladder when right (due later), down when wrong (due again soon)
    func practised(_ id: UUID, right: Bool, kind: Int) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        var p = all[i]
        p.attempts.append(.init(date: Date(), right: right, kind: kind))
        p.edited = Date()
        if p.attempts.count > 200 { p.attempts.removeFirst(p.attempts.count - 200) }
        if right {
            p.level = min(GrammarPoint.steps.count - 1, p.level + 1)
            p.due = Date().addingTimeInterval(GrammarPoint.steps[p.level] * 86400)
        } else {
            p.level = max(0, p.level - 1)
            p.due = Date().addingTimeInterval(10 * 60)
        }
        all[i] = p
        save()
    }
}

// MARK: - finding sentences, and the AI

enum GrammarFind {
    /// sentences in the dictionary with all the structure's parts, in order (the shorter first), leaving out the ones
    /// already there or taken out
    static func candidates(_ p: GrammarPoint, dict: Dict?, zh: ZhDict?, limit: Int = 120) async -> [GrammarPoint.Example] {
        let pat = p.pattern
        guard !pat.isEmpty else { return [] }
        let skip = Set(p.examples.map(\.text) + p.rejected + p.pending.map(\.text))
        return await Task.detached(priority: .userInitiated) { () -> [GrammarPoint.Example] in
            var out: [GrammarPoint.Example] = []
            var seen = Set<String>()
            if let dict {
                for (entry, senses) in dict.raw.ex {
                    for exs in senses {
                        for e in exs where !e.isEmpty {
                            let t = e[0]
                            guard !skip.contains(t), pat.match(t) != nil, seen.insert(t).inserted else { continue }
                            out.append(.init(text: t, trans: e.count > 2 ? e[2] : "", entry: entry, codes: e.count > 1 ? e[1] : ""))
                        }
                    }
                }
            } else if let zh {
                for e in zh.entries {
                    // (a quick look first: the first part's characters somewhere in its sentences)
                    for s in e.senses {
                        for x in s.ex {
                            let t = x.h
                            guard !skip.contains(t), pat.match(t) != nil, seen.insert(t).inserted else { continue }
                            out.append(.init(text: t, trans: x.src, entry: e.h))
                        }
                    }
                    if out.count > limit * 4 { break }
                }
            }
            return Array(out.sorted { $0.text.count < $1.text.count }.prefix(limit))
        }.value
    }

    static func langName(_ lang: Int) -> String {
        lang == 0 ? "Taiwanese Hokkien (台語)" : lang == 2 ? "Cantonese (粵語)" : lang == 3 ? "Hakka (客語)" : lang == 4 ? "Japanese" : "Mandarin Chinese (華語)"
    }
    /// 設定: what the AI writes its explanations, comparisons, notes and corrections in
    static let explainLangKey = "grammarExplainLang"
    /// the choices: code, name ("": the app's own language)
    static let explainLangs: [(String, String)] = [
        ("", "跟 App 一樣"), ("zh", "繁體中文"), ("tw", "台語（漢字）"), ("en", "English"), ("sv", "Svenska"), ("ja", "日本語"), ("yue", "粵語（廣東話）"),
    ]
    static var answerLang: String {
        switch UserDefaults.standard.string(forKey: explainLangKey) ?? "" {
        case "zh": return "Traditional Chinese (繁體中文, Taiwan usage)"
        case "tw": return "Taiwanese Hokkien written in Han characters (台語漢字, following the Ministry of Education's recommended characters), with Taiwanese grammar terms explained simply"
        case "en": return "English"
        case "sv": return "Swedish"
        case "ja": return "Japanese"
        case "yue": return "written Cantonese (粵語白話文, traditional characters)"
        default: return UILang.english ? "English" : UILang.hans ? "Simplified Chinese (简体中文)" : "Traditional Chinese (繁體中文, Taiwan usage)"
        }
    }

    /// (whatever language the explanation is in, the language learnt stays in its characters)
    private static var keepHan: String {
        "Whatever language you write in, always write the grammar point, its parts, every example sentence and every word or phrase of the language being learnt in its original Chinese characters (never only romanised, never only translated); a translation may follow in parentheses."
    }

    private static func structureNote(_ p: GrammarPoint) -> String {
        p.pattern.parts.count > 1
            ? "This structure has \(p.pattern.parts.count) separated parts (\(p.pattern.shown)); a sentence only has it when all the parts are there AND they work together as this one structure (not just the same characters appearing by chance or in another meaning). A part written with ／ may be any of its alternatives."
            : "This structure is \(p.pattern.shown); a sentence only has it when that word or construction is used with THIS grammatical function and meaning (not the same characters in another word or another use)."
    }

    /// the AI's explanation of the point's grammar (not a general one)
    /// the AI's explanation, a box each (GrammarRubric)
    static func explain(_ p: GrammarPoint) async throws -> [String: String] {
        // (in two halves, asked at the same time: each answer half as long, so quicker, and not cut off; one half
        // failing still leaves the other)
        async let a = explainPart(p, ["summary", "plain", "form", "position"])
        async let b = explainPart(p, ["meaning", "limits", "contrast", "mistakes", "examples"])
        var ra: Result<[String: String], Error>, rb: Result<[String: String], Error>
        do { ra = .success(try await a) } catch { ra = .failure(error) }
        do { rb = .success(try await b) } catch { rb = .failure(error) }
        var out: [String: String] = [:]
        if case .success(let x) = ra { out.merge(x) { o, _ in o } }
        if case .success(let x) = rb { out.merge(x) { o, _ in o } }
        if out.isEmpty {
            if case .failure(let e) = ra { throw e }
            if case .failure(let e) = rb { throw e }
        }
        return out
    }

    private static let partAsks: [String: String] = [
        "summary": "1–2 sentences: what the structure does.",
        "plain": "a clear, everyday definition for someone who reads the explanation's language: what it means, said simply; the closest way(s) to say the same thing in the explanation's language (e.g. in English \"not only … but also\", \"both … and\"), and where that equivalent fits and where it doesn't; then 2 example sentences, each followed by a natural translation into the explanation's language that shows which words carry the structure's meaning.",
        "form": "each part and what can fill each slot (which word classes, phrases or clauses).",
        "position": "its syntactic position (where the parts and the subject go).",
        "meaning": "what each part contributes, how the parts relate (concession, condition, sequence…), its semantic and pragmatic effect.",
        "limits": "restrictions (aspect, negation, subjects, word order, register).",
        "contrast": "how it differs from the closest similar structures.",
        "mistakes": "typical learner mistakes.",
        "examples": "3 short natural example sentences, one per line, each with the parts marked with 【】.",
    ]

    private static func explainPart(_ p: GrammarPoint, _ ids: [String]) async throws -> [String: String] {
        let own = p.ownText
        let asks = ids.map { "\"\($0)\": " + (partAsks[$0] ?? "") }.joined(separator: "\n")
        let shape = "{" + ids.map { "\"\($0)\":\"…\"" }.joined(separator: ",") + "}"
        let prompt = """
        You are a linguist teaching \(langName(p.lang)) grammar to an advanced learner. Explain the grammar point 「\(p.title)」 in \(answerLang).
        \(own.isEmpty ? "" : "The learner's own notes (build on them, correct them if wrong): \(own)\n")\(structureNote(p))
        Go into the grammar itself, not a general gloss. Write only these parts, each separately, concise but precise:
        \(asks)
        \(keepHan)
        Plain text inside each part, no headings in them, no markdown symbols like # or *; short lists may use "1." lines. Answer JSON only: \(shape)
        """
        let j = try await Gemini.ask(prompt, think: true)
        var out: [String: String] = [:]
        for id in ids {
            let t = (j[id] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out[id] = t }
        }
        // (an answer not in parts: cut at its headings)
        if out.isEmpty, let t = j["text"] as? String { out = GrammarRubric.split(t) }
        if out.isEmpty { throw Gemini.Failure.empty }
        return out
    }

    /// what tells two points apart
    static func compare(_ a: GrammarPoint, _ b: GrammarPoint) async throws -> String {
        let prompt = """
        You are a linguist teaching \(langName(a.lang)) grammar. The learner confuses 「\(a.title)」 and 「\(b.title)」. In \(answerLang), explain precisely what tells them apart: form, meaning, the relation between the clauses, restrictions, register, and when one can't replace the other. Give 2 minimal-pair examples (same sentence with each, and why one is odd or different). \(keepHan) Plain text, short sections, no markdown symbols. Answer JSON only: {"text":"…"}.
        """
        let j = try await Gemini.ask(prompt, think: true)
        return (j["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct Check { var right: Bool; var corrected: String; var explain: String }

    /// your own sentence with the point: does it use it, and rightly
    static func check(_ p: GrammarPoint, _ sentence: String) async throws -> Check {
        let prompt = """
        You are a strict but kind \(langName(p.lang)) teacher. The learner wrote a sentence to practise the grammar point 「\(p.title)」.
        \(structureNote(p))
        Sentence: \(sentence)
        \(keepHan)
        Judge: does it use this grammar point (all its parts, working together as the structure), correctly and naturally? Also note other grammar mistakes.
        Answer JSON only: {"corrected":"the sentence corrected (same as given if nothing to change)","explain":"in \(answerLang), one or two short sentences: what's right or wrong about the use of the grammar point, and any other mistake","uses":true,"right":true}
        """
        let j = try await Gemini.ask(prompt, hurry: true)
        let uses = j["uses"] as? Bool ?? false, right = j["right"] as? Bool ?? false
        return Check(right: uses && right, corrected: j["corrected"] as? String ?? sentence, explain: j["explain"] as? String ?? "")
    }
}

// MARK: - the list

struct GrammarPointsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var gp = GrammarPoints.shared
    @State private var newTitle = ""
    @State private var practising: [UUID]?
    @State private var exporting = false
    @FocusState private var addFocus: Bool

    private var lang: Int { Lang.current }
    private var points: [GrammarPoint] { gp.of(lang).sorted { $0.due < $1.due } }
    private var dueNow: [GrammarPoint] { points.filter { $0.due <= Date() } }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    TextField(tr("新語法點，如：連…都…"), text: $newTitle)
                        .scaledFont(17)
                        .focused($addFocus)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button(action: add) { Image(systemName: "plus.circle.fill").scaledFont(22) }.tip("新增")
                        .buttonStyle(.fangPlain).foregroundStyle(T.greenInk)
                        .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel(tr("新增"))
                }
            }
            if !points.isEmpty {
                Section {
                    Button {
                        practising = (dueNow.isEmpty ? points : dueNow).map(\.id)
                    } label: {
                        Label(dueNow.isEmpty ? tr("全部練習") : tr("複習到期（\(dueNow.count)）"), systemImage: "figure.run")
                            .ffFont(.body, .semibold)
                    }.tip("全部練習")
                    .keyboardShortcut("p", modifiers: .command)
                }
                Section {
                    ForEach(points) { p in
                        NavigationLink { GrammarPointPage(id: p.id).environmentObject(store) } label: { row(p) }.tip("#語法點")
                    }
                    .onDelete { ix in for i in ix { gp.remove(points[i].id) } }
                } header: {
                    Text(tr("\(trs(Lang.names[max(0, lang)]))的語法點"))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("語法點"))
        .pageTools()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { exporting = true } label: { Label(tr("匯出 PDF"), systemImage: "square.and.arrow.up") }.barTip("匯出 PDF")
                    .disabled(points.isEmpty)
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }
        .sheet(isPresented: $exporting) {
            GrammarExportSheet(points: points).environmentObject(store)
        }
        .sheet(isPresented: Binding(get: { practising != nil }, set: { if !$0 { practising = nil } })) {
            NavigationStack { GrammarPracticeView(ids: practising ?? []).environmentObject(store) }
        }
        .onAppear { if !store.isZh { store.loadDict() } }
    }

    private func add() {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        gp.add(t, lang: lang)
        newTitle = ""
        addFocus = true
    }

    private func row(_ p: GrammarPoint) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(p.title).scaledFont(18, weight: .semibold).foregroundStyle(T.glyph)
                HStack(spacing: 8) {
                    GrammarLevelBar(level: p.level)
                    Text(tr("例句 \(p.good.count)")).ffFont(.caption).foregroundStyle(T.muted)
                    if !p.links.isEmpty { Image(systemName: "link").ffFont(.caption).foregroundStyle(T.muted) }
                }
            }
            Spacer()
            if p.due <= Date() {
                Text(tr("待複習")).ffFont(.caption2, .bold).foregroundStyle(T.unknownInk)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .overlay(Capsule().stroke(T.unknownEdge, lineWidth: 1))
            } else {
                Text(p.due.formatted(.relative(presentation: .named))).ffFont(.caption2).foregroundStyle(T.muted)
            }
        }
        .padding(.vertical, 2)
    }
}

/// the ladder: how well a point is known (0 to 7)
struct GrammarLevelBar: View {
    let level: Int
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(i < level ? T.knownEdge : T.fnEdge.opacity(0.5))
                    .frame(width: 9, height: 5)
            }
        }
        .accessibilityLabel(tr("程度 \(level)／7"))
    }
}

// MARK: - one point

struct GrammarPointPage: View {
    let id: UUID
    @EnvironmentObject var store: Store
    @ObservedObject private var gp = GrammarPoints.shared
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var mine = ""
    @State private var parts: [String: String] = [:]
    /// the box being written
    @State private var rubric = "summary"
    @State private var busy: String?
    @State private var error: String?
    @State private var practising = false
    @State private var linking = false
    @State private var showRejected = false
    @State private var reviewing = false
    /// writing it (nil: a new point is being written, one with something in it is read)
    @State private var editing: Bool?
    @AppStorage(GrammarFind.explainLangKey) private var explainLang = ""

    private var p: GrammarPoint? { gp.point(id) }

    var body: some View {
        if let p {
            let edit = editing ?? (!p.hasExplanation && p.examples.isEmpty && p.pending.isEmpty)
            Group {
                if edit { editor(p) } else { GrammarEntryView(id: id, onPractise: { practising = true }) }
            }
            .navigationTitle(p.title)
            .pageTools()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(edit ? tr("完成") : tr("編輯")) { editing = !edit }.barTip("完成")
                        .keyboardShortcut("e", modifiers: .command)
                }
            }
            .onAppear { mine = p.mine; parts = p.parts }
            .sheet(isPresented: $practising) { NavigationStack { GrammarPracticeView(ids: [id]).environmentObject(store) } }
            .sheet(isPresented: $reviewing) { NavigationStack { GrammarReviewView(id: id).environmentObject(store) } }
            .sheet(isPresented: $linking) { NavigationStack { linkPicker(p) } }
        } else {
            Text(tr("此語法點已刪除")).foregroundStyle(T.muted)
        }
    }

    @ViewBuilder private func editor(_ p: GrammarPoint) -> some View {
            List {
                Section {
                    TextField(tr("語法點"), text: Binding(get: { p.title }, set: { var q = p; q.title = $0; gp.update(q) }))
                        .scaledFont(24, weight: .semibold)
                    FitRow(spacing: 10) {
                        GrammarLevelBar(level: p.level)
                        if let a = p.accuracy { Text(tr("最近答對 \(Int(a * 100))%")).ffFont(.caption).foregroundStyle(T.muted) }
                        Spacer()
                        Button { practising = true } label: { Label(tr("練習"), systemImage: "figure.run") }.tip("練習")
                            .softButton()
                            .keyboardShortcut("p", modifiers: .command)
                    }
                    if !p.attempts.isEmpty { history(p) }
                }
                explanation(p)
                examples(p)
                links(p)
                if let error { Section { Text(error).ffFont(.footnote).foregroundStyle(T.rustInk) } }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
    }

    /// the last answers, right or wrong, as small bars (the learning curve)
    private func history(_ p: GrammarPoint) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(p.attempts.suffix(40).enumerated()), id: \.offset) { _, a in
                RoundedRectangle(cornerRadius: 1)
                    .fill(a.right ? T.correctInk : T.wrongInk)
                    .frame(width: 5, height: a.right ? 16 : 8)
            }
        }
        .frame(height: 18, alignment: .bottom)
        .accessibilityLabel(tr("練習紀錄"))
    }

    private func ownText(_ r: String) -> String { r == "summary" ? mine : parts[r] ?? "" }
    private func setOwn(_ r: String, _ v: String) {
        if r == "summary" { mine = v } else { parts[r] = v.isEmpty ? nil : v }
        guard var q = gp.point(id) else { return }
        q.mine = mine; q.parts = parts
        gp.update(q)
    }

    @ViewBuilder private func explanation(_ p: GrammarPoint) -> some View {
        Section {
            // your own explanation, a box at a time: the box picked above, written below
            GrammarRubricButtons(selected: [rubric], filled: Set(GrammarRubric.all.map(\.id).filter { !ownText($0).isEmpty })) { r in
                withAnimation(.snappy) { rubric = r }
            }
            .listRowSeparator(.hidden)
            TextEditor(text: Binding(get: { ownText(rubric) }, set: { setOwn(rubric, $0) }))
                .scaledFont(16)
                .frame(minHeight: 90)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if ownText(rubric).isEmpty {
                        Text(tr("寫「\(GrammarRubric.title(rubric))」…")).scaledFont(16).foregroundStyle(T.muted.opacity(0.7))
                            .padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                    }
                }
            let ai = p.aiSections
            if !ai.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label(Gemini.name, systemImage: "sparkles").ffFont(.caption, .bold).foregroundStyle(T.muted)
                    GrammarExplainBoxes(boxes: GrammarRubric.all.compactMap { r in ai[r.id].map { (r.id, "", $0) } })
                }
            }
            Button {
                run("explain") {
                    var q = p; q.mine = mine; q.parts = parts
                    let t = try await GrammarFind.explain(q)
                    // (the point as it is now: changed meanwhile, kept)
                    if var now = gp.point(id) { now.aiParts = t; now.aiText = ""; gp.update(now) }
                }
            } label: {
                Label(busy == "explain" ? tr("產生說明中…") : (p.aiText.isEmpty ? tr("AI 語法說明") : tr("重新產生")), systemImage: "sparkles")
            }.tip("產生說明中…")
            .disabled(busy != nil || !Gemini.on)
            // (which language the AI writes in)
            Picker(tr("AI 語言"), selection: $explainLang) {
                ForEach(GrammarFind.explainLangs, id: \.0) { l in Text(trs(l.1)).tag(l.0) }
            }.tip("AI 語言")
            .pickerStyle(.menu)
        } header: {
            Text(tr("說明"))
        } footer: {
            HelpNote(tr("上面寫你自己的說明；AI 的說明會講這個語法的結構、每個部分的作用、限制和常見的錯。"))
        }
    }

    @ViewBuilder private func examples(_ p: GrammarPoint) -> some View {
        Section {
            ForEach(p.examples.filter { showRejected || $0.ai != false }) { e in exampleRow(p, e) }
            if !p.pending.isEmpty {
                Button { reviewing = true } label: {
                    Label(tr("挑例句（\(p.pending.count)）"), systemImage: "hand.draw")
                }.tip("挑例句（{0}）")
                .keyboardShortcut("r", modifiers: .command)
            }
            Button {
                run("find") {
                    let found = await GrammarFind.candidates(p, dict: store.isZh ? nil : store.dict, zh: store.isZh ? store.zh : nil)
                    if found.isEmpty { error = trs("沒有符合的例句"); return }
                    guard var q = gp.point(id) else { return }
                    q.pending += found
                    gp.update(q)
                    reviewing = true
                }
            } label: {
                Label(busy == "find" ? tr("找例句中…") : tr("從詞典找例句"), systemImage: "text.magnifyingglass")
            }.tip("找例句中…")
            .disabled(busy != nil || p.pattern.isEmpty)
            .keyboardShortcut("f", modifiers: [.command, .shift])
        } header: {
            Text(tr("例句（\(p.good.count)）"))
        } footer: {
            HelpNote(tr("找到有全部部分的句子以後，一句一句挑：往右滑留下當例句，往左滑不是這個語法點（不會再出現）。例句往左滑可以拿掉。"))
        }
    }

    private func exampleRow(_ p: GrammarPoint, _ e: GrammarPoint.Example) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(GrammarHighlight.text(e.text, p.pattern)).scaledFont(18).textSelection(.enabled)
            }
            if !store.isZh, !e.codes.isEmpty, let d = store.dict {
                Text(d.sentenceText(e.codes, rom, place: place, han: e.text, zh: e.trans)).latFont(13).foregroundStyle(T.readingInk)
            }
            if !e.trans.isEmpty { Text(e.trans).ffFont(.footnote).foregroundStyle(T.muted) }
            if !e.note.isEmpty { Text(e.note).ffFont(.caption).foregroundStyle(e.ai == false ? T.rustInk : T.greenInk) }
        }
        .padding(.vertical, 2)
        .swipeActions {
            Button(role: .destructive) { drop(e) } label: { Label(tr("拿掉"), systemImage: "minus.circle") }
        }
        .contextMenu {
            Button(role: .destructive) { drop(e) } label: { Label(tr("拿掉"), systemImage: "minus.circle") }
        }
    }

    @ViewBuilder private func links(_ p: GrammarPoint) -> some View {
        Section {
            ForEach(p.links, id: \.self) { lid in
                if let o = gp.point(lid) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(o.title).scaledFont(17, weight: .semibold)
                            Spacer()
                            Button(p.compare[lid.uuidString] == nil ? tr("AI 比較") : tr("重新比較")) {
                                run("cmp" + lid.uuidString) {
                                    let t = try await GrammarFind.compare(p, o)
                                    if var q = gp.point(id) { q.compare[lid.uuidString] = t; gp.update(q) }
                                    if var r = gp.point(lid) { r.compare[id.uuidString] = t; gp.update(r) }
                                }
                            }.tip("AI 比較")
                            .softButton()
                            .disabled(busy != nil || !Gemini.on)
                        }
                        if busy == "cmp" + lid.uuidString { ProgressView() }
                        if let t = p.compare[lid.uuidString] {
                            Text(t).scaledFont(15).foregroundStyle(T.glyph).textSelection(.enabled)
                        }
                    }
                    .swipeActions { Button(role: .destructive) { gp.link(id, lid, on: false) } label: { Label(tr("取消連結"), systemImage: "link") } }
                }
            }
            Button { linking = true } label: { Label(tr("連結易混淆語法"), systemImage: "link.badge.plus") }.tip("連結易混淆語法")
                .keyboardShortcut("l", modifiers: .command)
        } header: {
            Text(tr("易混淆"))
        }
    }

    private func linkPicker(_ p: GrammarPoint) -> some View {
        List {
            ForEach(gp.of(p.lang).filter { $0.id != id }) { o in
                Button {
                    gp.link(id, o.id, on: !p.links.contains(o.id))
                } label: {
                    HStack {
                        Text(o.title).foregroundStyle(T.glyph)
                        Spacer()
                        if (gp.point(id)?.links ?? []).contains(o.id) { Image(systemName: "checkmark").foregroundStyle(T.greenInk) }
                    }
                }.tip("#連結語法")
            }
        }
        .navigationTitle(tr("連結"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成")) { linking = false }.barTip("完成").keyboardShortcut(.defaultAction) } }
        .scrollContentBackground(.hidden)
        .appBackground()
    }

    /// an example taken out (and not offered again)
    private func drop(_ e: GrammarPoint.Example) {
        guard var q = gp.point(id) else { return }
        q.examples.removeAll { $0.id == e.id }
        q.rejected.append(e.text)
        gp.update(q)
    }

    private func run(_ what: String, _ job: @escaping () async throws -> Void) {
        busy = what; error = nil
        Task {
            do { try await job() } catch { self.error = Gemini.message(error) }
            busy = nil
        }
    }
}

/// a sentence with the structure's parts marked
enum GrammarHighlight {
    static func text(_ s: String, _ pat: GrammarPattern) -> AttributedString {
        var a = AttributedString(s)
        a.foregroundColor = T.glyph
        guard let rs = pat.match(s) else { return a }
        for r in rs {
            guard let lo = AttributedString.Index(r.lowerBound, within: a), let hi = AttributedString.Index(r.upperBound, within: a) else { continue }
            a[lo..<hi].foregroundColor = T.unknownInk
            a[lo..<hi].inlinePresentationIntent = .stronglyEmphasized
        }
        return a
    }
}

// MARK: - practice

/// one point after another (the due ones first): fill in the structure's parts in one of its sentences, or write a
/// sentence of your own with it for the AI to correct. ↩ answers, ⌘→ goes on.
struct GrammarPracticeView: View {
    let ids: [UUID]
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var gp = GrammarPoints.shared

    enum Kind { case fill, write }
    struct Round { let id: UUID; let kind: Kind; let example: GrammarPoint.Example?; let answers: [String] }

    @State private var rounds: [Round] = []
    @State private var at = 0
    @State private var inputs: [String] = []
    @State private var written = ""
    @State private var result: Bool?
    @State private var check: GrammarFind.Check?
    @State private var busy = false
    @State private var error: String?
    @State private var right = 0
    @FocusState private var focus: Int?
    /// the box for a sentence of your own has the keyboard
    @State private var writing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if rounds.isEmpty {
                Text(tr("尚無練習，請先加入例句")).foregroundStyle(T.muted)
            } else if at >= rounds.count {
                VStack(spacing: 12) {
                    Text(tr("練習完成")).scaledFont(24, weight: .bold)
                    Text(tr("答對 \(right)／\(rounds.count)")).ffFont(.title3).foregroundStyle(T.muted)
                    Button(tr("完成")) { dismiss() }.tip("完成").prominentButton().keyboardShortcut(.defaultAction)
                }
                .frame(maxWidth: .infinity)
            } else if let p = gp.point(rounds[at].id) {
                round(p, rounds[at])
            }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .appBackground()
        .navigationTitle(tr("語法練習"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("結束")) { dismiss() }.barTip("結束").keyboardShortcut(.cancelAction) }
            if !rounds.isEmpty && at < rounds.count {
                ToolbarItem(placement: .principal) { Text("\(at + 1)／\(rounds.count)").ffFont(.caption).foregroundStyle(T.muted) }
            }
        }
        .onAppear(perform: make)
    }

    /// the rounds: for each point, a fill-in when it has sentences, and a sentence of your own when the AI is on
    private func make() {
        var rs: [Round] = []
        for id in ids {
            guard let p = gp.point(id) else { continue }
            let pool = p.good.filter { p.pattern.match($0.text) != nil }
            if let e = pool.randomElement(), let ms = p.pattern.match(e.text) {
                rs.append(Round(id: id, kind: .fill, example: e, answers: ms.map { String(e.text[$0]) }))
            }
            if Gemini.on { rs.append(Round(id: id, kind: .write, example: nil, answers: [])) }
        }
        rounds = rs.shuffled()
        at = 0
        reset()
    }

    private func reset() {
        result = nil; check = nil; error = nil; written = ""
        inputs = Array(repeating: "", count: at < rounds.count ? rounds[at].answers.count : 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if at < rounds.count, rounds[at].kind == .write { writing = true } else { focus = 0 }
        }
    }

    @ViewBuilder private func round(_ p: GrammarPoint, _ r: Round) -> some View {
        Text(p.title).scaledFont(15, weight: .semibold).foregroundStyle(T.muted)
        switch r.kind {
        case .fill:
            Text(tr("填入語法")).ffFont(.subheadline).foregroundStyle(T.muted)
            if let e = r.example { Text(blanked(e.text, p.pattern)).scaledFont(24).lineSpacing(6) }
            if let e = r.example, !e.trans.isEmpty { Text(e.trans).ffFont(.footnote).foregroundStyle(T.muted) }
            ForEach(r.answers.indices, id: \.self) { i in
                HStack {
                    Text("\(i + 1)").ffFont(.caption, .bold).foregroundStyle(T.muted).frame(width: 18)
                    TextField(tr("第 \(i + 1) 個部分"), text: Binding(get: { i < inputs.count ? inputs[i] : "" }, set: { if i < inputs.count { inputs[i] = $0 } }))
                        .scaledFont(20)
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: i)
                        .submitLabel(i == r.answers.count - 1 ? .done : .next)
                        .onSubmit { if i < r.answers.count - 1 { focus = i + 1 } else { answerFill(p, r) } }
                        .disabled(result != nil)
                    if result != nil, i < inputs.count {
                        Image(systemName: norm(inputs[i]) == norm(r.answers[i]) ? "checkmark" : "xmark")
                            .foregroundStyle(norm(inputs[i]) == norm(r.answers[i]) ? T.correctInk : T.wrongInk)
                    }
                }
            }
            if result == nil {
                Button(tr("對答案")) { answerFill(p, r) }.tip("對答案").prominentButton().keyboardShortcut(.return, modifiers: .command)
            } else {
                if let e = r.example { Text(GrammarHighlight.text(e.text, p.pattern)).scaledFont(20) }
                nextButton
            }
        case .write:
            Text(tr("用「\(p.title)」造一個句子")).ffFont(.subheadline).foregroundStyle(T.muted)
            ComposeField(tr("你的句子"), text: $written, size: 20, corrects: false, focus: $writing)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(T.fn))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(T.fnEdge, lineWidth: 1.5))
                .disabled(check != nil || busy)
            if let error {
                Text(error).ffFont(.footnote).foregroundStyle(T.rustInk)
                // (the other sentences of your own go too: the AI wouldn't check them either)
                if check == nil && !busy {
                    Button(tr("跳過")) { rounds = Array(rounds.prefix(at)) + rounds.dropFirst(at).filter { $0.kind != .write }; reset() }
                        .tip("跳過").softButton()
                }
            }
            if let c = check {
                Label(c.right ? tr("用得對") : tr("還要改"), systemImage: c.right ? "checkmark.circle" : "xmark.circle")
                    .foregroundStyle(c.right ? T.correctInk : T.wrongInk).ffFont(.headline)
                if c.corrected != written { Text(GrammarHighlight.text(c.corrected, p.pattern)).scaledFont(20).textSelection(.enabled) }
                Text(c.explain).scaledFont(15).foregroundStyle(T.glyph).textSelection(.enabled)
                nextButton
            } else {
                Button {
                    answerWrite(p)
                } label: {
                    HStack { if busy { ProgressView() }; Text(busy ? tr("AI 檢查中…") : tr("檢查")) }
                }.tip("AI 檢查中…")
                .prominentButton()
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(busy || written.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var nextButton: some View {
        Button(tr("下一題")) { at += 1; reset() }.tip("下一題")
            .prominentButton()
            .keyboardShortcut(.rightArrow, modifiers: .command)
    }

    private func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }

    /// the sentence with each part as a numbered blank
    private func blanked(_ s: String, _ pat: GrammarPattern) -> AttributedString {
        guard let rs = pat.match(s) else { return AttributedString(s) }
        var out = AttributedString()
        var i = s.startIndex
        for (n, r) in rs.enumerated() {
            var plain = AttributedString(String(s[i..<r.lowerBound])); plain.foregroundColor = T.glyph
            out += plain
            var b = AttributedString(" \(n + 1)" + String(repeating: "＿", count: max(1, s[r].count)) + " ")
            b.foregroundColor = T.unknownInk
            out += b
            i = r.upperBound
        }
        var rest = AttributedString(String(s[i...])); rest.foregroundColor = T.glyph
        out += rest
        return out
    }

    private func answerFill(_ p: GrammarPoint, _ r: Round) {
        guard result == nil else { return }
        // (the part this sentence has: another alternative (也 for 可是) would make it another sentence)
        let ok = r.answers.indices.allSatisfy { i in norm(i < inputs.count ? inputs[i] : "") == norm(r.answers[i]) }
        result = ok
        if ok { right += 1 }
        gp.practised(p.id, right: ok, kind: 0)
        focus = nil
        writing = false
    }

    private func answerWrite(_ p: GrammarPoint) {
        let s = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !busy else { return }
        busy = true; error = nil
        Task {
            do {
                let c = try await GrammarFind.check(p, s)
                check = c
                if c.right { right += 1 }
                gp.practised(p.id, right: c.right, kind: 1)
            } catch { self.error = Gemini.message(error) }
            busy = false
        }
    }
}

// MARK: - picking the examples

/// the sentences found, one at a time: right (or →) keeps it as an example, left (or ←) says it isn't this structure
/// (it isn't offered again); ↺ (⌘Z) takes the last one back
struct GrammarReviewView: View {
    let id: UUID
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var gp = GrammarPoints.shared
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var drag: CGFloat = 0
    @State private var last: (GrammarPoint.Example, Bool)?

    var body: some View {
        VStack(spacing: 18) {
            if let p = gp.point(id) {
                if let e = p.pending.first {
                    Text(tr("是「\(p.title)」嗎？")).ffFont(.subheadline).foregroundStyle(T.muted)
                    card(p, e)
                        .offset(x: drag)
                        .rotationEffect(.degrees(Double(drag) / 30))
                        .gesture(DragGesture(minimumDistance: 12)
                            .onChanged { drag = $0.translation.width }
                            .onEnded { v in
                                let w = v.translation.width + v.predictedEndTranslation.width * 0.2
                                if abs(w) > 110 { decide(w > 0) } else { withAnimation(.spring) { drag = 0 } }
                            })
                        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: drag)
                    HStack(spacing: 22) {
                        Button { decide(false) } label: {
                            Label(tr("不是"), systemImage: "xmark").frame(minWidth: 110)
                        }.tip("不是")
                        .softButton()
                        .keyboardShortcut(.leftArrow, modifiers: [])
                        Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }.tip("復原")
                            .softButton()
                            .disabled(last == nil)
                            .keyboardShortcut("z", modifiers: .command)
                            .accessibilityLabel(tr("復原"))
                        Button { decide(true) } label: {
                            Label(tr("留下"), systemImage: "checkmark").frame(minWidth: 110)
                        }.tip("留下")
                        .prominentButton()
                        .keyboardShortcut(.rightArrow, modifiers: [])
                    }
                    Text(tr("剩 \(p.pending.count) 句・已留 \(p.examples.count) 句")).ffFont(.caption).foregroundStyle(T.muted)
                } else {
                    Text(tr("已全部挑完")).scaledFont(22, weight: .bold)
                    Text(tr("已留 \(p.examples.count) 句")).foregroundStyle(T.muted)
                    Button(tr("完成")) { dismiss() }.tip("完成").prominentButton().keyboardShortcut(.defaultAction)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .appBackground()
        .navigationTitle(tr("挑例句"))
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("結束")) { dismiss() }.barTip("結束").keyboardShortcut(.cancelAction) } }
    }

    private func card(_ p: GrammarPoint, _ e: GrammarPoint.Example) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(GrammarHighlight.text(e.text, p.pattern)).scaledFont(24).lineSpacing(6)
            if !store.isZh, !e.codes.isEmpty, let d = store.dict {
                Text(d.sentenceText(e.codes, rom, place: place, han: e.text, zh: e.trans)).latFont(15).foregroundStyle(T.readingInk)
            }
            if !e.trans.isEmpty { Text(e.trans).ffFont(.subheadline).foregroundStyle(T.muted) }
            if !e.entry.isEmpty { Text(tr("出自「\(e.entry)」")).ffFont(.caption).foregroundStyle(T.muted) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(drag > 40 ? T.knownEdge : drag < -40 ? T.unknownEdge : T.fnEdge, lineWidth: 2))
    }

    private func decide(_ keep: Bool) {
        guard var q = gp.point(id), let e = q.pending.first else { return }
        q.pending.removeFirst()
        if keep { q.examples.append(e) } else { q.rejected.append(e.text) }
        gp.update(q)
        last = (e, keep)
        drag = 0
    }

    private func undo() {
        guard let l = last, var q = gp.point(id) else { return }
        let (e, kept) = l
        if kept { q.examples.removeAll { $0.id == e.id } } else { q.rejected.removeAll { $0 == e.text } }
        q.pending.insert(e, at: 0)
        gp.update(q)
        last = nil
    }
}

// MARK: - a grammar point, as it's read

/// text of the language learnt in its tone colours, cut into words (each swells under the pointer or the finger),
/// with how it's read; the grammar point's parts underlined
@MainActor
enum GrammarInk {
    /// one reader of 台語 kept (making one for every line of a note was slow)
    private static var cached: (ObjectIdentifier, ConvertEngine)?
    static func engine(_ d: Dict) -> ConvertEngine {
        if let c = cached, c.0 == ObjectIdentifier(d) { return c.1 }
        let e = ConvertEngine(dict: d)
        cached = (ObjectIdentifier(d), e)
        return e
    }
    static func pieces(_ text: String, store: Store, pattern: GrammarPattern? = nil, codes: String = "", trans: String = "",
                       base: Color = T.glyph) -> (pieces: [AttributedString], reading: AttributedString?, keys: [String?]) {
        let rom = UserDefaults.standard.integer(forKey: "rom")
        let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
        let sys = ToneColors.system
        var whole: AttributedString
        var lengths: [Int]
        var keys: [String?] = []
        var reading: AttributedString? = nil
        if store.isZh, let z = store.zh {
            let ps = z.convertPieces(text)
            whole = AttributedString()
            lengths = []
            for p in ps {
                let a = z.sentenceHan([p], store.zhPlace, base: base); whole += a; lengths.append(a.characters.count)
                keys.append(p.tw != nil ? z.entry(for: p)?.k : nil)
            }
            reading = z.sentence(ps, store.zhRom, store.zhPlace)
        } else if let d = store.dict, !codes.isEmpty {
            // (a dictionary sentence: its own reading and its words, as in the dictionary)
            let t = d.exampleTones(text, codes, place: place, zh: trans.isEmpty ? nil : trans)
            whole = sys != 0 ? d.hanToneText(text, tones: t.tones, system: sys, base: base) : { var a = AttributedString(text); a.foregroundColor = base; return a }()
            let ws = d.exampleWords(text, codes)
            if ws.map(\.text).joined() == String(whole.characters) {
                lengths = ws.map { $0.text.count }
                keys = ws.map(\.key)
            } else {
                lengths = Array(repeating: 1, count: whole.characters.count)
            }
            reading = d.sentenceText(codes, rom, place: place, han: text, zh: trans.isEmpty ? nil : trans)
        } else if let d = store.dict {
            // (any text: read the way 轉換 reads it)
            let e = engine(d)
            let r = e.convert(text)
            let ps = e.pieces(r.items, mode: 0, rom: rom, place: place)
            let tones = d.convItemTones(r.items, place)
            whole = AttributedString()
            lengths = []
            for p in ps {
                var a: AttributedString
                if sys != 0, let i = p.item, i >= 0, let tt = tones[i] { a = d.hanToneText(p.text, tones: tt.tones, system: sys, base: base) }
                else { a = AttributedString(p.text); a.foregroundColor = base }
                whole += a; lengths.append(a.characters.count)
                keys.append(p.item.flatMap { i in i >= 0 && i < r.items.count ? d.keyOf(r.items[i].current) : nil })
            }
            reading = AttributedString(e.pieces(r.items, mode: 1, rom: min(max(rom, 0), 2), place: place).map(\.text).joined())
        } else {
            whole = AttributedString(text); whole.foregroundColor = base
            lengths = Array(repeating: 1, count: whole.characters.count)
        }
        // (the grammar point's parts: underlined, a little heavier)
        if let pattern, let rs = pattern.match(String(whole.characters)) {
            let plain = String(whole.characters)
            for r in rs {
                let a = plain.distance(from: plain.startIndex, to: r.lowerBound), b = plain.distance(from: plain.startIndex, to: r.upperBound)
                let lo = whole.characters.index(whole.startIndex, offsetBy: a), hi = whole.characters.index(whole.startIndex, offsetBy: b)
                whole[lo..<hi].underlineStyle = Text.LineStyle(pattern: .solid, color: T.unknownInk)
                whole[lo..<hi].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        // cut into its words again
        var out: [AttributedString] = []
        var i = whole.startIndex
        for n in lengths where n > 0 {
            guard i < whole.endIndex else { break }
            let j = whole.characters.index(i, offsetBy: n, limitedBy: whole.endIndex) ?? whole.endIndex
            out.append(AttributedString(whole[i..<j]))
            i = j
        }
        if i < whole.endIndex { out.append(AttributedString(whole[i..<whole.endIndex])) }
        while keys.count < out.count { keys.append(nil) }
        return (out, reading, keys)
    }
}

/// a grammar point when it's done: like a dictionary entry: the point big in its tone colours, how it's read, the
/// explanations, the example sentences (their words swell under the pointer or a finger), what tells it apart
struct GrammarEntryView: View {
    let id: UUID
    var onPractise: () -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var gp = GrammarPoints.shared
    /// a word tapped: its dictionary entry
    @State private var word: GrammarWord?
    struct GrammarWord: Identifiable { let id: String }

    var body: some View {
        if let p = gp.point(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    head(p)
                    let ai = p.aiSections
                    let boxes = GrammarRubric.all.compactMap { r -> (String, String, String)? in
                        let o = p.own(r.id), a = ai[r.id] ?? ""
                        return o.isEmpty && a.isEmpty ? nil : (r.id, o, a)
                    }
                    if !boxes.isEmpty { section(tr("說明")) { GrammarExplainBoxes(boxes: boxes, buttons: true) } }
                    if !p.good.isEmpty {
                        section(tr("例句")) {
                            VStack(alignment: .leading, spacing: 16) {
                                ForEach(p.good) { e in example(p, e) }
                            }
                        }
                    }
                    let linked = p.links.compactMap { gp.point($0) }
                    if !linked.isEmpty {
                        section(tr("易混淆")) {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(linked) { o in
                                    VStack(alignment: .leading, spacing: 6) {
                                        NavigationLink { GrammarPointPage(id: o.id).environmentObject(store) } label: {
                                            words(GrammarInk.pieces(o.title, store: store).pieces, keys: nil, size: 22)
                                        }.tip("#語法點")
                                        .buttonStyle(.fangPlain)
                                        if let t = p.compare[o.id.uuidString] {
                                            Text(t).scaledFont(15).foregroundStyle(T.glyph).lineSpacing(3).textSelection(.enabled)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .sheet(item: $word) { w in
                if store.isZh, let z = store.zh { ZhEntrySheet(dict: z, key: w.id).environmentObject(store) }
                else if let d = store.dict { WordEntrySheet(dict: d, key: w.id).environmentObject(store) }
            }
        }
    }

    private func head(_ p: GrammarPoint) -> some View {
        let ink = GrammarInk.pieces(p.title, store: store)
        return VStack(alignment: .leading, spacing: 8) {
            words(ink.pieces, keys: ink.keys, size: 44)
            if let r = ink.reading, !r.characters.isEmpty {
                Text(r).latFont(18).foregroundStyle(T.readingInk).toneGlow().textSelection(.enabled)
            }
            FitRow(spacing: 12) {
                GrammarLevelBar(level: p.level)
                if let a = p.accuracy { Text(tr("最近答對 \(Int(a * 100))%")).ffFont(.caption).foregroundStyle(T.muted) }
                Spacer()
                Button(action: onPractise) { Label(tr("練習"), systemImage: "figure.run") }.tip("練習")
                    .softButton()
                    .keyboardShortcut("p", modifiers: .command)
            }
        }
    }

    private func example(_ p: GrammarPoint, _ e: GrammarPoint.Example) -> some View {
        let ink = GrammarInk.pieces(e.text, store: store, pattern: p.pattern, codes: e.codes, trans: e.trans, base: T.linkInk)
        return VStack(alignment: .leading, spacing: 3) {
            words(ink.pieces, keys: ink.keys, size: 20)
            if let r = ink.reading, !r.characters.isEmpty {
                Text(r).latFont(14).foregroundStyle(T.readingInk).toneGlow().textSelection(.enabled)
            }
            if !e.trans.isEmpty { Text(e.trans).ffFont(.subheadline).foregroundStyle(T.muted).textSelection(.enabled) }
        }
    }

    /// the words, each swelling under the pointer or a finger (their glow is SwellWords' own, as in the
    /// dictionary's sentences); one that's a dictionary word opens its entry when tapped
    private func words(_ ps: [AttributedString], keys: [String?]?, size: CGFloat) -> some View {
        SwellWords(pieces: ps.indices.map { i in (ps[i], keys?[i] != nil, false, 0) }, lineSpacing: -4, vPad: 5) { i in
            if let k = keys?[i] { word = GrammarWord(id: k) }
        }
        .scaledFont(size)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).ffFont(.caption, .bold).foregroundStyle(T.muted).textCase(.uppercase)
            c()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


// MARK: - the explanation, a box per part

/// the parts an explanation is cut into
struct GrammarRubric {
    let id: String
    let zh: String
    let en: String
    static let all: [GrammarRubric] = [
        .init(id: "summary", zh: "概要", en: "Summary"),
        .init(id: "plain", zh: "白話", en: "In plain words"),
        .init(id: "form", zh: "結構", en: "Form"),
        .init(id: "position", zh: "位置", en: "Position"),
        .init(id: "meaning", zh: "意思與語氣", en: "Meaning"),
        .init(id: "limits", zh: "限制", en: "Restrictions"),
        .init(id: "contrast", zh: "比較", en: "Contrast"),
        .init(id: "mistakes", zh: "常見錯誤", en: "Mistakes"),
        .init(id: "examples", zh: "例子", en: "Examples"),
    ]
    /// its name in the app's language
    static func title(_ id: String) -> String {
        guard let r = all.first(where: { $0.id == id }) else { return id }
        return UILang.english ? r.en : UILang.zh(r.zh)
    }

    /// which part a heading names
    private static func of(_ heading: String) -> String? {
        let h = heading.lowercased()
        let words: [(String, [String])] = [
            ("mistakes", ["mistake", "error", "錯誤", "偏誤", "誤用"]),
            ("contrast", ["differ", "similar", "contrast", "compar", "versus", " vs", "區別", "比較", "差別", "不同"]),
            ("limits", ["restrict", "constraint", "limit", "限制", "條件"]),
            ("position", ["position", "syntactic", "word order", "位置", "句法", "語序"]),
            ("plain", ["plain", "equivalent", "in english", "白話", "簡單說", "對應"]),
            ("meaning", ["semantic", "pragmatic", "meaning", "contribution", "function", "意思", "語意", "語用", "語氣", "功能"]),
            ("form", ["form", "slot", "structure", "pattern", "結構", "形式", "句型"]),
            ("examples", ["example", "例"]),
            ("summary", ["summary", "overview", "概要", "總結"]),
        ]
        return words.first { $0.1.contains { h.contains($0) } }?.0
    }

    /// a heading line: short, no full stop, all capitals or ending with a colon
    private static func heading(_ line: String) -> String? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 60, !t.hasSuffix("."), !t.hasSuffix("。") else { return nil }
        var h = t
        if h.hasSuffix(":") || h.hasSuffix("：") { h.removeLast() }
        else {
            let letters = t.unicodeScalars.filter { CharacterSet.letters.contains($0) && $0.value < 0x2E80 }
            let l = String(letters)
            guard l.count >= 3, l == l.uppercased() else { return nil }
        }
        return of(h) == nil && !h.lowercased().hasPrefix("grammar point") ? nil : h
    }

    /// an explanation written in one piece, cut at its headings (what comes before them, or under a heading not
    /// known: 概要)
    static func split(_ text: String) -> [String: String] {
        var out: [String: [String]] = [:]
        var cur = "summary"
        for line in text.components(separatedBy: "\n") {
            if let h = heading(line) {
                if h.lowercased().hasPrefix("grammar point") { continue }
                cur = of(h) ?? "summary"
                continue
            }
            out[cur, default: []].append(line)
        }
        var res: [String: String] = [:]
        for (k, ls) in out {
            let t = ls.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { res[k] = res[k].map { $0 + "\n\n" + t } ?? t }
        }
        return res
    }
}

/// a button for each part; the ones picked light up red
struct GrammarRubricButtons: View {
    let ids: [String]
    let selected: Set<String>
    /// parts with something in them (the others are shown faint)
    var filled: Set<String>? = nil
    let onTap: (String) -> Void

    init(ids: [String] = GrammarRubric.all.map(\.id), selected: Set<String>, filled: Set<String>? = nil, onTap: @escaping (String) -> Void) {
        self.ids = ids; self.selected = selected; self.filled = filled; self.onTap = onTap
    }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(ids, id: \.self) { id in
                let on = selected.contains(id)
                let faint = filled.map { !$0.contains(id) } ?? false
                Button { onTap(id) } label: {
                    Text(GrammarRubric.title(id))
                        .ffFont(.subheadline, on ? .semibold : nil)
                        .foregroundStyle(on ? T.wrongInk : (faint ? T.muted.opacity(0.7) : T.glyph))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(on ? T.wrongInk.opacity(0.18) : T.fn.opacity(faint ? 0.3 : 0.6)))
                        .overlay(Capsule().stroke(on ? T.wrongInk.opacity(0.85) : T.fnEdge.opacity(faint ? 0.3 : 0.7), lineWidth: on ? 1.5 : 1))
                        .shadow(color: on ? T.wrongInk.opacity(0.45) : .clear, radius: on ? 6 : 0)
                        .scaleEffect(on ? 1.04 : 1)
                        .contentShape(Capsule())
                }.tip("#語法評分")
                .buttonStyle(.fangPlain)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: on)
            }
        }
    }
}

/// the explanation's parts, each in its own box (as the dictionary's sentences are); with buttons: the ones pressed
/// show only their boxes (none pressed: all of them)
struct GrammarExplainBoxes: View {
    /// (part, your text, the AI's text)
    let boxes: [(String, String, String)]
    var buttons = false
    @State private var shown = Set<String>()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if buttons && boxes.count > 1 {
                GrammarRubricButtons(ids: boxes.map(\.0), selected: shown) { id in
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                        if shown.contains(id) { shown.remove(id) } else { shown.insert(id) }
                    }
                }
                .padding(.bottom, 2)
            }
            ForEach(boxes.filter { shown.isEmpty || shown.contains($0.0) }, id: \.0) { b in
                box(b)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: -6)),
                        removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))))
            }
        }
    }

    private func box(_ b: (String, String, String)) -> some View {
        let lit = shown.contains(b.0)
        return VStack(alignment: .leading, spacing: 8) {
            Text(GrammarRubric.title(b.0))
                .ffFont(.caption, .bold)
                .foregroundStyle(lit ? T.wrongInk : T.muted)
            if !b.1.isEmpty {
                Text(b.1).scaledFont(17).foregroundStyle(T.glyph).lineSpacing(4).textSelection(.enabled)
            }
            if !b.2.isEmpty {
                if !b.1.isEmpty {
                    Label(Gemini.name, systemImage: "sparkles").ffFont(.caption2, .bold).foregroundStyle(T.muted).padding(.top, 2)
                }
                Text(b.2).scaledFont(16).foregroundStyle(T.glyph).lineSpacing(4).textSelection(.enabled)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(lit ? T.wrongInk.opacity(0.5) : T.fnEdge.opacity(0.5), lineWidth: 1))
    }
}
