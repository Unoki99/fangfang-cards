import Foundation

// The full 方方 dictionary (the same data as the website), for the native 轉換 tab.
// A word is identified by its key "漢字\tcodes" (codes = the 通行 reading as syllable codes).

struct CmpRow: Codable {
    let place: Int
    let han: String
    let codes: String
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        place = try c.decode(Int.self)
        han = try c.decode(String.self)
        codes = try c.decode(String.self)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(place); try c.encode(han); try c.encode(codes)
    }
}

struct CmpEntry: Codable {
    let zh: String
    let rows: [CmpRow]
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        zh = try c.decode(String.self)
        rows = try c.decode([CmpRow].self)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(zh); try c.encode(rows)
    }
}

/// how often each reading of a character appears in the example sentences, alone (u) and after (l) / before (r)
/// another character: keys "字\tcode", "前字\t字\tcode", "字\tcode\t後字"
struct CtxRaw: Codable {
    let u: [String: Int]
    let l: [String: Int]
    let r: [String: Int]
}

struct DefsRaw: Codable {
    let t: TwTexts
    let m: [String: Int]
}

/// (Codable: its light part, the big maps left empty, is written into the SQLite copy)
struct DictRaw: Codable {
    let words: [[String]]
    let syl: [String: [String]]
    let tl: [String: [String]]
    let pj: [String: String]
    let defs: DefsRaw
    let pos: [String: String]
    let ex: TwMap<[[[String]]]>
    let reg: [String: String]
    let own: [String]
    let au: [String: Int]
    let gl: [[String]]
    let freq: [String: Double]
    let places: [String]
    let alt: [String: [[String]]]
    let dia: TwMap<[String: String]>
    let tok: [String: String]
    let sub: [String]
    let typ: [String: Int]
    let sy: TwMap<[String: [String]]>
    let an: TwMap<[String: [String]]>
    let variants: [String: [String]]
    let cmp: [CmpEntry]
    let names: TwMap<[[String]]>
    let sur: TwMap<[[String]]>
    let types: [String]?
    let cats: [String]?
    let cat: [String: [Int]]?
    let ctx: CtxRaw?
    let dia2: TwMap<[String: [String]]>?   // other ways the place says the word (粗紙 in 高雄: tshoo-tsuá, thoo-tsuá)
    let dex: [String: String]?          // places whose reading MOE states (the others are worked out by rule)
    /// a place's reading of one meaning only: key -> meaning (from 0) -> place -> codes (足「很」in 臺南: tsok)
    let sdia: TwMap<[String: [String: String]]>?
    /// 方言詞 (words only some places say, from 詞彙比較): key -> the places that say it
    let loc: [String: [Int]]?
    /// 方言詞: key -> the usual words for its meaning (看「臭柿仔」、「柑仔蜜」)
    let lstd: [String: [String]]?

    enum CodingKeys: String, CodingKey {
        case words, syl, tl, pj, defs, pos, ex, reg, own, au, gl, freq, places, alt, dia, tok, sub, typ, sy, an, cmp, names, sur, types, cats, cat, dex, ctx, dia2, sdia, loc, lstd
        case variants = "var"
    }
}

/// one meaning of a word, ready to show
struct DictSense {
    let n: Int
    let pos: String
    let text: String
    let ex: [[String]]          // [漢字, template, 華語, audio name]
    let syn: [String]           // keys
    let ant: [String]
    /// a local word (方言詞): the usual words its meaning was taken from (看：某、牽手)
    var see: [String] = []
}

/// a reading choice for a word in the converter
struct Opt: Equatable {
    var han: String?
    var codes: [String]?
    var parent: String? = nil   // the word's key, for alternative readings and variant characters
    var label: String? = nil    // 又 / 俗 / 合
    var tokens: String? = nil
}

final class Dict: @unchecked Sendable {
    /// opened from its SQLite copy (ZhSQL.swift)
    var fromSQL = false
    let raw: DictRaw
    let baseKeys: Set<String>
    let own: Set<String>
    let subst: Set<String>
    /// places where 台羅 o is always said ㄜ (臺南, 高雄)
    let orPlaces: Set<Int>
    private(set) var hanMap: [String: [String]] = [:]        // 漢字 -> codes strings
    private(set) var codeMap: [String: [String]] = [:]       // codes string -> 漢字
    private(set) var hanAlt: [String: [Opt]] = [:]
    private(set) var altParent: [String: String] = [:]
    private(set) var maxHan = 1
    /// a usual word -> the 方言詞 that point to it (臭柿仔 -> 柑仔得, 虎井蜜 …), in the dictionary's order
    private(set) var localOf: [String: [String]] = [:]
    /// words places say differently (詞彙比較): 轉換 marks them (各地講法)
    private(set) var sayingHans: Set<String> = []
    private(set) var maxSyl = 1
    // input
    private(set) var zyRev: [String: [String]] = [:]
    private(set) var zyRev0: [String: [String]] = [:]
    private(set) var latRev: [String: [String]] = [:]
    private(set) var tlRev: [String: [String]] = [:]
    private(set) var pojRev: [String: [String]] = [:]
    private(set) var maxZy = 1
    private(set) var plainRev: [String: [String]] = [:]     // spelling without tone -> codes (皓羅, 台羅, 白話字)
    // 華語 lookup
    private(set) var gl: [String: [(t: String, ex: Bool)]] = [:]
    private(set) var termIndex: [String: [String]] = [:]
    private var pairCount: [String: Int] = [:]
    // 分類
    private(set) var catWords: [Int: [String]] = [:]
    var catCounts: [Int: Int] { catWords.mapValues { $0.count } }

    static let taigiCommon = Set("阮咱恁怹伊我你佇欲咧予共佮毋袂會閣攏遮遐啥厝媠囝仔个的矣嘛猶抑煞較足誠真去來看講聽想做食飯人有無是佗遐爾按怎彼這".map { String($0) })

    init(_ r: DictRaw) {
        raw = r
        baseKeys = Set(r.words.map { $0[0] + "\t" + $0[1] })
        own = Set(r.own)
        subst = Set(r.sub)
        orPlaces = Set(r.places.indices.filter { r.places[$0].hasPrefix("臺南") || r.places[$0].hasPrefix("高雄") })
        for e in r.cmp {
            let hs = Set(e.rows.filter { !$0.codes.isEmpty }.map(\.han))
            if hs.count > 1 { sayingHans.formUnion(hs) }
        }
        if let ls = r.lstd {
            for w in r.words where w.count == 2 {
                let k = w[0] + "\t" + w[1]
                for s in ls[k] ?? [] where !(localOf[s] ?? []).contains(k) { localOf[s, default: []].append(k) }
            }
        }

        func push(_ m: inout [String: [String]], _ k: String, _ v: String) {
            if var a = m[k] { if !a.contains(v) { a.append(v); m[k] = a } } else { m[k] = [v] }
        }
        // syllables for input
        for (c, v) in r.syl {
            let z = v[0], l = v[1]
            push(&zyRev, z, c)
            maxZy = max(maxZy, z.unicodeScalars.count)
            if c.contains("ø") { push(&zyRev, z.replacingOccurrences(of: "ㄜ", with: "ㄛ"), c) }
            if z.hasSuffix("ˉ") { push(&zyRev0, String(z.dropLast()), c) }
            push(&latRev, l.precomposedStringWithCanonicalMapping.lowercased(), c)
        }
        for (c, v) in r.tl where v.count > 1 {
            push(&tlRev, v[1], c)
            push(&pojRev, Dict.tl2poj(v[1]), c)
            push(&plainRev, Dict.plainKey(v[1]), c)
            push(&plainRev, Dict.plainKey(Dict.tl2poj(v[1])), c)
        }
        for (c, v) in r.syl { push(&plainRev, Dict.plainKey(v[1]), c) }
        // words
        var light: [(h: String, c: String)] = []
        for w in r.words where w.count == 2 {
            let h = w[0], c = w[1]
            // (the 輕聲 one of a pair, 的\t-- e5: a choice of the other one, below)
            if c.contains("--") { light.append((h, c)); continue }
            push(&hanMap, h, c); push(&codeMap, c, h)
            maxHan = max(maxHan, h.count)
            maxSyl = max(maxSyl, c.split(separator: " ").count)
        }
        // the 輕聲 one of a pair (的 --ê, beside 的 ê): another choice for the same characters and syllables (轉換),
        // and right after the other one in searches
        for (h, c) in light {
            let k = h + "\t" + c, clean = Dict.codesOf(k), plain = h + "\t" + clean
            if hanMap[h]?.contains(clean) == true {
                hanAlt[h, default: []].append(Opt(han: h, codes: clean.split(separator: " ").map(String.init), parent: k, label: "輕聲", tokens: r.tok[k]))
                localOf[plain, default: []].insert(k, at: 0)
            } else {
                push(&hanMap, h, clean); push(&codeMap, clean, h)
                altParent[plain] = k
            }
            maxHan = max(maxHan, h.count)
        }
        maxHan = min(maxHan, 12)
        for w in r.words where w.count == 2 {
            let hs = w[0].map { String($0) }, cs = w[1].split(separator: " ").map(String.init)
            guard hs.count == cs.count else { continue }
            for (k, ch) in hs.enumerated() { pairCount[ch + "|" + cs[k], default: 0] += 1 }
        }
        for (c, list) in codeMap {
            codeMap[c] = list.sorted { score($0, c) > score($1, c) }
        }
        let rank = ["白": 0, "俗": 1, "": 2, "文": 3]
        for (h, list) in hanMap where h.count == 1 && list.count > 1 {
            hanMap[h] = list.sorted { (rank[r.reg[h + "\t" + $0] ?? ""] ?? 2) < (rank[r.reg[h + "\t" + $1] ?? ""] ?? 2) }
        }
        // other readings and dialect readings: typing them finds the word too
        // (the places' readings read once, all of them: from the SQLite copy, one pass instead of a question a word)
        var diaCodes: [String: Set<String>] = [:]
        for (k, d) in r.dia { diaCodes[k] = Set(d.values) }
        for w in r.words where w.count == 2 {
            let h = w[0], c = w[1], k = h + "\t" + c
            var extra: [Opt] = []
            for a in r.alt[k] ?? [] where !a.isEmpty {
                extra.append(Opt(han: h, codes: a[0].split(separator: " ").map(String.init), parent: k,
                                 label: (a.count > 1 && !a[1].isEmpty) ? a[1] : "又", tokens: a.count > 2 ? a[2] : nil))
            }
            for dc in diaCodes[k] ?? [] where dc != c {
                altParent[h + "\t" + dc] = k
                push(&codeMap, dc, h)
            }
            for o in extra {
                let cs = o.codes!.joined(separator: " ")
                if cs == c { continue }
                altParent[h + "\t" + cs] = k
                push(&codeMap, cs, h)
                maxSyl = max(maxSyl, o.codes!.count)
                hanAlt[h, default: []].append(o)
            }
        }
        // variant characters (異用字)
        for (v, keys) in r.variants where hanMap[v] == nil {
            for k in keys {
                guard k.contains("\t") else { continue }
                let c = Dict.codesOf(k)
                push(&hanMap, v, c)
                altParent[v + "\t" + c] = k
                maxHan = max(maxHan, v.count)
            }
        }
        for (k, cs) in r.cat ?? [:] { for c in cs { catWords[c, default: []].append(k) } }
        // 華語 glossary
        for e in r.gl where e.count == 2 {
            let arr = e[1].split(separator: "|").map { s -> (t: String, ex: Bool) in
                s.hasPrefix("~") ? (String(s.dropFirst()), true) : (String(s), false)
            }
            gl[e[0]] = arr
            for x in arr { push(&termIndex, x.t, e[0]) }
        }
    }

    /// a romanized syllable without tone: lower case, no marks, no tone number
    static func plainKey(_ s: String) -> String {
        let t = ConvertEngine.pojOO(s.lowercased().decomposedStringWithCanonicalMapping)
            .replacingOccurrences(of: "ⁿ", with: "nn")
        var out = ""
        for u in t.unicodeScalars where !(0x300...0x36F).contains(u.value) && !("0"..."9").contains(Character(u)) {
            out.unicodeScalars.append(u)
        }
        return out
    }

    static func tl2poj(_ s: String) -> String {
        var t = s
        if t.hasPrefix("tsh") { t = "chh" + t.dropFirst(3) } else if t.hasPrefix("ts") { t = "ch" + t.dropFirst(2) }
        t = t.replacingOccurrences(of: "ua", with: "oa").replacingOccurrences(of: "ue", with: "oe")
        if let r = t.range(of: #"ing(?=\d)"#, options: .regularExpression) { t.replaceSubrange(r, with: "eng") }
        if let r = t.range(of: #"ik(?=\d)"#, options: .regularExpression) { t.replaceSubrange(r, with: "ek") }
        return t
    }

    func charScore(_ ch: String, _ c: String) -> Double {
        log(1 + Double(pairCount[ch + "|" + c] ?? 0)) + 0.45 * (raw.freq[ch] ?? 0) + (Dict.taigiCommon.contains(ch) ? 6 : 0)
    }
    func score(_ h: String, _ c: String) -> Double {
        let hs = h.map { String($0) }, cs = c.split(separator: " ").map(String.init)
        guard hs.count == cs.count, !hs.isEmpty else { return 0 }
        return zip(hs, cs).reduce(0) { $0 + charScore($1.0, $1.1) } / Double(hs.count)
    }

    // MARK: 自訂 (your own words)

    /// your own words (not in the MOE dictionary): found by 轉換 and 詞典 like any other word
    private(set) var userKeys: Set<String> = []
    func isUser(_ key: String) -> Bool { userKeys.contains(key) }

    /// your own words' meanings and example sentences (自訂: key -> [meaning, example])
    var userInfo: [String: [String]] = [:]

    /// the current list of your words: the ones removed leave the dictionary, new ones join it
    func setUserWords(_ keys: Set<String>) {
        let wanted = Set(keys.filter { !baseKeys.contains($0) && altParent[$0] == nil && $0.contains("\t") })
        guard wanted != userKeys else { return }
        for k in userKeys.subtracting(wanted) {
            let h = Dict.hanOf(k), c = Dict.codesOf(k)
            hanMap[h]?.removeAll { $0 == c }
            if hanMap[h]?.isEmpty == true { hanMap[h] = nil }
            codeMap[c]?.removeAll { $0 == h }
            if codeMap[c]?.isEmpty == true { codeMap[c] = nil }
        }
        for k in wanted.subtracting(userKeys) {
            let h = Dict.hanOf(k), c = Dict.codesOf(k)
            if !(hanMap[h]?.contains(c) ?? false) { hanMap[h, default: []].append(c) }
            if !(codeMap[c]?.contains(h) ?? false) { codeMap[c, default: []].append(h) }
            maxHan = max(maxHan, min(h.count, 12))
            maxSyl = max(maxSyl, c.split(separator: " ").count)
        }
        userKeys = wanted
    }

    // MARK: keys

    func keyOf(_ o: Opt) -> String? {
        guard let h = o.han, let codes = o.codes else { return nil }
        if let p = o.parent { return p }
        let k = h + "\t" + codes.joined(separator: " ")
        return baseKeys.contains(k) ? k : (altParent[k] ?? k)
    }
    /// a key's syllables (the 輕聲 one of a pair, 的\t-- e5, without its "--")
    static func codesOf(_ key: String) -> String {
        guard let tab = key.firstIndex(of: "\t") else { return "" }
        let s = String(key[key.index(after: tab)...])
        return s.contains("--") ? s.split(separator: " ").filter { $0 != "--" }.joined(separator: " ") : s
    }
    static func hanOf(_ key: String) -> String {
        guard let tab = key.firstIndex(of: "\t") else { return key }
        return String(key[..<tab])
    }

    // MARK: rendering (same rules as fangcore.js)

    /// 台羅: the nasal oo is written onn (hōnn, not hōonn): a nasal o is always the open one
    static func tlStandard(_ s: String) -> String {
        guard s.contains("nn") else { return s }
        let d = s.decomposedStringWithCanonicalMapping
        let r = d.replacingOccurrences(of: "([oO])([\\u0300-\\u036f]*)o(?=nn)", with: "$1$2", options: .regularExpression)
        return r == d ? s : r.precomposedStringWithCanonicalMapping
    }

    /// sys: 0 皓羅, 1 台羅, 2 白話字, 3 方音; place: -1 = 通行
    func syl(_ c: String, _ sys: Int, _ place: Int) -> String {
        guard let s = raw.syl[c] else { return c }
        switch sys {
        // with a place chosen, 台羅 o is ㄛ — except in 臺南 and 高雄, where o is always said ㄜ
        case 3: return HongimTone1.syllable(place >= 0 && c.contains("ø") && !orPlaces.contains(place) ? s[0].replacingOccurrences(of: "ㄜ", with: "ㄛ") : s[0])
        case 1: return raw.tl[c]?.first.map(Self.tlStandard) ?? s[1]
        case 2: return raw.pj[c] ?? s[1]
        default: return s[1]
        }
    }
    func isCode(_ t: String) -> Bool { raw.syl[t] != nil }

    func codesFor(_ key: String, _ place: Int) -> String {
        // (your own word: each 字 as the place says it, the same rules as the dictionary's words put together from
        // their 字 (轉換); before, it kept the 通行 reading everywhere)
        if place >= 0, isUser(key), let c = composedCodes(key, place) { return c }
        // (新竹, which says some 字 with -ir and -i both: the -ir one first, the -i one 也講)
        if let f = irForms(key, place) { return f.main }
        return statedCodes(key, place)
    }

    /// how many syllables a word has (its 輕聲 mark not counted)
    func sylCount(_ key: String) -> Int { Dict.codesOf(key).split(separator: " ").count }

    /// 轉換, one 字 at a time: a word whose 字 and syllables pair up one to one (and more than one of them)
    func canSplit(_ key: String) -> Bool {
        let n = sylCount(key)
        return n > 1 && Dict.hanOf(key).count == n
    }

    /// a word the dictionary has no place readings for (轉換 put it together from its 字): each 字 as the place
    /// says it; nil when the dictionary has the word's own
    func composedCodes(_ key: String, _ place: Int) -> String? {
        guard place >= 0, raw.dia[key] == nil, canSplit(key) else { return nil }
        return (0..<sylCount(key)).map { sylAt(key, $0, place).code }.joined(separator: " ")
    }

    /// syllable j of a word as place says it, and whether that's a guess. The word's own place readings when the
    /// dictionary has them; else that 字's own (charKey: the 字's entry it came from)
    func sylAt(_ key: String, _ j: Int, _ place: Int) -> (code: String, guessed: Bool, charKey: String?) {
        let base = Dict.codesOf(key).split(separator: " ").map(String.init)
        guard base.indices.contains(j) else { return ("", false, nil) }
        if place < 0 { return (base[j], false, nil) }
        if raw.dia[key] != nil {
            let c = codesFor(key, place).split(separator: " ").map(String.init)
            if c.count == base.count { return (c[j], guessedSyllables(key, place).contains(j), nil) }
            return (base[j], false, nil)
        }
        let han = Array(Dict.hanOf(key))
        guard han.count == base.count else { return (base[j], false, nil) }
        let k0 = String(han[j]) + "\t" + base[j]
        let ck = baseKeys.contains(k0) ? k0 : (altParent[k0] ?? k0)
        guard raw.dia[ck] != nil, sylCount(ck) == 1 else { return (base[j], false, nil) }
        let c = codesFor(ck, place).split(separator: " ").map(String.init)
        guard c.count == 1 else { return (base[j], false, nil) }
        return (c[0], !guessedSyllables(ck, place).isEmpty, ck)
    }

    /// a place's reading as the dictionary has it (no -ir / -i swapped)
    private func statedCodes(_ key: String, _ place: Int) -> String {
        if place >= 0, let d = raw.dia[key]?[String(place)] { return d }
        return Dict.codesOf(key)
    }

    /// places that say -ir and -i both (新竹: 去 khìr and khì): neither is the only one there
    func irAndI(_ place: Int) -> Bool { place >= 0 && place < raw.places.count && raw.places[place].hasPrefix("新竹") }

    /// the 字 新竹 itself is recorded saying both ways, -i and -ir (the 字's own entry, one syllable: 去 khì, 也講
    /// khìr): "去|khi3" → "khɨ3". Only these; never from how other places say a word
    private var irPairsMade: [String: String]?
    private let irLock = NSLock()
    private func irPairs(_ place: Int) -> [String: String] {
        irLock.lock(); defer { irLock.unlock() }
        if let m = irPairsMade { return m }
        var m: [String: String] = [:]
        let p = String(place)
        for (k, d) in raw.dia {
            guard let mine = d[p] else { continue }
            let han = Dict.hanOf(k)
            guard han.count == 1, !mine.contains(" ") else { continue }
            let all = [mine] + (raw.dia2?[k]?[p] ?? [])
            for x in all where x.contains("ɨ") {
                let i = x.replacingOccurrences(of: "ɨ", with: "i")
                if all.contains(i) { m[han + "|" + i] = x }
            }
        }
        irPairsMade = m
        return m
    }

    /// 新竹: a word with a 字 新竹 says both ways: (main: the -ir way, alt: the -i way); nil when there's none
    private func irForms(_ key: String, _ place: Int) -> (main: String, alt: String)? {
        guard place >= 0, irAndI(place) else { return nil }
        let stated = statedCodes(key, place).split(separator: " ").map(String.init)
        let han = Array(Dict.hanOf(key)).map(String.init)
        guard han.count == stated.count else { return nil }
        let pairs = irPairs(place)
        var main = stated, alt = stated, any = false
        for j in stated.indices {
            let i = stated[j].replacingOccurrences(of: "ɨ", with: "i")
            guard let ir = pairs[han[j] + "|" + i] else { continue }
            main[j] = ir; alt[j] = i; any = true
        }
        return any ? (main.joined(separator: " "), alt.joined(separator: " ")) : nil
    }

    func tokensFor(_ key: String, _ place: Int, codes: String? = nil) -> [String] {
        let cs = (codes ?? codesFor(key, place)).split(separator: " ").map(String.init)
        guard let base = raw.tok[key] else { return cs }
        var i = 0
        return base.split(separator: " ").map { t0 in
            let t = String(t0)
            let cap = t.hasPrefix("^"), c = cap ? String(t.dropFirst()) : t
            guard isCode(c) else { return t }
            let n = i < cs.count ? cs[i] : c
            i += 1
            return (cap ? "^" : "") + n
        }
    }

    func render(_ tokens: [String], _ sys: Int, _ place: Int) -> String {
        var out = "", prevCode = false, prevRaw = "", light = false
        for t in tokens {
            let cap = t.hasPrefix("^"), c = cap ? String(t.dropFirst()) : t
            if isCode(c) {
                // (方音: no "-" between syllables; a space when asked; the light tone with ˙ before it)
                if prevCode { out += sys == 3 ? HongimTone1.gap(after: prevRaw) : "-" }
                var s = syl(c, sys, place)
                if sys == 3 { prevRaw = raw.syl[c]?.first ?? ""; if light { s = HongimTone1.light(s) } }
                if cap && sys != 3 { s = s.prefix(1).uppercased() + s.dropFirst() }
                out += s; prevCode = true
            } else if t == "--" { if sys != 3 { out += "--"; prevCode = false }; light = true }
            else if t == "_" { out += " "; prevCode = false; light = false }
            else if t.hasPrefix("~") { out += String(t.dropFirst()); prevCode = false; light = false }
            else { out += t; prevCode = false; light = false }
        }
        return out
    }

    func word(_ key: String, _ sys: Int, _ place: Int) -> String { render(tokensFor(key, place), sys, place) }

    /// a local syllable that sounds like the 通行 one. In 臺南 and 高雄 o is said "or" (ㄜ), which is how 通行 o
    /// is said too: MOE just spells it o. So there o → or is no change (the "or" spelling is still shown).
    func sameSound(_ common: String, _ local: String, _ place: Int) -> Bool {
        common == local || (orPlaces.contains(place) && common.replacingOccurrences(of: "ø", with: "ɵ") == local)
    }

    /// the place says the word differently from 通行 (not counting 臺南/高雄 o → or)
    func differsFromCommon(_ key: String, _ place: Int) -> Bool {
        guard place >= 0, let dc = irAndI(place) ? codesFor(key, place) : raw.dia[key]?[String(place)] else { return false }
        let a = Dict.codesOf(key).split(separator: " ").map(String.init), b = dc.split(separator: " ").map(String.init)
        guard a.count == b.count else { return true }
        return b.indices.contains { !sameSound(a[$0], b[$0], place) }
    }

    /// syllables (by position) whose reading for the place is worked out by rule, not stated by the dictionary
    func guessedSyllables(_ key: String, _ place: Int) -> Set<Int> {
        guard place >= 0 else { return [] }
        // (your own word: a 字 whose place reading is itself worked out by rule)
        if isUser(key), raw.dia[key] == nil, canSplit(key) {
            return Set((0..<sylCount(key)).filter { sylAt(key, $0, place).guessed })
        }
        var out = Set<Int>()
        if !isStated(key, place), let dc = raw.dia[key]?[String(place)] {
            let a = Dict.codesOf(key).split(separator: " ").map(String.init), b = dc.split(separator: " ").map(String.init)
            if a.count != b.count { return Set(0..<b.count) }
            out = Set(b.indices.filter { !sameSound(a[$0], b[$0], place) })
        }
        // (新竹: a 字 it says both ways, given the -ir way where the dictionary has the -i one for the word (來去
        // lâi-khìr): that -ir is assumed, so 推測, unless it's how 通行 says it)
        if let f = irForms(key, place) {
            let s = statedCodes(key, place).split(separator: " "), c = f.main.split(separator: " ")
            let a = Dict.codesOf(key).split(separator: " ")
            if s.count == c.count && a.count == c.count { for j in c.indices where s[j] != c[j] && a[j] != c[j] { out.insert(j) } }
        }
        return out
    }

    /// the word as (text, guessed) pieces, so guessed syllables can be coloured
    func wordPieces(_ key: String, _ sys: Int, _ place: Int) -> [(text: String, guessed: Bool)] {
        let g = guessedSyllables(key, place)
        if g.isEmpty { return [(word(key, sys, place), false)] }
        var out: [(text: String, guessed: Bool)] = []
        func put(_ t: String, _ guessed: Bool) {
            guard !t.isEmpty else { return }
            if let l = out.last, l.guessed == guessed { out[out.count - 1].text += t } else { out.append((t, guessed)) }
        }
        var prevCode = false, n = 0, prevRaw = "", light = false
        for t in tokensFor(key, place) {
            let cap = t.hasPrefix("^"), c = cap ? String(t.dropFirst()) : t
            if isCode(c) {
                if prevCode { put(sys == 3 ? HongimTone1.gap(after: prevRaw) : "-", false) }
                var s = syl(c, sys, place)
                if sys == 3 { prevRaw = raw.syl[c]?.first ?? ""; if light { s = HongimTone1.light(s) } }
                if cap && sys != 3 { s = s.prefix(1).uppercased() + s.dropFirst() }
                put(s, g.contains(n)); n += 1; prevCode = true
            } else if t == "--" { if sys != 3 { put("--", false); prevCode = false }; light = true }
            else if t == "_" { put(" ", false); prevCode = false; light = false }
            else if t.hasPrefix("~") { put(String(t.dropFirst()), false); prevCode = false; light = false }
            else { put(t, false); prevCode = false; light = false }
        }
        return out
    }

    func codes(_ cs: String, _ sys: Int, _ place: Int, tokens: String? = nil) -> String {
        render((tokens ?? cs).split(separator: " ").map(String.init), sys, place)
    }

    /// 各地讀音 → 讀音從哪裡來: the dictionary's words with this 字 said this way in the place (the place's reading of
    /// the word has that syllable where the 字 is), most common first; worked out when asked, kept
    private var evidenceCache: [String: [String]] = [:]
    private let evidenceLock = NSLock()
    func placeEvidence(_ ch: String, code: String, place: Int) -> [String] {
        let ck = ch + "\u{1}" + code + "\u{1}" + String(place)
        evidenceLock.lock(); if let c = evidenceCache[ck] { evidenceLock.unlock(); return c }; evidenceLock.unlock()
        var out: [String] = []
        for k in raw.dia.keys {
            let han = Array(Dict.hanOf(k))
            guard han.contains(where: { String($0) == ch }), han.count == sylCount(k), isStated(k, place) || place < 0 else { continue }
            let pc = codesFor(k, place).split(separator: " ").map(String.init)
            guard pc.count == han.count else { continue }
            if han.indices.contains(where: { String(han[$0]) == ch && pc[$0] == code }) { out.append(k) }
        }
        out.sort { (raw.freq[$0] ?? 0, $1) > (raw.freq[$1] ?? 0, $0) }
        evidenceLock.lock(); evidenceCache[ck] = out; evidenceLock.unlock()
        return out
    }

    /// true when MOE's 語音差異 gives this word's reading for the place (not worked out by rule)
    func isStated(_ key: String, _ place: Int) -> Bool {
        guard place >= 0, let s = raw.dex?[key] else { return false }
        return s.contains(Character(String(place)))
    }

    /// an example sentence as (text, guessed) pieces; with a place chosen, the words in it take that
    /// place's reading (the 漢字 sentence tells which syllables belong to which dictionary word).
    /// guessed = a reading the dictionary doesn't state for that word and place.
    func sentencePieces(_ tpl: String, _ sys: Int, place: Int = -1, han: String? = nil) -> [(text: String, guessed: Bool)] {
        examplePieces(tpl, sys, place: place, han: han, zh: nil).map { ($0.text, $0.mark == 1) }
    }

    /// an example sentence in 羅馬字 as pieces: mark 0 = as MOE has it (or a reading MOE states for the place),
    /// 1 = guessed local reading, 2 = a word the place says differently (各地講法), swapped in.
    /// With a place: the place's own words first (localizedExample), then its readings (dialectTemplate).
    func examplePieces(_ tpl: String, _ sys: Int, place: Int = -1, han: String? = nil, zh: String? = nil) -> [(text: String, mark: Int)] {
        var t = tpl
        if place >= 0, let h = han {
            let loc = localizedExample(h, tpl, place, zh: zh)
            t = dialectTemplate(loc.han, loc.tpl, place)
        }
        var out: [(text: String, mark: Int)] = []
        var rest = Substring(t)
        func put(_ x: String, _ m: Int) {
            guard !x.isEmpty else { return }
            if let l = out.last, l.mark == m { out[out.count - 1].text += x } else { out.append((x, m)) }
        }
        var light = false, prevRaw = "", started = false
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            var lit = String(rest[..<open])
            if sys == 3 && started { lit = hongimJoin(lit, prevRaw: prevRaw, light: &light) }
            put(lit, 0)
            var c = String(rest[rest.index(after: open)..<close])
            let cap = c.hasPrefix("^")
            if cap { c.removeFirst() }
            var m = 0
            if c.hasPrefix("?") { m = 1; c.removeFirst() } else if c.hasPrefix("!") { m = 2; c.removeFirst() }
            var s = isCode(c) ? syl(c, sys, place) : c
            if sys == 3 && isCode(c) { prevRaw = raw.syl[c]?.first ?? ""; if light { s = HongimTone1.light(s) }; started = true }
            if cap { s = s.prefix(1).uppercased() + s.dropFirst() }
            put(s, m)
            rest = rest[rest.index(after: close)...]
        }
        put(String(rest), 0)
        return out
    }

    /// 方音 has no "-": what's between two syllables of an example. "-" → nothing (a space when asked), "--" → the
    /// same, and the syllables after it in the light tone (˙ before them); anything else stays and ends the light tone
    func hongimJoin(_ lit: String, prevRaw: String, light: inout Bool) -> String {
        if lit == "-" { return HongimTone1.gap(after: prevRaw) }
        if lit == "--" { light = true; return HongimTone1.gap(after: prevRaw) }
        light = false
        return lit
    }

    // MARK: words each place says differently (各地講法)

    private var vocabIndex: [String: [Int]]? = nil
    /// (word -> the words whose meanings list it as 近義 / 反義: the word, which meaning, 近 or 反)
    private var backLinks: [String: [(key: String, sense: Int, syn: Bool)]]? = nil
    private let backLock = NSLock()

    /// a word the dictionary lists only as another word's 近義 or 反義, with no meaning of its own (光龐龐, one of
    /// the 近反義詞不單列詞目者): those words and the meaning it's listed under
    func linkedFrom(_ key: String) -> [(key: String, sense: Int, syn: Bool)] {
        backLock.lock(); defer { backLock.unlock() }
        if backLinks == nil {
            var idx: [String: [(key: String, sense: Int, syn: Bool)]] = [:]
            for (src, m) in raw.sy { for (s, list) in m { for t in list { idx[t, default: []].append((src, Int(s) ?? -1, true)) } } }
            for (src, m) in raw.an { for (s, list) in m { for t in list { idx[t, default: []].append((src, Int(s) ?? -1, false)) } } }
            for k in idx.keys { idx[k]?.sort { ($0.syn ? 0 : 1, $0.key) < ($1.syn ? 0 : 1, $1.key) } }
            backLinks = idx
        }
        return backLinks?[key] ?? []
    }
    private let vocabLock = NSLock()

    /// the 各地講法 index (word -> meanings it's listed for); call with vocabLock held
    private func ensureVocabIndexLocked() {
        if vocabIndex != nil { return }
        var idx: [String: [Int]] = [:]
        for (i, e) in raw.cmp.enumerated() {
            for h in Set(e.rows.map { $0.han }) { idx[h, default: []].append(i) }
        }
        vocabIndex = idx
        // 近義 links between words, by 漢字, both ways (啥物 ↔ 啥貨)
        var syn: [String: Set<String>] = [:]
        for (k, m) in raw.sy {
            let a = Dict.hanOf(k)
            for list in m.values {
                for other in list {
                    let b = Dict.hanOf(other)
                    if a != b { syn[a, default: []].insert(b); syn[b, default: []].insert(a) }
                }
            }
        }
        synHan = syn
    }
    /// 近義 by 漢字, both ways: a place's word listed as 近義 of the original means the original is a normal word too
    private var synHan: [String: Set<String>] = [:]

    /// a word of the place's own, with whether it may be swapped in by itself (auto) or only picked in 選詞
    struct VocabCandidate { let han: String; let codes: [String]; var auto: Bool }

    /// the words this place uses instead of `word`, from 詞彙比較: only when the place lists words for the
    /// meaning and `word` isn't one of them (做伙 → 金門 相佮). Empty = the place says it this way too.
    /// zh = the sentence's 華語 translation: a meaning only counts when its 華語 word is in it, so 愛 meaning
    /// 要 (你愛去 → 你要去) can become 欲, while 愛 meaning 喜歡 (我愛你) stays. No translation = no change.
    /// A candidate is only swapped in by itself (auto) when the match is trustworthy:
    ///  - the meaning's 華語 word that matched is longer than one character (是, 很, 要, 大, 頭, 家 match almost
    ///    every sentence, so they say little about this one)
    ///  - the meaning doesn't have a long list of ways to say it (6 or more words = people say it many ways, and
    ///    a word missing from the place's list probably just wasn't recorded)
    ///  - the candidate isn't the same word made longer or shorter (落雨 → 落雨天, 學校 → 公學校, 囡仔人 → 囡仔,
    ///    目睭 → 目睭仁, 莫 → 莫去): those are variants, and the original is very likely said there too
    ///  - MOE doesn't list the two as 近義 (啥物 ↔ 啥貨): then the original is a normal word in its own right
    func vocabCandidates(_ word: String, _ place: Int, zh: String?) -> [VocabCandidate] {
        guard let zh, !zh.isEmpty else { return [] }
        if sentenceCount(word) >= Dict.commonCutoff { return [] }     // a very common word: never changed, nothing to pick
        vocabLock.lock()
        ensureVocabIndexLocked()
        let concepts = vocabIndex?[word] ?? []
        let syns = synHan[word] ?? []
        vocabLock.unlock()
        var out: [VocabCandidate] = []
        for i in concepts {
            let matched = Dict.conceptTerms(raw.cmp[i].zh).filter { zh.contains($0) }
            if matched.isEmpty { continue }
            let rows = raw.cmp[i].rows.filter { $0.place == place }
            if rows.isEmpty { continue }                       // nothing known for this place
            if rows.contains(where: { $0.han == word }) { return [] }    // the place says it this way too
            let strongMeaning = matched.contains { $0.count > 1 } && Set(raw.cmp[i].rows.map { $0.han }).count < 6
            for r in rows {
                if Dict.wrongPairs.contains(word + "→" + r.han) { continue }
                let codes = r.codes.split(separator: " ").map(String.init)
                guard !codes.isEmpty, codes.count == r.han.count, codes.allSatisfy({ isCode($0) }) else { continue }
                let auto = strongMeaning && !r.han.contains(word) && !word.contains(r.han) && !syns.contains(r.han)
                if let j = out.firstIndex(where: { $0.han == r.han }) { out[j].auto = out[j].auto || auto }
                else { out.append(VocabCandidate(han: r.han, codes: codes, auto: auto)) }
            }
        }
        return out
    }

    /// pairs where the 華語 meaning matches but the words don't mean the same in a sentence: never swapped or offered
    static let wrongPairs: Set<String> = ["無夠→較無一半", "穡頭→職業", "開講→畫虎𡳞", "烏白講→臭彈"]

    /// every word the place could use instead (the 選詞 menu)
    func vocabOptions(_ word: String, _ place: Int, zh: String?) -> [(han: String, codes: [String])] {
        vocabCandidates(word, place, zh: zh).map { ($0.han, $0.codes) }
    }

    /// words used in this many example sentences or more are never swapped and can't be picked in 選詞
    /// (是, 真, 愛, 毋通, 莫, 這馬, 啥物…): they're grammar and everyday words, and 各地講法 only covers one use of them.
    static let commonCutoff = 100
    private var wordCounts: [String: Int]? = nil

    /// in how many MOE example sentences the word is used, split into words the same way as the swaps
    /// (only counted for words in 各地講法)
    func sentenceCount(_ word: String) -> Int {
        vocabLock.lock(); defer { vocabLock.unlock() }
        ensureVocabIndexLocked()
        if wordCounts == nil {
            var counts: [String: Int] = [:]
            let listed = vocabIndex ?? [:]
            for senses in raw.ex.values {
                for exs in senses {
                    for e in exs where e.count > 1 {
                        for w in Set(sentenceWords(e[0], e[1])) where listed[w] != nil { counts[w, default: 0] += 1 }
                    }
                }
            }
            wordCounts = counts
        }
        return wordCounts?[word] ?? 0
    }

    /// an example's words: the dashes join syllables; inside a group, the longest dictionary words
    private func sentenceWords(_ han: String, _ tpl: String) -> [String] {
        let chars = Array(han)
        let hanIdx = chars.indices.filter { chars[$0].unicodeScalars.first.map { ConvertEngine.isHan($0.value) } ?? false }
        var codes: [String] = [], seps: [Substring] = []
        var i = tpl.startIndex, prevEnd = tpl.startIndex
        while let open = tpl[i...].firstIndex(of: "{"), let close = tpl[open...].firstIndex(of: "}") {
            var start = tpl.index(after: open)
            if start < close && tpl[start] == "^" { start = tpl.index(after: start) }
            codes.append(String(tpl[start..<close])); seps.append(tpl[prevEnd..<open])
            prevEnd = tpl.index(after: close); i = prevEnd
        }
        guard !codes.isEmpty, codes.count == hanIdx.count else { return [] }
        var groups: [[Int]] = []
        for n in codes.indices {
            if n > 0, seps[n] == "-" || seps[n] == "--" { groups[groups.count - 1].append(n) } else { groups.append([n]) }
        }
        var out: [String] = []
        for g in groups {
            var a = 0
            while a < g.count {
                var step = 1
                for L in stride(from: g.count - a, through: 1, by: -1) {
                    let seg = g[a..<a + L]
                    let w = seg.map { String(chars[hanIdx[$0]]) }.joined()
                    let k = w + "\t" + seg.map { codes[$0] }.joined(separator: " ")
                    if baseKeys.contains(k) || altParent[k] != nil { out.append(w); step = L; break }
                }
                a += step
            }
        }
        return out
    }

    /// a 各地講法 meaning's 華語 words: notes in brackets dropped, alternatives split
    /// ("土缸、醃缸" → 土缸, 醃缸; "父親(面稱)" → 父親)
    static func conceptTerms(_ zh: String) -> [String] {
        let t = zh.replacingOccurrences(of: #"[（(][^）)]*[）)]"#, with: "", options: .regularExpression)
        return t.split(whereSeparator: { "、，, ".contains($0) }).map { String($0) }.filter { !$0.isEmpty }
    }

    /// your choices in the word picker: "place|original word" -> chosen word (the original = keep it)
    private var choiceCache: (raw: String, map: [String: String]) = ("", [:])
    func swapChoices() -> [String: String] {
        let raw = UserDefaults.standard.string(forKey: "ff-swaps") ?? ""
        vocabLock.lock(); defer { vocabLock.unlock() }
        if raw != choiceCache.raw {
            let m = (try? JSONDecoder().decode([String: String].self, from: Data(raw.utf8))) ?? [:]
            choiceCache = (raw, m)
        }
        return choiceCache.map
    }

    /// sentences whose 在地詞 switch is off ("place|sentence 漢字"): they keep their original words
    private var offCache: (raw: String, set: Set<String>) = ("", [])
    func swapsOff() -> Set<String> {
        let raw = UserDefaults.standard.string(forKey: "ff-swap-off") ?? ""
        vocabLock.lock(); defer { vocabLock.unlock() }
        if raw != offCache.raw {
            offCache = (raw, Set((try? JSONDecoder().decode([String].self, from: Data(raw.utf8))) ?? []))
        }
        return offCache.set
    }
    static func swapOffKey(_ han: String, _ place: Int) -> String { "\(place)|\(han)" }

    /// the word to show instead of `word` for this place (nil = keep `word`): your choice in 選詞; else the place's
    /// first word whose match is trustworthy (see vocabCandidates; very common words have no candidates at all)
    func vocabSwap(_ word: String, _ place: Int, zh: String?) -> (han: String, codes: [String])? {
        let cands = vocabCandidates(word, place, zh: zh)
        guard !cands.isEmpty else { return nil }
        if let c = swapChoices()["\(place)|\(word)"] {
            if c == word { return nil }
            if let o = cands.first(where: { $0.han == c }) { return (o.han, o.codes) }
        }
        return cands.first(where: { $0.auto }).map { ($0.han, $0.codes) }
    }

    /// the example with the words the place says differently swapped in: new 漢字, new template (swapped
    /// syllables written {!code}), and the positions of the swapped 漢字 in the new sentence
    func localizedExample(_ han: String, _ tpl: String, _ place: Int, zh: String?) -> (han: String, tpl: String, swapped: Set<Int>, words: [Int: String]) {
        let chars = Array(han)
        let hanIdx = chars.indices.filter { chars[$0].unicodeScalars.first.map { ConvertEngine.isHan($0.value) } ?? false }
        struct Tk { let range: Range<String.Index>; let code: String; let cap: Bool; let sep: Range<String.Index> }
        var tks: [Tk] = []
        var i = tpl.startIndex, prevEnd = tpl.startIndex
        while let open = tpl[i...].firstIndex(of: "{"), let close = tpl[open...].firstIndex(of: "}") {
            var start = tpl.index(after: open)
            let cap = start < close && tpl[start] == "^"
            if cap { start = tpl.index(after: start) }
            tks.append(Tk(range: open..<tpl.index(after: close), code: String(tpl[start..<close]), cap: cap, sep: prevEnd..<open))
            prevEnd = tpl.index(after: close)
            i = prevEnd
        }
        guard !tks.isEmpty, tks.count == hanIdx.count else { return (han, tpl, [], [:]) }
        let off = swapsOff().contains(Dict.swapOffKey(han, place))     // the sentence's 在地詞 switch is off
        // words: the dashes join syllables; inside a group, the longest dictionary words
        var groups: [[Int]] = []
        for (n, t) in tks.enumerated() {
            let sep = tpl[t.sep]
            if n > 0, sep == "-" || sep == "--" { groups[groups.count - 1].append(n) } else { groups.append([n]) }
        }
        var origin: [Int: String] = [:]
        var swaps: [Int: (len: Int, han: String, codes: [String])] = [:]     // first syllable -> replacement
        var kept: [Int: (len: Int, word: String)] = [:]                       // words with choices, kept as they are
        for g in groups {
            var a = 0
            while a < g.count {
                var step = 1
                for L in stride(from: g.count - a, through: 1, by: -1) {
                    let seg = g[a..<a + L]
                    let w = seg.map { String(chars[hanIdx[$0]]) }.joined()
                    let k = w + "\t" + seg.map { tks[$0].code }.joined(separator: " ")
                    if baseKeys.contains(k) || altParent[k] != nil {
                        if !off, let r = vocabSwap(w, place, zh: zh) { swaps[seg.first!] = (L, r.han, r.codes); origin[seg.first!] = w }
                        else if !vocabOptions(w, place, zh: zh).isEmpty { kept[seg.first!] = (L, w) }
                        step = L; break
                    }
                }
                a += step
            }
        }
        if swaps.isEmpty && kept.isEmpty { return (han, tpl, [], [:]) }
        // new template
        var outT = "", n = 0
        while n < tks.count {
            outT += tpl[tks[n].sep]
            if let s = swaps[n] {
                outT += s.codes.enumerated().map { j, c in "{" + (j == 0 && tks[n].cap ? "^" : "") + "!" + c + "}" }.joined(separator: "-")
                n += s.len
            } else {
                outT += tpl[tks[n].range]
                n += 1
            }
        }
        outT += tpl[tks[tks.count - 1].range.upperBound...]
        // new 漢字
        var outH: [Character] = [], swapped = Set<Int>(), skip = Set<Int>(), words: [Int: String] = [:]
        let pos = Dictionary(uniqueKeysWithValues: hanIdx.enumerated().map { ($1, $0) })   // char index -> syllable
        for (ci, ch) in chars.enumerated() {
            if skip.contains(ci) { continue }
            if let syl = pos[ci], let k = kept[syl] {
                for j in 0..<k.len where syl + j < hanIdx.count { words[outH.count] = k.word; outH.append(chars[hanIdx[syl + j]]); if j > 0 { skip.insert(hanIdx[syl + j]) } }
                continue
            }
            if let syl = pos[ci], let s = swaps[syl] {
                for c in s.han { swapped.insert(outH.count); words[outH.count] = origin[syl] ?? ""; outH.append(c) }
                for j in 1..<max(s.len, 1) where syl + j < hanIdx.count { skip.insert(hanIdx[syl + j]) }
                continue
            }
            outH.append(ch)
        }
        return (String(outH), outT, swapped, words)
    }

    func sentence(_ tpl: String, _ sys: Int, place: Int = -1, han: String? = nil) -> String {
        sentencePieces(tpl, sys, place: place, han: han).map { $0.text }.joined()
    }

    /// an example sentence's 漢字 split into words: (text, dictionary key or nil). The template's dashes tell
    /// which syllables make one word; a word that isn't in the dictionary is split into the longest words it has.
    func exampleWords(_ han: String, _ tpl: String) -> [(text: String, key: String?)] {
        let codes = tpl.matches(of: #/\{\^?([^}]*)\}/#).map { String($0.1) }
        var seps: [Substring] = []
        var prev = tpl.startIndex
        for m in tpl.matches(of: #/\{[^}]*\}/#) { seps.append(tpl[prev..<m.range.lowerBound]); prev = m.range.upperBound }
        let chars = Array(han)
        let hanIdx = chars.indices.filter { chars[$0].unicodeScalars.first.map { ConvertEngine.isHan($0.value) } ?? false }
        guard !codes.isEmpty, codes.count == hanIdx.count else { return [(han, nil)] }
        // syllable n -> key of the word it belongs to
        var keyOf = [String?](repeating: nil, count: codes.count)
        var groups: [[Int]] = []
        for n in codes.indices {
            if n > 0, seps[n] == "-" || seps[n] == "--" { groups[groups.count - 1].append(n) } else { groups.append([n]) }
        }
        func key(_ seg: ArraySlice<Int>) -> String {
            seg.map { String(chars[hanIdx[$0]]) }.joined() + "\t" + seg.map { codes[$0] }.joined(separator: " ")
        }
        func found(_ k: String) -> String? { baseKeys.contains(k) ? k : altParent[k] }
        for g in groups {
            var a = 0
            while a < g.count {
                var step = 1
                for L in stride(from: g.count - a, through: 1, by: -1) {
                    if let k = found(key(g[a..<a + L])) {
                        for n in g[a..<a + L] { keyOf[n] = k }
                        step = L; break
                    }
                }
                a += step
            }
        }
        // pieces over the whole 漢字 sentence (punctuation stays plain)
        var out: [(text: String, key: String?)] = []
        var n = 0, lastGroup = -1
        var groupOf = [Int](repeating: 0, count: codes.count)
        for (gi, g) in groups.enumerated() { for x in g { groupOf[x] = gi } }
        for (i, ch) in chars.enumerated() {
            if n < hanIdx.count, hanIdx[n] == i {
                let k = keyOf[n]
                if let last = out.last, last.key == k, k != nil, groupOf[n] == lastGroup {
                    out[out.count - 1].text.append(ch)
                } else {
                    out.append((String(ch), k))
                }
                lastGroup = groupOf[n]
                n += 1
            } else {
                if let last = out.last, last.key == nil { out[out.count - 1].text.append(ch) } else { out.append((String(ch), nil)) }
                lastGroup = -1
            }
        }
        return out
    }

    /// the template with syllables lower..<upper (by position) replaced by ＿＿ (for 例句填空)
    static func blanked(_ tpl: String, _ r: Range<Int>) -> String {
        var spans: [Range<String.Index>] = []
        var i = tpl.startIndex
        while let open = tpl[i...].firstIndex(of: "{"), let close = tpl[open...].firstIndex(of: "}") {
            spans.append(open..<tpl.index(after: close))
            i = tpl.index(after: close)
        }
        guard r.lowerBound >= 0, r.upperBound <= spans.count, !r.isEmpty else { return tpl }
        var out = tpl
        out.replaceSubrange(spans[r.lowerBound].lowerBound..<spans[r.upperBound - 1].upperBound, with: "＿＿")
        return out
    }

    /// 例句填空 sentence in 羅馬字 for a place: the word's syllables blanked out, the rest in local readings
    func blankSentencePieces(_ tpl: String, han: String, word codes: [String], _ sys: Int, place: Int) -> [(text: String, guessed: Bool)]? {
        let base = tpl.matches(of: #/\{\^?([^}]*)\}/#).map { String($0.1) }
        guard !codes.isEmpty, base.count >= codes.count,
              let at = (0...(base.count - codes.count)).first(where: { Array(base[$0..<$0 + codes.count]) == codes }) else { return nil }
        let t = place >= 0 ? dialectTemplate(han, tpl, place) : tpl
        return sentencePieces(Dict.blanked(t, at..<at + codes.count), sys, place: place)
    }

    /// does this example have a guessed reading for the place?
    func hasGuess(_ tpl: String, han: String, place: Int) -> Bool {
        guard place >= 0 else { return false }
        let t = dialectTemplate(han, tpl, place)
        return t.contains("{?") || t.contains("{^?")
    }

    private var dialectCache: [String: String] = [:]
    private let cacheLock = NSLock()

    /// the template with each word's codes swapped for the place's reading, where the dictionary has one
    func dialectTemplate(_ han: String, _ tpl: String, _ place: Int) -> String {
        let ck = String(place) + "|" + tpl
        cacheLock.lock()
        if let c = dialectCache[ck] { cacheLock.unlock(); return c }
        cacheLock.unlock()
        let result = makeDialectTemplate(han, tpl, place)
        cacheLock.lock(); dialectCache[ck] = result; cacheLock.unlock()
        return result
    }

    private func makeDialectTemplate(_ han: String, _ tpl: String, _ place: Int) -> String {
        // 漢字 of the sentence, one per syllable
        let hs: [String] = han.unicodeScalars.filter { ConvertEngine.isHan($0.value) }.map { String($0) }
        // syllables of the template: (content range, code, separator before it)
        struct Tk { let range: Range<String.Index>; let code: String; let sep: Substring }
        var tks: [Tk] = []
        var i = tpl.startIndex, prevEnd = tpl.startIndex
        while let open = tpl[i...].firstIndex(of: "{"), let close = tpl[open...].firstIndex(of: "}") {
            var start = tpl.index(after: open)
            if tpl[start] == "^" { start = tpl.index(after: start) }
            tks.append(Tk(range: start..<close, code: String(tpl[start..<close]), sep: tpl[prevEnd..<open]))
            prevEnd = tpl.index(after: close)
            i = prevEnd
        }
        guard !tks.isEmpty, tks.count == hs.count else { return tpl }
        // words: syllables joined with - or --
        var groups: [[Int]] = []
        for (n, t) in tks.enumerated() {
            if n > 0, t.sep == "-" || t.sep == "--" { groups[groups.count - 1].append(n) } else { groups.append([n]) }
        }
        var rep: [Int: String] = [:]
        func key(_ seg: ArraySlice<Int>) -> String {
            seg.map { hs[$0] }.joined() + "\t" + seg.map { tks[$0].code }.joined(separator: " ")
        }
        func use(_ seg: ArraySlice<Int>, _ k: String, whole: Bool) {
            guard let dc = raw.dia[k]?[String(place)] else { return }
            let cs = dc.split(separator: " ").map(String.init)
            guard cs.count == seg.count else { return }
            // sure only when the dictionary states this word's reading for the place
            let sure = whole && isStated(k, place)
            for (j, n) in seg.enumerated() {
                rep[n] = (sure || sameSound(tks[n].code, cs[j], place)) ? cs[j] : "?" + cs[j]
            }
        }
        for g in groups {
            // the whole word; else each part around a light-tone -- (入選--無 → 入選, 無), each as a word
            // or as the longest known words inside it
            if baseKeys.contains(key(g[...])) { use(g[...], key(g[...]), whole: true); continue }
            var parts: [ArraySlice<Int>] = [], from = 0
            for (j, n) in g.enumerated() where j > 0 && tks[n].sep == "--" { parts.append(g[from..<j]); from = j }
            parts.append(g[from...])
            for part in parts {
                if baseKeys.contains(key(part)) { use(part, key(part), whole: true); continue }
                var a = part.startIndex
                while a < part.endIndex {
                    var step = 1
                    for L in stride(from: part.endIndex - a, through: 1, by: -1) {
                        let seg = part[a..<a + L], k = key(seg)
                        if baseKeys.contains(k) { use(seg, k, whole: false); step = L; break }
                    }
                    a += step
                }
            }
        }
        if rep.isEmpty { return tpl }
        var out = tpl
        for (n, t) in tks.enumerated().reversed() { if let c = rep[n] { out.replaceSubrange(t.range, with: c) } }
        return out
    }

    /// other readings: 又 / 俗 / 合, and the 通行 one when a place is shown
    /// the place's other way(s) of saying the word, as codes
    func alsoSaid(_ key: String, _ place: Int) -> [String] {
        guard place >= 0 else { return [] }
        let base = raw.dia2?[key]?[String(place)] ?? []
        // (新竹: a 字 it says both ways: the -i way too)
        guard let f = irForms(key, place), f.alt != f.main, !base.contains(f.alt) else { return base }
        return base + [f.alt]
    }

    func others(_ key: String, _ place: Int) -> [(label: String, codes: String, tokens: String?)] {
        var out: [(label: String, codes: String, tokens: String?)] = []
        let main = Dict.codesOf(key), shown = codesFor(key, place)
        for x in alsoSaid(key, place) where x != shown { out.append(("也講", x, nil)) }
        // (a 方言詞 has no 通行 reading: its places' readings are in the row of places)
        if raw.loc?[key] == nil, differsFromCommon(key, place), !alsoSaid(key, place).contains(main) { out.append(("通行", main, raw.tok[key])) }
        // (the same syllables in another way, 輕聲 or not: 的 --ê / ê 第5義)
        for a in raw.alt[key] ?? [] where !a.isEmpty && (a[0] != shown || (a.count > 2 && a[2] != (raw.tok[key] ?? a[0]))) {
            out.append(((a.count > 1 && !a[1].isEmpty) ? a[1] : "又", a[0], a.count > 2 ? a[2] : nil))
        }
        return out
    }

    // MARK: sentences with a word (查詞 → 台語句子裡有「…」)

    /// an example sentence that uses a word: [漢字, template, 華語, audio], and the entry it's listed under
    struct SentenceHit: Sendable, Hashable { let ex: [String]; let entry: String; let word: String }
    private var sentenceIndex: [String: [(ex: [String], entry: String)]]? = nil
    private let sentenceLock = NSLock()

    /// every example sentence in the dictionary that uses one of these words (same characters and reading,
    /// found the same way as the tappable words in example sentences), shortest first
    func sentences(with keys: [String], limit: Int = 300) -> [SentenceHit] {
        guard !keys.isEmpty else { return [] }
        sentenceLock.lock()
        if sentenceIndex == nil {
            var idx: [String: [(ex: [String], entry: String)]] = [:]
            for (entry, senses) in raw.ex {
                for exs in senses {
                    for e in exs where e.count > 1 {
                        var seen = Set<String>()
                        for p in exampleWords(e[0], e[1]) {
                            if let k = p.key, seen.insert(k).inserted { idx[k, default: []].append((e, entry)) }
                        }
                    }
                }
            }
            sentenceIndex = idx
        }
        let idx = sentenceIndex ?? [:]
        sentenceLock.unlock()
        var out: [SentenceHit] = [], seenHan = Set<String>()
        for k in keys {
            for h in idx[k] ?? [] where seenHan.insert(h.ex[0]).inserted { out.append(SentenceHit(ex: h.ex, entry: h.entry, word: k)) }
        }
        return Array(out.sorted { $0.ex[0].count < $1.ex[0].count }.prefix(limit))
    }

    // MARK: meanings

    func senses(_ key: String) -> [DictSense] {
        guard let di = raw.defs.m[key] else {
            // one of your own words: its meaning (and example), as you wrote them
            guard let i = userInfo[key], !i.isEmpty else { return [] }
            let m = i[0], x = i.count > 1 ? i[1] : ""
            if m.isEmpty && x.isEmpty { return [] }
            let text = m + (x.isEmpty ? "" : (m.isEmpty ? "" : "\n") + trs("例：") + x)
            return [DictSense(n: 1, pos: "", text: text, ex: [], syn: [], ant: [])]
        }
        let pos = (raw.pos[key] ?? "").components(separatedBy: "|")
        let sy = raw.sy[key] ?? [:], an = raw.an[key] ?? [:]
        return raw.defs.t[di].components(separatedBy: "\n").enumerated().map { i, line in
            var text = line
            if let r = line.range(of: #"^\d+\.\s*"#, options: .regularExpression) { text = String(line[r.upperBound...]) }
            let exs = (raw.ex[key].flatMap { i < $0.count ? $0[i] : nil }) ?? []
            let syn = sy[String(i)] ?? []
            text = Dict.tidyPlaceList(text, syn)
            let see = raw.loc?[key] != nil ? seeWords(key, text, syn) : []
            if !see.isEmpty {
                // a local word (家內): the meaning of the usual words it points to (看「某」、「牽手」), then 看： them
                return DictSense(n: i + 1, pos: i < pos.count ? pos[i] : "", text: localMeaning(key, text, see), ex: exs,
                                 syn: syn.filter { !see.contains($0) }, ant: an[String(i)] ?? [], see: see)
            }
            return DictSense(n: i + 1, pos: i < pos.count ? pos[i] : "", text: text, ex: exs,
                             syn: syn, ant: an[String(i)] ?? [])
        }
    }

    private static let placeListRe = try! NSRegularExpression(pattern: "^華語：([^。]+)。\\s*各地講法：(.+?)。?\\s*$")

    /// a meaning the dictionary wrote out as a list (批瓦批: 「華語：打水漂。各地講法：搧水沫 siàn-tsuí-bī (鹿港)、…」): the
    /// 華語 word as the meaning, like the other entries; the places' words are the linked words under it already, so
    /// only the ones that aren't (no entry of their own) are kept, on a short line of their own
    static func tidyPlaceList(_ text: String, _ syn: [String]) -> String {
        let ns = text as NSString
        guard let m = placeListRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return text }
        let zh = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        let linked = Set(syn.map { hanOf($0) })
        let rest = ns.substring(with: m.range(at: 2)).components(separatedBy: "、")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { item in !item.isEmpty && !linked.contains(String(item.prefix { $0 != " " })) }
        return zh + "。" + (rest.isEmpty ? "" : "\n" + trs("也講：") + rest.joined(separator: "、") + "。")
    }

    private static let seeRe = try! NSRegularExpression(pattern: "看((?:「[^」]+」、?)+)。?\\s*$")
    private static let seeWordRe = try! NSRegularExpression(pattern: "「([^」]+)」")

    /// the usual words a local word's meaning points to (看「某」、「牽手」): their keys
    private func seeWords(_ key: String, _ text: String, _ syn: [String]) -> [String] {
        let ns = text as NSString
        guard let m = Dict.seeRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return [] }
        let inner = ns.substring(with: m.range(at: 1))
        let hans = Dict.seeWordRe.matches(in: inner, range: NSRange(location: 0, length: (inner as NSString).length))
            .map { (inner as NSString).substring(with: $0.range(at: 1)) }
        var out: [String] = []
        for h in hans {
            let k = syn.first { Dict.hanOf($0) == h && $0 != key }
                ?? hanMap[h]?.map { h + "\t" + $0 }.first { raw.defs.m[$0] != nil && $0 != key }
            if let k, !out.contains(k) { out.append(k) }
        }
        return out
    }

    /// a local word's meaning: what's before 看「…」 (the 華語 word, 妻子), else from the usual words' meanings: the one
    /// with the word's 華語 meaning (詞彙比較) in it, else their first
    private func localMeaning(_ key: String, _ text: String, _ see: [String]) -> String {
        let ns = text as NSString
        let at = Dict.seeRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))?.range.location ?? 0
        var before = ns.substring(to: at).trimmingCharacters(in: .whitespaces)
        while before.hasSuffix("。") { before.removeLast() }
        if !before.isEmpty { return before + "。" }
        let han = Dict.hanOf(key)
        let zh = raw.cmp.first { $0.rows.contains { $0.han == han } }?.zh ?? ""
        var all: [String] = []
        for k in see {
            guard let di = raw.defs.m[k] else { continue }
            for line in raw.defs.t[di].components(separatedBy: "\n") {
                var t = line
                if let r = line.range(of: #"^\d+\.\s*"#, options: .regularExpression) { t = String(line[r.upperBound...]) }
                if !t.isEmpty && !t.contains("看「") { all.append(t) }
            }
        }
        if !zh.isEmpty, let b = all.first(where: { $0.contains(zh) }) { return b }
        return all.first ?? (zh.isEmpty ? text : zh + "。")
    }
    /// whole-word links that are not already shown under a meaning
    func wordLinks(_ key: String) -> (syn: [String], ant: [String]) {
        func pick(_ m: [String: [String]]?) -> [String] {
            guard let m else { return [] }
            return (m["e"] ?? []).filter { x in !m.contains { $0.key != "e" && $0.value.contains(x) } }
        }
        return (pick(raw.sy[key]), pick(raw.an[key]))
    }

    func defText(_ key: String) -> String? {
        if let i = raw.defs.m[key] { return raw.defs.t[i] }
        // (one of your own words: the meaning you gave it)
        if let m = userInfo[key]?.first, !m.isEmpty { return m }
        return nil
    }

    // MARK: 方言詞 and 各地講法

    private var usageCache: [String: (said: Set<Int>, other: [Int: String])?] = [:]
    /// where a usual word is the one said (詞彙比較: 讀書 in 鹿港, 三峽, 臺北 …), and what the other places say instead
    /// (宜蘭 → 讀冊); nil: said everywhere, or the dictionary doesn't compare it
    func usage(_ key: String) -> (said: Set<Int>, other: [Int: String])? {
        if let c = usageCache[key] { return c }
        let han = Dict.hanOf(key)
        var said: Set<Int> = [], other: [Int: String] = [:], zhs: [String] = []
        if raw.loc?[key] == nil {
            for e in raw.cmp where e.rows.contains(where: { $0.han == han }) {
                let mine = e.rows.filter { r in
                    r.han == han && keyOf(Opt(han: r.han, codes: r.codes.split(separator: " ").map(String.init))) == key
                }
                if mine.isEmpty { continue }
                zhs.append(e.zh)
                said.formUnion(mine.map(\.place))
                for r in e.rows where r.han != han && !r.han.isEmpty && other[r.place] == nil { other[r.place] = r.han }
            }
            for p in said { other[p] = nil }
            // (a word of several meanings, compared only for one that isn't its first: said everywhere for the rest)
            let ss = other.isEmpty ? [] : senses(key)
            if ss.count > 1, let first = ss.first?.text, !zhs.contains(where: { first.contains($0) }) { other = [:] }
        }
        let u: (said: Set<Int>, other: [Int: String])? = said.isEmpty || other.isEmpty ? nil : (said, other)
        usageCache[key] = .some(u)
        return u
    }
    /// a 方言詞's places, short (金門, 臺南・高雄); nil: not one
    func placeLabel(_ key: String) -> String? {
        guard let ps = raw.loc?[key], !ps.isEmpty else { return nil }
        return placeNames(ps)
    }
    /// a reading with fewer syllables than the word has characters: a 合音 (佗位 tuē)
    func isContraction(_ codes: String, _ key: String) -> Bool {
        codes.split(separator: " ").filter { isCode(String($0)) }.count < Dict.hanOf(key).count
    }
    func placeNames(_ ps: [Int], most: Int = 3) -> String {
        let names = ps.prefix(most).map { $0 < raw.places.count ? trs(String(raw.places[$0].prefix(2))) : "" }
        return names.joined(separator: "・") + (ps.count > most ? "…" : "")
    }
    /// the same syllables said another way, with or without 輕聲 (的 --ê: "/ê"), each after a "/"
    func otherSpellings(_ key: String, _ sys: Int, _ place: Int) -> String {
        let c = Dict.codesOf(key)
        var s = ""
        for a in raw.alt[key] ?? [] where a.count > 2 && a[0] == c {
            s += "/" + render(a[2].split(separator: " ").map(String.init), sys, place)
        }
        return s
    }
    /// the keys, each 方言詞 right after the usual word it points to
    func withLocal(_ keys: [String]) -> [String] {
        var out: [String] = [], seen = Set<String>()
        for k in keys {
            if seen.insert(k).inserted { out.append(k) }
            for l in localOf[k] ?? [] where seen.insert(l).inserted { out.append(l) }
        }
        return out
    }
    /// 各地講法: for each meaning (華語) a word is compared under in 詞彙比較, the words the places say for it (the
    /// ones most places say first), each with the places that say it
    func sayings(of han: String) -> [(zh: String, words: [(key: String, places: [Int])])] {
        var out: [(zh: String, words: [(key: String, places: [Int])])] = []
        for e in raw.cmp where e.rows.contains(where: { $0.han == han }) {
            var order: [String] = [], by: [String: [Int]] = [:]
            for r in e.rows where !r.codes.isEmpty {
                guard let k = keyOf(Opt(han: r.han, codes: r.codes.split(separator: " ").map(String.init))),
                      raw.defs.m[k] != nil || baseKeys.contains(k) else { continue }
                if by[k] == nil { order.append(k) }
                if !(by[k] ?? []).contains(r.place) { by[k, default: []].append(r.place) }
            }
            guard order.count > 1 else { continue }
            let words = order.enumerated().sorted { a, b in
                let x = by[a.element]!.count, y = by[b.element]!.count
                return x != y ? x > y : a.offset < b.offset
            }.map { (key: $0.element, places: by[$0.element]!.sorted()) }
            out.append((zh: e.zh, words: words))
            if out.count >= 4 { break }
        }
        return out
    }
}

/// a card's meaning as shown: a local word's (家內, 看「某」…) the meaning of the usual words it points to, as in its
/// dictionary entry (the cards' file made before data version 8 has only the pointer)
@MainActor func shownDef(_ key: String, _ i: Int, _ t: String) -> String {
    guard t.contains("看「"), let d = Store.shared.dict, d.raw.loc?[key] != nil else { return t }
    let ss = d.senses(key)
    guard i < ss.count, !ss[i].see.isEmpty else { return t }
    return ss[i].text + "（" + tr("看") + "：" + ss[i].see.map { Dict.hanOf($0) }.joined(separator: "、") + "）"
}
