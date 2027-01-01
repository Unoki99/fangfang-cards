import Foundation

// MARK: - 台語 and 華語 searched in English: the word people would use first
//
// How a word's English matches says little about which word to give first: 夕 and 下昏 are both "night, evening". So the
// English is also turned into 華語 (en_zh.txt: night → 晚上), and a 台語 word whose meaning in its dictionary is that 華語
// word is what was asked for. With that: how common the word is, how often the dictionary's sentences use it, and how
// close and how early its English is. For the most common words en_zh.txt says which 台語 words come first. The weights
// were tried out on 295 everyday words, half of them kept apart to check with.

enum EnglishZh {
    /// the 華語 for an English word, each with how close it is (0–1); `sure`: written for the app, not worked out from
    /// CC-CEDICT; `tw`: the 台語 words that come first; `word`: the word it was found under (ate → eat, dogs → dog)
    struct Hit { var word: String; var zh: [(w: String, s: Double)]; var sure: Bool; var tw: [String] }

    private static let lines: (words: [String: Substring], forms: [String: String]) = {
        guard let url = Bundle.main.url(forResource: "en_zh", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return ([:], [:]) }
        var t: [String: Substring] = [:], f: [String: String] = [:]
        t.reserveCapacity(56_000)
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            guard let a = line.firstIndex(of: "\t") else { continue }
            let rest = line[line.index(after: a)...]
            guard let b = rest.firstIndex(of: "\t") else { continue }
            let key = String(rest[..<b])
            if line.hasPrefix("f") { f[key] = String(rest[rest.index(after: b)...]) } else { t[key] = line }
        }
        return (t, f)
    }()

    /// small letters, without "a", "an", "the" before it
    static func plain(_ q: String) -> String {
        var s = q.enFold.trimmingCharacters(in: .whitespaces)
        for a in ["a ", "an ", "the "] where s.hasPrefix(a) && s.count > a.count { s = String(s.dropFirst(a.count)) }
        return s
    }

    static func find(_ q: String) -> Hit? {
        let s = plain(q), verb = s.hasPrefix("to "), b = verb ? String(s.dropFirst(3)) : s
        // (written by hand before worked out; "to close" apart from "close" when it means something else)
        if let l = lines.words[b], l.hasPrefix("h") { return read(b, l) }
        if let l = lines.words[s] ?? lines.words[b] { return read(b, l) }
        for w in base(b) { if let l = lines.words[w] { return read(w, l) } }
        return nil
    }

    private static func read(_ word: String, _ line: Substring) -> Hit {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false)
        let ws = f.count > 2 ? f[2].split(separator: " ") : []
        if f.first == "h" {
            return Hit(word: word, zh: ws.enumerated().map { (w: String($0.element), s: max(0.4, 1 - 0.12 * Double($0.offset))) }, sure: true,
                       tw: f.count > 3 ? f[3].split(separator: " ").map(String.init) : [])
        }
        return Hit(word: word, zh: ws.compactMap { x in
            guard let c = x.last else { return nil }
            return (w: String(x.dropLast()), s: c == "a" ? 1 : Double(c.wholeNumberValue ?? 5) / 10)
        }, sure: false, tw: [])
    }

    /// what a form may be of: children → child, running → run, tried → try
    static func base(_ w: String) -> [String] {
        if let f = lines.forms[w] { return [f] }
        var out: [String] = []
        func cut(_ end: String, _ put: String = "") { if w.hasSuffix(end), w.count - end.count >= 2 { out.append(String(w.dropLast(end.count)) + put) } }
        cut("ies", "y"); cut("ied", "y"); cut("s"); cut("es")
        for end in ["ing", "ed"] {
            guard w.hasSuffix(end), w.count - end.count >= 2 else { continue }
            let stem = String(w.dropLast(end.count))
            if stem.count > 2, stem.last == stem.dropLast().last { out.append(String(stem.dropLast())) }
            out.append(stem); out.append(stem + "e")
        }
        return out
    }
}

enum EnglishCloseness {
    /// How close English meanings (separated by ";") are to a search: `tier` under 10 a meaning that's just the word, under 20
    /// nearly, from 20 on the word inside something longer, 99 not at all; `pos` which meaning (0 the first). "To park" (a
    /// verb) before "park" (a noun) and the other way round; each word more that the meaning says a little lower
    struct Query {
        let bare: String, wantVerb: Bool, words: Int, inside: String
        init?(_ q0: String) {
            let q = EnglishZh.plain(q0)
            guard q.count >= 2 || q == "i" || q == "a", q.unicodeScalars.allSatisfy({ $0.isASCII }) else { return nil }
            wantVerb = q.hasPrefix("to ") && q.count > 3
            bare = wantVerb ? String(q.dropFirst(3)) : q
            words = bare.split(separator: " ").count
            inside = #"[^a-z]"# + NSRegularExpression.escapedPattern(for: bare) + #"[^a-z]"#
        }
    }
    /// (`en`: folded already)
    static func of(_ en: String, _ q: Query) -> (tier: Int, pos: Int) {
        var best = (tier: 99, pos: 9)
        guard en.contains(q.bare) else { return best }
        for (pos, g0) in en.components(separatedBy: ";").enumerated() where g0.contains(q.bare) {
            var g = g0, noted = false
            while let r = g.range(of: #"\([^()]*\)"#, options: .regularExpression) { g.removeSubrange(r); noted = true }
            // (several meanings in one: "to eat, to have a meal")
            for part in g.components(separatedBy: ",") {
                let p = part.trimmingCharacters(in: .whitespaces)
                // ("to be happy" is "happy")
                let be = p.hasPrefix("to be ") && !q.bare.hasPrefix("be ")
                let verb = p.hasPrefix("to ") && !be
                var v = be ? String(p.dropFirst(6)) : verb ? String(p.dropFirst(3)) : p
                for a in ["a ", "an ", "the "] where v.hasPrefix(a) { v = String(v.dropFirst(a.count)); break }
                var t = 9
                if v == q.bare { t = 0 }
                else if v.hasPrefix(q.bare + " ") { t = 2 }
                else if (" " + v + " ").range(of: q.inside, options: .regularExpression) != nil { t = 4 }
                guard t < 9 else { continue }
                if verb != q.wantVerb && (q.wantVerb || t == 0) { t += q.wantVerb ? 2 : 1 }
                if noted { t += 1 }
                let extra = max(0, v.split(separator: " ").count - q.words)
                t = t * 10 + min(extra, 9) + (extra > 4 ? 20 : 0)
                if t < best.tier || (t == best.tier && pos < best.pos) { best = (t, pos) }
            }
        }
        return best
    }
}

// MARK: 台語

extension TwEnglish {
    /// the words for an English search, the one people would use first
    static func search(_ q0: String, in d: Dict, limit: Int = 200) -> [String] {
        guard let q = EnglishCloseness.Query(q0) else { return [] }
        let to = EnglishZh.find(q0)
        // what the words' own English says (and that of the word it's a form of: "dogs" is "dog")
        var hits: [String: (tier: Int, pos: Int)] = [:]
        var qs = [q]
        if let w = to?.word, w != q.bare, let b = EnglishCloseness.Query(q.wantVerb ? "to " + w : w) { qs.append(b) }
        for (k, en) in folded { for x in qs { let m = EnglishCloseness.of(en, x); if m.tier < 90, m.tier < hits[k]?.tier ?? 99 { hits[k] = m } } }
        // what their 華語 meanings say
        var near: [String: Double] = [:]
        if let to {
            // (w: the 華語 word. One of a single character often means several things, 元 both "primary" and "dollar", 想 both
            // "think" and "want": a word found only through it (箍, 欲) isn't shown when its own English says something else)
            func put(_ k: String, _ s: Double, _ w: String) {
                if w.count == 1, hits[k] == nil, !TwEnglish.meanings(k).isEmpty { return }
                near[k] = max(near[k] ?? 0, s)
            }
            func meaning(_ g: String, _ s: Double, _ w: String) {
                for k in d.termIndex[g] ?? [] {
                    let i = d.gl[k]?.firstIndex { $0.t == g } ?? 0
                    put(k, s * max(0.5, 1 - 0.1 * Double(i)), w)
                }
            }
            for z in to.zh {
                meaning(z.w, z.s, z.w)
                // (the same word in both languages)
                for c in d.hanMap[z.w] ?? [] { let k = z.w + "\t" + c; if d.baseKeys.contains(k) { put(k, z.s * (to.sure ? 0.75 : 0.5), z.w) } }
            }
            // (撿 in 撿到: a meaning that only starts with it; not 表示意願: that says how the word is used)
            let longer = to.zh.filter { (2...3).contains($0.w.count) && !["表示", "形容", "比喻"].contains($0.w) }
            if !longer.isEmpty {
                for g in d.termIndex.keys { for z in longer where g.count > z.w.count && g.count <= z.w.count + 2 && g.hasPrefix(z.w) { meaning(g, z.s * 0.45, z.w) } }
            }
        }
        let sure = to?.sure ?? false, use = used(d)
        var keys = Set(hits.keys)
        for (k, s) in near where s >= (sure ? 0.3 : 0.45) { keys.insert(k) }
        let scored = keys.map { k -> (s: Double, k: String) in
            let han = Dict.hanOf(k), b = near[k] ?? 0
            var s = SearchOrder.rarity(d, k) * 1.5, exact = false
            if let m = hits[k] {
                exact = m.tier < 20
                s += 2.9 * Double(min(m.pos, 3))
                if exact { s += Double(m.tier / 10) * 2.9 + Double(m.tier % 10) * 1.3 } else { s += 9 + Double(m.tier - 20) * 0.3 }
                if m.pos > 0 { exact = false }
            } else { s += 11.5 }
            s -= log2(1 + Double(use[han] ?? 0)) * (exact || b > 0.7 ? 1.2 : 0.87)
            if han.count == 1 { s += 1.7 }
            if (d.gl[k] ?? []).isEmpty { s += han.count == 1 ? 1.7 : 1 }
            if d.raw.reg[k] == "文" { s += 3.6 }
            if d.raw.loc?[k] != nil { s += 5.3 }
            s -= b * (sure ? 9.3 : 10.6)
            // (the search only inside something longer, "primary school student": after all the words that mean it)
            if let m = hits[k], m.tier >= 20, b < 0.5 { s += 100 }
            return (s, k)
        }
        var out = scored.sorted { ($0.s, $0.k) < ($1.s, $1.k) }.map { $0.k }
        // the ones known to come first (each in the reading that came highest)
        var first: [String] = []
        for h in to?.tw ?? [] {
            if let k = out.first(where: { Dict.hanOf($0) == h }) { first.append(k) }
            else if let c = (d.hanMap[h] ?? []).first(where: { d.baseKeys.contains(h + "\t" + $0) }) { first.append(h + "\t" + c) }
        }
        if !first.isEmpty { let f = Set(first); out = first + out.filter { !f.contains($0) } }
        return Array(out.prefix(limit))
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
}

// MARK: 華語

extension ZhDict {
    /// the 華語 words for an English search, the one people would use first: the words written for it in en_zh.txt, then by how
    /// close and early the English is, how common the word is and whether it's on the HSK list. `best`: 0 = a meaning that's
    /// exactly the words
    func mandarinHits(_ q0: String, _ texts: [String]) -> (list: [Int], best: Int) {
        guard let q = EnglishCloseness.Query(q0) else { return ([], 9) }
        let to = EnglishZh.find(q0)
        var qs = [q]
        if let w = to?.word, w != q.bare, let b = EnglishCloseness.Query(q.wantVerb ? "to " + w : w) { qs.append(b) }
        var hits: [(s: Double, i: Int)] = [], best = 9
        for i in texts.indices where !texts[i].isEmpty {
            var m = (tier: 99, pos: 9)
            for x in qs { let y = EnglishCloseness.of(texts[i], x); if y.tier < m.tier { m = y } }
            guard m.tier < 90 else { continue }
            best = min(best, m.tier / 10)
            let e = entries[i]
            var s = log2(Double(i) + 2) * 1.05 + 2.3 * Double(min(m.pos, 4))
            if m.tier < 20 { s += Double(m.tier / 10) * 1.9 + Double(m.tier % 10) * 1.2 } else { s += 2.4 + Double(m.tier) * 0.1 }
            if e.hsk > 0 { s -= 9 - 0.65 * Double(e.hsk) }
            if e.h.count == 1 { s += 0.35 }
            if texts[i].hasPrefix("(bound form)") || texts[i].hasPrefix("(literary)") { s += 5.4 }
            hits.append((s, i))
        }
        hits.sort { ($0.s, $0.i) < ($1.s, $1.i) }
        var out = hits.prefix(250).map { $0.i }
        if let to, to.sure {
            let first = to.zh.compactMap { z in hits.first { entries[$0.i].h == z.w }?.i ?? usual(z.w) }
            if !first.isEmpty { best = 0; let f = Set(first); out = first + out.filter { !f.contains($0) } }
        }
        return (out, best)
    }
}
