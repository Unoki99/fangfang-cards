import Foundation

// MARK: - 日語: the text split into words
//
// Every way of cutting the text into the dictionary's words (and their forms, and runs of numbers, letters, katakana
// and kanji it doesn't have) is weighed, each word as a kind of word (noun, verb, particle…), and the cut that costs
// least is taken: few words, common ones, spelt the way they usually are, and kinds of words that follow each other
// the way they do in real Japanese (a particle after a noun, not a noun after the particle で, like で|すね). How
// often each kind follows another was counted in UD Japanese-GSD (CC BY-SA 4.0); the costs were tried out on it, on
// KWDLC and on everyday sentences.

/// a kind of word
enum JaKind: Int, CaseIterable {
    case n, v, a, adv, p, aux, c, d, i, x, num, suf, pre, vt, cop, bos, eos

    var bit: Int { 1 << rawValue }
}

struct JaSegmenter {
    /// what one kind of word costs after another (row: the one before)
    static let follow: [[Double]] = [
        [1.01, 3.89, 4.01, 4.65, 0.45, 4.27, 4.70, 5.63, 7.31, 1.72, 2.61, 1.75, 4.12, 3.50, 0.70, 8.08, 6.29],   // N (→ VT lower: songs leave out the particle, 涙流して)
        [0.80, 2.71, 3.12, 4.31, 1.27, 1.75, 5.83, 4.52, 7.19, 0.55, 3.40, 3.86, 3.50, 3.66, 1.75, 7.19, 5.39],   // V
        [0.97, 2.22, 2.86, 4.24, 1.55, 6.13, 4.24, 5.01, 6.13, 1.51, 4.24, 2.27, 3.50, 2.72, 0.65, 6.13, 6.13],   // A
        [0.87, 1.24, 1.53, 2.54, 1.50, 2.89, 5.81, 3.68, 5.81, 1.51, 2.46, 3.68, 2.61, 1.84, 1.75, 5.81, 5.81],   // ADV
        [0.70, 1.00, 2.17, 2.68, 1.73, 2.89, 7.13, 3.77, 7.90, 1.74, 2.50, 6.77, 3.00, 1.74, 3.10, 7.90, 6.53],   // P
        [1.67, 4.76, 3.99, 4.76, 0.56, 1.37, 4.76, 4.76, 5.53, 0.95, 4.40, 3.40, 3.99, 4.40, 2.39, 5.53, 5.53],   // AUX
        [0.80, 3.04, 2.85, 2.91, 1.32, 5.11, 5.11, 2.85, 5.11, 0.62, 2.38, 5.11, 3.21, 3.74, 5.11, 5.11, 5.11],   // C
        [0.04, 5.22, 2.97, 4.46, 4.10, 5.22, 5.22, 5.22, 5.22, 3.86, 3.24, 5.22, 3.16, 5.22, 5.22, 5.22, 5.22],   // D
        [1.83, 2.60, 2.60, 2.60, 1.47, 2.60, 2.60, 2.60, 1.83, 0.62, 2.60, 2.60, 2.60, 2.60, 2.60, 2.60, 2.60],   // I
        [0.65, 3.11, 2.77, 2.59, 2.04, 5.98, 3.82, 2.95, 5.55, 2.80, 2.18, 5.28, 3.00, 3.96, 4.34, 7.34, 0.66],   // X
        [0.26, 6.39, 4.71, 5.26, 2.53, 6.39, 6.39, 6.39, 6.39, 1.95, 2.26, 1.21, 5.03, 5.62, 4.33, 6.39, 6.39],   // NUM
        [1.39, 3.73, 3.98, 4.06, 0.35, 3.37, 4.45, 4.97, 6.51, 1.67, 3.22, 2.35, 3.94, 4.53, 1.70, 6.51, 6.51],   // SUF
        [0.30, 1.96, 2.37, 4.78, 5.55, 5.55, 5.55, 5.55, 5.55, 4.42, 1.04, 4.42, 3.41, 3.06, 5.55, 5.55, 5.55],   // PRE
        [1.49, 0.30, 2.72, 2.97, 1.89, 3.60, 5.52, 4.23, 6.29, 1.85, 3.10, 6.29, 3.98, 2.34, 6.29, 6.29, 6.29],   // VT
        [1.02, 0.99, 2.59, 3.46, 1.25, 1.81, 5.50, 4.90, 6.27, 1.10, 3.82, 6.27, 3.21, 2.60, 6.27, 6.27, 5.50],   // COP
        [0.32, 2.93, 2.61, 1.96, 5.56, 6.69, 1.77, 2.13, 5.15, 2.68, 1.69, 6.69, 2.63, 3.79, 6.69, 6.69, 6.69],   // BOS
        [1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98],   // EOS
    ]

    // what a word costs: a word, a rare one, a common one by how common (JMdict's 1…48), and the rest
    private static let word = 2.5, rare = 0.6, rank = 0.015, ukCost = 0.3, ukShort = 1.5, funcLess = 0.5, expCost = 15.0
    private static let unknown = 4.0, katRun = 1.0, kanRun = 3.0, numRun = 0.5, form = 0.2, stem = 0.6, kanaRead = 2.0
    private static let old = 3.0, rareKana = 1.5, prtStart = 3.0, rarePhrase = 8.0, unclassed = 1.5, spoken = 0.3
    private static let form2 = 0.5, oneKana = 2.0, kanaRead2 = 2.0, colPrt = 1.5, copForm = 1.5, okuri = 1.5, nDesu = 4.0
    private static let mKana = 1.0, expMixed = 15.0, shorter = 1.5, startsWord = 2.0, otherKanji = 1.0

    /// particles made of several words
    private static let compounds: Set<String> = ["において", "における", "について", "によって", "による", "により", "によれば", "によると", "にとって", "に対して", "に対し", "に対する",
        "にたいして", "に関して", "に関する", "にわたって", "に渡って", "につれて", "にしたがって", "に従って", "に伴って", "として", "とともに", "と共に",
        "に基づいて", "を通して", "をめぐって", "を巡って"]
    /// words that are particles only now and then, and nouns (or endings) nearly always
    private static let notParticles: Set<String> = ["こと", "もの", "等", "よう", "え", "ところを"]
    private static let oneKanaWords: Set<String> = ["は", "が", "を", "に", "へ", "と", "の", "も", "や", "か", "で"]
    private static let limits: Set<String> = ["ほど", "のみ", "くらい", "ぐらい", "だけ", "まで", "ばかり", "しか", "など", "さえ", "こそ", "すら", "とか", "ずつ"]
    private static let pointing: Set<String> = ["この", "その", "あの", "どの"]
    private static let closing: Set<String> = ["」", "』", "）", ")", "”", "\"", "》", "〉", "】", "％", "%"]
    /// conjunctions that are two words after a word: では → で and は
    private static let conjSplit: [String: (String, JaKind, String)] = ["では": ("で", .p, "は"), "ですが": ("です", .cop, "が"),
        "だが": ("だ", .cop, "が"), "ですから": ("です", .cop, "から"), "だから": ("だ", .cop, "から"),
        "すると": ("する", .v, "と"), "だけど": ("だ", .cop, "けど"), "ですけど": ("です", .cop, "けど"),
        "とは": ("と", .p, "は"), "でも": ("で", .p, "も")]
    /// what follows a で cut off です: す, しょう, した, and a particle after it (すか)
    private static func desuTail(_ t: String?) -> (String, String)? {
        guard let t else { return nil }
        for h in ["しょう", "した", "す"] where t.hasPrefix(h) {
            let rest = String(t.dropFirst(h.count))
            if ["", "か", "よ", "ね", "が", "から", "けど"].contains(rest) { return (h, rest) }
        }
        return nil
    }

    private static let particles: Set<Character> = ["は", "が", "を", "に", "で", "と", "の", "も", "へ", "や", "か"]
    /// kana that only ends a word (after kanji: 住|んで is 住んで)
    private static let okurigana: Set<Character> = Set("んっいうえおぐすずつぶむるれろわべせけげびみりきぎ")
    /// expressions that work as endings: 見て|ください
    private static let auxExp: Set<String> = ["下さい", "ください", "ちゃう", "じゃう", "ちまう"]
    /// particles after the て form are words of their own: 食べて|も, 食べて|から
    private static let prtAfterTe = ["ても", "でも", "てから"]
    private static let stems: [String: String] = ["く": "き", "ぐ": "ぎ", "す": "し", "つ": "ち", "ぬ": "に", "ぶ": "び", "む": "み", "る": "り", "う": "い"]
    private static let copula: [String: String] = ["でした": "です", "でしょう": "です", "でしょ": "です", "でして": "です", "でしたら": "です",
        "だった": "だ", "だろう": "だ", "だろ": "だ", "だったら": "だ", "じゃない": "だ", "ではない": "だ", "じゃなかった": "だ",
        "ではなかった": "だ", "であった": "だ", "である": "だ", "でない": "だ", "なら": "だ", "ならば": "だ"]
    /// said quickly: たら, たり (行ったら, 食べたり); ている as てる, てしまう as ちゃう, ておく as とく, each with its endings
    private static let spokenEnds: [(String, String)] = {
        var r: [(String, String)] = [("たら", "た"), ("だら", "だ"), ("たり", "た"), ("だり", "だ")]
        let sets: [(String, String, [String])] = [
            ("て", "で", ["る", "た", "て", "ない", "なかった", "ます", "ました", "ません", "ませんでした", "たら", "れば"]),
            ("ちゃ", "じゃ", ["う", "った", "って", "います", "いました", "いません", "わない", "おう", "えば", "ったら"]),
            ("と", "ど", ["く", "いた", "いて", "きます", "きました", "こう", "かない"])]
        for (t, d, rest) in sets { for x in rest { r.append((t + x, "て")); r.append((d + x, "で")) } }
        return r
    }()

    struct Cand { let e: Int; let kinds: Int; let cost: Double; let base: String? }
    struct Piece { let text: String; let e: Int?; let base: String?; var kind: JaKind = .n }

    let dict: ZhDict
    private final class Memo { var words: [String: [Cand]] = [:]; var forms: [String: [Cand]] = [:]; var phrase: [String: Bool] = [:] }
    private let memo = Memo()

    init(_ dict: ZhDict) { self.dict = dict }

    // MARK: letters

    private static func isKanji(_ c: Character) -> Bool { JaKana.isKanji(c) }
    private static func isHira(_ c: Character) -> Bool { JaKana.isHiragana(c) }
    private static func isKata(_ c: Character) -> Bool { JaKana.isKatakana(c) }
    static func jaLetter(_ c: Character) -> Bool { isKanji(c) || isHira(c) || isKata(c) || c == "ー" || c == "々" }
    private static func kanaOnly(_ w: String) -> Bool { w.allSatisfy { isHira($0) || isKata($0) || $0 == "ー" } }
    /// (katakana letters, not ー or ・)
    private static func hasKatakanaLetter(_ w: String) -> Bool { w.unicodeScalars.contains { (0x30A1...0x30FA).contains($0.value) } }

    private enum Run { case kanji, kata, hira, digit, latin, other }
    private static func run(_ c: Character) -> Run {
        if isKanji(c) { return .kanji }
        if isKata(c) || c == "ー" { return .kata }
        if isHira(c) { return .hira }
        if c.unicodeScalars.count == 1, let u = c.unicodeScalars.first {
            if (0x30...0x39).contains(u.value) || (0xFF10...0xFF19).contains(u.value) { return .digit }
            if (0x41...0x5A).contains(u.value) || (0x61...0x7A).contains(u.value) || (0xFF21...0xFF3A).contains(u.value) || (0xFF41...0xFF5A).contains(u.value) { return .latin }
        }
        return .other
    }

    // MARK: words

    private func entry(_ i: Int) -> ZhEntry { dict.entries[i] }
    private func common(_ e: ZhEntry) -> Bool { e.hsk > 0 }
    private func uk(_ e: ZhEntry) -> Bool { e.jp.contains("*uk") }

    static func kinds(_ jp: [String]) -> Int {
        var g = 0
        for c in jp {
            if c.hasPrefix("v1") || c.hasPrefix("v5") || c.hasPrefix("vk") || c.hasPrefix("vz") || c.hasPrefix("vs-i") || c.hasPrefix("vs-s")
                || c.hasPrefix("vr") || c.hasPrefix("vn") { g |= JaKind.v.bit }
            else if c == "adj-i" || c == "adj-ix" { g |= JaKind.a.bit }
            else if c == "adj-na" { g |= JaKind.a.bit | JaKind.n.bit }
            else if ["n", "n-adv", "n-t", "n-pr", "pn", "ctr", "adj-no", "vs", "unc"].contains(c) { g |= JaKind.n.bit }
            else if c == "num" { g |= JaKind.num.bit }
            else if c == "n-suf" || c == "suf" { g |= JaKind.suf.bit }
            else if c == "pref" || c == "n-pref" { g |= JaKind.pre.bit }
            else if c == "adv" || c == "adv-to" { g |= JaKind.adv.bit }
            else if c == "prt" { g |= JaKind.p.bit }
            else if c == "conj" { g |= JaKind.c.bit }
            else if c == "int" { g |= JaKind.i.bit }
            else if c == "adj-pn" { g |= JaKind.d.bit }
            else if c == "cop" { g |= JaKind.cop.bit }
            else if c == "aux-v" || c == "aux" || c == "aux-adj" { g |= JaKind.aux.bit }
        }
        return g
    }

    private func ids(_ w: String) -> [Int] { dict.byHan[w] ?? [] }
    private func idsRead(_ w: String) -> [Int] { dict.jaReadAs(JaKana.hiragana(w)) }

    /// a common word (of two letters or more, or one kanji)
    private func known(_ x: String) -> Bool {
        guard x.count >= 2 || (x.count == 1 && Self.isKanji(x.first!)) else { return false }
        return (ids(x) + idsRead(x)).contains { common(entry($0)) }
    }
    private func knownForm(_ x: String) -> Bool { known(x) || JaGrammar.deinflect(x).contains { known($0.0) } }

    /// a phrase of words and particles: a particle at its start or end (これは, とする), or between two words (見に行く,
    /// ことができる, 居心地がいい); loose: whatever comes after the particle in the middle
    private func phrase(_ h: String, loose: Bool) -> Bool {
        let key = (loose ? "1" : "0") + h
        if let x = memo.phrase[key] { return x }
        let cs = Array(h)
        var r = false
        if cs.count >= 2 {
            if Self.particles.contains(cs[0]) && knownForm(String(cs[1...])) { r = true }
            else if Self.particles.contains(cs[cs.count - 1]) && known(String(cs[..<(cs.count - 1)])) { r = true }
            else {
                for k in 1..<max(1, cs.count - 1) where Self.particles.contains(cs[k]) {
                    let a = String(cs[..<k]), b = String(cs[(k + 1)...])
                    if known(a) && (loose || known(b) || JaGrammar.deinflect(b).contains { known($0.0) }) { r = true; break }
                }
            }
        }
        memo.phrase[key] = r
        return r
    }

    /// the dictionary's words written w
    func words(_ w: String) -> [Cand] {
        if let x = memo.words[w] { return x }
        var out: [Cand] = []
        var seen = Set<Int>()
        let wc = Array(w)
        let kana = Self.kanaOnly(w)
        func take(_ i: Int, _ extra: Double) {
            guard seen.insert(i).inserted else { return }
            let e = entry(i)
            var g = Self.kinds(e.jp)
            if Self.auxExp.contains(e.h) { g = JaKind.aux.bit }
            let com = common(e)
            var c = Self.word + (com ? Self.rank * Double(e.hsk) : Self.rare) + extra
            // (old words, and rare words in kana spelt otherwise: いの of 維那 in 広いの, いと of 異図)
            if !com && (e.jp.contains("*arch") || e.jp.contains("*obs")) { c += Self.old }
            if !com && kana && e.h != w { c += Self.rareKana }
            // (a hiragana word starting with a particle (はそん, はま of は|まだ) only when it's written so)
            if let f = wc.first, Self.particles.contains(f), wc.allSatisfy(Self.isHira), e.h != w, wc.count > 1,
               !uk(e) || (wc.count <= 2 && g & ~JaKind.n.bit == 0) { c += Self.prtStart }
            // (particles and endings are the commonest words of all: は, が, です)
            let fn = g & (JaKind.p.bit | JaKind.aux.bit | JaKind.cop.bit) != 0
            if fn && !com && (e.jp.contains("*col") || e.jp.contains("*fam")) { c += Self.colPrt }
            // (a word in another spelling with fewer kana: 切 of 切り isn't 切ない's 切)
            if e.h != w && !kana && wc.count < e.h.count { c += Self.shorter }
            if fn && wc.allSatisfy(Self.isHira) { c -= Self.funcLess }
            // (one hiragana that's not a particle or an ending: こ|とも isn't こと|も)
            else if wc.count == 1 && Self.isHira(wc[0]) && g & (JaKind.pre.bit | JaKind.suf.bit) == 0 { c += Self.oneKana }
            let exp = e.jp.contains("exp")
            let onlyExp = exp && g == 0
            // (a character JMdict hasn't classed (混 of 混んで))
            if !e.jp.isEmpty && e.jp.allSatisfy({ $0 == "unc" || $0.hasPrefix("*") }) { c += Self.unclassed }
            // (an expression made of words and particles (見に行く, ことができる, これは, とする) is its words: kept whole
            // only when nothing else fits; te-form grammar written as one (ても良い) too)
            if onlyExp || (exp && (e.h.hasPrefix("て") || e.h.hasPrefix("で")) && e.h.count > 2) { c += Self.expCost }
            else if exp && phrase(e.h, loose: true) { c += com ? Self.expMixed : Self.expCost }
            else if !com && phrase(e.h, loose: false) { c += Self.rarePhrase }
            if g == 0 { g = JaKind.n.bit }
            out.append(Cand(e: i, kinds: g, cost: c, base: nil))
        }
        // (kana spellings of kanji words are taken below, with what kana words cost)
        for i in ids(w) where !(kana && entry(i).h != w && !Self.kanaOnly(entry(i).h)) { take(i, 0) }
        if kana {
            // (kana: a word written so, or one usually written in kana (脛 → すね); not just any word read so, not a
            // katakana word in hiragana (ますか isn't マスカ), and not with its katakana turned to hiragana)
            let mixed = wc.contains(where: Self.isKata) && wc.contains(where: Self.isHira)
            let kataLetters = Self.hasKatakanaLetter(w)
            if !mixed {
                for i in idsRead(w) {
                    let e = entry(i)
                    let noun = Self.kinds(e.jp) & ~(JaKind.n.bit | JaKind.suf.bit) == 0
                    let veryCommon = common(e) && e.hsk <= 10
                    if e.h == w || (e.eq.contains(w) && Self.kanaOnly(e.h)) { take(i, 0) }
                    else if Self.kanaOnly(e.h) { continue }
                    // (a kanji word's kana spelling (肝 たん): like a word usually written in kana)
                    else if e.eq.contains(w) {
                        take(i, Self.ukCost + (wc.count <= 2 && noun && !veryCommon ? Self.ukShort : 0) + (wc.count <= 2 && noun ? Self.mKana : 0))
                    }
                    // (a word written in kanji, in hiragana here: ふつう, われわれ, ぜひ; and the commonest two-kana ones: ぼく)
                    else if !uk(e) && !kataLetters && (wc.count >= 3 || (common(e) && Self.kinds(e.jp) & JaKind.adv.bit != 0)) { take(i, Self.kanaRead) }
                    else if !uk(e) && !kataLetters && wc.count == 2 && Self.kinds(e.jp) != JaKind.num.bit && common(e) && (e.hsk <= 20 || Self.kinds(e.jp) & JaKind.suf.bit != 0) { take(i, Self.kanaRead2) }
                    // (a short word in hiragana that's mostly written so but isn't one of the commonest: すね of です|ね)
                    else if uk(e) && !kataLetters { take(i, Self.ukCost + (wc.count <= 2 && noun && !veryCommon ? Self.ukShort : 0)) }
                }
            }
        }
        memo.words[w] = out
        return out
    }

    private static func kindOf(_ c: JaClass, _ w: String) -> Int {
        switch c {
        case .adjI, .adjII, .adjNa: return JaKind.a.bit
        default: return (w.hasSuffix("て") || w.hasSuffix("で")) ? JaKind.vt.bit : JaKind.v.bit
        }
    }

    /// forms of words (食べた, 書いて, でした)
    func forms(_ w: String) -> [Cand] {
        if let x = memo.forms[w] { return x }
        var out: [Cand] = []
        if let b = Self.copula[w] {
            for x in words(b) { out.append(Cand(e: x.e, kinds: JaKind.cop.bit, cost: x.cost + Self.form - Self.copForm, base: b)) }
        }
        var first = true
        let prtAfter = Self.prtAfterTe.contains { w.hasSuffix($0) && w.count > $0.count }
        if !prtAfter {
            for (b, end) in JaGrammar.deinflect(w) {
                // (できる alone is 出来る, not する's)
                if end == "できる" && w.count <= 3 { continue }
                var got = false
                for x in words(b) {
                    // (a class that has the ending: いらない is 要る, not いる)
                    guard let cl = JaGrammar.classOf(entry(x.e)), JaGrammar.fits(cl.0, end) else { continue }
                    // (the verb written so first: 遊んで is 遊ぶ, not 荒む, which can be written 遊む)
                    let other = entry(x.e).h != b && b.contains(where: Self.isKanji) ? Self.otherKanji : 0
                    out.append(Cand(e: x.e, kinds: Self.kindOf(cl.0, w), cost: x.cost + Self.form + other + (first ? 0 : Self.form2), base: b))
                    got = true
                }
                if got { first = false }
            }
        }
        // (ござる, なさる, くださる, いらっしゃる, おっしゃる: い before ます (ございます, いらっしゃいました))
        let cs = Array(w)
        if cs.count >= 3, let k = (1..<(cs.count - 1)).first(where: { cs[$0] == "い" && cs[$0 + 1] == "ま" }) {
            let head = String(cs[..<k]), rest = String(cs[(k + 1)...])
            let dictForm = head + "る"
            for x in words(dictForm) {
                let e = entry(x.e)
                guard e.jp.contains("v5aru") || dictForm.hasSuffix("ござる") || dictForm.hasSuffix("さる") || dictForm.hasSuffix("しゃる") else { continue }
                for y in forms(head + "り" + rest) where y.e == x.e { out.append(y) }
            }
        }
        for (end, te) in Self.spokenEnds where w.hasSuffix(end) && w.count > end.count {
            let st = String(w.dropLast(end.count)) + te
            for x in forms(st) where x.kinds & JaKind.vt.bit != 0 || te == "た" || te == "だ" {
                out.append(Cand(e: x.e, kinds: JaKind.v.bit, cost: x.cost + Self.spoken, base: x.base))
            }
        }
        // (a verb's 連用形 alone: 行き, 亡くし, 見 (見に行く), 食べ (食べ始める))
        if let last = w.last {
            for (u, s) in Self.stems where s == String(last) {
                let b = String(w.dropLast()) + u
                for x in words(b) {
                    if case .godan(_, _)? = JaGrammar.classOf(entry(x.e))?.0 { out.append(Cand(e: x.e, kinds: JaKind.v.bit, cost: x.cost + Self.stem, base: b)) }
                }
            }
        }
        for x in words(w + "る") where JaGrammar.classOf(entry(x.e))?.0 == .ichidan {
            out.append(Cand(e: x.e, kinds: JaKind.v.bit, cost: x.cost + Self.stem, base: w + "る"))
        }
        memo.forms[w] = out
        return out
    }

    // MARK: the cut

    private struct Edge { let j: Int; let kind: Int; let cost: Double; let e: Int?; let base: String? }

    func split(_ text: String) -> [Piece] {
        let chars = Array(text)
        let n = chars.count
        guard n > 0 else { return [] }
        let longest = min(dict.maxLen + 4, 14)
        var edges = [[Edge]](repeating: [], count: n)
        let runs = chars.map(Self.run)
        func add(_ i: Int, _ j: Int, _ kinds: Int, _ cost: Double, _ e: Int?, _ base: String?) {
            for k in JaKind.allCases where kinds & k.bit != 0 { edges[i].append(Edge(j: j, kind: k.rawValue, cost: cost, e: e, base: base)) }
        }
        for i in 0..<n {
            let k = runs[i]
            if k == .kanji || k == .hira || k == .kata {
                var L = 1
                while L <= min(longest, n - i) {
                    let last = chars[i + L - 1]
                    guard Self.jaLetter(last) else { break }
                    let w = String(chars[i..<(i + L)])
                    // (a word ending in kanji, then kana that only ends words (住|んで, 会|い): more likely one word)
                    var extra = 0.0
                    if i + L < n && Self.isKanji(last) {
                        let next = chars[i + L]
                        var ends = Self.okurigana.contains(next)
                        if next == "く" {
                            let n1: Character? = i + L + 1 < n ? chars[i + L + 1] : nil
                            let n2: Character? = i + L + 2 < n ? chars[i + L + 2] : nil
                            // (not くん after a name: 田中くん; but 行くんだ)
                            let kun = n1 == "ん" && !(n2.map { "でだじ".contains($0) } ?? true)
                            ends = !kun
                        }
                        if ends { extra += Self.okuri }
                    }
                    // (ん of んです, んだ: の said quickly)
                    if w == "ん" && i + 1 < n && "でだじ".contains(chars[i + 1]) && !(i > 0 && "さくゃ".contains(chars[i - 1])) { extra -= Self.nDesu }
                    for x in words(w) { add(i, i + L, x.kinds, x.cost + extra, x.e, nil) }
                    if (L >= 2 && Self.isHira(last)) || (Self.isKanji(last) && L <= 2) {
                        for x in forms(w) { add(i, i + L, x.kinds, x.cost, x.e, x.base) }
                    }
                    L += 1
                }
            }
            // runs: numbers, letters (one word); katakana and kanji the dictionary may not have (a name)
            if i == 0 || runs[i - 1] != k {
                var j = i
                while j < n && runs[j] == k { j += 1 }
                switch k {
                case .digit: add(i, j, JaKind.num.bit, Self.numRun, nil, nil)
                case .latin: add(i, j, JaKind.n.bit, Self.numRun, nil, nil)
                case .kata: add(i, j, JaKind.n.bit, Self.word + Self.katRun, nil, nil)
                case .kanji:
                    // (a run of kanji as one word only when no kana but a particle or a name's さん follows it)
                    let after = String(chars[j..<min(n, j + 3)])
                    let kanaAfter = j < n && Self.isHira(chars[j]) && !Self.particles.contains(chars[j])
                        && !["さん", "くん", "ちゃん", "さま", "たち"].contains { after.hasPrefix($0) }
                    if j - i >= 2 && !kanaAfter { add(i, j, JaKind.n.bit, Self.word + Self.kanRun, nil, nil) }
                default: break
                }
            }
            // (an unknown kanji before kana that only ends words is the start of a word: 飛|んで isn't)
            var okU = k == .kanji && i + 1 < n && Self.okurigana.contains(chars[i + 1]) ? Self.okuri : 0
            // (an unknown kanji that starts a word the dictionary has (逃 of 逃して): that word is likelier)
            if k == .kanji && edges[i].contains(where: { $0.e != nil && $0.j > i + 1 }) { okU += Self.startsWord }
            add(i, i + 1, k == .other ? JaKind.x.bit : JaKind.n.bit, (k == .other ? 0.5 : Self.unknown) + okU, nil, nil)
        }
        // best[i][kind]: the least cost to reach i ending in a word of that kind, and how
        let kc = JaKind.allCases.count
        var best = [[Double]](repeating: [Double](repeating: .infinity, count: kc), count: n + 1)
        var back = [[(Int, Int, Int)?]](repeating: [(Int, Int, Int)?](repeating: nil, count: kc), count: n + 1)   // (i, kind before, edge)
        best[0][JaKind.bos.rawValue] = 0
        for i in 0..<n {
            for (ei, ed) in edges[i].enumerated() {
                for pg in 0..<kc where best[i][pg] < .infinity {
                    let c = best[i][pg] + ed.cost + Self.follow[pg][ed.kind]
                    if c < best[ed.j][ed.kind] { best[ed.j][ed.kind] = c; back[ed.j][ed.kind] = (i, pg, ei) }
                }
            }
        }
        var endK = -1, endC = Double.infinity
        for g in 0..<kc where best[n][g] < .infinity {
            let c = best[n][g] + Self.follow[g][JaKind.eos.rawValue]
            if c < endC { endC = c; endK = g }
        }
        guard endK >= 0 else { return [Piece(text: text, e: nil, base: nil)] }
        var out: [Piece] = []
        var j = n, g = endK
        while j > 0, let b = back[j][g] {
            let (i, pg, ei) = b
            let ed = edges[i][ei]
            out.append(Piece(text: String(chars[i..<j]), e: ed.e, base: ed.base, kind: JaKind(rawValue: ed.kind) ?? .n))
            j = i; g = pg
        }
        return tidy(out.reversed())
    }

    // MARK: the particles put right after the cut

    /// a word of the kind given with this spelling (nil: the dictionary doesn't have it)
    private func wordOf(_ w: String, _ kind: JaKind) -> Int? {
        words(w).filter { $0.kinds & kind.bit != 0 }.min { $0.cost < $1.cost }?.e ?? ids(w).first
    }

    /// what the cut leaves unclear, decided by what stands around it: a particle pair taken for a conjunction (これ|では:
    /// で and は), する's し and して after a noun (勉強|し), こと and もの (nouns, not the particles they can also be), の, と, は
    /// taken for rare nouns, and the particles made of several words (について, によって, として) in one piece
    private func tidy(_ ps: [Piece]) -> [Piece] {
        let nounish: Set<JaKind> = [.n, .suf, .num, .pre]
        func p(_ t: String) -> Piece { Piece(text: t, e: wordOf(t, .p), base: nil, kind: .p) }
        var out: [Piece] = []
        var i = 0
        while i < ps.count {
            let x = ps[i]
            let before = out.last
            let open = before.map { $0.kind == .x && !Self.closing.contains($0.text) } ?? true
            // について, によって, に対して…: one particle
            if !open, let before {
                var t = "", hit = 0, whole = ""
                for j in i..<min(ps.count, i + 4) {
                    t += ps[j].text
                    if Self.compounds.contains(t) { hit = j + 1; whole = t }
                }
                if hit > 0, let e = ids(whole).first ?? idsRead(whole).first {
                    let next: Piece? = hit < ps.count ? ps[hit] : nil
                    let went = whole == "について" && (next.map { ($0.kind == .v || $0.kind == .vt) && ["き", "く", "こ", "い", "行", "来"].contains(String($0.text.prefix(1))) } ?? false)
                    let trying = whole.hasPrefix("と") && whole != "とともに" && !nounish.contains(before.kind) && before.kind != .x
                    if !went && !trying {
                        out.append(Piece(text: whole, e: e, base: nil, kind: .p))
                        i = hit
                        continue
                    }
                }
            }
            // の|です cut as ので|す, で|しょう: です (でしょう, でした)
            let after: String? = i + 1 < ps.count ? ps[i + 1].text : nil
            if x.kind == .p, ["で", "ので", "んで"].contains(x.text), let tail = Self.desuTail(after) {
                if x.text != "で" { out.append(p(String(x.text.dropLast()))) }
                let whole = "で" + tail.0
                out.append(Piece(text: whole, e: wordOf("です", .cop), base: whole == "です" ? nil : "です", kind: .cop))
                if !tail.1.isEmpty { out.append(p(tail.1)) }
                i += 2
                continue
            }
            // (この, その…: not 九 and the like)
            if Self.pointing.contains(x.text) && x.kind != .d {
                out.append(Piece(text: x.text, e: wordOf(x.text, .d), base: nil, kind: .d))
                i += 1
                continue
            }
            if x.text == "ほうが" && x.kind == .n {
                out.append(Piece(text: "ほう", e: wordOf("ほう", .n), base: nil, kind: .n))
                out.append(p("が"))
                i += 1
                continue
            }
            // 春に|なると: なる と, not 鳴門
            if x.text == "なると" && x.kind == .n && !open {
                out.append(Piece(text: "なる", e: wordOf("なる", .v), base: nil, kind: .v))
                out.append(p("と"))
                i += 1
                continue
            }
            // 見に行く, 迎えに来た: three words, に in the middle
            if x.kind == .v || x.kind == .vt, let r = x.text.range(of: "に行") ?? x.text.range(of: "に来"), r.lowerBound > x.text.startIndex {
                let a = String(x.text[..<r.lowerBound]), b = String(x.text[x.text.index(after: r.lowerBound)...])
                if let f = forms(a).first(where: { $0.kinds & JaKind.v.bit != 0 }),
                   let g = words(b).first(where: { $0.kinds & JaKind.v.bit != 0 }) ?? forms(b).first {
                    out.append(Piece(text: a, e: f.e, base: f.base, kind: .v))
                    out.append(p("に"))
                    out.append(Piece(text: b, e: g.e, base: g.base, kind: x.kind))
                    i += 1
                    continue
                }
            }
            // (the よう of ような, ように cut in two)
            if x.text == "よ" && after == "う" {
                out.append(Piece(text: "よう", e: wordOf("よう", .n), base: nil, kind: .n))
                i += 2
                continue
            }
            let suru = (x.text == "し" && x.kind != .v && (before.map { nounish.contains($0.kind) || $0.kind == .p || $0.kind == .adv } ?? false))
                || (x.text == "して" && x.kind != .vt && before != nil)
            let nounParticle = !open && ((Self.oneKanaWords.contains(x.text) && [JaKind.n, .suf, .num, .pre, .i].contains(x.kind))
                || (Self.limits.contains(x.text) && [JaKind.n, .suf, .adv].contains(x.kind)))
            var list = false
            if x.text == "や" && x.kind == .cop && !open && i + 1 < ps.count {
                list = [JaKind.n, .d, .num, .pre, .a].contains(ps[i + 1].kind) || ["、", "，", ","].contains(ps[i + 1].text)
            }
            if x.kind == .c, !open, let (a, k, b) = Self.conjSplit[x.text] {
                // これ|では, 雨|ですが: a conjunction only at the start of a sentence (or after 、)
                out.append(k == .p ? p(a) : Piece(text: a, e: wordOf(a, k), base: nil, kind: k))
                out.append(p(b))
            } else if suru {
                // 勉強|し, 勉強|して: する's
                out.append(Piece(text: x.text, e: wordOf("する", .v), base: "する", kind: x.text == "し" ? .v : .vt))
            } else if x.kind == .p && Self.notParticles.contains(x.text) {
                out.append(Piece(text: x.text, e: wordOf(x.text, .n), base: nil, kind: .n))
            } else if nounParticle || list {
                // 私|の taken for 野, 猫|と for 斗…; だけ, ほど, のみ as nouns or suffixes
                out.append(p(x.text))
            } else {
                out.append(x)
            }
            i += 1
        }
        return out
    }
}
