import Foundation

// MARK: - 瑞典語 practice: what a word can be asked about, worked out from the dictionary (no views here)
//
// Swedish has no characters or readings to choose between; what's hard is the word itself and its spelling, en or
// ett, its forms (läsa, läser, läste, läst), the word that fits in a sentence, and long words made of short ones
// (kyl|skåp). Everything asked is made from the entry: its forms, its sentences and its morphemes.

/// what the questions need of an entry
struct SvItem: Sendable {
    let k: String
    let h: String
    let pos: [String]
    let forms: [String]
    /// Chinese and English meanings, the first ones first
    let zh: [String]
    let en: [String]
    let syn: [String]
    /// (text, kind: r root, p prefix, s suffix, l linking letter, e ending)
    let parts: [(text: String, kind: String)]
    var ex: [(h: String, z: String)] = []
    /// its place in the dictionary, the most common first
    var rank = 0

    var isNoun: Bool { pos.contains("名詞") }
    var isVerb: Bool { pos == ["動詞"] }
    var isAdj: Bool { pos == ["形容詞"] }
}

enum SvForms {
    private static let vowels = Set("aeiouyåäöé")
    /// (their forms are listed together with another verb's, or not all)
    private static let known: [String: (String, String, String)] = [
        "vara": ("är", "var", "varit"), "bry": ("bryr", "brydde", "brytt"), "finnas": ("finns", "fanns", "funnits"),
        "växa": ("växer", "växte", "vuxit"), "stödja": ("stöder", "stödde", "stött"), "sluta": ("slutar", "slutade", "slutat"),
        "må": ("mår", "mådde", "mått"), "säga": ("säger", "sa", "sagt"), "lägga": ("lägger", "la", "lagt"),
    ]
    private static let skip: Set<String> = ["ska", "skola", "torde", "bör", "böra", "måste", "svära"]
    /// another way to write a form that's as right
    static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let pairs = [("sa", "sade"), ("la", "lade")]
        return pairs.contains { ($0.0 == a && $0.1 == b) || ($0.1 == a && $0.0 == b) }
    }
    private static func clean(_ i: SvItem) -> [String]? {
        let m = i.forms.map { $0.replacingOccurrences(of: "|", with: "") }
        return i.h.contains(" ") || m.contains { $0.contains(" ") || $0.contains(".") || $0.contains("!") } ? nil : m
    }

    /// 動詞: now, before, and after har (läser, läste, läst)
    static func verb(_ i: SvItem) -> (now: String, past: String, supine: String)? {
        guard i.isVerb else { return nil }
        if let k = known[i.h] { return k }
        guard !skip.contains(i.h), let m = clean(i) else { return nil }
        let h = i.h
        if h.hasSuffix("s") {
            guard m.count == 2 || m.count == 3, m[0].hasSuffix("s"), m[1].hasSuffix("ts"), m.last!.hasSuffix("s") else { return nil }
            return (m.count == 3 ? m[2] : h, m[0], m[1])
        }
        let r: String
        switch m.count {
        case 3: r = m[2]
        case 4:
            guard h.hasPrefix(m[2]) || m[2] + "a" == h else { return nil }
            r = m[3]
        case 5 where m[3].hasSuffix("a"): r = m[4]          // (ta: tog, tagit, tag, taga, tar)
        default: return nil
        }
        guard m[1].hasSuffix("t"), m[1] != m[0], m[0] != r, !m[0].hasSuffix("er"), r != h else { return nil }
        guard r.hasSuffix("r") || ["kan", "vill", "vet"].contains(r) || r == String(h.dropLast()) else { return nil }
        return (r, m[0], m[1])
    }

    /// 名詞: en or ett, the word with its ending (bilen), several (bilar; nil when it isn't sure), all of them (bilarna, when given)
    static func noun(_ i: SvItem) -> (article: String, def: String, plural: String?, defPlural: String?)? {
        guard i.isNoun, let m = clean(i), let f = m.first, m.count <= 3 else { return nil }
        let h = i.h
        let same = zip(f, h).prefix { $0 == $1 }.count
        guard f != h, same >= min(3, h.count - 2), same >= h.count - 3 else { return nil }
        let en: Bool
        if f.hasSuffix("n") { en = true } else if f.hasSuffix("t") { en = false } else { return nil }
        // (numren for nummer: a definite plural first, or a form of a word that's another gender too)
        if en && m.dropFirst().contains(where: { $0.hasSuffix("t") && !$0.hasSuffix("tt") }) { return nil }
        var pl: String? = nil, all: String? = nil
        if m.count >= 2 {
            let x = m[1]
            if m.count == 3, m[2].hasSuffix("na") || m[2].hasSuffix("en") { pl = x; all = m[2] }
            else if m.count == 3 { pl = nil }                              // (bok: bokar, böcker)
            else if vowelLast(h), !en, x == h + "n" { pl = x }             // (äpple: äpplen)
            else if x.hasSuffix("na") || x.hasSuffix("en") { pl = h; all = x }     // (hus: hus, husen; lärare: lärarna)
            else { pl = x }
        }
        return (en ? "en" : "ett", f, pl, all)
    }

    /// 形容詞: with ett, with several (stort, stora), and more, most (större, störst) when they're irregular
    static func adjective(_ i: SvItem) -> (ett: String, many: String, more: String?, most: String?)? {
        guard i.isAdj, let m = clean(i), !m.contains(i.h) else { return nil }
        if i.h == "liten" { return ("litet", "små", "mindre", "minst") }
        if i.h == "bra" { return ("bra", "bra", "bättre", "bäst") }
        // (one that ends in -t already is the same with ett: svart)
        if m.count == 1, i.h.hasSuffix("t"), m[0].hasSuffix("a") { return (i.h, m[0], nil, nil) }
        guard m.count == 2 || m.count == 4, m[0].hasSuffix("t"), m[1].hasSuffix("a") || m[1].hasSuffix("de") else { return nil }
        if m.count == 4 { return m[3].hasSuffix("st") ? (m[0], m[1], m[2], m[3]) : nil }
        return (m[0], m[1], nil, nil)
    }

    private static func vowelLast(_ s: String) -> Bool { s.last.map { vowels.contains($0) } ?? false }

    /// the forms in one order for the class (so another word can be put in the same form); the first is the word
    static func slots(_ i: SvItem) -> [String?] {
        if let v = verb(i) { return [i.h, v.now, v.past, v.supine] }
        if let n = noun(i) { return [i.h, n.def, n.plural, n.defPlural] }
        if let a = adjective(i) { return [i.h, a.ett, a.many, a.more, a.most] }
        return [i.h]
    }

    /// the forms as they're learned: en bil · bilen · bilar
    static func line(_ i: SvItem) -> [String] {
        if let v = verb(i) { return [i.h, v.now, v.past, v.supine] }
        if let n = noun(i) { return [n.article + " " + i.h, n.def] + (n.plural.map { [$0] } ?? []) }
        if let a = adjective(i) { return [i.h, a.ett, a.many] + (a.more.map { [$0] } ?? []) + (a.most.map { [$0] } ?? []) }
        return []
    }
}

/// a form to give: the little phrase that calls for it ("i går ＿＿"), what the form is, and the answer
struct SvFormAsk: Sendable, Equatable {
    /// 0 now, 1 past, 2 supine; 3 definite, 4 plural; 5 ett, 6 many, 7 more, 8 most
    let kind: Int
    let before: String
    let after: String
    let answer: String
}

enum SvDrill {
    // MARK: forms

    static func formAsks(_ i: SvItem) -> [SvFormAsk] {
        var out: [SvFormAsk] = []
        if let v = SvForms.verb(i) {
            out = [SvFormAsk(kind: 0, before: "nu", after: "", answer: v.now), SvFormAsk(kind: 1, before: "i går", after: "", answer: v.past),
                   SvFormAsk(kind: 2, before: "har", after: "", answer: v.supine)]
        } else if let n = SvForms.noun(i) {
            out = [SvFormAsk(kind: 3, before: "var är", after: "?", answer: n.def)]
            if let p = n.plural { out.append(SvFormAsk(kind: 4, before: "två", after: "", answer: p)) }
        } else if let a = SvForms.adjective(i) {
            out = [SvFormAsk(kind: 5, before: "ett", after: "hus", answer: a.ett), SvFormAsk(kind: 6, before: "två", after: "hus", answer: a.many)]
            if let m = a.more { out.append(SvFormAsk(kind: 7, before: "", after: "än", answer: m)) }
            if let m = a.most { out.append(SvFormAsk(kind: 8, before: "", after: "av alla", answer: m)) }
        }
        return out
    }

    /// the wrong choices: the word's other forms first, then what a learner would guess (gådde, bilet)
    static func wrongForms(_ i: SvItem, _ a: SvFormAsk, count: Int = 3) -> [String] {
        let real = Set(([i.h] + i.forms).map { $0.lowercased() } + SvForms.slots(i).compactMap { $0 })
        var out: [String] = []
        func add(_ w: String?) {
            guard let w, !w.isEmpty, !SvForms.same(w, a.answer), !out.contains(w) else { return }
            out.append(w)
        }
        func guess(_ w: String) { if !real.contains(w) { add(w) } }
        let h = i.h
        let stem = h.hasSuffix("a") ? String(h.dropLast()) : h
        if let v = SvForms.verb(i) {
            if !h.hasSuffix("s") {
                switch a.kind {
                case 1: guess(h.hasSuffix("a") ? h + "de" : h + "dde"); guess(stem + "te")
                case 2: guess(h.hasSuffix("a") ? h + "t" : h + "tt"); guess(stem + "it")
                default: guess(h.hasSuffix("a") ? stem + "er" : h + "er"); guess(h + "r")
                }
            }
            for w in [v.past, v.supine, v.now, h] { add(w) }
        } else if let n = SvForms.noun(i) {
            let v = h.last.map { "aeiouyåäöé".contains($0) } ?? false
            if a.kind == 3 { guess(n.article == "en" ? h + (v ? "t" : "et") : h + (v ? "n" : "en")) }
            else {
                let st = h.hasSuffix("a") || h.hasSuffix("e") ? String(h.dropLast()) : h
                for e in ["ar", "er", "or"].shuffled() { guess(st + e) }
            }
            add(n.def); add(n.plural); add(h); add(n.defPlural)
        } else if let j = SvForms.adjective(i) {
            // (dåligare and godare are said too)
            if !["dålig", "god"].contains(h) {
                if a.kind == 7 { guess(h + "are") }
                if a.kind == 8 { guess(h + "ast") }
            }
            if a.kind == 5 || a.kind == 6 { guess(h + "a"); guess(h + "t"); guess(h + "e") }
            add(j.ett); add(j.many); add(h); add(j.more); add(j.most)
        }
        return Array(out.prefix(count))
    }

    // MARK: sentences

    struct Token: Sendable, Equatable { let lead: String; let core: String; let tail: String }
    static func tokens(_ s: String) -> [Token] {
        s.split(whereSeparator: { $0 == " " || $0 == "\u{a0}" }).map { t in
            let w = String(t)
            let lead = String(w.prefix { !$0.isLetter && !$0.isNumber })
            let rest = w.dropFirst(lead.count)
            let tail = String(rest.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
            return Token(lead: lead, core: String(rest.dropLast(tail.count)), tail: tail)
        }
    }
    /// a sentence that can be asked: not one with a note in it ("(i) tio dagar", "inte bara ... utan också")
    static func plain(_ s: String) -> Bool {
        !s.contains(where: { "()[]/\"”“…=+*<>|".contains($0) }) && !s.contains("..") && !s.contains("--")
    }

    /// a sentence with the word (in any of its forms) taken out: which of its words, and which form it is
    static func gap(_ i: SvItem, _ s: String) -> (at: Int, slot: Int, form: String)? {
        guard plain(s), !i.h.contains(" ") else { return nil }
        let ts = tokens(s)
        guard ts.count >= 3, ts.count <= 14 else { return nil }
        let slots = SvForms.slots(i)
        var hit: (Int, Int, String)? = nil
        for (n, t) in ts.enumerated() {
            guard let j = slots.firstIndex(where: { f in f.map { SvForms.same($0.lowercased(), t.core.lowercased()) } ?? false }) else { continue }
            if hit != nil { return nil }          // (twice in it: one left would give the other away)
            hit = (n, j, t.core)
        }
        guard let h = hit else { return nil }
        return h
    }

    /// a sentence cut into its words for putting back in order, the first one's capital taken off
    static func order(_ s: String) -> (words: [String], end: String)? {
        guard plain(s) else { return nil }
        let ts = tokens(s)
        guard ts.count >= 4, ts.count <= 9, ts.allSatisfy({ !$0.core.isEmpty }) else { return nil }
        guard Set(ts.map { $0.core.lowercased() }).count >= 4 else { return nil }
        var w = ts.enumerated().map { n, t in t.core + (n < ts.count - 1 ? t.tail : "") }
        // (names keep theirs: only a small word loses it)
        if let f = w.first, f.first?.isUppercase == true { w[0] = f.prefix(1).lowercased() + f.dropFirst() }
        let end = ts.last!.tail
        return (w, end)
    }

    // MARK: long words from short ones

    /// kylskåp → kyl, skåp; arbetslöshet → arbet, s, lös, het. nil: not made of two words
    static func pieces(_ i: SvItem) -> [String]? {
        let p = i.parts
        // (only plain ones: every word in it three letters or more, no prefix)
        guard p.count >= 2, p.count <= 6, p.filter({ $0.kind == "r" }).count >= 2,
              !p.contains(where: { $0.kind == "p" || ($0.kind == "r" && $0.text.count < 3) }),
              p.map(\.text).joined().lowercased() == i.h.lowercased() else { return nil }
        // (an ending isn't a piece of its own: skol|flick|a → skol, flicka)
        var out: [String] = []
        for x in p {
            if x.kind == "e", !out.isEmpty { out[out.count - 1] += x.text } else { out.append(x.text) }
        }
        return out.count >= 2 ? out : nil
    }

    // MARK: what's typed

    enum Typed: Equatable { case right, accents, near, wrong }
    static func fold(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().split(separator: " ").joined(separator: " ")
    }
    private static func bare(_ s: String) -> String {
        String(s.map { c -> Character in switch c { case "å", "ä": return "a"; case "ö": return "o"; case "é": return "e"; default: return c } })
    }
    static func judge(_ typed: String, _ answer: String) -> Typed {
        let a = fold(typed), b = fold(answer)
        if SvForms.same(a, b) { return .right }
        if bare(a) == bare(b) { return .accents }
        let d = distance(a, b)
        // (two letters changed places is one slip)
        if d == 2, a.count == b.count, a.sorted() == b.sorted() { return .near }
        return b.count >= 4 && d <= (b.count >= 9 ? 2 : 1) ? .near : .wrong
    }

    static func distance(_ x: String, _ y: String) -> Int {
        let a = Array(x), b = Array(y)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count { cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    /// the word's letters as dots, the first one shown when asked: k • • • • • •
    static func dots(_ w: String, first: Bool) -> String {
        w.enumerated().map { n, c in c == " " ? "  " : (first && n == 0 ? String(c) : "•") }.joined(separator: " ")
    }

    // MARK: the wrong choices

    /// two words that mean the same would both be right
    static func alikeInMeaning(_ a: SvItem, _ b: SvItem) -> Bool {
        if a.syn.contains(b.h) || b.syn.contains(a.h) { return true }
        func bits(_ l: [String]) -> Set<String> {
            var out = Set<String>()
            for s in l {
                for t in s.lowercased().components(separatedBy: CharacterSet(charactersIn: "、，,；;（）()／/≈＋[]")) {
                    var u = t.trimmingCharacters(in: .whitespaces)
                    for p in ["to ", "a ", "an ", "the "] where u.hasPrefix(p) { u = String(u.dropFirst(p.count)) }
                    if u.hasSuffix("的"), u.count > 1 { u = String(u.dropLast()) }
                    if !u.isEmpty { out.insert(u) }
                }
            }
            return out
        }
        return !bits(a.zh.map(SvChinese.plain)).isDisjoint(with: bits(b.zh.map(SvChinese.plain))) || !bits(a.en).isDisjoint(with: bits(b.en))
    }

    /// how alike two words look, for hearing one and choosing its spelling: 0 the same; less is closer
    static func lookAlike(_ a: String, _ b: String) -> Int {
        var d = distance(a, b) * 2
        if a.first == b.first { d -= 1 }
        if a.last == b.last { d -= 1 }
        return max(d, 0)
    }
}
