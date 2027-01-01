import SwiftUI

// MARK: - 台語 words' English
//
// tw_en.json (tools/build_tw_english.py): English for the 教育部 dictionary's words, one for each meaning, from its 華語
// definition: translated for this app (tools/tw_hand.tsv), else worked out with CC-CEDICT; Wiktionary's for the words
// without one. Each word knows which of them its English is from. A file of its own: the dictionary's data and its search
// results stay as they are; the English is only added (a line on a word's page, a section in the search).

enum TwEnglish {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var table: [String: String]?
    /// (not every meaning has English: which ones these are)
    nonisolated(unsafe) private static var which: [String: [Int]] = [:]
    /// where each meaning's English is from, a letter each (h: translated for this app, c: CC-CEDICT, w: Wiktionary)
    nonisolated(unsafe) private static var from: [String: String] = [:]
    /// (a file made before that was written down)
    nonisolated(unsafe) private static var told = false
    /// words with meanings Wiktionary marks as Hokkien's own (they come first among equals)
    nonisolated(unsafe) private static var hokkien: Set<String> = []

    /// key → meanings (read the first time; empty when the file isn't there)
    private static var all: [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let t = table { return t }
        var t: [String: String] = [:], h = Set<String>()
        if let url = DataFiles.url("tw_en"),
           let data = try? Data(contentsOf: url, options: .mappedIfSafe),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let e = obj["e"] as? [String: String] {
            which = obj["n"] as? [String: [Int]] ?? [:]
            if let s = obj["s"] as? [String: String] { from = s; told = true }
            for (k, v) in e {
                if v.hasPrefix("*") { t[k] = String(v.dropFirst()); h.insert(k) } else { t[k] = v }
            }
        }
        table = t; hokkien = h
        return t
    }

    static var available: Bool { !all.isEmpty }

    /// a word's English meanings, one each
    static func meanings(_ key: String) -> [String] {
        guard let s = all[key] else { return [] }
        return s.components(separatedBy: "; ").filter { !$0.isEmpty }
    }

    /// the number of the dictionary's meaning each of them is (關掉 1, 剎車 3)
    static func numbers(_ key: String) -> [Int]? {
        _ = all
        lock.lock(); defer { lock.unlock() }
        return which[key]
    }

    /// where each of a word's English meanings is from (nil: a file that doesn't say)
    static func sources(_ key: String) -> [Character]? {
        let n = meanings(key).count
        lock.lock(); defer { lock.unlock() }
        guard told else { return nil }
        guard let s = from[key] else { return Array(repeating: "c", count: n) }
        return Array(s)
    }

    /// a source's colour, on the number of its meanings and its name at the bottom of the entry: Wiktionary blue,
    /// CC-CEDICT green, translated for this app (AI) purple. (Yellow is the 華語 meanings'.)
    static func colors(_ c: Character) -> (fill: Color, edge: Color, ink: Color) {
        switch c {
        case "c": return (T.green, T.greenEdge, T.greenInk)
        case "h": return (T.own, T.ownEdge, T.ownInk)
        default: return (T.blue, T.blueEdge, T.blueInk)
        }
    }

    /// the entry's sources as they're shown at its bottom, each in its numbers' colour
    @MainActor static func sourceList(_ key: String) -> [EntrySources.Source] {
        var out = [EntrySources.own(trs("教育部《臺灣台語常用詞辭典》（CC BY-ND 3.0 TW）"))]
        guard !meanings(key).isEmpty else { return out }
        lock.lock()
        let l = told ? (from[key] ?? "c") : "w"
        lock.unlock()
        if l.contains("h") { out.append(EntrySources.english(trs("方方詞卡照華語解釋翻譯（AI）"), "h")) }
        if l.contains("c") { out.append(EntrySources.english(trs("照華語解釋查 CC-CEDICT（CC BY-SA 4.0）"), "c")) }
        if l.contains("w") { out.append(EntrySources.english(trs("維基詞典（CC BY-SA 4.0）"), "w")) }
        return out
    }

    /// the entry's sources, with where this word's own English is from
    static func sourceLine(_ key: String) -> String {
        let en = meanings(key)
        lock.lock()
        let s = from[key], known = told
        lock.unlock()
        let moe = trs("資料：教育部《臺灣台語常用詞辭典》（CC BY-ND 3.0 TW）")
        guard !en.isEmpty else { return moe }
        let l = known ? (s ?? "c") : "cw"
        var names: [String] = []
        if l.contains("h") { names.append(trs("方方詞卡照華語解釋翻譯（AI）")) }
        if l.contains("c") { names.append(trs("照華語解釋查 CC-CEDICT（CC BY-SA 4.0）")) }
        if l.contains("w") { names.append(trs("維基詞典（CC BY-SA 4.0）")) }
        return moe + trs("；英文解釋：") + names.joined(separator: UILang.english ? ", " : "、")
    }

    /// the words whose English has the word(s): a meaning that is just the word first ("eat", "to eat"), then
    /// meanings that start with it, then the rest; "to park" (a verb) before "park" (a noun) and the other way round;
    /// the closer the meaning is to the word, the higher ("quality" before "good quality" before a long description
    /// that has "quality" somewhere in it); among equals, Hokkien's own meanings first, then the shorter words
    /// (with the dictionary: in the order 台語 really uses them, see `ranked`)
    static func search(_ q0: String, in d: Dict? = nil, limit: Int = 200) -> [String] {
        var hits = find(q0)
        if let d {
            // (a word the dictionary translates with a near synonym: 講 is "to speak", and 說)
            let q = q0.enFold.trimmingCharacters(in: .whitespaces)
            if let other = near[q.hasPrefix("to ") ? String(q.dropFirst(3)) : q] {
                let have = Set(hits.map { $0.k })
                hits += find(q.hasPrefix("to ") ? "to " + other : other).filter { $0.tier < 8 && !have.contains($0.k) }
                    .map { (tier: $0.tier + 12, later: $0.later, hok: $0.hok, len: $0.len, k: $0.k) }
            }
            return Array(ranked(hits, d).prefix(limit))
        }
        hits.sort { ($0.tier, $0.later, $0.hok, $0.len, $0.k) < ($1.tier, $1.later, $1.hok, $1.len, $1.k) }
        return Array(hits.prefix(limit).map { $0.k })
    }
    private static let near: [String: String] = [
        "say": "speak", "talk": "speak", "mom": "mother", "mum": "mother", "dad": "father", "kid": "child", "pretty": "beautiful",
        "kids": "child", "children": "child", "rest room": "toilet", "bathroom": "toilet", "glad": "happy", "ill": "sick", "start": "begin",
        "tv": "television", "phone": "telephone", "movie": "film", "large": "big", "little": "small", "tasty": "delicious"]

    /// The usual word first. How close the meaning is comes first of all (exactly the word before the word inside a longer one);
    /// among those: how common the word is, how often the dictionary's own sentences use it, and whether its 華語 meaning is
    /// the one most of them share (night: 晚上). A single character that's only read that way in writing (文), or has no
    /// meaning of its own in the dictionary (夕), comes after the words people say (下昏, 暗時).
    private static func ranked(_ hits: [(tier: Int, later: Int, hok: Int, len: Int, k: String)], _ d: Dict) -> [String] {
        var shared: [String: Int] = [:]
        for h in hits where h.tier < 20 { for g in Set((d.gl[h.k] ?? []).map { $0.t }) { shared[g, default: 0] += 1 } }
        let use = used(d)
        return hits.map { h -> (s: Double, k: String) in
            let han = Dict.hanOf(h.k), gl = d.gl[h.k] ?? [], exact = h.tier < 20
            var s = SearchOrder.rarity(d, h.k) + 3.5 * Double(h.later)
            s += exact ? Double(h.tier / 10) * 2 + Double(h.tier % 10) * 1.5 : 9 + Double(h.tier - 20) * 0.25
            s -= log2(1 + Double(use[han] ?? 0)) * (h.later == 0 && exact ? 0.9 : 0.45)
            if h.len == 1 { s += 2.5 }
            if gl.isEmpty { s += h.len == 1 ? 4 : 1 }
            if d.raw.reg[h.k] == "文" { s += 3 }
            s -= Double(min(gl.map { shared[$0.t] ?? 0 }.max() ?? 0, 6)) * 0.4
            if d.raw.loc?[h.k] != nil { s += 3 }
            return (s, h.k)
        }
        .sorted { ($0.s, $0.k) < ($1.s, $1.k) }.map { $0.k }
    }

    /// how many of the dictionary's sentences use each word (the longest word at each place; its own sentences don't
    /// count), counted once
    nonisolated(unsafe) private static var uses: [String: Int]?
    private static let usesLock = NSLock()
    private static func used(_ d: Dict) -> [String: Int] {
        usesLock.lock(); defer { usesLock.unlock() }
        if let u = uses { return u }
        var u: [String: Int] = [:]
        for (key, senses) in d.raw.ex {
            let own = Dict.hanOf(key)
            for x in senses.joined() {
                guard let h = x.first, h != own else { continue }
                let cs = Array(h)
                var i = 0
                while i < cs.count {
                    var n = min(4, cs.count - i)
                    while n > 0 {
                        let w = String(cs[i..<(i + n)])
                        if d.hanMap[w] != nil { u[w, default: 0] += 1; break }
                        n -= 1
                    }
                    i += max(n, 1)
                }
            }
        }
        uses = u
        return u
    }

    private static func find(_ q0: String) -> [(tier: Int, later: Int, hok: Int, len: Int, k: String)] {
        let q = q0.enFold.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 || q == "i" || q == "a", q.unicodeScalars.allSatisfy({ $0.isASCII }) else { return [] }
        let t = all
        let wantVerb = q.hasPrefix("to ")
        let bare = wantVerb ? String(q.dropFirst(3)) : q
        let inWord = #"[^a-z]"# + NSRegularExpression.escapedPattern(for: bare) + #"[^a-z]"#
        let qWords = bare.split(separator: " ").count
        var hits: [(tier: Int, later: Int, hok: Int, len: Int, k: String)] = []
        for (k, en0) in t {
            let en = en0.enFold
            guard en.contains(bare) else { continue }
            var best = 99, bestPos = 1
            for (pos, g0) in en.components(separatedBy: "; ").enumerated() {
                var g = g0
                var noted = false
                while let r = g.range(of: #"\([^()]*\)"#, options: .regularExpression) { g.removeSubrange(r); noted = true }
                // (several meanings in one: "to eat, to have a meal")
                for part in g.components(separatedBy: ",") {
                    let p = part.trimmingCharacters(in: .whitespaces)
                    // ("to be happy" is "happy")
                    let be = p.hasPrefix("to be ") && !bare.hasPrefix("be ")
                    let isVerb = p.hasPrefix("to ") && !be
                    let v = be ? String(p.dropFirst(6)) : isVerb ? String(p.dropFirst(3)) : p
                    var tier = 9
                    if v == bare { tier = 0 }
                    else if v.hasPrefix(bare + " ") { tier = 2 }
                    else if (" " + v + " ").range(of: inWord, options: .regularExpression) != nil { tier = 4 }
                    if tier < 9 && isVerb != wantVerb && (wantVerb || tier == 0) { tier += wantVerb ? 2 : 1 }
                    if tier < 9 && noted { tier += 1 }
                    guard tier < 9 else { continue }
                    // how much more the meaning says than the word (each word more: a little lower; a long
                    // description that only mentions it: at the end)
                    let extra = max(0, v.split(separator: " ").count - qWords)
                    tier = tier * 10 + min(extra, 9) + (extra > 4 ? 20 : 0)
                    let p0 = pos == 0 ? 0 : 1
                    if tier < best || (tier == best && p0 < bestPos) { best = tier; bestPos = p0 }
                }
            }
            if best < 90 {
                let han = k.split(separator: "\t").first.map(String.init) ?? k
                hits.append((best, bestPos, hokkien.contains(k) ? 0 : 1, han.count, k))
            }
        }
        return hits
    }
}
