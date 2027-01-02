import SwiftUI

// MARK: - 華語 words' Swedish
//
// zh_sv.txt: Swedish for CC-CEDICT's English, written for this app (the words of HSK and TOCFL first; "漢字<tab>注音<tab>Swedish").
// It's a translation of CC-CEDICT, so it's shared as CC-CEDICT is: CC BY-SA 4.0. A word it doesn't have is translated by
// the AI chosen in 設定 when its entry is opened (from CC-CEDICT's English too), kept on this device and marked 推測.

enum ZhSwedish {
    /// key → Swedish, "; " between the meanings (read the first time it's asked for)
    private static let written: [String: String] = table("zh_sv", 72_000)
    /// key → the Swedish words that mean it in the 瑞典語 dictionary and aren't among its own (巴結: fjäska), ", " between
    /// them: zh_sv_more.txt, made by tools/build_fill.py
    private static let filled: [String: String] = table("zh_sv_more", 8_000)
    static func also(_ key: String) -> [String] { filled[key]?.components(separatedBy: ", ") ?? [] }

    /// a file of "key<tab>text" lines (the key may have a tab of its own)
    static func table(_ name: String, _ size: Int) -> [String: String] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var t: [String: String] = [:]
        t.reserveCapacity(size)
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            guard let i = line.lastIndex(of: "\t") else { continue }
            t[String(line[..<i])] = String(line[line.index(after: i)...])
        }
        return t
    }

    // MARK: looking words up in Swedish

    /// the Swedish meanings as they're searched: 華語 words by a Swedish word (allvarlig → 嚴重, 嚴肅), the closest and
    /// most common first
    struct Look: Sendable {
        /// each word's place in the dictionary (the more common the lower) and its Swedish in small letters
        private let texts: [(i: Int, text: String)]
        /// every meaning on its own, to know whether a form's word is there (allvarligt → allvarlig)
        private let words: Set<String>
        /// each word in the texts → where in `texts` it is (so a search doesn't read all of them)
        private let at: [String: [Int32]]

        init(_ place: (String) -> Int?) {
            var t: [(i: Int, text: String)] = []
            t.reserveCapacity(written.count)
            var w = Set<String>()
            var x: [String: [Int32]] = [:]
            for (k, s) in written {
                guard let i = place(k) else { continue }
                // (the words from the 瑞典語 dictionary after its own: a later meaning)
                var full = s
                if let m = filled[k] { full += "; " + m }
                let low = full.enFold
                let n = Int32(t.count)
                t.append((i, low))
                for p in low.split(whereSeparator: { !$0.isLetter }) {
                    let word = String(p)
                    if x[word]?.last != n { x[word, default: []].append(n) }
                }
                for m in low.components(separatedBy: ";") { for a in m.components(separatedBy: ",") { w.insert(Look.bare(a).text) } }
            }
            texts = t
            words = w
            at = x
        }

        /// without its notes in brackets: "(vard.) allvarlig" → "allvarlig"
        private static func bare(_ s: String) -> (text: String, noted: Bool) {
            guard s.contains("(") || s.contains(")") else { return (s.trimmingCharacters(in: .whitespaces), false) }
            var t = "", depth = 0
            for c in s {
                if c == "(" {
                    depth += 1
                    t.append(" ")
                } else if c == ")" {
                    // (a note cut by its own comma: "vard.) oj")
                    if depth == 0 { t = "" } else { depth -= 1 }
                } else if depth == 0 { t.append(c) }
            }
            return (t.split(separator: " ").joined(separator: " "), true)
        }

        /// the endings of Swedish words, and what the word itself ends in
        private static let endings: [(String, String)] = [
            ("arna", ""), ("arna", "e"), ("orna", "a"), ("erna", ""), ("erna", "a"), ("ena", ""), ("nen", ""), ("nen", "n"),
            ("men", ""), ("ade", "a"), ("dde", ""), ("de", "a"), ("te", "a"), ("ten", "t"), ("en", ""), ("et", ""), ("n", ""), ("na", ""), ("na", "a"),
            ("ar", ""), ("ar", "e"), ("or", "a"), ("er", ""), ("er", "a"), ("r", ""), ("at", "a"), ("ad", "a"), ("it", "a"),
            ("tt", ""), ("t", ""), ("a", ""), ("s", ""),
            // adjectives: sant → sann, blint → blind, rött → röd, vitt → vit; vackra → vacker, enkla → enkel, öppna → öppen;
            // noggrannare, noggrannast
            ("nt", "nn"), ("nt", "nd"), ("tt", "d"), ("tt", "t"), ("ra", "er"), ("la", "el"), ("na", "en"), ("ma", ""),
            ("are", ""), ("ast", ""), ("aste", ""), ("rare", "er"), ("rast", "er"), ("lare", "el"), ("last", "el"),
        ]
        /// the forms of adjectives → their word (noggrant → noggrann, vitt → vit, not vid): sv_adj.txt, made
        /// by tools/build_sv_adj.py
        private static let adjectives: [String: String] = {
            guard let url = Bundle.main.url(forResource: "sv_adj", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
            var t: [String: String] = [:]
            for line in text.split(separator: "\n") where !line.hasPrefix("#") {
                let c = line.split(separator: "\t")
                if c.count == 2 { t[String(c[0])] = String(c[1]) }
            }
            return t
        }()
        /// how many words have `w` in their Swedish
        private func uses(_ w: String) -> Int { at[w]?.count ?? 0 }
        /// the words `q` may be a form of (bilarna → bil, allvarligt → allvarlig)
        private func bases(_ q: String) -> [String] {
            var out: [String] = []
            for (end, to) in Self.endings where q.hasSuffix(end) && q.count - end.count + to.count >= 3 {
                let b = String(q.dropLast(end.count)) + to
                if words.contains(b), !out.contains(b) { out.append(b) }
            }
            return out
        }

        private static let rare = ["(litt", "(förr", "(dial", "(åld", "(klass", "(gram"]
        private static func isLetter(_ c: Character?) -> Bool { c?.isLetter ?? false }
        /// `q` in `s` as a word of its own
        static func hasWord(_ s: String, _ q: String) -> Bool {
            var from = s.startIndex
            while let r = s.range(of: q, range: from..<s.endIndex) {
                let before = r.lowerBound > s.startIndex ? s[s.index(before: r.lowerBound)] : nil
                let after = r.upperBound < s.endIndex ? s[r.upperBound] : nil
                if !isLetter(before) && !isLetter(after) { return true }
                from = s.index(after: r.lowerBound)
            }
            return false
        }

        /// (exact: a meaning is just the word, or the word it's a form of)
        /// word: the one the meanings were found by (noggrant: noggrann)
        func hits(_ q0: String) -> (list: [Int], exact: Bool, word: String) {
            var q = q0.enFold.trimmingCharacters(in: .whitespaces)
            if q.hasPrefix("att ") { q = String(q.dropFirst(4)) }
            guard q.count >= 2 || q == "ö" || q == "å" else { return ([], false, q) }
            // the word itself, then (when no meaning is just it) the words it may be a form of
            // (allvarligt, roligt, tyska: a meaning can be just that and still be meant as allvarlig, rolig, tysk)
            let own = words.contains(q)
            let known = Self.adjectives[q]
            let forms: [String]
            if let known, words.contains(known) { forms = [known] }
            else if own { forms = bases(q).filter { $0.hasSuffix("ig") || $0.hasSuffix("sk") } }
            else { forms = bases(q) }
            // (a form few words have as their meaning, of an adjective many have: as if the adjective was asked for)
            var lead = q
            if own {
                if let a = known, uses(a) >= 3 * uses(q) { lead = a }
            } else if let a = forms.max(by: { uses($0) < uses($1) }) { lead = a }
            var best: [Int: Double] = [:]
            for w in [q] + forms {
                let form = w == lead ? 0.0 : 1.0
                let places = w.split(whereSeparator: { !$0.isLetter }).first.flatMap { at[String($0)] } ?? []
                for p in places {
                    let (i, text) = texts[Int(p)]
                    for (m, meaning) in text.components(separatedBy: ";").enumerated() where meaning.contains(w) {
                        for (a, alt) in meaning.components(separatedBy: ",").enumerated() where alt.contains(w) {
                            let b = Self.bare(alt)
                            var cost: Double
                            if b.text == w { cost = 0 }
                            else if Self.hasWord(b.text, w) { cost = 4 + 0.5 * Double(b.text.split(separator: " ").count) }
                            else { continue }
                            // (a later meaning, a later word of it, a word with a note: less what's asked for)
                            cost += 1.5 * Double(min(m, 3))
                            cost += 0.5 * Double(min(a, 3))
                            // (old, literary or local: after the usual words)
                            if Self.rare.contains(where: { meaning.contains($0) || text.hasPrefix($0) }) { cost += 5 } else if b.noted { cost += 1 }
                            cost += form
                            cost += 0.5 * log2(Double(i) + 2)
                            if cost < best[i] ?? .infinity { best[i] = cost }
                        }
                    }
                }
            }
            let exact = own || !forms.isEmpty
            // (still being typed: the meanings that start with it)
            if best.isEmpty, q.count >= 4 {
                for (i, text) in texts where text.contains(q) {
                    for (m, meaning) in text.components(separatedBy: ";").enumerated() {
                        for alt in meaning.components(separatedBy: ",") {
                            let b = Self.bare(alt).text
                            guard b.hasPrefix(q) else { continue }
                            var cost = 0.3 * Double(b.count - q.count)
                            cost += 1.5 * Double(min(m, 3))
                            cost += 0.5 * log2(Double(i) + 2)
                            if cost < best[i] ?? .infinity { best[i] = cost }
                        }
                    }
                }
            }
            return (best.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(150).map(\.key), exact, lead)
        }
    }

    /// a word's Swedish meanings, the ones with the searched word first
    static func first(_ list: [String], _ q0: String) -> [String] {
        var q = q0.enFold.trimmingCharacters(in: .whitespaces)
        if q.hasPrefix("att ") { q = String(q.dropFirst(4)) }
        let hit = list.filter { Look.hasWord($0.enFold, q) }
        return hit + list.filter { !hit.contains($0) }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: String] = load()
    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("zh-sv-ai.json")
    }
    private static func load() -> [String: String] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }
    private static func aiText(_ key: String) -> String? { lock.lock(); defer { lock.unlock() }; return made[key] }
    private static func keep(_ key: String, _ text: String) {
        lock.lock()
        made[key] = text
        let all = made
        lock.unlock()
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: file, options: .atomic) }
    }

    /// a word's Swedish meanings, one each
    static func meanings(_ key: String) -> [String] {
        guard let s = written[key] ?? aiText(key) else { return [] }
        return s.components(separatedBy: "; ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// by AI, not one of those written for the app
    static func guessed(_ key: String) -> Bool { written[key] == nil && aiText(key) != nil }

    /// asks the AI for a word's Swedish, and tells the pages showing it when it's there
    @MainActor final class Made: ObservableObject {
        static let shared = Made()
        @Published private(set) var version = 0
        private var asked: Set<String> = []

        func make(_ e: ZhEntry) async {
            let en = e.enList
            guard Gemini.on, !en.isEmpty, ZhSwedish.meanings(e.k).isEmpty, asked.insert(e.k).inserted else { return }
            let prompt = """
            Translate this entry of a Chinese–English dictionary into Swedish, as a Chinese–Swedish dictionary would \
            write it: short natural Swedish equivalents, verbs in the infinitive without "att", nouns in the indefinite form \
            without article, one string for each English sense, in the same order. Keep notes short, in parentheses. Translate \
            only the English given; add no meanings of your own.
            Word: \(e.h)
            English: \(en.joined(separator: "; "))
            Answer with JSON only: {"sv": ["…", "…"]}
            """
            guard let j = try? await Gemini.ask(prompt, fast: true), let l = j["sv"] as? [String] else { asked.remove(e.k); return }
            let out = l.map { $0.replacingOccurrences(of: ";", with: ",").trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !out.isEmpty else { return }
            ZhSwedish.keep(e.k, out.joined(separator: "; "))
            version += 1
        }
    }
}
