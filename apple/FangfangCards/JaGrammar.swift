import SwiftUI

// MARK: - 日語 grammar: the colours, conjugation (活用), the suffixes the 實驗室 chains, and finding a word's
// dictionary form (食べなかった → 食べる)

// the colours: kanji, hiragana, katakana, particles, grammatical suffixes (設定 in 日語 → 顏色)
enum JaColors {
    static let keys = ["jaColor.kanji", "jaColor.hira", "jaColor.kata", "jaColor.particle", "jaColor.suffix"]
    static let names = ["漢字", "平假名", "片假名", "助詞", "語尾（助動詞）"]
    static let standard: [Int] = [0xffe991, 0x97e6a3, 0x97c2ff, 0xff9494, 0xd4b7ff]
    static func hex(_ i: Int) -> Int { (UserDefaults.standard.object(forKey: keys[i]) as? Int) ?? standard[i] }
    static func color(_ i: Int) -> Color { Color(hex: UInt32(truncatingIfNeeded: hex(i))) }
    static var kanji: Color { color(0) }
    static var hira: Color { color(1) }
    static var kata: Color { color(2) }
    static var particle: Color { color(3) }
    static var suffix: Color { color(4) }

    static func of(_ c: Character) -> Color {
        if JaKana.isKanji(c) { return kanji }
        if JaKana.isKatakana(c) { return kata }
        if JaKana.isHiragana(c) { return hira }
        return T.glyph
    }
}

/// a piece of a word or sentence, coloured by what it is
struct JaPiece: Identifiable, Hashable {
    enum Kind: Hashable { case word, suffix, particle, plain }
    var id = UUID()
    var text: String
    var kind: Kind
    /// what it is (語幹, 使役, 否定…)
    var label: String = ""
    /// what it does (a sentence)
    var note: String = ""
    /// its dictionary form (食べる, させる…): the part both have stays, the rest is what changed
    var dict: String = ""
}

enum JaInk {
    /// the pieces as coloured text: words by their script, suffixes and particles in their own colours
    static func attributed(_ pieces: [JaPiece]) -> AttributedString {
        var out = AttributedString()
        for p in pieces {
            switch p.kind {
            case .suffix:
                var a = AttributedString(p.text); a.foregroundColor = JaColors.suffix; out += a
            case .particle:
                var a = AttributedString(p.text); a.foregroundColor = JaColors.particle; out += a
            case .word, .plain:
                for ch in p.text { var a = AttributedString(String(ch)); a.foregroundColor = JaColors.of(ch); out += a }
            }
        }
        return out
    }
    static func word(_ s: String) -> AttributedString { attributed([JaPiece(text: s, kind: .word)]) }

    /// a sentence written with marks: [は] a particle, {ます} a suffix, the rest by script
    static func marked(_ s: String) -> [JaPiece] {
        var out: [JaPiece] = []
        var cur = ""
        var kind = JaPiece.Kind.word
        func flush() { if !cur.isEmpty { out.append(JaPiece(text: cur, kind: kind)) }; cur = "" }
        for ch in s {
            switch ch {
            case "[": flush(); kind = .particle
            case "{": flush(); kind = .suffix
            case "]", "}": flush(); kind = .word
            default: cur.append(ch)
            }
        }
        flush()
        return out
    }
    static func plainText(_ marked: String) -> String { marked.filter { !"[]{}".contains($0) } }
}

// MARK: conjugation

enum JaClass: Equatable {
    enum Special: Equatable { case none, iku, aru, nasaru, us, vss }
    case godan(String, Special)     // (the last kana)
    case ichidan, suru, kuru, adjI, adjII, adjNa
    case masu, masen, te, done
    /// a finished past (食べた, でした) or です / だ: only から after it; finAdj: です too (高かったです)
    case fin, finAdj

    var isVerb: Bool {
        switch self { case .godan, .ichidan, .suru, .kuru: return true; default: return false }
    }
    var isAdj: Bool { self == .adjI || self == .adjII }
    var name: String {
        switch self {
        case .godan(_, let sp): return sp == .vss ? "サ變動詞（する）" : "五段動詞"
        case .ichidan: return "一段動詞"
        case .suru: return "サ變動詞（する）"
        case .kuru: return "カ變動詞（来る）"
        case .adjI, .adjII: return "い形容詞"
        case .adjNa: return "な形容詞"
        default: return ""
        }
    }
}

enum JaForm: CaseIterable {
    case a, aSa, i, u, e, o, te, ta, imp, bare
    var name: String {
        switch self {
        case .a, .aSa: return "未然形"
        case .i: return "連用形"
        case .u: return "終止形（辭書形）"
        case .e: return "假定形"
        case .o: return "意向形"
        case .te: return "て形"
        case .ta: return "た形"
        case .imp: return "命令形"
        case .bare: return "語幹"
        }
    }
}

enum JaGrammar {
    private static let rows: [String: [String]] = [
        "く": ["か", "き", "く", "け", "こ"], "ぐ": ["が", "ぎ", "ぐ", "げ", "ご"], "す": ["さ", "し", "す", "せ", "そ"],
        "つ": ["た", "ち", "つ", "て", "と"], "ぬ": ["な", "に", "ぬ", "ね", "の"], "ぶ": ["ば", "び", "ぶ", "べ", "ぼ"],
        "む": ["ま", "み", "む", "め", "も"], "る": ["ら", "り", "る", "れ", "ろ"], "う": ["わ", "い", "う", "え", "お"],
    ]
    static let vowelRow = ["あ段", "い段", "う段", "え段", "お段"]

    /// the class of a dictionary word, and the text that conjugates (a する noun gets its する)
    static func classOf(_ e: ZhEntry) -> (JaClass, String)? {
        classOf(pos: e.jp, head: e.h, reading: e.tw.joined())
    }
    static func classOf(pos: [String], head: String, reading: String) -> (JaClass, String)? {
        let last = reading.last.map(String.init) ?? ""
        for p in pos {
            switch p {
            case "v1", "v1-s": return (.ichidan, head)
            case "v5k-s": return (.godan("く", .iku), head)
            case "v5r-i": return (.godan("る", .aru), head)
            case "v5aru": return (.godan("る", .nasaru), head)
            case "v5u-s": return (.godan("う", .us), head)
            case "v5u", "v5k", "v5g", "v5s", "v5t", "v5n", "v5b", "v5m", "v5r":
                return rows[last] != nil ? (.godan(last, .none), head) : nil
            case "vk": return (.kuru, head)
            // (愛する: 愛さない, 愛せる, 愛そう like a 五段 verb; the ones ending っ or ん, 達する, 関する, like する)
            case "vs-s":
                guard head.hasSuffix("する") || head.hasSuffix("為る") else { return nil }
                return reading.hasSuffix("っする") || reading.hasSuffix("んする") ? (.suru, head) : (.godan("す", .vss), head)
            case "vs-i": return head.hasSuffix("する") || head.hasSuffix("為る") ? (.suru, head) : nil
            case "adj-i": return head.hasSuffix("い") ? (.adjI, head) : nil
            case "adj-ix": return (.adjII, head)
            default: break
            }
        }
        if pos.contains("vs") { return (.suru, head + "する") }
        if pos.contains("adj-na") { return (.adjNa, head) }
        return nil
    }
    /// the same, for the reading (kana)
    static func readingOf(_ e: ZhEntry, _ c: JaClass) -> String {
        let r = e.tw.joined()
        if c == .suru && !e.h.hasSuffix("する") && !e.h.hasSuffix("為る") { return r + "する" }
        return r
    }

    private static func drop(_ s: String, _ n: Int) -> String { String(s.dropLast(n)) }
    static func voiced(_ c: JaClass) -> Bool {
        if case .godan(let k, _) = c { return ["ぐ", "ぬ", "ぶ", "む"].contains(k) }
        return false
    }

    /// the text in a form ("書く", godan く, .a → "書か"); nil: no such form
    static func stem(_ t: String, _ c: JaClass, _ f: JaForm) -> String? {
        switch c {
        case .godan(let k, let sp):
            guard let r = rows[k] else { return nil }
            let b = drop(t, sp == .vss ? 2 : 1)
            switch f {
            case .a, .aSa: return sp == .aru ? drop(t, 2) : b + r[0]
            case .i: return sp == .nasaru ? b + "い" : b + r[1]
            case .u: return t
            case .e: return b + r[3]
            case .o: return b + r[4]
            case .imp: return sp == .nasaru ? b + "い" : b + r[3]
            case .te, .ta:
                if sp == .iku { return b + "っ" }
                if sp == .us { return t }
                switch k {
                case "く", "ぐ": return b + "い"
                case "す": return b + "し"
                case "ぬ", "ぶ", "む": return b + "ん"
                default: return b + "っ"
                }
            case .bare: return b + r[1]
            }
        case .ichidan:
            let b = drop(t, 1)
            switch f {
            case .a, .aSa, .i, .te, .ta, .bare: return b
            case .u: return t
            case .e: return b + "れ"
            case .o: return b + "よ"
            case .imp: return t.hasSuffix("くれる") ? b : b + "ろ"
            }
        case .suru:
            let b = drop(t, 2)
            switch f {
            case .a, .i, .te, .ta: return b + "し"
            case .aSa: return b + "さ"
            case .u: return t
            case .e: return b + "すれ"
            case .o: return b + "しよ"
            case .imp: return b + "しろ"
            case .bare: return b
            }
        case .kuru:
            // (what's before it stays: 持って来る → 持って来ない)
            let b = drop(t, 2)
            if t.hasSuffix("来る") {
                switch f {
                case .u: return t
                case .e: return b + "来れ"
                case .o: return b + "来よ"
                case .imp: return b + "来い"
                default: return b + "来"
                }
            }
            switch f {
            case .a, .aSa: return b + "こ"
            case .i, .te, .ta, .bare: return b + "き"
            case .u: return t
            case .e: return b + "くれ"
            case .o: return b + "こよ"
            case .imp: return b + "こい"
            }
        case .adjI, .adjII:
            let b = c == .adjII ? drop(t, 2) + (t.hasSuffix("良い") ? "良" : "よ") : drop(t, 1)
            switch f {
            case .a, .i, .te: return b + "く"
            case .u: return t
            case .e: return b + "けれ"
            case .o: return b + "かろ"
            case .ta: return b + "かっ"
            case .bare: return c == .adjII || t == "ない" || t == "無い" ? b + "さ" : b
            default: return nil
            }
        case .adjNa:
            switch f {
            case .a: return t + "じゃ"
            case .ta: return t + "だっ"
            case .u, .bare, .te, .i: return t
            default: return nil
            }
        case .masu:
            switch f {
            case .a: return "ませ"
            case .i, .te, .ta: return "まし"
            case .u: return t
            case .o: return "ましょ"
            default: return nil
            }
        case .masen, .te, .fin, .finAdj:
            return f == .u ? t : nil
        case .done:
            return nil
        }
    }

    // MARK: the suffixes

    struct Suffix: Identifiable {
        let id: String
        /// its name (中文)
        let name: String
        /// what it does (中文)
        let note: String
        var kind: JaPiece.Kind = .suffix
        /// for the class before it: the form that class must be in, the suffix's text, and the class it makes
        let attach: (JaClass) -> (JaForm, String, JaClass)?
    }

    static let suffixes: [Suffix] = [
        Suffix(id: "nai", name: "否定 ない", note: "「不…」。接在未然形後面；ない自己像い形容詞一樣活用（なかった、なくて）。") { c in
            if c.isVerb { return (.a, "ない", .adjI) }
            if c.isAdj { return (.a, "ない", .adjI) }
            if c == .adjNa { return (.a, "ない", .adjI) }
            return nil
        },
        Suffix(id: "masu", name: "禮貌 ます", note: "有禮貌的說法。接在連用形（ます形）後面。") { c in c.isVerb ? (.i, "ます", .masu) : nil },
        Suffix(id: "masen", name: "否定 ん", note: "ます的否定：ませ＋ん。") { c in c == .masu ? (.a, "ん", .masen) : nil },
        Suffix(id: "deshita", name: "過去 でした", note: "ません的過去：ませんでした。") { c in c == .masen ? (.u, "でした", .fin) : nil },
        Suffix(id: "ta", name: "過去 た", note: "過去或完成。動詞用た形（音便：書いた、読んだ）。") { c in
            if c.isVerb { return (.ta, voiced(c) ? "だ" : "た", .fin) }
            if c.isAdj { return (.ta, "た", .finAdj) }
            if c == .adjNa || c == .masu { return (.ta, "た", .fin) }
            return nil
        },
        Suffix(id: "te", name: "て形 て", note: "連接下一個動作「…然後…」，也接いる、しまう、ください。") { c in
            if c.isVerb { return (.te, voiced(c) ? "で" : "て", .te) }
            if c.isAdj || c == .masu { return (.te, "て", .te) }
            if c == .adjNa { return (.te, "で", .te) }
            return nil
        },
        Suffix(id: "tara", name: "條件 たら", note: "「…了以後／要是…的話」。") { c in
            if c.isVerb { return (.ta, voiced(c) ? "だら" : "たら", .done) }
            if c.isAdj || c == .adjNa || c == .masu { return (.ta, "たら", .done) }
            return nil
        },
        Suffix(id: "ba", name: "條件 ば", note: "「如果…」。接在假定形（え段）後面。") { c in
            if c.isVerb || c.isAdj { return (.e, "ば", .done) }
            if c == .adjNa { return (.u, "なら", .done) }
            return nil
        },
        Suffix(id: "you", name: "意向 う／よう", note: "「…吧！（一起）」或「打算…」。接在意向形（お段）後面。") { c in
            if c.isVerb || c == .masu { return (.o, "う", .done) }
            return nil
        },
        Suffix(id: "imp", name: "命令", note: "命令「…！」。五段動詞用え段，一段動詞加ろ。") { c in c.isVerb ? (.imp, "", .done) : nil },
        Suffix(id: "tai", name: "願望 たい", note: "「想…」。接在連用形後面；たい像い形容詞一樣活用。") { c in c.isVerb ? (.i, "たい", .adjI) : nil },
        Suffix(id: "seru", name: "使役 せる／させる", note: "「讓（人）…、叫（人）…」。五段動詞＋せる，其他＋させる；變成一段動詞。") { c in
            switch c {
            case .godan: return (.a, "せる", .ichidan)
            case .ichidan, .kuru: return (.a, "させる", .ichidan)
            case .suru: return (.aSa, "せる", .ichidan)
            default: return nil
            }
        },
        Suffix(id: "reru", name: "被動 れる／られる", note: "「被…」（也是尊敬）。五段動詞＋れる，其他＋られる；變成一段動詞。") { c in
            switch c {
            case .godan: return (.a, "れる", .ichidan)
            case .ichidan, .kuru: return (.a, "られる", .ichidan)
            case .suru: return (.aSa, "れる", .ichidan)
            default: return nil
            }
        },
        Suffix(id: "pot", name: "可能", note: "「能…、會…」。五段動詞：え段＋る；一段動詞：＋られる；する → できる。") { c in
            switch c {
            case .godan(_, let sp) where sp != .aru: return (.e, "る", .ichidan)
            case .ichidan, .kuru: return (.a, "られる", .ichidan)
            case .suru: return (.bare, "できる", .ichidan)
            default: return nil
            }
        },
        Suffix(id: "nagara", name: "同時 ながら", note: "「一邊…一邊…」。接在連用形後面。") { c in c.isVerb ? (.i, "ながら", .done) : nil },
        Suffix(id: "naide", name: "ないで", note: "「不…（就）…、別…」，也接ください（請不要…）。") { c in c.isVerb ? (.a, "ないで", .te) : nil },
        Suffix(id: "sou", name: "樣態 そう", note: "「看起來好像…」。動詞接連用形，形容詞接語幹。") { c in
            if c.isVerb { return (.i, "そう", .adjNa) }
            if c.isAdj { return (.bare, "そう", .adjNa) }
            if c == .adjNa { return (.u, "そう", .adjNa) }
            return nil
        },
        Suffix(id: "naru", name: "變成 なる", note: "「變得…」。い形容詞く＋なる，な形容詞に＋なる。") { c in
            if c.isAdj { return (.i, "なる", .godan("る", .none)) }
            if c == .adjNa { return (.u, "になる", .godan("る", .none)) }
            return nil
        },
        Suffix(id: "iru", name: "持續 いる", note: "「正在…、…著」。て形＋いる；變成一段動詞。") { c in c == .te ? (.u, "いる", .ichidan) : nil },
        Suffix(id: "shimau", name: "完了 しまう", note: "「…完了、不小心…了」。て形＋しまう。") { c in c == .te ? (.u, "しまう", .godan("う", .none)) : nil },
        Suffix(id: "miru", name: "嘗試 みる", note: "「…看看」。て形＋みる。") { c in c == .te ? (.u, "みる", .ichidan) : nil },
        Suffix(id: "kudasai", name: "請求 ください", note: "「請…」。て形＋ください。") { c in c == .te ? (.u, "ください", .done) : nil },
        Suffix(id: "desu", name: "禮貌 です", note: "形容詞的禮貌說法。") { c in (c.isAdj || c == .adjNa || c == .finAdj) ? (.u, "です", .fin) : nil },
        Suffix(id: "da", name: "斷定 だ", note: "な形容詞的普通說法「是…的」。") { c in c == .adjNa ? (.u, "だ", .fin) : nil },
        Suffix(id: "na", name: "連體 な", note: "放在名詞前面修飾名詞（静かな部屋）。", kind: .particle) { c in c == .adjNa ? (.u, "な", .done) : nil },
        Suffix(id: "kara", name: "原因 から", note: "「因為…」。", kind: .particle) { c in
            (c.isVerb || c.isAdj || c == .masu || c == .masen || c == .fin || c == .finAdj) ? (.u, "から", .done) : nil
        },
        Suffix(id: "tekara", name: "之後 から", note: "「…之後（再…）」。て形＋から。", kind: .particle) { c in c == .te ? (.u, "から", .done) : nil },
        Suffix(id: "to", name: "條件 と", note: "「一…就…」（每次都會這樣）。", kind: .particle) { c in
            (c.isVerb || c.isAdj || c == .masu) ? (.u, "と", .done) : nil
        },
    ]
    static func suffix(_ id: String) -> Suffix? { suffixes.first { $0.id == id } }

    /// what can really follow each ending (the class alone lets through things nobody says: ない after ない gives
    /// 食べなくなくない…, させ after させ, られ after られ). nil: after the word itself, everything its class takes.
    static let after: [String: Set<String>] = [
        // 使役 (食べさせる): + 被動 = 使役受身 (食べさせられる); not 使役 again, not 可能 (it would be the same as 被動)
        "seru": ["nai", "masu", "ta", "te", "tara", "ba", "you", "imp", "tai", "reru", "nagara", "naide", "sou", "kara", "to"],
        // 被動 (食べられる): not 使役 or 被動 again, no 命令 / 意向
        "reru": ["nai", "masu", "ta", "te", "tara", "ba", "tai", "nagara", "naide", "sou", "kara", "to"],
        // 可能 (書ける, 食べられる): a state: no 命令, 意向, 願望, ながら
        "pot": ["nai", "masu", "ta", "te", "tara", "ba", "sou", "kara", "to"],
        // ない: なかった, なくて, なければ, なかったら, ないです, なくなる (not ない again)
        "nai": ["ta", "te", "ba", "tara", "desu", "naru", "kara", "to"],
        // たい: たかった, たくて, たければ, たくない, たいです, たくなる
        "tai": ["nai", "ta", "te", "ba", "tara", "desu", "naru", "kara", "to"],
        // なる (高くなる): a verb again
        "naru": ["nai", "masu", "ta", "te", "tara", "ba", "you", "tai", "sou", "pot", "kara", "to"],
        // ます: ません, ました, まして, ましたら, ましょう, ますから, ますと
        "masu": ["masen", "ta", "te", "tara", "you", "kara", "to"],
        // ません: ませんでした, ませんから
        "masen": ["deshita", "kara"],
        // て: ている, てしまう, てみる, てください, てから
        "te": ["iru", "shimau", "miru", "kudasai", "tekara"],
        "iru": ["nai", "masu", "ta", "te", "tara", "ba", "you", "tai", "kara", "to"],
        "shimau": ["nai", "masu", "ta", "te", "tara", "ba", "you", "tai", "sou", "kara", "to"],
        "miru": ["nai", "masu", "ta", "te", "tara", "ba", "you", "tai", "kara", "to"],
        // the past, です, だ: から (食べたから, 高いですから); an adjective's past: です too (高かったです)
        "ta": ["desu", "kara"], "deshita": ["kara"], "desu": ["kara"], "da": ["kara"],
        // ないで: ください (食べないでください)
        "naide": ["kudasai"],
        // そう (食べそう): そうだ, そうです, そうな, そうだった, そうで, そうなら, そうになる
        "sou": ["da", "desu", "na", "ta", "te", "ba", "naru"],
    ]
    /// ある: no 使役, 被動, 可能, 命令, 願望, 意向, ないで
    private static let notAfterAru: Set<String> = ["seru", "reru", "pot", "imp", "tai", "you", "naide"]

    /// can this ending come after the chain as it is?
    static func allowed(_ c: Chain, _ id: String) -> Bool {
        // each ending once (て may come twice: ていて): no loops like たく・なり・たく・なり…
        if id != "te" && c.ops.contains(id) { return false }
        // て: いる, しまう, みる, ください, から only after a verb's て (食べて・いる); after なくて, 高くて, まして
        // nothing more; after ていて, てみて only ください and から
        if c.ops.last == "te" {
            let prev = c.ops.dropLast().last
            var verbal: Bool
            if let prev { verbal = ["seru", "reru", "pot", "naru", "shimau"].contains(prev) } else { verbal = c.base.isVerb }
            if case .godan(_, .aru) = c.base, prev == nil { verbal = false }
            if verbal { return ["iru", "shimau", "miru", "kudasai", "tekara"].contains(id) }
            if prev == "iru" || prev == "miru" { return ["kudasai", "tekara"].contains(id) }
            return false
        }
        if let last = c.ops.last { return after[last]?.contains(id) ?? false }
        if case .godan(_, .aru) = c.cls, notAfterAru.contains(id) { return false }
        // (なさる, 下さる: said of what someone else does, so no 可能, 使役, 被動, たい, ながら, そう)
        if case .godan(_, .nasaru) = c.cls, ["seru", "reru", "pot", "tai", "you", "nagara", "sou"].contains(id) { return false }
        // (達する, 関する: no できる after one 漢字)
        if id == "pot", c.cls == .suru, let w = c.pieces.first?.dict, w.count == 3, let f = w.first, JaKana.isKanji(f) { return false }
        return true
    }

    /// a conjugation being built: the pieces, and the class of the last one (the one that conjugates next)
    struct Chain {
        var pieces: [JaPiece]
        var cls: JaClass
        var ops: [String] = []
        /// the word's own class (食べる: 一段動詞), whatever comes after it
        let base: JaClass

        init(_ text: String, _ cls: JaClass, label: String = "") {
            pieces = [JaPiece(text: text, kind: .word, label: label.isEmpty ? cls.name : label, note: "", dict: text)]
            self.cls = cls
            base = cls
        }

        /// the suffixes that can come next
        var next: [Suffix] { JaGrammar.suffixes.filter { $0.attach(cls) != nil && JaGrammar.allowed(self, $0.id) } }

        /// with one more suffix (nil: it can't come here)
        func adding(_ id: String) -> Chain? {
            guard JaGrammar.allowed(self, id), let s = JaGrammar.suffix(id), case let (f, text, c2)? = s.attach(cls), let last = pieces.last,
                  let st = JaGrammar.stem(last.text, cls, f) else { return nil }
            var ch = self
            var p = last
            p.text = st
            var form = f.name
            if case .godan(let k, _) = cls, let r = JaGrammar.rows[k], let i = r.firstIndex(where: { st.hasSuffix($0) }),
               [.a, .i, .e, .o, .imp].contains(f) {
                form += "（" + JaGrammar.vowelRow[i] + "）"
            }
            p.note = (p.note.isEmpty ? "" : p.note + "　") + "→ " + form
            ch.pieces[ch.pieces.count - 1] = p
            ch.pieces.append(JaPiece(text: text, kind: s.kind, label: s.name, note: s.note, dict: text))
            ch.cls = c2
            ch.ops.append(id)
            return ch
        }
        func adding(_ ids: [String]) -> Chain? {
            var c: Chain? = self
            for i in ids { c = c?.adding(i) }
            return c
        }
        var text: String { pieces.map(\.text).joined() }
    }

    /// the rows of the 活用 table: (name, English, suffixes)
    static func table(for c: JaClass) -> [(String, String, [String])] {
        if c.isVerb {
            var t: [(String, String, [String])] = [
                ("辭書形", "dictionary", []), ("ます形", "polite", ["masu"]),
                ("ない形", "negative", ["nai"]), ("ません", "polite negative", ["masu", "masen"]),
                ("た形", "past", ["ta"]), ("ました", "polite past", ["masu", "ta"]),
                ("なかった", "past negative", ["nai", "ta"]), ("ませんでした", "polite past negative", ["masu", "masen", "deshita"]),
                ("て形", "te-form", ["te"]), ("ている", "progressive", ["te", "iru"]),
                ("ないで", "without doing", ["naide"]), ("たい", "want to", ["tai"]),
                ("可能形", "potential", ["pot"]), ("受身形", "passive", ["reru"]),
                ("使役形", "causative", ["seru"]), ("使役受身", "causative-passive", ["seru", "reru"]),
                ("意向形", "volitional", ["you"]), ("ましょう", "polite volitional", ["masu", "you"]),
                ("命令形", "imperative", ["imp"]), ("ば形", "conditional", ["ba"]),
                ("たら", "if / when", ["tara"]), ("ながら", "while", ["nagara"]),
            ]
            if case .godan(_, .aru) = c { t.removeAll { $0.2 == ["pot"] } }
            return t
        }
        if c.isAdj {
            return [("辭書形", "dictionary", []), ("です", "polite", ["desu"]), ("否定", "negative", ["nai"]),
                    ("過去", "past", ["ta"]), ("かったです", "polite past", ["ta", "desu"]), ("過去否定", "past negative", ["nai", "ta"]), ("て形", "te-form", ["te"]),
                    ("ば形", "conditional", ["ba"]), ("たら", "if / when", ["tara"]), ("～そう", "looks", ["sou"]),
                    ("～なる", "become", ["naru"])]
        }
        if c == .adjNa {
            return [("～だ", "plain", ["da"]), ("～です", "polite", ["desu"]), ("～な＋名詞", "before a noun", ["na"]),
                    ("否定", "negative", ["nai"]), ("過去", "past", ["ta"]), ("過去否定", "past negative", ["nai", "ta"]),
                    ("て形", "te-form", ["te"]), ("なら", "if", ["ba"]), ("～そう", "looks", ["sou"]), ("～になる", "become", ["naru"])]
        }
        return []
    }

    /// the 活用 table in groups: forms that belong together (plain and polite, the voices, the conditionals) side by side
    struct ConjGroup: Identifiable {
        var id: String { name }
        let name: String
        let en: String
        /// the group's colour (the app's rainbow)
        let color: UInt32
        let rows: [(String, String, [String])]
    }
    static func groups(for c: JaClass) -> [ConjGroup] {
        let t = table(for: c)
        func g(_ name: String, _ en: String, _ color: UInt32, _ names: [String]) -> ConjGroup? {
            let rows = names.compactMap { n in t.first { $0.0 == n } }
            return rows.isEmpty ? nil : ConjGroup(name: name, en: en, color: color, rows: rows)
        }
        let green: UInt32 = 0x5fd38d, red: UInt32 = 0xff6b6b, yellow: UInt32 = 0xffd95a, blue: UInt32 = 0x6eaaff
        let purple: UInt32 = 0xb38bff, pink: UInt32 = 0xff8cc6, orange: UInt32 = 0xffa94d, teal: UInt32 = 0x4fd8c4
        let wine: UInt32 = 0xd0577a, olive: UInt32 = 0x9ccc5a, violet: UInt32 = 0x8f6bd8
        var out: [ConjGroup?]
        if c.isVerb {
            out = [g("現在", "present", green, ["辭書形", "ます形"]),
                   g("否定", "negative", red, ["ない形", "ません"]),
                   g("過去", "past", yellow, ["た形", "ました"]),
                   g("過去否定", "past negative", blue, ["なかった", "ませんでした"]),
                   g("て形", "te-form", purple, ["て形", "ている"]),
                   g("意向", "volitional", wine, ["意向形", "ましょう"]),
                   g("可能・受身・使役", "potential, passive, causative", orange, ["可能形", "受身形", "使役形", "使役受身"]),
                   g("條件・同時", "conditional, while", teal, ["ば形", "たら", "ながら"]),
                   g("ないで", "without", pink, ["ないで"]),
                   g("願望", "want", olive, ["たい"]),
                   g("命令", "imperative", violet, ["命令形"])]
        } else if c.isAdj {
            out = [g("現在", "present", green, ["辭書形", "です"]),
                   g("否定・過去", "negative, past", red, ["否定", "過去", "かったです", "過去否定"]),
                   g("て形", "te-form", purple, ["て形"]),
                   g("條件", "conditional", teal, ["ば形", "たら"]),
                   g("樣子・變化", "looks, become", orange, ["～そう", "～なる"])]
        } else {
            out = [g("現在", "present", green, ["～だ", "～です", "～な＋名詞"]),
                   g("否定・過去", "negative, past", red, ["否定", "過去", "過去否定"]),
                   g("て形", "te-form", purple, ["て形"]),
                   g("條件", "conditional", teal, ["なら"]),
                   g("樣子・變化", "looks, become", orange, ["～そう", "～になる"])]
        }
        return out.compactMap { $0 }
    }

    // MARK: back to the dictionary form (for search)

    private static let endings: [(String, String)] = {
        var r: [(String, String)] = [
            // 一段
            ("ませんでした", "る"), ("ました", "る"), ("ません", "る"), ("ます", "る"), ("なかった", "る"), ("ない", "る"),
            ("させられる", "る"), ("られる", "る"), ("させる", "る"), ("たい", "る"), ("よう", "る"), ("れば", "る"),
            ("ている", "る"), ("た", "る"), ("て", "る"), ("ろ", "る"), ("ながら", "る"),
            // い形容詞
            ("くなかった", "い"), ("かった", "い"), ("くない", "い"), ("くて", "い"), ("ければ", "い"), ("く", "い"), ("さ", "い"), ("そう", "い"),
            // する・来る
            ("しませんでした", "する"), ("しました", "する"), ("しません", "する"), ("します", "する"), ("しない", "する"),
            ("した", "する"), ("して", "する"), ("させる", "する"), ("される", "する"), ("しよう", "する"), ("すれば", "する"),
            ("しろ", "する"), ("できる", "する"), ("したい", "する"), ("している", "する"),
            ("きます", "くる"), ("こない", "くる"), ("きた", "くる"), ("きて", "くる"), ("こよう", "くる"), ("くれば", "くる"), ("こい", "くる"),
            ("来ます", "来る"), ("来ない", "来る"), ("来た", "来る"), ("来て", "来る"), ("来よう", "来る"), ("来れば", "来る"), ("来い", "来る"),
            // 五段 て/た
            ("いて", "く"), ("いた", "く"), ("いで", "ぐ"), ("いだ", "ぐ"), ("して", "す"), ("した", "す"),
            ("って", "う"), ("った", "う"), ("って", "つ"), ("った", "つ"), ("って", "る"), ("った", "る"), ("って", "く"), ("った", "く"),
            ("んで", "む"), ("んだ", "む"), ("んで", "ぶ"), ("んだ", "ぶ"), ("んで", "ぬ"), ("んだ", "ぬ"),
            // (the て / た form with more after it: back to the て / た form first, then the step above. 書いてる →
            // 書いて → 書く; 飲んじゃった → 飲んで → 飲む)
            ("ている", "て"), ("てる", "て"), ("ていた", "て"), ("てた", "て"), ("ています", "て"), ("てます", "て"),
            ("ちゃう", "て"), ("ちゃった", "て"), ("ちゃって", "て"), ("てしまう", "て"), ("てしまった", "て"),
            ("ていく", "て"), ("てく", "て"), ("てくる", "て"), ("てきた", "て"), ("てくれる", "て"), ("てくれ", "て"),
            ("てあげる", "て"), ("てもらう", "て"), ("てほしい", "て"), ("ても", "て"), ("てから", "て"), ("てて", "て"),
            ("でいる", "で"), ("でる", "で"), ("でいた", "で"), ("でた", "で"), ("じゃう", "で"), ("じゃった", "で"),
            ("でしまう", "で"), ("でしまった", "で"), ("でいく", "で"), ("でく", "で"), ("でくる", "で"), ("でも", "で"),
            ("たら", "た"), ("たり", "た"), ("だら", "だ"), ("だり", "だ"), ("たって", "た"), ("だって", "だ"),
            // (not: back to ない, then ない back to the word)
            ("なくて", "ない"), ("なければ", "ない"), ("なきゃ", "ない"), ("なくちゃ", "ない"), ("ないで", "ない"),
            ("なかったら", "ない"), ("ずに", "ない"), ("ず", "ない"),
            // (polite, wanting, too much)
            ("ましょう", "ます"), ("ませんか", "ます"), ("たかった", "たい"), ("たくない", "たい"), ("たくて", "たい"),
            ("すぎる", "る"), ("すぎた", "る"),
            // (commands, must)
            ("なさい", "る"), ("しなさい", "する"), ("しましょう", "する"), ("きましょう", "くる"), ("来ましょう", "来る"), ("せず", "する"),
            ("しなきゃ", "する"), ("しなくちゃ", "する"), ("しなくて", "する"), ("しなければ", "する"),
        ]
        for (u, row) in rows {
            r.append((row[1] + "ませんでした", u)); r.append((row[1] + "ました", u)); r.append((row[1] + "ません", u))
            r.append((row[1] + "ます", u)); r.append((row[1] + "たい", u)); r.append((row[1] + "ながら", u))
            r.append((row[0] + "なかった", u)); r.append((row[0] + "ない", u)); r.append((row[0] + "れる", u)); r.append((row[0] + "せる", u))
            r.append((row[0] + "される", u)); r.append((row[3] + "ば", u)); r.append((row[3] + "る", u)); r.append((row[4] + "う", u))
            r.append((row[3], u))
            r.append((row[1] + "すぎる", u)); r.append((row[1] + "そう", u)); r.append((row[1] + "なさい", u))
        }
        return r.sorted { $0.0.count > $1.0.count }
    }()

    /// the endings that only an 一段 verb, or only a 五段 one, has (食べ+ない, 書か+ない): a word read back to its
    /// dictionary form has to be of a class that has the ending used (いらない is 要る, not いる)
    private static let ichidanEnds: Set<String> = ["ませんでした", "ました", "ません", "ます", "なかった", "ない", "させられる", "られる", "させる",
        "たい", "よう", "れば", "ている", "た", "て", "ろ", "ながら", "すぎる", "すぎた", "なさい"]
    private static let godanEnds: Set<String> = {
        var g: Set<String> = ["いて", "いた", "いで", "いだ", "して", "した", "って", "った", "んで", "んだ"]
        for (_, row) in rows {
            for x in ["ませんでした", "ました", "ません", "ます", "たい", "ながら", "すぎる", "そう", "なさい"] { g.insert(row[1] + x) }
            for x in ["なかった", "ない", "れる", "せる", "される"] { g.insert(row[0] + x) }
            g.insert(row[3] + "ば"); g.insert(row[3] + "る"); g.insert(row[4] + "う"); g.insert(row[3])
        }
        return g
    }()
    /// a word of this class can have this ending (classes other than the verbs: no check)
    static func fits(_ c: JaClass, _ end: String) -> Bool {
        switch c {
        case .ichidan: return ichidanEnds.contains(end)
        case .godan: return godanEnds.contains(end)
        default: return true
        }
    }

    /// the dictionary forms a word can be a form of (two steps: 食べさせなかった → 食べさせる → 食べる)
    static func deinflect(_ s: String) -> [(String, String)] {
        var out: [(String, String)] = []
        var seen = Set<String>()
        var todo = [s]
        for _ in 0..<3 {
            var next: [String] = []
            for w in todo {
                for (end, base) in endings where w.hasSuffix(end) && w.count > end.count - (base == "する" || base == "くる" ? 1 : 0) {
                    let b = String(w.dropLast(end.count)) + base
                    if b != w && seen.insert(b).inserted { out.append((b, end)); next.append(b) }
                    if base == "する" { let n = String(w.dropLast(end.count)); if !n.isEmpty && seen.insert(n).inserted { out.append((n, end)) } }
                }
            }
            todo = next
        }
        return out
    }

}

// MARK: the meaning of a chain in English (roughly: 大意)

enum JaEnglish {
    private static let irregular: [String: (String, String)] = [
        "be": ("was", "been"), "eat": ("ate", "eaten"), "go": ("went", "gone"), "come": ("came", "come"), "see": ("saw", "seen"),
        "do": ("did", "done"), "make": ("made", "made"), "take": ("took", "taken"), "give": ("gave", "given"), "write": ("wrote", "written"),
        "read": ("read", "read"), "speak": ("spoke", "spoken"), "say": ("said", "said"), "buy": ("bought", "bought"), "drink": ("drank", "drunk"),
        "know": ("knew", "known"), "think": ("thought", "thought"), "teach": ("taught", "taught"), "find": ("found", "found"), "tell": ("told", "told"),
        "get": ("got", "gotten"), "hold": ("held", "held"), "leave": ("left", "left"), "lose": ("lost", "lost"), "meet": ("met", "met"),
        "pay": ("paid", "paid"), "sell": ("sold", "sold"), "send": ("sent", "sent"), "stand": ("stood", "stood"), "understand": ("understood", "understood"),
        "break": ("broke", "broken"), "choose": ("chose", "chosen"), "forget": ("forgot", "forgotten"), "wake": ("woke", "woken"),
        "wear": ("wore", "worn"), "sleep": ("slept", "slept"), "sit": ("sat", "sat"), "run": ("ran", "run"), "swim": ("swam", "swum"),
        "sing": ("sang", "sung"), "begin": ("began", "begun"), "bring": ("brought", "brought"), "build": ("built", "built"), "catch": ("caught", "caught"),
        "fall": ("fell", "fallen"), "feel": ("felt", "felt"), "fly": ("flew", "flown"), "grow": ("grew", "grown"), "hide": ("hid", "hidden"),
        "keep": ("kept", "kept"), "put": ("put", "put"), "ride": ("rode", "ridden"), "rise": ("rose", "risen"), "shut": ("shut", "shut"),
        "steal": ("stole", "stolen"), "throw": ("threw", "thrown"), "win": ("won", "won"), "hear": ("heard", "heard"), "have": ("had", "had"),
        "let": ("let", "let"), "cut": ("cut", "cut"), "hit": ("hit", "hit"), "lend": ("lent", "lent"), "spend": ("spent", "spent"),
        "draw": ("drew", "drawn"), "become": ("became", "become"), "forgive": ("forgave", "forgiven"), "lie": ("lay", "lain"), "show": ("showed", "shown"),
        "want": ("wanted", "wanted"), "try": ("tried", "tried"), "can": ("could", "could"),
        "arise": ("arose", "arisen"), "awake": ("awoke", "awoken"), "bear": ("bore", "borne"), "beat": ("beat", "beaten"), "bend": ("bent", "bent"), "bet": ("bet", "bet"), "bind": ("bound", "bound"), "bite": ("bit", "bitten"), "blow": ("blew", "blown"), "breed": ("bred", "bred"), "burst": ("burst", "burst"), "cost": ("cost", "cost"), "creep": ("crept", "crept"), "deal": ("dealt", "dealt"), "dig": ("dug", "dug"), "drive": ("drove", "driven"), "feed": ("fed", "fed"), "fight": ("fought", "fought"), "flee": ("fled", "fled"), "freeze": ("froze", "frozen"), "grind": ("ground", "ground"), "hang": ("hung", "hung"), "hurt": ("hurt", "hurt"), "lay": ("laid", "laid"), "lead": ("led", "led"), "light": ("lit", "lit"), "mean": ("meant", "meant"), "mistake": ("mistook", "mistaken"), "overcome": ("overcame", "overcome"), "quit": ("quit", "quit"), "ring": ("rang", "rung"), "seek": ("sought", "sought"), "set": ("set", "set"), "sew": ("sewed", "sewn"), "shake": ("shook", "shaken"), "shine": ("shone", "shone"), "shoot": ("shot", "shot"), "shrink": ("shrank", "shrunk"), "sink": ("sank", "sunk"), "slide": ("slid", "slid"), "spin": ("spun", "spun"), "split": ("split", "split"), "spread": ("spread", "spread"), "spring": ("sprang", "sprung"), "stick": ("stuck", "stuck"), "strike": ("struck", "struck"), "swear": ("swore", "sworn"), "sweep": ("swept", "swept"), "tear": ("tore", "torn"), "undergo": ("underwent", "undergone"), "undo": ("undid", "undone"), "weep": ("wept", "wept"), "wind": ("wound", "wound"), "withdraw": ("withdrew", "withdrawn"),
    ]
    private static let doubling: Set<String> = ["run", "swim", "sit", "stop", "get", "put", "cut", "begin", "shop", "plan", "hit", "win", "drop", "chat", "jog", "hug", "nod", "rob", "beg", "dig", "let", "set",
        "refer", "occur", "admit", "permit", "commit", "prefer", "regret", "control", "upset", "wrap", "strip", "trip", "slip", "skip", "drip", "grab", "pat", "tap", "ship", "whip", "zip", "pop", "mop", "hop", "ban", "pin", "stir", "scrub", "knit", "quit", "spit", "slam", "jam", "trim", "flap", "clap", "snap", "scan", "forget", "spin", "split", "bet"]

    private static func split(_ p: String) -> (String, String) {
        guard let sp = p.firstIndex(of: " ") else { return (p, "") }
        return (String(p[..<sp]), String(p[sp...]))
    }
    static func past(_ v: String) -> String {
        if let x = irregular[v] { return x.0 }
        if doubling.contains(v), let l = v.last { return v + String(l) + "ed" }
        if v.hasSuffix("e") { return v + "d" }
        if v.hasSuffix("y"), let b = v.dropLast().last, !"aeiou".contains(b) { return String(v.dropLast()) + "ied" }
        return v + "ed"
    }
    static func participle(_ v: String) -> String { irregular[v]?.1 ?? past(v) }
    static func gerund(_ v: String) -> String {
        if v == "be" { return "being" }
        if v.hasSuffix("ie") { return String(v.dropLast(2)) + "ying" }
        if doubling.contains(v), let l = v.last { return v + String(l) + "ing" }
        if v.hasSuffix("e") && !v.hasSuffix("ee") && v.count > 2 { return String(v.dropLast()) + "ing" }
        return v + "ing"
    }
    private static func onFirst(_ p: String, _ f: (String) -> String) -> String { let (a, b) = split(p); return f(a) + b }

    /// the first meaning, as a bare verb phrase ("to eat" → "eat"; an adjective: "be big")
    static func base(_ e: ZhEntry, _ c: JaClass) -> String {
        var g = e.senses.first?.text.components(separatedBy: ";").first ?? ""
        if let r = g.range(of: " (") { g = String(g[..<r.lowerBound]) }
        if g.hasPrefix("to ") { g = String(g.dropFirst(3)) }
        if c.isAdj || c == .adjNa { return "be " + g }
        return g
    }

    static func compose(_ base: String, _ ops: [String]) -> String {
        var p = base
        var neg = false, pastT = false, polite = false
        var mode = ""
        // (an adjective: "if (it) is expensive"; a verb: "if (you) eat")
        let adj = base == "be" || base.hasPrefix("be ")
        func pushNeg() { if neg { p = "not " + p; neg = false } }
        for op in ops {
            switch op {
            case "seru": pushNeg(); p = "make (someone) " + p
            case "reru":
                pushNeg()
                if p.hasPrefix("make (someone) ") { p = "be made to " + String(p.dropFirst(15)) } else { p = "be " + onFirst(p, participle) }
            case "pot": pushNeg(); p = "be able to " + p
            case "tai": pushNeg(); p = "want to " + p
            case "naru":
                let not = neg ? "not " : ""
                p = p.hasPrefix("be ") ? "become " + not + String(p.dropFirst(3)) : "come to " + not + p
                neg = false
            // (after て: the て isn't the end any more: 食べている "is eating", not "eating and…")
            case "iru": mode = ""; pushNeg(); p = "be " + onFirst(p, gerund)
            case "shimau": mode = ""; pushNeg(); p += " (completely / regrettably)"
            case "miru": mode = ""; pushNeg(); p = "try " + onFirst(p, gerund)
            case "sou": pushNeg(); p = p.hasPrefix("be ") && (adj || p.hasPrefix("be able")) ? "seem " + String(p.dropFirst(3)) : "seem about to " + p
            case "nai": neg.toggle()
            case "masen": neg.toggle(); polite = true
            case "masu", "desu": polite = true
            case "ta", "deshita": pastT = true
            case "te": mode = "te"
            case "tara": mode = "tara"
            case "ba": mode = "if"
            case "you": mode = "lets"
            case "imp": mode = "imp"
            case "nagara": mode = "while"
            case "naide": mode = "without"
            case "kudasai": if mode == "without" { neg = true }; mode = "please"
            case "kara": mode = "because"
            case "tekara": mode = "after"
            case "to": mode = "when"
            default: break
            }
        }
        if p.hasPrefix("not ") { p = String(p.dropFirst(4)); neg.toggle() }
        // (who: nobody on its own; "(you)" or "(it)" after if, when, because)
        func finite(_ isPast: Bool, _ who: Bool) -> String {
            let (v, rest) = split(p)
            let you = who && !adj
            let s: String = !who ? "" : (adj ? "(it) " : "(you) ")
            if v == "be" {
                let be = you ? (isPast ? "were" : "are") : (isPast ? "was" : "is")
                return s + be + (neg ? " not" : "") + rest
            }
            if neg {
                let not: String = isPast ? "did not " : (adj ? "does not " : "do not ")
                return s + not + p
            }
            if isPast { return s + JaEnglish.past(v) + rest }
            return adj ? s + third(v) + rest : s + p
        }
        let out: String
        switch mode {
        case "te": out = (neg ? "not " : "") + onFirst(p, gerund) + " and…"
        case "tara": out = "if / when " + finite(false, true)
        case "if": out = "if " + finite(false, true)
        case "lets": out = "let's " + p
        case "imp": out = p + "!"
        case "while": out = "while " + onFirst(p, gerund)
        case "without": out = "without " + onFirst(p, gerund)
        case "please": out = "please " + (neg ? "don't " : "") + p
        case "because": out = "because " + finite(pastT, true)
        case "after": out = "after " + onFirst(p, gerund)
        case "when": out = "when " + finite(pastT, true)
        default: out = finite(pastT, false)
        }
        return out + (polite ? " (polite)" : "")
    }
    /// seem → seems, become → becomes
    private static func third(_ v: String) -> String {
        if ["s", "sh", "ch", "x", "o"].contains(where: { v.hasSuffix($0) }) { return v + "es" }
        if v.hasSuffix("y"), let b = v.dropLast().last, !"aeiou".contains(b) { return String(v.dropLast()) + "ies" }
        return v + "s"
    }
}
