import Foundation
import SwiftUI
import AVFoundation

// MARK: - 華語 mode
//
// The 華語 deck comes from 《兩岸常用詞典》 (中華文化總會), built into zh.json by tools/build_mandarin.py.
// The dictionary's 注音 is kept as it is; 漢語拼音 is spelled from it here, by rule.

enum Lang {
    /// 0 = 台語, 1 = 華語, 2 = 粵語, 3 = 客語, 4 = 日語, 5 = 瑞典語, 6 = 英語
    static let key = "lang"
    static let count = 7
    static var current: Int { min(max(UserDefaults.standard.integer(forKey: key), 0), count - 1) }
    /// a language with a 華語-style dictionary (華語, 粵語 or 客語)
    static var isZh: Bool { current != 0 }
    /// 粵語 (Cantonese): the same pages as 華語, its own dictionary (yue.json) and reading (粵拼 / 耶魯)
    static var isYue: Bool { current == 2 }
    /// 客語 (Taiwanese Hakka): the same pages as 華語, its own dictionary (hak.json, 教育部《臺灣客語辭典》), six accents
    static var isHak: Bool { current == 3 }
    /// 日語: the same pages as 華語, its own dictionary (ja.json, JMdict and KANJIDIC2), read in kana or rōmaji
    static var isJa: Bool { current == 4 }
    /// 瑞典語: the same pages as 華語, its own dictionary (sv.json, Folkets lexikon), each word in its morphemes.
    /// Also 英語 (the same pages: words in letters); isEn tells it apart
    static var isSv: Bool { current == 5 || current == 6 }
    /// 英語: its own dictionary (en.json, ECDICT), read in IPA (British and American)
    static var isEn: Bool { current == 6 }
    /// 粵語 and 客語: no HSK / TOCFL lists (the words come in groups of how common they are)
    static var ownGroups: Bool { current >= 2 }
    static let names = ["台語", "華語", "粵語", "客語", "日語", "瑞典語", "英語"]
    /// 華語 reading: 0 = 拼音, 1 = 注音 (粵語, its own setting: 0 = 粵拼, 1 = 耶魯; 客語: 0 = 拼音, 1 = 注音)
    static var romKey: String { isEn ? enRomKey : isSv ? svRomKey : (isJa ? jaRomKey : (isYue ? yueRomKey : (isHak ? hakRomKey : "zhRom"))) }
    /// 瑞典語: 0 = the morphemes under the word (be-tal-a), 1 = not
    static let svRomKey = "svRom"
    /// 英語: 0 = the British and the American reading, 1 = American, 2 = British, 3 = none
    static let enRomKey = "enRom"
    /// 英語's meanings: which are shown (英文, 中文, 瑞典文), at least one
    static let enShowEnKey = "enShowEn", enShowZhKey = "enShowZh", enShowSvKey = "enShowSv"
    static var enShow: (en: Bool, zh: Bool, sv: Bool) {
        let d = UserDefaults.standard
        let en = d.object(forKey: enShowEnKey) as? Bool ?? true, zh = d.object(forKey: enShowZhKey) as? Bool ?? true
        let sv = d.object(forKey: enShowSvKey) as? Bool ?? false
        return (en || (!zh && !sv), zh, sv)
    }
    /// 英語's word lists: 0 how common (groups of 500), 1 Collins (★★★★★ … ★), 2 the exams (中考 … GRE)
    static let enListKey = "enList"
    static let enExamNames = ["", "中考", "高考", "CET-4", "CET-6", "考研", "TOEFL／IELTS", "GRE"]
    /// 日語: 0 = rōmaji, 1 = かな (the first time: かな)
    static let jaRomKey = "jaRom"
    static let yueRomKey = "yueRom"
    static let hakRomKey = "hakRom"
    static var zhRom: Int { UserDefaults.standard.integer(forKey: romKey) }
    /// 華語 reading of: 0 = 臺灣, 1 = 大陸 (客語: the accent, 0 四縣 … 5 南四縣)
    static var placeKey: String { isEn ? "enPlace" : isSv ? "svPlace" : (isJa ? "jaPlace" : (isHak ? hakPlaceKey : "zhPlace")) }
    static let hakPlaceKey = "hakPlace"
    static var zhPlace: Int { UserDefaults.standard.integer(forKey: placeKey) }
    /// 客語: the accent chosen
    static var hakAccent: Int { min(max(UserDefaults.standard.integer(forKey: hakPlaceKey), 0), hakAccents.count - 1) }
    static let hakAccents = ["四縣", "海陸", "大埔", "饒平", "詔安", "南四縣"]
    static var romNames: [String] { isEn ? ["英式＋美式", "美式", "英式", "不顯示"] : isSv ? ["詞素", "不顯示"] : (isJa ? ["羅馬字", "假名"] : (isYue ? ["粵拼", "耶魯"] : ["拼音", "注音"])) }
    /// HSK 3.0 levels (7 = 7–9)
    static func hskName(_ l: Int) -> String { l >= 7 ? "HSK 7–9" : "HSK \(l)" }
    /// the word list the 華語 cards follow: 0 = HSK 3.0, 1 = TOCFL
    /// (英語 has its own: 0 常用度, 1 Collins, 2 考試)
    static var listKey: String { isEn ? enListKey : "zhList" }
    static var zhList: Int { UserDefaults.standard.integer(forKey: listKey) }
    static var listNames: [String] { isEn ? ["常用度", "Collins", "考試"] : ["HSK", "TOCFL"] }
    static let tocflNames = ["", "準備一級", "準備二級", "入門級", "基礎級", "進階級", "高階級", "流利級"]
    static func tocflName(_ l: Int) -> String { l > 0 && l < tocflNames.count ? tocflNames[l] : "" }
    /// (en: an 英語 word's level, whatever language the dictionary is on)
    static func levelName(_ list: Int, _ l: Int, en: Bool = false) -> String {
        if en || isEn {
            if list == 0 { return "常用詞 \((l - 1) * yueGroup + 1)–\(l * yueGroup)" }
            if list == 2 { return l > 0 && l < enExamNames.count ? enExamNames[l] : "" }
            return l >= 1 && l <= 5 ? "Collins " + String(repeating: "★", count: 6 - l) : ""
        }
        if ownGroups { return "常用詞 \((l - 1) * yueGroup + 1)–\(l * yueGroup)" }
        return list == 1 ? "TOCFL " + tocflName(l) : hskName(l)
    }
    /// 粵語: the words and characters come in groups of how common they are (no official lists)
    static let yueGroup = 500
    static func yueCharLevelName(_ l: Int) -> String { "常用字 \((l - 1) * yueGroup + 1)–\(l * yueGroup)" }
    static var placeNames: [String] { isEn ? ["English"] : isSv ? ["Svenska"] : (isJa ? ["日本語"] : (isHak ? hakAccents : zhPlaceNames)) }
    /// 華語's readings: 國語 (臺灣), 普通話 (大陸), 四川話 (成都, from Wiktionary; a word without one: 普通話's)
    static let zhPlaceNames = ["國語", "普通話", "四川話"]

    /// a 華語 or 粵語 word's key: "漢字\t注音", "漢字\t粵jyut6 ping3" (台語 keys have syllable codes in letters
    /// after the tab)
    static func isZhKey(_ k: String) -> Bool {
        guard let t = k.firstIndex(of: "\t"), let s = k[k.index(after: t)...].unicodeScalars.first else { return false }
        return (0x3100...0x312F).contains(s.value) || (0x31A0...0x31BF).contains(s.value) || s == "˙" || s == "字" || s == "粵" || s == "客" || s == "日" || s == "瑞" || s == "英"
    }
    /// a 粵語 word's or character's key ("漢字\t粵…")
    static func isYueKey(_ k: String) -> Bool {
        guard let t = k.firstIndex(of: "\t") else { return false }
        return k[k.index(after: t)...].hasPrefix("粵")
    }
    /// a 客語 word's or character's key ("漢字\t客…")
    static func isHakKey(_ k: String) -> Bool {
        guard let t = k.firstIndex(of: "\t") else { return false }
        return k[k.index(after: t)...].hasPrefix("客")
    }
    /// a 日語 word's or kanji's key ("食べる\t日たべる", "食\t日字")
    static func isJaKey(_ k: String) -> Bool {
        guard let t = k.firstIndex(of: "\t") else { return false }
        return k[k.index(after: t)...].hasPrefix("日")
    }
    /// a 瑞典語 word's key ("läsa\t瑞vb")
    static func isSvKey(_ k: String) -> Bool {
        guard let t = k.firstIndex(of: "\t") else { return false }
        return k[k.index(after: t)...].hasPrefix("瑞")
    }
    /// a 英語 word's key ("run\t英")
    static func isEnKey(_ k: String) -> Bool {
        guard let t = k.firstIndex(of: "\t") else { return false }
        return k[k.index(after: t)...].hasPrefix("英")
    }
    /// which language a key is of: 0 台語, 1 華語, 2 粵語, 3 客語, 4 日語, 5 瑞典語, 6 英語
    static func kind(_ k: String) -> Int { isYueKey(k) ? 2 : (isHakKey(k) ? 3 : (isJaKey(k) ? 4 : (isSvKey(k) ? 5 : (isEnKey(k) ? 6 : (isZhKey(k) ? 1 : 0))))) }
    /// a character card's key: "好\t字" (粵語: "好\t粵字", 客語: "好\t客字", 日語: "食\t日字")
    static func charKey(_ ch: String, yue: Bool = isYue, hak: Bool = isHak, ja: Bool = isJa) -> String {
        ch + (ja ? "\t日字" : (yue ? "\t粵字" : (hak ? "\t客字" : "\t字")))
    }
    /// the character of a character card's key (nil = a word)
    static func charOf(_ k: String) -> String? {
        if k.hasSuffix("\t粵字") || k.hasSuffix("\t客字") || k.hasSuffix("\t日字") { return String(k.dropLast(3)) }
        return k.hasSuffix("\t字") ? String(k.dropLast(2)) : nil
    }
    /// the 新詞 topics of the character cards: 100 + level, 108 = more characters
    static let charTopicBase = 100
    static let moreChars = 108
    /// 台語: the most common words, 500 a group (1000 + group), and the most common characters (2000 + group)
    static let freqWordBase = 1000
    static let freqCharBase = 2000
    static let freqSize = 500
    static func isFreqTopic(_ t: Int) -> Bool { t >= freqWordBase }
    static func freqName(_ t: Int, count: Int) -> String {
        let g = t >= freqCharBase ? t - freqCharBase : t - freqWordBase
        return (t >= freqCharBase ? "常用字 " : "常用詞 ") + "\(g * freqSize + 1)–\(g * freqSize + count)"
    }
}

// MARK: - 注音 → 拼音

enum Zhuyin {
    private static let initials: [Character: String] = [
        "ㄅ": "b", "ㄆ": "p", "ㄇ": "m", "ㄈ": "f", "ㄉ": "d", "ㄊ": "t", "ㄋ": "n", "ㄌ": "l", "ㄍ": "g", "ㄎ": "k",
        "ㄏ": "h", "ㄐ": "j", "ㄑ": "q", "ㄒ": "x", "ㄓ": "zh", "ㄔ": "ch", "ㄕ": "sh", "ㄖ": "r", "ㄗ": "z", "ㄘ": "c", "ㄙ": "s"]
    private static let finals: [String: String] = [
        "": "", "ㄚ": "a", "ㄛ": "o", "ㄜ": "e", "ㄝ": "ê", "ㄞ": "ai", "ㄟ": "ei", "ㄠ": "ao", "ㄡ": "ou",
        "ㄢ": "an", "ㄣ": "en", "ㄤ": "ang", "ㄥ": "eng", "ㄦ": "er",
        "ㄧ": "i", "ㄧㄚ": "ia", "ㄧㄛ": "io", "ㄧㄝ": "ie", "ㄧㄞ": "iai", "ㄧㄠ": "iao", "ㄧㄡ": "iu",
        "ㄧㄢ": "ian", "ㄧㄣ": "in", "ㄧㄤ": "iang", "ㄧㄥ": "ing",
        "ㄨ": "u", "ㄨㄚ": "ua", "ㄨㄛ": "uo", "ㄨㄞ": "uai", "ㄨㄟ": "ui", "ㄨㄢ": "uan", "ㄨㄣ": "un",
        "ㄨㄤ": "uang", "ㄨㄥ": "ong",
        "ㄩ": "ü", "ㄩㄝ": "üe", "ㄩㄢ": "üan", "ㄩㄣ": "ün", "ㄩㄥ": "iong"]
    private static let alone: [String: String] = [
        "i": "yi", "ia": "ya", "io": "yo", "ie": "ye", "iai": "yai", "iao": "yao", "iu": "you", "ian": "yan",
        "in": "yin", "iang": "yang", "ing": "ying", "u": "wu", "ua": "wa", "uo": "wo", "uai": "wai",
        "ui": "wei", "uan": "wan", "un": "wen", "uang": "wang", "ong": "weng", "ü": "yu", "üe": "yue",
        "üan": "yuan", "ün": "yun", "iong": "yong"]
    private static let marks: [Character: [String]] = [
        "a": ["ā", "á", "ǎ", "à"], "e": ["ē", "é", "ě", "è"], "i": ["ī", "í", "ǐ", "ì"], "o": ["ō", "ó", "ǒ", "ò"],
        "u": ["ū", "ú", "ǔ", "ù"], "ü": ["ǖ", "ǘ", "ǚ", "ǜ"], "ê": ["ê̄", "ế", "ê̌", "ề"]]
    private static var cache: [String: String] = [:]
    private static let lock = NSLock()

    /// a 客語 syllable: letters, the tone category (a superscript digit) and the accent (a subscript digit): "bau¹₀"
    static func isHak(_ s: String) -> Bool {
        guard let l = s.unicodeScalars.last else { return false }
        return (0x2080...0x2089).contains(l.value)
    }
    private static let superDigits: [Unicode.Scalar: Int] = ["⁰": 0, "¹": 1, "²": 2, "³": 3, "⁴": 4, "⁵": 5, "⁶": 6, "⁷": 7, "⁸": 8, "⁹": 9]
    /// a 客語 syllable's parts: letters, tone category (1 陰平 2 上聲 3 去聲 4 陰入 5 陽平 7 陽去 8 陽入), accent
    static func hakParts(_ s: String) -> (letters: String, tone: Int, accent: Int) {
        let u = Array(s.unicodeScalars)
        guard u.count >= 3, isHak(s) else { return (s, 0, 0) }
        let acc = Int(u[u.count - 1].value - 0x2080)
        let t = superDigits[u[u.count - 2]] ?? 0
        var l = String.UnicodeScalarView(); l.append(contentsOf: u[..<(u.count - 2)])
        return (String(l), t, acc)
    }
    private static let superOf = ["⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"]

    /// a 粵語 syllable (Jyutping: letters and a tone number, "goi1")
    static func isJyut(_ s: String) -> Bool {
        guard let f = s.unicodeScalars.first, let l = s.unicodeScalars.last else { return false }
        return f.isASCII && f.properties.isLowercase && ("1"..."6").contains(Character(l))
    }

    /// the tone of a syllable: 1–4, 0 = light tone (˙); 粵語 1–6
    static func tone(_ s: String) -> Int {
        if isHak(s) { return hakParts(s).tone }
        if isJyut(s), let d = s.last?.wholeNumberValue { return d }
        if s.hasPrefix("˙") || s.hasSuffix("˙") { return 0 }
        switch s.last {
        case "ˊ": return 2
        case "ˇ": return 3
        case "ˋ": return 4
        default: return 1
        }
    }

    /// the letters without the tone mark
    static func bare(_ s: String) -> String {
        if isHak(s) { return hakParts(s).letters }
        return isJyut(s) ? String(s.dropLast()) : s.filter { !"ˊˇˋ˙".contains($0) }
    }

    /// the syllable with another tone
    static func withTone(_ s: String, _ t: Int) -> String {
        if isHak(s) { let p = hakParts(s); return p.letters + superOf[min(max(t, 0), 9)] + String(UnicodeScalar(0x2080 + UInt32(p.accent))!) }
        if isJyut(s) { return String(s.dropLast()) + String(t) }
        let b = bare(s)
        switch t {
        case 0: return "˙" + b
        case 2: return b + "ˊ"
        case 3: return b + "ˇ"
        case 4: return b + "ˋ"
        default: return b
        }
    }

    /// a 四川話 syllable as it's shown: a mark on the vowel for how the tone sounds ("ce1" → "cē"):
    /// 1 high level ā, 2 low falling a̱ (a line under it), 3 high falling à, 4 low dipping ǎ, 5 (入聲) like 2
    static func sichuan(_ s0: String) -> String {
        let s = sichuanV(s0)
        guard let d = s.last?.wholeNumberValue else { return s }
        let letters = Array(String(s.dropLast()))
        let mark: String
        switch d {
        case 1: mark = "\u{0304}"
        case 2, 5: mark = "\u{0331}"
        case 3: mark = "\u{0300}"
        case 4: mark = "\u{030C}"
        default: return String(letters)
        }
        // where the mark goes, as in 拼音: a, e (ê), o in ou, else the last vowel (no vowel: the first letter, ng̀)
        var v: Int?
        if let i = letters.firstIndex(of: "a") { v = i }
        else if let i = letters.firstIndex(where: { $0 == "e" || $0 == "ê" }) { v = i }
        else if let i = letters.firstIndex(of: "o"), i + 1 < letters.count, letters[i + 1] == "u" { v = i }
        else { v = letters.lastIndex { "iouüv".contains($0) } }
        let i = v ?? 0
        guard i < letters.count else { return String(letters) }
        let out = String(letters[...i]) + mark + String(letters[(i + 1)...])
        return out.precomposedStringWithCanonicalMapping
    }

    /// 四川話: an initial w before u, e or o is v (wu → vu, wo → vo, wei → vei); wa, wai, wan… stay
    static func sichuanV(_ s: String) -> String {
        let c = Array(s)
        guard c.count >= 2, c[0] == "w" || c[0] == "W", "ueo".contains(c[1]) else { return s }
        return (c[0] == "W" ? "V" : "v") + String(c.dropFirst())
    }

    /// a 四川話 syllable in 注音 ("ce1" → "ㄘㆤ"): as 國語's, with 台語's and 客語's letters for the sounds 國語
    /// doesn't have: ng- ㄫ, ni- ㄬ (nia, niao, niu…), v- ㄪ, r- ㆡ; a final e ㆤ (ie ㄧㆤ, ue ㄩㆤ); ou ㄜㄨ (iu: ㄧㄜㄨ).
    /// The tones: 1 none, 2 ˨˩ (and 5, the 入聲 that 成都 reads like 2), 3 ˋ, 4 ˇ
    static func sichuanZhuyin(_ s0: String) -> String {
        let s = sichuanV(s0)
        guard let d = s.last?.wholeNumberValue else { return s }
        var x = String(s.dropLast()).lowercased()
        // (y- and w- spellings: their vowels)
        if x.hasPrefix("yu") { x = "ü" + x.dropFirst(2) }
        else if x.hasPrefix("yi") { x = "i" + x.dropFirst(2) }
        else if x.hasPrefix("y") { x = "i" + x.dropFirst(1) }
        else if x.hasPrefix("wu") { x = "u" + x.dropFirst(2) }
        else if x.hasPrefix("w") { x = "u" + x.dropFirst(1) }
        let inits: [(String, String)] = [("zh", "ㄓ"), ("ch", "ㄔ"), ("sh", "ㄕ"), ("ng", "ㄫ"), ("nh", "ㄬ"), ("ny", "ㄬ"),
                                         ("b", "ㄅ"), ("p", "ㄆ"), ("m", "ㄇ"), ("f", "ㄈ"), ("v", "ㄪ"), ("d", "ㄉ"), ("t", "ㄊ"),
                                         ("n", "ㄋ"), ("l", "ㄌ"), ("g", "ㄍ"), ("k", "ㄎ"), ("h", "ㄏ"), ("j", "ㄐ"), ("q", "ㄑ"),
                                         ("x", "ㄒ"), ("z", "ㄗ"), ("c", "ㄘ"), ("s", "ㄙ"), ("r", "ㆡ")]
        var ini = "", zi = "", rest = x
        for (l, z) in inits where x.hasPrefix(l) {
            // (m, n, ng on their own: the syllable is just that sound)
            ini = l; zi = z; rest = String(x.dropFirst(l.count)); break
        }
        if rest.hasPrefix("v") { rest = "ü" + rest.dropFirst() }
        // ni-: ㄬ (ȵ)
        if ini == "n" && (rest.hasPrefix("i") || rest.hasPrefix("ü")) { zi = "ㄬ" }
        if (ini == "nh" || ini == "ny") && !(rest.hasPrefix("i") || rest.hasPrefix("ü")) { rest = "i" + rest }
        // ju, qu, xu: ü
        if ["j", "q", "x"].contains(ini) && rest.hasPrefix("u") { rest = "ü" + rest.dropFirst() }
        let finals: [String: String] = [
            "": "", "a": "ㄚ", "o": "ㄛ", "e": "ㆤ", "ê": "ㆤ", "er": "ㄦ", "ai": "ㄞ", "ei": "ㄟ", "ao": "ㄠ", "ou": "ㄜㄨ",
            "an": "ㄢ", "en": "ㄣ", "ang": "ㄤ", "eng": "ㄥ", "ong": "ㄨㄥ", "ung": "ㄨㄥ",
            "i": "ㄧ", "ia": "ㄧㄚ", "io": "ㄧㄛ", "ie": "ㄧㆤ", "iai": "ㄧㄞ", "iao": "ㄧㄠ", "iu": "ㄧㄜㄨ", "iou": "ㄧㄜㄨ",
            "ian": "ㄧㄢ", "in": "ㄧㄣ", "iang": "ㄧㄤ", "ing": "ㄧㄥ", "iong": "ㄩㄥ", "iung": "ㄩㄥ",
            "u": "ㄨ", "ua": "ㄨㄚ", "uo": "ㄨㄛ", "ue": "ㄨㆤ", "uai": "ㄨㄞ", "ui": "ㄨㄟ", "uei": "ㄨㄟ", "uan": "ㄨㄢ",
            "un": "ㄨㄣ", "uen": "ㄨㄣ", "uang": "ㄨㄤ",
            "ü": "ㄩ", "üe": "ㄩㆤ", "üo": "ㄩㄛ", "üan": "ㄩㄢ", "ün": "ㄩㄣ"]
        var f: String
        if rest == "i" && ["z", "c", "s", "zh", "ch", "sh", "r"].contains(ini) { f = "" }    // (zi, ci, si: the initial alone)
        else if let m = finals[rest] { f = m }
        else { return sichuan(s) }
        if ini.isEmpty && f.isEmpty { return sichuan(s) }
        let mark = d == 2 || d == 5 ? "˨˩" : (d == 3 ? "ˋ" : (d == 4 ? "ˇ" : ""))
        return zi + f + mark
    }

    /// one 注音 syllable in 拼音 with its tone mark ("" when it can't be spelled); a 粵語 syllable stays as it is
    static func pinyin(_ s: String) -> String {
        if isJyut(s) || isHak(s) { return s }
        lock.lock(); if let c = cache[s] { lock.unlock(); return c }; lock.unlock()
        let r = spell(s)
        lock.lock(); cache[s] = r; lock.unlock()
        return r
    }

    private static func spell(_ s0: String) -> String {
        let t = tone(s0)
        var s = bare(s0)
        guard !s.isEmpty else { return "" }
        var er = false
        if s.count > 1, s.hasSuffix("ㄦ") { er = true; s.removeLast() }
        let ini = s.first.flatMap { initials[$0] } ?? ""
        let rest = ini.isEmpty ? s : String(s.dropFirst())
        guard var f = finals[rest] else { return s0 }
        var p: String
        if !ini.isEmpty {
            if f.isEmpty {
                guard ["zh", "ch", "sh", "r", "z", "c", "s"].contains(ini) else { return s0 }
                f = "i"
            }
            if ["j", "q", "x"].contains(ini) { f = f.replacingOccurrences(of: "ü", with: "u") }
            p = ini + f
        } else {
            p = alone[f] ?? f
        }
        if er { p += "r" }
        guard (1...4).contains(t) else { return p }
        // where the tone mark goes: a, e (ê), o in ou, else the last vowel
        let chars = Array(p)
        var v: Int?
        if let i = chars.firstIndex(of: "a") { v = i }
        else if let i = chars.firstIndex(of: "e") { v = i }
        else if let i = chars.firstIndex(of: "ê") { v = i }
        else if let i = chars.firstIndex(of: "o"), i + 1 < chars.count, chars[i + 1] == "u" { v = i }
        else { v = chars.lastIndex { "iouü".contains($0) } }
        guard let i = v, let m = marks[chars[i]] else { return p }
        return String(chars[..<i]) + m[t - 1] + String(chars[(i + 1)...])
    }

    /// a word's syllables as one word: chīfàn, Xī'ān
    static func joinPinyin(_ sy: [String]) -> String {
        var s = ""
        for p in sy where !p.isEmpty {
            if !s.isEmpty, let f = p.first, "aāáǎàoōóǒòeēéěèê".contains(f) { s += "'" }
            s += p
        }
        return s
    }

    private static var plainCache: [String: String] = [:]
    /// one 注音 syllable as 拼音 letters without tone, for searching ("ㄔ" → "chi", "ㄌㄩˋ" → "lv")
    static func plainSyllable(_ s: String) -> String {
        if isHak(s) { return hakParts(s).letters }
        if isJyut(s) { return String(s.dropLast()) }
        let b = bare(s)
        lock.lock(); if let c = plainCache[b] { lock.unlock(); return c }; lock.unlock()
        let r = plain(pinyin(b))
        lock.lock(); plainCache[b] = r; lock.unlock()
        return r
    }

    /// 拼音 without tone marks, for searching: ü → v
    static func plain(_ s: String) -> String {
        // (ü with a tone mark is a letter of its own, ǜ: v too. It was read as a plain u, so 綠 lǜ was "lu" and "lv"
        // found only lüè's "lve")
        var a = s.lowercased().replacingOccurrences(of: "u:", with: "v")
        for u in ["ü", "ǖ", "ǘ", "ǚ", "ǜ"] { a = a.replacingOccurrences(of: u, with: "v") }
        return a.applyingTransform(.stripDiacritics, reverse: false)?.filter { $0.isLetter || $0.isNumber } ?? a
    }

    /// the colour of a 華語 tone (the 台語 colours: 1 red, 2 like 台語 5, 3 blue, 4 like 台語 2, light grey)
    static func color(_ t: Int, _ sys: Int, yue: Bool = Lang.isYue, hak: Bool = Lang.isHak) -> Color? {
        guard sys != 0 else { return nil }
        // 客語: its tone categories (陰平 1, 上聲 2, 去聲 3, 陰入 4, 陽平 5, 陽去 7, 陽入 8), in the colours picked for 客語
        if hak { return ToneColors.hakColor(t) }
        // 粵語: tones 1–6 (in the colours picked for 粵語)
        if yue { return (1...6).contains(t) ? ToneColors.yueColor(t) : nil }
        switch t {
        case 0...4: return ToneColors.zhColor(t)       // the colours picked in 設定 (red, green, blue, purple, grey)
        default: return nil
        }
    }

    static func isHan(_ u: Unicode.Scalar) -> Bool {
        let v = u.value
        return (0x3400...0x9FFF).contains(v) || (0x20000...0x3FFFF).contains(v) || (0xF900...0xFAFF).contains(v)
    }
}

// MARK: - 簡體

/// 設定 → 字形: 華語 and 粵語 shown in 簡體字. The keys and the data stay 正體; what's shown is changed, character by
/// character, with the pairs the dictionaries give (後→后, 開→开…).
enum Simp {
    static let key = "simplified"
    static var on: Bool { Lang.isZh && !Lang.isHak && UserDefaults.standard.bool(forKey: key) }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var table: [Character: Character] = [:]

    /// every word of a dictionary with its 簡體 (the same when it has none). A character is made 簡體 only when most
    /// words change it, and to what most of them change it to: a word whose 簡體 is another way of writing it (瞳人 →
    /// 瞳仁, 菜子 → 菜籽) made every 人 仁 and every 子 籽
    static func learn(_ pairs: [(String, String)]) {
        var changed: [Character: [Character: Int]] = [:]
        var kept: [Character: Int] = [:]
        for (h, a) in pairs where h.count == a.count {
            for (x, y) in zip(h, a) {
                if x != y { changed[x, default: [:]][y, default: 0] += 1 } else { kept[x, default: 0] += 1 }
            }
        }
        var t: [Character: Character] = [:]
        var b: [Character: (Character, Int)] = [:]
        for (x, m) in changed {
            guard let best = m.max(by: { $0.value < $1.value }), best.value > kept[x, default: 0] else { continue }
            t[x] = best.key
            // (back to 正體 only when the 簡體 character isn't a 正體 one of its own in more words: 法 stays 法, not
            // 灋, though 灋's 簡體 is 法)
            guard best.value > kept[best.key, default: 0] else { continue }
            if b[best.key].map({ best.value > $0.1 }) ?? true { b[best.key] = (x, best.value) }
        }
        lock.lock()
        table.merge(t) { old, _ in old }
        for (s, v) in b where backVotes[s] == nil { backVotes[s] = v.0 }
        for (c, n) in kept { keptCount[c, default: 0] += n }
        back = [:]
        lock.unlock()
    }
    nonisolated(unsafe) private static var backVotes: [Character: Character] = [:]
    /// how many words have each character unchanged (a 正體 character of its own)
    nonisolated(unsafe) private static var keptCount: [Character: Int] = [:]
    /// whether there are pairs to go back to 正體 with
    static var canReverse: Bool { lock.lock(); defer { lock.unlock() }; return !backVotes.isEmpty || !table.isEmpty }

    /// a 簡體 character's 正體 one (the one most words have)
    static func reverse(_ c: Character) -> Character? {
        lock.lock(); defer { lock.unlock() }
        if back.isEmpty { back = backVotes; for (t, s) in table where back[s] == nil && keptCount[s, default: 0] == 0 { back[s] = t } }
        return back[c]
    }
    nonisolated(unsafe) private static var back: [Character: Character] = [:]

    /// in 簡體 (when that's chosen)
    static func show(_ s: String) -> String { on && !Lang.isJa ? convert(s) : s }
    static func convert(_ s: String) -> String {
        lock.lock(); defer { lock.unlock() }
        guard !table.isEmpty else { return s }
        return String(s.map { table[$0] ?? $0 })
    }
}

// MARK: - 粵拼 → 耶魯

enum Yale {
    private static let marks: [Int: String] = [1: "\u{0304}", 2: "\u{0301}", 3: "", 4: "\u{0300}", 5: "\u{0301}", 6: ""]
    private static let initials = ["gw", "kw", "ng", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "w", "z", "c", "s", "j"]

    /// one Jyutping syllable in Yale with tone marks: goi1 → gōi, m4 → m̀h, sik6 → sihk, zyu1 → jyū
    static func of(_ s: String) -> String {
        guard Zhuyin.isJyut(s), let t = s.last?.wholeNumberValue else { return s }
        let b = String(s.dropLast())
        var ini = initials.first { b.hasPrefix($0) && b.count > $0.count } ?? ""
        var fin = String(b.dropFirst(ini.count))
        ini = ["z": "j", "c": "ch", "j": "y"][ini] ?? ini
        if ini == "y" && fin.hasPrefix("yu") { ini = "" }
        if fin == "aa" { fin = "a" }
        if fin.hasPrefix("eo") || fin.hasPrefix("oe") { fin = "eu" + String(fin.dropFirst(2)) }
        let nasal = ini.isEmpty && (fin == "m" || fin == "ng")
        let syl = Array(ini + fin)
        let v = nasal ? 0 : (syl.firstIndex { "aeiou".contains($0) } ?? ini.count)
        var out = String(syl[...v]) + (marks[t] ?? "")
        var rest = String(syl[(v + 1)...])
        if t >= 4 {
            // the h after the vowels (before the final consonant)
            let vowels = String(rest.prefix { "aeiouy".contains($0) })
            if nasal { out += rest + "h"; rest = "" } else { out += vowels + "h"; rest = String(rest.dropFirst(vowels.count)) }
        }
        return (out + rest).precomposedStringWithCanonicalMapping
    }
}

// MARK: - the 華語 dictionary

struct ZhEx: Codable {
    let h: String           // the sentence
    let src: String         // where it's from (old books), or a note
    let code: String        // its reading, word by word (see build_mandarin.py)
    /// 華語: a quotation from an old book (where it's from names the book: 《紅樓夢．第三回》, 唐．李白〈靜夜思〉)
    var isQuote: Bool { src.contains("《") || src.contains("〈") || src.contains("‧") || src.contains("•") }
}

struct ZhSense {
    let n: Int
    /// as kept: its word class first, between two \u{1}, when it has one ("\u{1}名詞\u{1}…"; the quick copy keeps it
    /// so, with no change to its format)
    let raw: String
    let ex: [ZhEx]

    init(n: Int, text: String, ex: [ZhEx]) { self.n = n; self.raw = text; self.ex = ex }
    init(n: Int, text: String, pos: String, ex: [ZhEx]) {
        self.init(n: n, text: pos.isEmpty ? text : "\u{1}" + pos + "\u{1}" + text, ex: ex)
    }

    /// the meaning (its word class taken off)
    var text: String { Self.strip(raw) }
    /// its word class (名詞, 動詞…; "" when the dictionary doesn't say)
    var pos: String {
        guard raw.hasPrefix("\u{1}"), let e = raw.dropFirst().firstIndex(of: "\u{1}") else { return "" }
        return String(raw[raw.index(after: raw.startIndex)..<e])
    }
    static func strip(_ t: String) -> String {
        guard t.hasPrefix("\u{1}"), let e = t.dropFirst().firstIndex(of: "\u{1}") else { return t }
        return String(t[t.index(after: e)...])
    }
}

/// 英語: ECDICT writes a meaning's word class in front of it ("n. 呼叫", "vt. 召集", "[醫] 發作"): taken off, and shown as a
/// tag like the other dictionaries' 詞類
enum EnClass {
    private static let names: [String: String] = [
        "n": "名詞", "v": "動詞", "vt": "及物動詞", "vi": "不及物動詞", "adj": "形容詞", "a": "形容詞", "adv": "副詞", "ad": "副詞",
        "prep": "介詞", "conj": "連詞", "pron": "代名詞", "interj": "感嘆詞", "int": "感嘆詞", "num": "數詞", "art": "冠詞",
        "aux": "助動詞", "abbr": "縮寫", "pref": "前綴", "suf": "後綴", "pl": "名詞"]
    /// (a line of a field's own words: "[計] 調用")
    private static let fields: [String: String] = [
        "計": "電腦", "醫": "醫學", "法": "法律", "化": "化學", "經": "經濟", "機": "機械", "電": "電學", "建": "建築", "域": "網域"]

    static func split(_ t: String) -> (pos: String, text: String) {
        if t.hasPrefix("["), let e = t.firstIndex(of: "]") {
            let f = String(t[t.index(after: t.startIndex)..<e])
            let rest = t[t.index(after: e)...].trimmingCharacters(in: .whitespaces)
            if !f.isEmpty, f.count <= 4, !rest.isEmpty { return (fields[f] ?? f, rest) }
            return ("", t)
        }
        guard let d = t.prefix(7).firstIndex(of: "."), let c = names[String(t[..<d])] else { return ("", t) }
        let rest = t[t.index(after: d)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? ("", t) : (c, rest)
    }
    static func tagged(_ s: ZhSense) -> ZhSense {
        guard !s.raw.hasPrefix("\u{1}") else { return s }
        let x = split(s.raw)
        return x.pos.isEmpty ? s : ZhSense(n: s.n, text: x.text, pos: x.pos, ex: s.ex)
    }
}

extension ZhEntry {
    /// the meanings in the order they're shown, with the numbers shown. 華語: those with a word class first (`n`, the
    /// meaning's own number, stays what 收藏 keeps); a word on the lists has a class for each meaning (ZhPos): as they are
    var shownSenses: [(no: Int, s: ZhSense)] {
        let ss = senses
        guard Lang.kind(k) == 1, pos.isEmpty else { return ss.map { (no: $0.n, s: $0) } }
        let tagged = ss.filter { !$0.pos.isEmpty }
        guard !tagged.isEmpty, tagged.count < ss.count else { return ss.map { (no: $0.n, s: $0) } }
        return (tagged + ss.filter { $0.pos.isEmpty }).enumerated().map { (no: $0.offset + 1, s: $0.element) }
    }
    /// the number a meaning is shown with
    func shownNumber(_ n: Int) -> Int { shownSenses.first { $0.s.n == n }?.no ?? n }
    /// 英語: the Chinese meanings, a line for each word class
    var enZhLines: [(pos: String, text: String)] { jp.map { EnClass.split($0) } }

    /// 英語's own fields (en.json): g the group of how common, x Collins, y the exam, sw the Swedish, ox Oxford 3000
    /// (marked as from 《重編國語辭典修訂本》)
    func fromMoe(_ yes: Bool) -> ZhEntry {
        guard yes else { return self }
        var o = self
        o.moe = true
        return o
    }

    func withEnglish(_ e: [String: Any]) -> ZhEntry {
        guard Lang.isEnKey(k) else { return self }
        var o = self
        o.hsk = e["g"] as? Int ?? 0
        o.tocfl = e["x"] as? Int ?? 0
        o.exam = e["y"] as? Int ?? 0
        o.sw = e["sw"] as? [String] ?? []
        o.oxford = (e["ox"] as? Int ?? 0) == 1
        o.rank = e["r"] as? Int ?? 0
        return o
    }
}

struct ZhEntry {
    let k: String
    let h: String
    var tw: [String]        // 注音 syllables, one per 漢字 ("-" = 兒 sharing the syllable before)
    let lu: [String]?       // 大陸 reading, where it differs
    /// 四川話 (成都): 四川話拼音 with the tone as a number ("ce1"), from Wiktionary (zh_sc.json); nil = none
    var sc: [String]? = nil
    /// where the 四川話 reading is from: 0 Wiktionary, 1 guessed (put together from how each character is read in
    /// other words), 2 predicted (from the regular sound changes from 普通話)
    var scKind = 0
    let spec: Int           // 1 臺灣特有, 2 大陸特有
    let alt: String?        // 簡化字
    /// the meanings, when they're in memory (a dictionary read from its SQLite copy keeps them there instead, and
    /// `senses` reads them when they're needed)
    var sensesMem: [ZhSense]
    var en: String? = nil   // English (CC-CEDICT)
    var hsk = 0             // HSK 3.0 level (1–6, 7 = 7–9), 0 = not on the list
    var tocfl = 0           // TOCFL level (1 準備一級 … 7 流利級), 0 = not on the list
    /// 英語: hsk is the group of how common (500 a group), tocfl the Collins level (1 ★★★★★ … 5 ★), exam the first
    /// exam list it's on (1 中考 … 7 GRE)
    var exam = 0
    /// the level on a word list (0 HSK, 1 TOCFL; 英語: 0 常用度, 1 Collins, 2 考試)
    func level(_ list: Int) -> Int { list == 2 ? exam : (list == 1 ? tocfl : hsk) }
    /// 英語: the Swedish words, on the Oxford 3000, how common (its rank; 0 not known)
    var sw: [String] = []
    var oxford = false
    var rank = 0
    var extra = false       // an HSK word the dictionary doesn't have (added, with the English meaning)
    /// a word the 兩岸 dictionary doesn't have, from 教育部《重編國語辭典修訂本》 (zh.json "q": 2)
    var moe = false
    var pos: [String] = []  // 詞類 (from the HSK / TOCFL lists), in the 台語 dictionary's names
    var syn: [String] = []  // 近義詞 (教育部《重編國語辭典修訂本》)
    var ant: [String] = []  // 反義詞
    /// 粵語: the 華語 words with the same meaning (Wiktionary's dialect tables)
    var eq: [String] = []
    /// 粵語: a recording of the word (Wikimedia Commons), when there is one
    var audio: String? = nil
    /// 客語: the reading in each accent (0 四縣 … 5 南四縣; nil = that accent doesn't have the word); `tw` is the one
    /// of the accent chosen
    var acc: [[String]?]? = nil
    /// 客語: the accents that say it with another word (accent → word)
    var otherWords: [Int: String] = [:]
    /// 客語: the accent chosen doesn't have the word; its reading (`tw`) was put together from how that accent reads
    /// each of its characters
    var hakGuess = false
    /// 日語: JMdict's codes (v1, v5r, adj-i…; "*uk" for notes), for 活用
    var jp: [String] = []
    /// a word you added yourself (詞典 → 自訂), not from the dictionary
    var own = false
    /// … the language its meaning is written in (OwnMeaning; -1: no meaning)
    var ownIn = -1
    /// (read from the dictionary's SQLite copy: where its meanings are, how many, and whether they're all 參見)
    var sql: ZhSQL? = nil
    var row: Int32 = -1
    var nSenses = 0
    var seeOnly = false
    /// (read from the quick copy: its meanings stay in the file, read when they're needed; where they are in it)
    var lazySrc: ZhLazySenses? = nil
    var lazyOff: Int32 = -1
    /// the meanings (with their sentences)
    var senses: [ZhSense] {
        let ss: [ZhSense]
        if let lazySrc, lazyOff >= 0 { ss = lazySrc.senses(Int(lazyOff)) }
        else if let sql, row >= 0 { ss = sql.senses(row) }
        else { ss = sensesMem }
        // (英語: "n. …" as a tag)
        if Lang.isEnKey(k) { return ss.map { EnClass.tagged($0) } }
        // (華語, 粵語, 客語: "連詞。用於…" the same)
        return (1...3).contains(Lang.kind(k)) ? ss.map { ZhClassLead.tagged($0) } : ss
    }
    /// the meanings' texts only (searching the meanings: their sentences not read)
    var senseTexts: [String] {
        if let lazySrc, lazyOff >= 0 { return lazySrc.texts(Int(lazyOff)) }
        return senses.map(\.text)
    }
    /// how many meanings, without reading them
    var senseCount: Int { (lazySrc != nil && lazyOff >= 0) || (sql != nil && row >= 0) ? nSenses : sensesMem.count }
    /// every meaning only says 參見 (see another word), without reading them
    var onlySee: Bool { (lazySrc != nil && lazyOff >= 0) || (sql != nil && row >= 0) ? seeOnly : sensesMem.allSatisfy { $0.text.hasPrefix("參見") } }
    /// the English meanings, one each (CC-CEDICT separates them with ;)
    var enList: [String] {
        (en ?? "").components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// 華語: its Swedish meanings (none: not written yet)
    var svList: [String] { ZhSwedish.meanings(k) }
    /// 華語: more Swedish words, the ones that mean it in the 瑞典語 dictionary
    var svAlso: [String] { ZhSwedish.also(k) }
    /// what's shown where the main meaning isn't the 中文 one: the Swedish when 設定 says so (the English when the word
    /// has no Swedish), else the English
    var foreign: [String] {
        guard ZhMeaning.swedish, Lang.kind(k) == 1 else { return enList }
        let l = svList
        return l.isEmpty ? enList : l
    }

    /// syllables for 國語 (0), 普通話 (1) or 四川話 (2: 普通話's when there's no 四川話 reading)
    func syl(_ place: Int) -> [String] { place == 2 ? (sc ?? lu ?? tw) : (place == 1 ? (lu ?? tw) : tw) }
}

/// a radical and its characters, for looking a character up by its 部首
struct ZhRadical: Identifiable {
    let radical: String
    let strokes: Int
    let chars: [(ch: String, rest: Int)]
    var id: String { radical }
}

/// a character with its meanings from 教育部《重編國語辭典修訂本》 (each reading: 注音, 拼音, [(詞類, meaning)])
struct ZhChar {
    struct Reading { let zy: String; let py: String; let defs: [(pos: String, text: String)]; let label: String? }
    let h: String
    let readings: [Reading]     // the usual reading first
    let hsk: Int                // HSK 3.0 character level (7 = 7–9), 0 = not on the list
    let tocfl: Int              // TOCFL (TBCL) character level, 0 = not on the list
    let radical: String?
    let strokes: Int?
    func level(_ list: Int) -> Int { list == 1 ? tocfl : hsk }
}

/// one word of a sentence: its characters and, for each character, its syllable ("_" = not a 漢字)
struct ZhPiece {
    let text: [String]
    let tw: [String]?
    let lu: [String]?
    /// 日語: the dictionary form of a word written in another form (食べた → 食べる), to open its entry
    var base: String? = nil
    /// 日語: what kind of word it is (1 a particle, 2 an ending word: です, ます, た; 0 the rest) and its entry, as the
    /// sentence was split
    var jaKind: UInt8 = 0
    var jaEntry: Int? = nil
    /// (四川話: filled in by ZhDict.sentence from the dictionary's words)
    func syl(_ place: Int) -> [String]? { place >= 1 ? (lu ?? tw) : tw }
}

final class ZhDict: @unchecked Sendable {
    /// opened from its SQLite copy (ZhSQL.swift)
    private(set) var fromSQL = false
    let entries: [ZhEntry]
    /// the 粵語 dictionary (yue.json, tools/build_cantonese.py), not the 華語 one
    let isYue: Bool
    /// the 客語 dictionary (hak.json, tools/build_hakka.py)
    let isHak: Bool
    /// the 日語 dictionary (ja.json, Install/japanese.js)
    let isJa: Bool
    /// the 瑞典語 dictionary (sv.json, Install/swedish.js): `tw` is the word's morphemes ("läs:r a:e"), `eq` its
    /// forms, `jp` its Chinese meanings
    let isSv: Bool
    /// 瑞典語: sv.json made by the converter that works each word's morphemes out whole (v 5 on): a word it left in one
    /// piece is one piece (manifest, brott), not worked out again by the rules, and its parts aren't fixed up here
    let svFinal: Bool
    /// the 英語 dictionary (en.json, Install/english.js; isSv too, for the pages they share): `tw` is the British and
    /// the American reading in IPA ("-" for none), `jp` its Chinese meanings, `sw` its Swedish words
    let isEn: Bool
    /// 瑞典語: 華語 → English (CC-CEDICT, sv.json's "ce"), for looking Swedish words up in Chinese through the English
    let svCE: [String: String]
    /// 1 華語, 2 粵語, 3 客語, 4 日語, 5 瑞典語
    var lang: Int { isEn ? 6 : isSv ? 5 : (isJa ? 4 : (isHak ? 3 : (isYue ? 2 : 1))) }
    /// 日語: what JMdict's codes mean (in English)
    let jaTags: [String: String]
    /// 日語: each entry's reading in hiragana (for "starts with"); empty for the other languages
    let jaKana: [String]
    /// 客語: the accent the readings (`tw`) are of, its tone marks (per accent, per tone) and each syllable's 注音
    let accent: Int
    let hakMarks: [[String]]
    let hakZy: [String: String]
    /// how many of the first entries are study cards (the rest are rare words and references)
    let cardCount: Int
    let index: ZhIndex
    let byHan: ZhMap
    /// 粵語: a 華語 word → the 粵語 words for it (from the entries' 華語 words)
    let byMandarin: ZhMap
    private let byPlain: ZhMap                 // 拼音 without tones: "chifan"
    /// 瑞典語: the words worked out by rules (svEstimate), kept
    private var svCache: [String: [SvMorpheme]] = [:]
    private var svSylCache: [String: [String]] = [:]
    private let svLock = NSLock()
    private let byToned: ZhMap                 // "chi1fan4"
    private let byZy: ZhMap                    // 注音 without tones
    private let byZyToned: ZhMap
    let maxLen: Int
    /// the character cards (教育部《重編國語辭典修訂本》), the listed ones first, the more common first
    let chars: [ZhChar]
    let charIndex: [String: Int]
    /// 部首 lookup: the radicals (fewest strokes first) with their characters (by the strokes besides the radical)
    private(set) var radicals: [ZhRadical]
    /// 部首組合: radical → every character with it anywhere inside (empty with an older zh.json)
    private(set) var radicalInside: [String: [String]]
    /// a character's number of strokes
    private(set) var strokesOf: [String: Int]
    /// each entry's English, in small letters (粵語: Wiktionary's meanings too), for the English search: made the
    /// first time it's needed, not every search (127,000 粵語 words made the search slow)
    private var englishCache: [String]? = nil
    private let englishLock = NSLock()
    private var englishTexts: [String] {
        englishLock.lock(); defer { englishLock.unlock() }
        if let c = englishCache { return c }
        let c = entries.map { e in
            (isYue ? (e.senses.map { $0.text }.joined(separator: ";") + ";" + (e.en ?? "")) : (e.en ?? "")).enFold
        }
        englishCache = c
        return c
    }
    /// 華語: the Swedish of its words, for the Swedish search (ZhSwedish.swift); made the first time it's needed
    private var swedishCache: ZhSwedish.Look? = nil
    private let swedishLock = NSLock()
    var swedishLook: ZhSwedish.Look {
        swedishLock.lock(); defer { swedishLock.unlock() }
        if let c = swedishCache { return c }
        let c = ZhSwedish.Look { self.index[$0] }
        swedishCache = c
        return c
    }
    /// (made ahead of the first English or Swedish search, when the dictionary page opens)
    func warmEnglish() {
        _ = englishTexts
        if lang == 1 { _ = swedishLook }
    }

    /// 字的組成: a character's parts as 部首組合 finds them (the radicals inside it), fewest strokes first; made the
    /// first time it's needed
    private var componentsCache: [String: [String]]?
    private let componentsLock = NSLock()
    func components(_ ch: String) -> [String] {
        componentsLock.lock(); defer { componentsLock.unlock() }
        if componentsCache == nil {
            var st: [String: Int] = [:]
            for r in radicals { st[r.radical] = r.strokes }
            var m: [String: [String]] = [:]
            for (r, cs) in radicalInside { for c in cs { m[c, default: []].append(r) } }
            for (c, rs) in m { m[c] = rs.sorted { (st[$0] ?? strokesOf[$0] ?? 99, $0) < (st[$1] ?? strokesOf[$1] ?? 99, $1) } }
            componentsCache = m
        }
        return (componentsCache?[ch] ?? []).filter { $0 != ch }
    }

    /// the same as sets (made the first time they're needed)
    lazy var radicalSets: [String: Set<String>] = radicalInside.mapValues { Set($0) }

    /// the characters that have all these radicals inside them (fewest strokes first)
    func charsWith(radicals rs: [String]) -> [String] {
        guard let first = rs.min(by: { (radicalInside[$0]?.count ?? 0) < (radicalInside[$1]?.count ?? 0) }),
              let base = radicalInside[first] else { return [] }
        let others = rs.filter { $0 != first }.map { radicalSets[$0] ?? [] }
        return base.filter { c in others.allSatisfy { $0.contains(c) } }
    }

    /// 部首查字 / 部首組合: the radicals with their characters, the characters with each radical anywhere inside
    /// (fewest strokes first), and every character's strokes (the radical's + the rest)
    private static func radicalData(_ obj: [String: Any]) -> ([ZhRadical], [String: [String]], [String: Int]) {
        var rads: [ZhRadical] = []
        for r in obj["r"] as? [[Any]] ?? [] {
            guard r.count >= 4, let rad = r[0] as? String, let n = r[1] as? Int, let cs = r[2] as? String, let res = r[3] as? [Int] else { continue }
            let list = cs.unicodeScalars.map { String($0) }
            rads.append(ZhRadical(radical: rad, strokes: n, chars: Array(zip(list, res).map { (ch: $0.0, rest: $0.1) })))
        }
        var inside: [String: [String]] = [:]
        for (r, v) in obj["rx"] as? [String: String] ?? [:] { inside[r] = v.unicodeScalars.map { String($0) } }
        var st: [String: Int] = [:]
        for r in rads { for c in r.chars where st[c.ch] == nil { st[c.ch] = r.strokes + c.rest } }
        return (rads, inside, st)
    }

    /// 粵語: yue.json doesn't carry the radicals (they're from the 華語 data, whose licence doesn't allow sharing
    /// them in another file), so they're read from zh.json's beginning when it's there
    func borrowRadicals(from data: Data) {
        guard radicals.isEmpty, let r = data.range(of: Data(",\"e\":[\n".utf8)) else { return }
        var head = Data(data[data.startIndex..<r.lowerBound])
        head.append(contentsOf: Array("}".utf8))
        guard let obj = (try? JSONSerialization.jsonObject(with: head)) as? [String: Any] else { return }
        let rd = Self.radicalData(obj)
        radicals = rd.0; radicalInside = rd.1; strokesOf = rd.2
        radicalSets = radicalInside.mapValues { Set($0) }
    }

    /// one entry of zh.json (客語: the readings of this accent, the main one when the accent doesn't have the word)
    private static func makeEntry(_ e: [String: Any], accent: Int) -> ZhEntry? {
        guard let k = e["k"] as? String, let h = e["h"] as? String, var s = e["s"] as? String else { return nil }
        var acc: [[String]?]? = nil
        if let v = e["v"] as? [Any] {
            let a = v.map { ($0 as? String)?.components(separatedBy: " ") }
            acc = a
            if accent < a.count, let mine = v[accent] as? String { s = mine }
        }
        var others: [Int: String] = [:]
        for (a, w) in e["o"] as? [String: String] ?? [:] { if let i = Int(a) { others[i] = w } }
        var senses: [ZhSense] = []
        for (i, d) in (e["d"] as? [[Any]] ?? []).enumerated() {
            let t = d.first as? String ?? ""
            let xs = (d.count > 1 ? d[1] as? [[String]] : nil) ?? []
            // (its word class, third, when the dictionary gives one)
            let pos = (d.count > 2 ? d[2] as? String : nil) ?? ""
            senses.append(ZhSense(n: i + 1, text: t, pos: pos, ex: xs.map { ZhEx(h: $0[0], src: $0.count > 1 ? $0[1] : "", code: $0.count > 2 ? $0[2] : "") }))
        }
        return ZhEntry(k: k, h: h, tw: s.components(separatedBy: " "),
                       lu: (e["l"] as? String)?.components(separatedBy: " "),
                       spec: e["p"] as? Int ?? 0, alt: e["a"] as? String, sensesMem: senses, en: e["n"] as? String,
                       hsk: e["x"] as? Int ?? 0, tocfl: e["y"] as? Int ?? 0, extra: (e["q"] as? Int ?? 0) == 1,
                       pos: e["w"] as? [String] ?? [], syn: e["j"] as? [String] ?? [], ant: e["f"] as? [String] ?? [],
                       eq: e["m"] as? [String] ?? [], audio: e["u"] as? String, acc: acc, otherWords: others,
                       jp: e["jp"] as? [String] ?? [])
            .withEnglish(e).fromMoe((e["q"] as? Int ?? 0) == 2)
    }

    /// reads zh.json: the entries are one per line at the end, so they're read in parts on all the cores at
    /// the same time (much faster than one big read); an older file (all on one line) is read in one go
    private static func readFile(_ data: Data, accent: Int) throws -> (obj: [String: Any], entries: [ZhEntry]) {
        let marker = Data(",\"e\":[\n".utf8)
        guard let r = data.range(of: marker) else {
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let es = obj["e"] as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
            return (obj, es.compactMap { makeEntry($0, accent: accent) })
        }
        var head = Data(data[data.startIndex..<r.lowerBound])
        head.append(contentsOf: Array("}".utf8))
        guard let obj = try JSONSerialization.jsonObject(with: head) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        // where each line starts and ends
        let start = r.upperBound
        var lines: [Range<Int>] = []
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            let base = data.startIndex
            var a = start - base
            let n = buf.count
            for i in a..<n where buf[i] == 0x0A {
                lines.append((a + base)..<(i + base)); a = i + 1
            }
            if a < n { lines.append((a + base)..<(n + base)) }
        }
        // the last line is "]}"
        lines = lines.filter { $0.count > 2 }
        let parts = max(4, ProcessInfo.processInfo.activeProcessorCount * 2)
        let per = (lines.count + parts - 1) / max(parts, 1)
        var results = [[ZhEntry]](repeating: [], count: parts)
        var failed = false
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: parts) { p in
            let lo = p * per, hi = min(lines.count, lo + per)
            guard lo < hi else { return }
            var chunk = Data("[".utf8)
            for i in lo..<hi {
                var l = lines[i]
                if data[l.upperBound - 1] == UInt8(ascii: ",") { l = l.lowerBound..<(l.upperBound - 1) }
                if i > lo { chunk.append(UInt8(ascii: ",")) }
                chunk.append(data[l])
            }
            chunk.append(UInt8(ascii: "]"))
            // (in a pool of its own: the parsed JSON of each part is let go as soon as its entries are made, instead of
            // all the parts' at the end, which made the memory peak high enough for iOS to close the app)
            let made: [ZhEntry]? = autoreleasepool {
                guard let es = (try? JSONSerialization.jsonObject(with: chunk)) as? [[String: Any]] else { return nil }
                return es.compactMap { makeEntry($0, accent: accent) }
            }
            guard let made else { lock.lock(); failed = true; lock.unlock(); return }
            lock.lock(); results[p] = made; lock.unlock()
        }
        if failed { throw CocoaError(.fileReadCorruptFile) }
        return (obj, results.flatMap { $0 })
    }

    /// accent: 客語, the accent whose readings are used
    /// a word's 四川話 reading, by its 漢字 and 國語 reading ("車\tㄔㄜ" → ["ce1"]), for the sentences
    private var scByWord: [String: [String]] = [:]

    /// the 四川話 readings (zh_sc.json, tools/build_sichuan.py: key → ("ce1 …", kind)): from Wiktionary (0), guessed
    /// from how each character is read in other words (1), or predicted from the sound changes (2); empty when the
    /// file isn't there
    static var sichuanFile: [String: (String, Int)] { sichuanData.readings }
    /// zh_sc.json: the readings; 四川話's own words (not in the dictionary: 耍朋友, 日白 …); and the dictionary's
    /// words that 成都 says, with the 華語 words for them (擺龍門陣 → 聊天)
    struct SichuanData {
        var readings: [String: (String, Int)] = [:]
        var words: [[String: Any]] = []
        var eq: [String: [String]] = [:]
    }
    static let sichuanData: SichuanData = {
        guard let u = DataFiles.url("zh_sc"), let d = try? Data(contentsOf: u),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return SichuanData() }
        var s = SichuanData()
        for (k, v) in o["p"] as? [String: String] ?? [:] { s.readings[k] = (v, 2) }
        for (k, v) in o["g"] as? [String: String] ?? [:] { s.readings[k] = (v, 1) }
        for (k, v) in o["s"] as? [String: String] ?? [:] { s.readings[k] = (v, 0) }
        s.words = o["w"] as? [[String: Any]] ?? []
        s.eq = o["q"] as? [String: [String]] ?? [:]
        return s
    }()
    /// 四川話's own words have this `spec` (shown only when 讀音 = 四川話)
    static let sichuanSpec = 3
    /// the words of a spec (1 臺灣用語, 2 大陸用語, 3 四川話's own: those with a reading from Wiktionary first,
    /// then the guessed, then the predicted), the more common first; made once
    private var specCache: [Int: [Int]] = [:]
    private let specLock = NSLock()
    func specWords(_ spec: Int) -> [Int] {
        specLock.lock(); defer { specLock.unlock() }
        if let c = specCache[spec] { return c }
        var l = entries.indices.filter { entries[$0].spec == spec && !entries[$0].onlySee }
        if spec == Self.sichuanSpec { l.sort { (entries[$0].scKind, $0) < (entries[$1].scKind, $1) } }
        specCache[spec] = l
        return l
    }
    var sichuanWordCount: Int { specWords(Self.sichuanSpec).count }

    /// (華語: with the 四川話 readings of zh_sc.json)
    /// from: the file it's read from (its entries are kept in a quick copy, so the next start reads that instead)
    init(data: Data, accent: Int = Lang.hakAccent, from url: URL? = nil) throws {
        let tRead = Date()
        let (obj, out0) = try Self.readQuick(data, accent: accent, from: url)
        fromSQL = out0.first?.sql != nil
        let mandarin = obj["lang"] == nil && url?.deletingPathExtension().lastPathComponent == "zh"
        if mandarin { DictOpenInfo.record("zhRead", secs: Date().timeIntervalSince(tRead), sql: fromSQL) }
        let tExtra = Date()
        var out = out0, scw: [String: [String]] = [:]
        // (what goes in the stamps of the maps' copies: how many 四川話 readings, 華語 words for them, own words)
        var scCount = 0, eqCount = 0, scWordsCount = 0
        // 華語: the 四川話 readings, the Taiwan readings filled in, 四川話's own words — the same every time from the
        // same files: kept from the last time (ZhExtraCache), so a start doesn't read zh_sc.json and go through
        // every word again (that took a second)
        let cacheURL = mandarin ? url.map { ZhExtraCache.url($0, accent) } : nil
        let cacheStamp = mandarin ? url.map { ZhExtraCache.stamp($0, accent, count: out0.count) } : nil
        let cached = cacheURL.flatMap { cu in cacheStamp.flatMap { ZhExtraCache.read(cu, stamp: $0) } }
        if mandarin { DictOpenInfo.mark(cached == nil ? "四川話：沒有存的，重新做" : "四川話：讀好存的（\(cached!.patches.count) 個詞）") }
        if let c = cached, c.apply(&out, &scw) {
            scCount = c.scCount; eqCount = c.eqCount; scWordsCount = c.wordsCount
            if mandarin { DictOpenInfo.mark("四川話：放好存的") }
        } else {
            let sichuan = obj["lang"] == nil ? Self.sichuanFile : [:]
            if mandarin { DictOpenInfo.mark("四川話：讀好 zh_sc.json") }
            if !sichuan.isEmpty {
                for i in out.indices {
                    guard let v = sichuan[out[i].k] else { continue }
                    let (s, kind) = v
                    let sy = s.components(separatedBy: " ")
                    if sy.count == out[i].tw.count, sy.allSatisfy(Zhuyin.isJyut) {
                        out[i].sc = sy
                        out[i].scKind = kind
                        scw[out[i].h + "\t" + out[i].tw.joined(separator: " ")] = sy
                    }
                }
            }
            if mandarin { DictOpenInfo.mark("四川話：讀音放好") }
            // 華語: an HSK word the 兩岸 dictionary doesn't have: its characters in their Taiwan readings
            if obj["lang"] == nil { Self.fillTaiwan(&out) }
            if mandarin { DictOpenInfo.mark("補上台灣讀音好了") }
            // 客語: a word the accent chosen doesn't have (惜圓): each character read the way this accent reads it
            if obj["lang"] as? String == "hak" { Self.fillAccent(&out, accent: accent) }
            // 四川話's own words, after the dictionary's (so they're never study cards); and the 華語 words for the
            // dictionary's words that 成都 says
            if obj["lang"] == nil {
                let sd = Self.sichuanData
                if !sd.eq.isEmpty {
                    for i in out.indices { if let m = sd.eq[out[i].h] { out[i].eq = m } }
                }
                for w in sd.words {
                    guard let h = w["h"] as? String, let s = w["s"] as? String, let z = w["z"] as? String else { continue }
                    let sy = s.components(separatedBy: " "), tw = z.components(separatedBy: " ")
                    guard sy.count == tw.count, sy.allSatisfy(Zhuyin.isJyut) else { continue }
                    let ms = w["m"] as? [String] ?? []
                    let en = w["e"] as? [String] ?? []
                    let text = ms.isEmpty ? "四川話的詞。" : "四川話，意思同「" + ms.prefix(3).joined(separator: "」、「") + "」。"
                    var e = ZhEntry(k: h + "\t" + z + "#川", h: h, tw: tw, lu: nil, sc: sy, scKind: w["k"] as? Int ?? 2,
                                    spec: Self.sichuanSpec, alt: nil, sensesMem: [ZhSense(n: 1, text: text, ex: [])])
                    e.en = en.isEmpty ? nil : en.map { $0.replacingOccurrences(of: ";", with: ",") }.joined(separator: "; ")
                    e.eq = ms
                    out.append(e)
                }
                scCount = sichuan.count; eqCount = sd.eq.count; scWordsCount = sd.words.count
                if mandarin { DictOpenInfo.mark("四川話的詞放好") }
            }
            // (kept for the next start, in the background)
            if let cu = cacheURL, let cs = cacheStamp {
                let base = out0, done = out, sw = scw
                let counts = (scCount, eqCount, scWordsCount)
                Task.detached(priority: .background) {
                    let ok = ZhExtraCache.write(cu, stamp: cs, base: base, done: done, scw: sw, counts: counts)
                    DictOpenInfo.mark(ok ? "四川話：存好了" : "四川話：存不起來")
                }
            }
        }
        scByWord = scw
        if mandarin { DictOpenInfo.record("zhExtra", secs: Date().timeIntervalSince(tExtra), sql: false) }
        cardCount = obj["nc"] as? Int ?? out.count
        if obj["lang"] == nil { ZhEnglishMore.fill(&out) }
        if obj["lang"] as? String == "sv" { SvChinese.fill(&out) }
        // your own words (詞典 → 自訂), after the dictionary's (so they're never study cards)
        let ownLang = ["yue": 2, "hak": 3, "ja": 4, "sv": 5, "en": 6][obj["lang"] as? String ?? ""] ?? 1
        for w in ZhOwnWords.of(ownLang) where !w.h.isEmpty && !w.tw.isEmpty {
            let ex = w.example.isEmpty ? [] : [ZhEx(h: w.example, src: "", code: "")]
            // (瑞典語, 英語: a meaning in Chinese is the word's Chinese meaning, so searching it in Chinese finds it)
            let zhMeaning = ownLang >= 5 && w.lang == 0
            var e = ZhEntry(k: w.key, h: w.h, tw: w.tw, lu: nil, spec: 0, alt: nil,
                            sensesMem: [ZhSense(n: 1, text: w.meaning.isEmpty ? "（自己加的詞）" : w.meaning, ex: ex)])
            if zhMeaning { e.jp = [w.meaning] }
            e.own = true
            e.ownIn = w.lang
            out.append(e)
        }
        isYue = obj["lang"] as? String == "yue"
        isHak = obj["lang"] as? String == "hak"
        isJa = obj["lang"] as? String == "ja"
        if obj["lang"] as? String == "ja" { JaData.warm() }
        isEn = obj["lang"] as? String == "en"
        isSv = obj["lang"] as? String == "sv" || isEn
        svFinal = obj["lang"] as? String == "sv" && (obj["v"] as? Int ?? 0) >= 5
        svCE = isSv ? (obj["ce"] as? [String: String] ?? [:]) : [:]
        jaTags = obj["tags"] as? [String: String] ?? [:]
        self.accent = accent
        hakMarks = obj["ht"] as? [[String]] ?? []
        hakZy = obj["hz"] as? [String: String] ?? [:]
        // 華語 from its SQLite copy: the search maps read a key at a time from their own copy (ZhIx), made once;
        // only the words added after the dictionary's own (四川話's, yours) are put in maps here
        let baseCount = out0.count
        let ixStamp: String? = (fromSQL && obj["lang"] == nil)
            ? url.map { ZhIx.stamp($0, accent, "\(scCount)|\(eqCount)") } : nil
        let ix: ZhIx? = ixStamp.flatMap { st in url.flatMap { ZhIx.open($0, accent: accent, stamp: st) } }
        let tMaps = Date()
        let ja = obj["lang"] as? String == "ja"
        let sv = obj["lang"] as? String == "sv" || obj["lang"] as? String == "en"
        // (華語, 粵語, 客語: the maps of the dictionary's own words kept from the last time, when they're there;
        // only the words added after them (四川話's, yours) put in here)
        let keepMaps = ix == nil && !ja && !sv && url != nil
        let mapsURL = keepMaps ? url.map { ZhMapsQuick.url($0, accent) } : nil
        let mapsStamp = keepMaps ? url.map { ZhMapsQuick.stamp($0, accent, "\(baseCount)|\(scCount)|\(eqCount)|\(scWordsCount)") } : nil
        let kept: ZhMapsQuick.Maps? = mapsURL.flatMap { u in mapsStamp.flatMap { ZhMapsQuick.read(u, stamp: $0) } }
        let from = ix != nil || kept != nil ? baseCount : 0
        var m = max(1, ix?.maxLen ?? kept?.maxLen ?? 1)
        var index: [String: Int] = kept?.index ?? [:], byHan: [String: [Int]] = kept?.byHan ?? [:]
        var byPlain: [String: [Int]] = kept?.byPlain ?? [:], byToned: [String: [Int]] = kept?.byToned ?? [:]
        var byZy: [String: [Int]] = kept?.byZy ?? [:], byZyToned: [String: [Int]] = kept?.byZyToned ?? [:]
        var jk: [String] = []
        if ja { jk.reserveCapacity(out.count) }
        for (i, e) in out.enumerated() where i >= from {
            index[e.k] = i
            byHan[e.h, default: []].append(i)
            if let a = e.alt, a != e.h { byHan[a, default: []].append(i) }
            m = max(m, e.h.unicodeScalars.count)
            // 瑞典語: the word and its forms, in small letters (bil, bilen, bilar)
            if sv {
                Self.add(&byPlain, e.h.lowercased(), i)
                for o in e.eq { Self.add(&byPlain, o.lowercased(), i) }
                continue
            }
            // 日語: the reading in hiragana and in rōmaji ("たべる", "taberu"), and the other spellings
            if ja {
                let kana = JaKana.hiragana(e.tw.joined())
                jk.append(kana)
                Self.add(&byPlain, kana, i)
                Self.add(&byPlain, JaKana.romaji(kana).filter { $0.isLetter }, i)
                for o in e.eq { byHan[o, default: []].append(i); Self.add(&byPlain, JaKana.hiragana(o), i) }
                continue
            }
            // (四川話 too: "ce1", "ce")
            for syl in [e.tw] + (e.lu.map { [$0] } ?? []) + (e.sc.map { [$0] } ?? []) {
                let ss = syl.filter { $0 != "-" }
                let py = ss.map { Zhuyin.plainSyllable($0) }
                let toned = zip(ss, py).map { $1 + ((Zhuyin.isJyut($0) || Zhuyin.isHak($0) || [1, 2, 3, 4].contains(Zhuyin.tone($0))) ? String(Zhuyin.tone($0)) : "") }
                Self.add(&byPlain, py.joined(), i)
                Self.add(&byToned, toned.joined(), i)
                Self.add(&byZy, ss.map { Zhuyin.bare($0) }.joined(), i)
                Self.add(&byZyToned, ss.joined(), i)
            }
        }
        // 瑞典語: comparatives (sen|are) and phrases (hitta på) as their parts
        // (a v5 sv.json has them right already: only the phrases)
        if obj["lang"] as? String == "sv" { out = Self.svFix(out, byPlain, partsToo: (obj["v"] as? Int ?? 0) < 5) }
        entries = out
        jaKana = jk
        Simp.learn(out.map { e in (e.h, e.alt ?? e.h) })
        var byM: [String: [Int]] = kept?.byM ?? [:]
        for (i, e) in out.enumerated() where i >= from { for m in e.eq where byM[m]?.last != i { byM[m, default: []].append(i) } }
        // 客語: its meanings are written in 華語 ("聊天、閒談。"): each short piece of a meaning is a 華語 word for it
        if obj["lang"] as? String == "hak" {
            let seps = CharacterSet(charactersIn: "、。；，;,：:（）()「」『』 　\n？！?!")
            for (i, e) in out.enumerated() where i >= from {
                for t in e.senseTexts where !t.hasPrefix("參見") {
                    for piece in t.components(separatedBy: seps) where !piece.isEmpty && piece.count <= 6 && piece != e.h {
                        if byM[piece]?.last != i { byM[piece, default: []].append(i) }
                    }
                }
            }
        }
        if let ix {
            byMandarin = ZhMap(ix: ix, m: 6, extra: byM)
            self.index = ZhIndex(ix: ix, extra: index)
            self.byHan = ZhMap(ix: ix, m: 1, extra: byHan)
            self.byPlain = ZhMap(ix: ix, m: 2, extra: byPlain); self.byToned = ZhMap(ix: ix, m: 3, extra: byToned)
            self.byZy = ZhMap(ix: ix, m: 4, extra: byZy); self.byZyToned = ZhMap(ix: ix, m: 5, extra: byZyToned)
        } else {
            byMandarin = ZhMap(byM)
            self.index = ZhIndex(index); self.byHan = ZhMap(byHan)
            self.byPlain = ZhMap(byPlain); self.byToned = ZhMap(byToned); self.byZy = ZhMap(byZy); self.byZyToned = ZhMap(byZyToned)
            // (made now: kept for the next time, in the background)
            if kept == nil, let u = mapsURL, let st = mapsStamp {
                let maps = ZhMapsQuick.Maps(index: index, byHan: byHan, byPlain: byPlain, byToned: byToned, byZy: byZy,
                                            byZyToned: byZyToned, byM: byM, maxLen: m)
                let n = baseCount
                DictSQLJob.run("zhMaps") { ZhMapsQuick.write(u, stamp: st, maps: maps, below: n); return nil }
            }
            // (華語 from its SQLite copy, without the maps' copy yet: made now, in the background, for the next time)
            if let st = ixStamp, let u = url {
                let idx = index, maps = [byHan, byPlain, byToned, byZy, byZyToned, byM], n = baseCount, mm = m
                DictSQLJob.run("zhIx") { ZhIx.write(u, accent: accent, stamp: st, index: idx, maps: maps, below: n, maxLen: mm) }
            }
        }
        maxLen = min(m, 12)
        if mandarin { DictOpenInfo.record("zhMaps", secs: Date().timeIntervalSince(tMaps), sql: ix != nil || kept != nil) }
        let tRest = Date()
        defer { if mandarin { DictOpenInfo.record("zhRest", secs: Date().timeIntervalSince(tRest), sql: false) } }
        var cs: [ZhChar] = []
        for c in obj["c"] as? [[String: Any]] ?? [] {
            guard let h = c["h"] as? String else { continue }
            var rs: [ZhChar.Reading] = []
            for r in c["m"] as? [[Any]] ?? [] {
                guard r.count >= 3, var zy = r[0] as? String, var py = r[1] as? String, let ds = r[2] as? [[String]] else { continue }
                // 粵語: [耶魯, 粵拼, …]; the 粵拼 syllable is kept as the one the readings are made from
                if obj["lang"] as? String == "yue" { zy = py }
                // 客語: [syllable, syllable, meanings, label, [the syllable in each accent]]: this accent's
                if r.count > 4, let v = r[4] as? [Any], accent < v.count, let mine = v[accent] as? String { zy = mine; py = mine }
                // 日語: [the readings in kana, …]: rōmaji made from them
                if obj["lang"] as? String == "ja" { py = JaKana.romaji(zy) }
                rs.append(ZhChar.Reading(zy: zy, py: py, defs: ds.map { (pos: $0.first ?? "", text: $0.count > 1 ? $0[1] : "") },
                                         label: r.count > 3 ? r[3] as? String : nil))
            }
            guard !rs.isEmpty else { continue }
            cs.append(ZhChar(h: h, readings: rs, hsk: c["x"] as? Int ?? 0, tocfl: c["y"] as? Int ?? 0,
                             radical: c["b"] as? String, strokes: c["n"] as? Int))
        }
        chars = cs
        let rd = Self.radicalData(obj)
        radicals = rd.0; radicalInside = rd.1; strokesOf = rd.2
        var ci: [String: Int] = [:]
        for (i, c) in cs.enumerated() { ci[c.h] = i }
        charIndex = ci
    }

    /// a character as a card: its usual reading (or reading `r`) and that reading's meanings; the other readings as 又
    func charCard(_ i: Int, list: Int = Lang.zhList, reading r: Int = 0) -> Card {
        let c = chars[i]
        let r = r < c.readings.count ? r : 0
        let main = c.readings[r]
        let defs = main.defs.map { Def(p: $0.pos, t: $0.text, x: [], sy: nil, an: nil) }
        let others = c.readings.enumerated().filter { $0.offset != r }.map(\.element).map { Other(l: $0.label ?? "又", r: [isHak ? readingPlain([$0.zy], 0) : $0.py], z: isYue ? Yale.of($0.zy) : (isHak ? readingPlain([$0.zy], 1) : $0.zy)) }
        let l = c.level(list)
        let topic = l > 0 ? Lang.charTopicBase + l : Lang.moreChars
        // (四川話: the reading of the character's own word read this way)
        let own = lang == 1 ? byHan[c.h]?.lazy.map { self.entries[$0] }.first(where: { $0.tw == [main.zy] }) : nil
        // (粵語: zy is the 粵拼 syllable, z its 耶魯)
        return Card(k: Lang.charKey(c.h, yue: isYue, hak: isHak, ja: isJa), h: Simp.show(c.h), r: [isHak ? readingPlain([main.py], 0) : main.py],
                    z: isYue ? Yale.of(main.zy) : (isHak ? readingPlain([main.zy], 1) : main.zy), a: nil, g: "", d: defs,
                    c: nil, zo: nil, v: nil, o: others.isEmpty ? nil : Array(others), s: nil, t: "漢字",
                    sy: nil, an: nil, cats: [topic], zs: [main.zy], zl: nil,
                    // (四川話: the reading of the character's own word read this way)
                    zc: own?.sc, zcKind: own?.scKind)
    }

    /// which of a character's readings a syllable is (the one in a word: 中 in 中獎 is ㄓㄨㄥˋ, not ㄓㄨㄥ); the
    /// syllables are tried in order (臺灣's, then 大陸's), each first as it is, then without the tone
    func readingIndex(_ i: Int, _ syllables: [String]) -> Int? {
        let rs = chars[i].readings
        for s in syllables where s != "-" && s != "_" && !s.isEmpty {
            if let j = rs.firstIndex(where: { $0.zy == s }) { return j }
        }
        for s in syllables where s != "-" && s != "_" && !s.isEmpty {
            let b = Zhuyin.plainSyllable(s)
            if let j = rs.firstIndex(where: { Zhuyin.plainSyllable($0.zy) == b }) { return j }
        }
        return nil
    }

    /// the dictionary entry of a character read a certain way (for 「查詞典」 on a character card)
    func entry(char ch: String, zy: String) -> ZhEntry? {
        (byHan[ch] ?? []).map { entries[$0] }.first { $0.h == ch && $0.tw.first == zy }
            ?? (byHan[ch] ?? []).map { entries[$0] }.first { $0.h == ch }
    }

    private static func add(_ d: inout [String: [Int]], _ k: String, _ i: Int) {
        if d[k]?.last != i { d[k, default: []].append(i) }
    }

    func entry(_ k: String) -> ZhEntry? { index[k].map { entries[$0] } }

    /// the other readings of the same 漢字
    func others(_ e: ZhEntry) -> [ZhEntry] { (byHan[e.h] ?? []).map { entries[$0] }.filter { $0.k != e.k && $0.h == e.h } }

    // MARK: readings

    /// 客語: each syllable's colour as the word says it (變調: every syllable but the last one by its accent's rules)
    private func hakTints(_ syl: [String], _ colours: Int) -> [String: Color]? { isHak ? Self.hakTints(syl, colours) : nil }
    static func hakTints(_ syl: [String], _ colours: Int) -> [String: Color]? {
        guard colours != 0 else { return nil }
        let idx = syl.indices.filter { Zhuyin.isHak(syl[$0]) }
        guard let firstIdx = idx.first else { return nil }
        let accent = Zhuyin.hakParts(syl[firstIdx]).accent
        let parts = idx.map { i -> (cat: Int, stop: Bool) in
            let p = Zhuyin.hakParts(syl[i])
            let l = p.letters
            return (p.tone, (l.last.map { "bdg".contains($0) } ?? false) && !l.hasSuffix("ng"))
        }
        let ps = HakSandhi.pitches(parts, accent: accent)
        var out: [String: Color] = [:]
        for (n, i) in idx.enumerated() {
            if let p = ps[n], let c = ToneColors.hakPitchColor(p.pitch, short: p.short, seven: colours != 5) { out["\(i)"] = c }
        }
        return out
    }

    /// an entry's reading as it's shown with the word (瑞典語: with its IPA after the morphemes)
    func reading(of e: ZhEntry, _ place: Int, _ mode: Int) -> AttributedString {
        // (日語: in the pitch's shades; none when 設定 hides it, or when it only says the word again)
        if isJa {
            let head = JaLook.head(e)
            if JaLook.reading == 2 || (mode == 1 && !Self.jaHasKanji(head) && !(JaLook.pitch && JaData.accents[e.k] != nil)) { return AttributedString() }
            return jaReadingLine(e, mode)
        }
        let r = reading(e.syl(place), mode)
        return isSv && !isEn ? SvIpa.after(r, e.k) : r
    }

    /// a word's reading: 0 = 拼音, 1 = 注音; in tone colours when they're on
    func reading(_ syl: [String], _ mode: Int, colours: Int = ToneColors.system) -> AttributedString {
        // 英語: the IPA, British and American as 設定 → 語言與讀音 → 英語 says (whatever the mode)
        if isEn { return AttributedString(Self.enIpa(syl)) }
        // 瑞典語: the morphemes with a hyphen between them (be-tal-a), each in its colour (1: nothing)
        if isSv {
            guard mode == 0 else { return AttributedString() }
            let ms = SvMorpheme.parse(syl)
            guard ms.count > 1 else { return AttributedString() }
            var out = AttributedString()
            for (i, m) in ms.enumerated() {
                if m.kind == .space { out += AttributedString(" "); continue }
                if i > 0 && ms[i - 1].kind != .space { var d = AttributedString("-"); d.foregroundColor = T.muted.opacity(0.7); out += d }
                var a = AttributedString(m.text)
                if colours != 0 { a.swiftUI.foregroundColor = SvColors.color(of: m, in: ms) }
                out += a
            }
            return out
        }
        // 日語: rōmaji (0) or kana (1, each script in its colour)
        if isJa {
            let kana = syl.filter { $0 != "-" && $0 != "_" }.joined()
            if mode == 0 { return AttributedString(JaKana.romaji(kana)) }
            return colours != 0 ? JaInk.word(kana) : AttributedString(kana)
        }
        var out = AttributedString()
        var first = true
        let hak = hakTints(syl, colours)
        for (si, s) in syl.enumerated() where s != "-" && s != "_" {
            var a: AttributedString
            if Zhuyin.isHak(s) {
                // 客語: 拼音 (0) or 注音 (1), with the accent's tone mark after the syllable
                a = AttributedString((first ? "" : " ") + hakSyllable(s, mode))
            } else if Zhuyin.isJyut(s) && !isYue {
                // 四川話: 四川話拼音 with the tone on the vowel ("cē"), or 注音 ("ㄘㆤ")
                a = AttributedString(mode == 1 ? (first ? "" : "\u{2009}") + Zhuyin.sichuanZhuyin(s) : (first ? "" : " ") + Zhuyin.sichuan(s))
            } else if Zhuyin.isJyut(s) {
                // 粵語: 粵拼 (0) or 耶魯 (1), a space between syllables
                a = AttributedString((first ? "" : " ") + (mode == 1 ? Yale.of(s) : s))
            } else if mode == 1 {
                a = AttributedString((first ? "" : "\u{2009}") + s)
            } else {
                let p = Zhuyin.pinyin(s)
                let apos = !first && (p.first.map { "aāáǎàoōóǒòeēéěèê".contains($0) } ?? false)
                a = AttributedString((apos ? "'" : "") + p)
            }
            if let hak, let c = hak["\(si)"] { a.swiftUI.foregroundColor = c }
            else if let c = tint(s, Zhuyin.tone(s), colours) { a.swiftUI.foregroundColor = c }
            out += a
            first = false
        }
        return out
    }

    /// a syllable's tone colour (四川話's own colours: 1 red, 2 and 5 teal, 3 purple, 4 blue)
    private func tint(_ s: String, _ t: Int, _ colours: Int) -> Color? {
        if colours != 0, !isYue, !isHak, Zhuyin.isJyut(s) { return ToneColors.scColor(t) }
        // 客語: by how the syllable's own accent says the tone (七聲: the 入聲 in colours of their own)
        if colours != 0, isHak, Zhuyin.isHak(s) { return ToneColors.hakAccentColor(Zhuyin.hakParts(s).accent, t, seven: colours != 5) }
        return Zhuyin.color(t, colours, yue: isYue, hak: isHak)
    }

    /// one 客語 syllable as it's shown: 拼音 (0) or 注音 (1), then its accent's tone mark ("bauˊ", "ㄅㄠˊ")
    func hakSyllable(_ s: String, _ mode: Int) -> String {
        let p = Zhuyin.hakParts(s)
        let mark = p.accent < hakMarks.count && p.tone < hakMarks[p.accent].count ? hakMarks[p.accent][p.tone] : ""
        return (mode == 1 ? (Self.hakZhuyin(p.letters, tone: p.tone) ?? hakZy[p.letters] ?? p.letters) : p.letters) + mark
    }

    private static let hakIni: [(String, String)] = [("zh", "ㄓ"), ("ch", "ㄔ"), ("sh", "ㄕ"), ("rh", "ㄖ"), ("ng", "ㄫ"), ("bb", "ㆠ"),
        ("b", "ㄅ"), ("p", "ㄆ"), ("m", "ㄇ"), ("f", "ㄈ"), ("v", "ㄪ"), ("d", "ㄉ"), ("t", "ㄊ"), ("n", "ㄋ"), ("l", "ㄌ"), ("g", "ㄍ"),
        ("k", "ㄎ"), ("h", "ㄏ"), ("z", "ㄗ"), ("c", "ㄘ"), ("s", "ㄙ"), ("j", "ㄐ"), ("q", "ㄑ"), ("x", "ㄒ")]
    private static let hakFin: [(String, String)] = [("ang", "ㄤ"), ("ai", "ㄞ"), ("au", "ㄠ"), ("an", "ㄢ"), ("ien", "ㄧㄢ"), ("ii", "ㄭ"),
        ("ee", "ㆤ"), ("oo", "ㆦ"), ("er", "ㄜ"), ("nn", "ⁿ"), ("ng", "ㄥ"), ("a", "ㄚ"), ("e", "ㄝ"), ("i", "ㄧ"), ("o", "ㄛ"),
        ("u", "ㄨ"), ("m", "ㄇ"), ("n", "ㄣ")]

    /// a 客語 syllable in 臺灣方音符號 (the dictionary file's table was made when it was installed; these rules on top):
    /// ii ㄭ; m by itself ㆬ, ng by itself ㆭ; the 入聲 endings b d g are ㆴ ㆵ ㆻ, with a dot over them in 陽入 (ㆴ̇ ㆵ̇
    /// ㆻ̇), not ㄅ ㄉ ㄍ
    static func hakZhuyin(_ letters: String, tone: Int) -> String? {
        if letters == "m" { return "ㆬ" }
        if letters == "ng" { return "ㆭ" }
        var rest = Substring(letters), out = ""
        // (the 入聲 ending, kept for last)
        var stop = ""
        if let l = rest.last, "bdg".contains(l), rest.count > 1 {
            stop = l == "b" ? "ㆴ" : (l == "d" ? "ㆵ" : "ㆻ")
            if tone == 8 { stop += "\u{0307}" }
            rest = rest.dropLast()
        }
        if let m = hakIni.first(where: { rest.hasPrefix($0.0) && rest.count > $0.0.count }) {
            out = m.1; rest = rest.dropFirst(m.0.count)
        }
        while !rest.isEmpty {
            guard let m = hakFin.first(where: { rest.hasPrefix($0.0) }) else { return nil }
            out += m.1; rest = rest.dropFirst(m.0.count)
        }
        return out + stop
    }

    /// 英語: a word's readings ([British, American], "-" for none) as 設定 → 英語 → 讀音 says: "UK /…/ · US /…/"
    static func enIpa(_ syl: [String]) -> String {
        let uk = syl.first.flatMap { $0 == "-" || $0.isEmpty ? nil : $0 }
        let us = syl.count > 1 ? (syl[1] == "-" || syl[1].isEmpty ? nil : syl[1]) : nil
        switch UserDefaults.standard.integer(forKey: Lang.enRomKey) {
        case 1: return (us ?? uk).map { "/\($0)/" } ?? ""
        case 2: return (uk ?? us).map { "/\($0)/" } ?? ""
        case 3: return ""
        default:
            if let uk, let us, uk != us { return "UK /\(uk)/ · US /\(us)/" }
            return (uk ?? us).map { "/\($0)/" } ?? ""
        }
    }

    func readingPlain(_ syl: [String], _ mode: Int) -> String { String(reading(syl, mode, colours: 0).characters) }

    /// 漢字 in tone colours (one syllable per 漢字; 兒 after -ㄦ takes the colour before it)
    func hanText(_ han0: String, _ syl: [String], base: Color?, colours: Int = ToneColors.system) -> AttributedString {
        // 英語: the word as it is
        if isEn { var a = AttributedString(han0); if let base { a.swiftUI.foregroundColor = base }; return a }
        // 瑞典語: each morpheme in its colour (the root, a prefix, a suffix, the linking letter, the ending)
        if isSv {
            var ms = SvMorpheme.parse(syl)
            // (a word the dictionary has without its parts, jobbigt: worked out, the same as its entry shows it)
            if colours != 0, ms.count <= 1 { let w = SvMorpheme.parse(svWordSyl(han0)); if w.count > 1 { ms = w } }
            guard colours != 0, ms.count > 1, ms.map(\.text).joined() == han0 else {
                var a = AttributedString(han0); if let base { a.swiftUI.foregroundColor = base }; return a
            }
            var out = AttributedString()
            for m in ms { var a = AttributedString(m.text); a.swiftUI.foregroundColor = SvColors.color(of: m, in: ms); out += a }
            return out
        }
        // 日語: kanji, hiragana and katakana each in their colour
        if isJa {
            var out = AttributedString()
            for ch in han0 {
                var a = AttributedString(String(ch))
                let kind = JaKana.isKanji(ch) || JaKana.isHiragana(ch) || JaKana.isKatakana(ch)
                if colours != 0 && kind { a.swiftUI.foregroundColor = JaColors.of(ch) } else if let base { a.swiftUI.foregroundColor = base }
                out += a
            }
            return out
        }
        var out = AttributedString(), i = 0, last = 1, lastSyl = ""
        let han = Simp.show(han0)       // (簡體, when chosen: one character for one)
        let hak = hakTints(syl, colours)
        var lastHak: Color?
        for u in han.unicodeScalars {
            var a = AttributedString(String(u))
            if Zhuyin.isHan(u), i < syl.count {
                let s = syl[i]; i += 1
                let t = s == "-" ? last : Zhuyin.tone(s)
                if s != "-" { lastSyl = s; lastHak = hak?["\(i - 1)"] }
                last = t
                if let c = lastHak { a.swiftUI.foregroundColor = c }
                else if let c = tint(lastSyl, t, colours) { a.swiftUI.foregroundColor = c } else if let base { a.swiftUI.foregroundColor = base }
            } else if let base { a.swiftUI.foregroundColor = base }
            out += a
        }
        return out
    }

    /// 瑞典語: a word that ends in -n and, with neuter words, -t (ingen, inget; öppen, öppet): its forms say so
    func svHasNT(_ e: ZhEntry) -> Bool {
        guard isSv, !isEn, e.h.hasSuffix("n"), e.pos.contains(where: { ["形容詞", "代名詞", "冠詞"].contains($0) }) else { return false }
        return e.eq.contains(String(e.h.dropLast()) + "t")
    }
    /// the n and the t as one letter, like ½
    static let svNT = "ⁿ⁄ₜ"
    /// an entry's word as a headword: 瑞典語's -n / -t ending as one letter (ingeⁿ⁄ₜ), in the colour of the n
    func headText(_ e: ZhEntry, _ syl: [String], base: Color?) -> AttributedString {
        if isJa { return hanText(JaLook.head(e), syl, base: base) }
        var a = hanText(e.h, syl, base: base)
        guard svHasNT(e), let last = a.characters.indices.last else { return a }
        var x = AttributedString(Self.svNT)
        x.swiftUI.foregroundColor = a[last..<a.endIndex].swiftUI.foregroundColor
        a.replaceSubrange(last..<a.endIndex, with: x)
        return a
    }
    /// the same without colours
    func headPlain(_ e: ZhEntry) -> String { svHasNT(e) ? String(e.h.dropLast()) + Self.svNT : e.h }

    // MARK: sentences

    static func pieces(_ x: ZhEx) -> [ZhPiece] { pieces(x.h, x.code) }

    static func pieces(_ text: String, _ code: String) -> [ZhPiece] {
        let chars = text.unicodeScalars.map { String($0) }
        var out: [ZhPiece] = []
        var i = 0
        for part in code.components(separatedBy: "|") {
            guard i < chars.count else { break }
            if part.isEmpty {
                out.append(ZhPiece(text: [chars[i]], tw: nil, lu: nil)); i += 1; continue
            }
            let sides = part.components(separatedBy: "/")
            let tw = sides[0].components(separatedBy: " ")
            let lu = sides.count > 1 ? sides[1].components(separatedBy: " ") : nil
            let n = min(tw.count, chars.count - i)
            out.append(ZhPiece(text: Array(chars[i..<i + n]), tw: tw, lu: lu))
            i += n
        }
        while i < chars.count { out.append(ZhPiece(text: [chars[i]], tw: nil, lu: nil)); i += 1 }
        return out.indices.map { reread(out, $0) }
    }

    /// characters the dictionary data reads wrongly on their own in a sentence: 地 after a doubled word (慢慢地) is
    /// ˙ㄉㄜ, 更 (更好) is ㄍㄥˋ unless it's a watch of the night (三更), 都會 before a verb is ㄉㄡ ㄏㄨㄟˋ
    private static func reread(_ ps: [ZhPiece], _ i: Int) -> ZhPiece {
        let p = ps[i]
        guard let first = p.text.first, first == "地" || first == "更" || first == "都", let tw = p.tw else { return p }
        let before = i > 0 ? ps[i - 1].text : [], next = i + 1 < ps.count ? ps[i + 1].text.first ?? "" : ""
        if p.text == ["地"], tw == ["ㄉㄧˋ"] {
            let last = Array((i > 1 ? ps[i - 2].text : []) + before).suffix(2)
            if last.count == 2, last.first == last.last { return ZhPiece(text: p.text, tw: ["˙ㄉㄜ"], lu: nil) }
        } else if p.text == ["更"], tw == ["ㄍㄥ"] {
            if !"一二兩三四五初幾殘深打坐絕移夜司巡".contains(before.last ?? "　"), !"鼓漏籌夫".contains(next.isEmpty ? "　" : next) {
                return ZhPiece(text: p.text, tw: ["ㄍㄥˋ"], lu: nil)
            }
        } else if p.text == ["都", "會"], tw.first == "ㄉㄨ", let b = before.last, b != "大", let u = next.unicodeScalars.first,
                  Zhuyin.isHan(u), !"區的裡中女生地化型人是之與和".contains(next) {
            return ZhPiece(text: p.text, tw: ["ㄉㄡ", "ㄏㄨㄟˋ"], lu: nil)
        }
        return p
    }

    private static let pinyinPunct: [String: String] = [
        "，": ", ", "。": ". ", "、": ", ", "？": "? ", "！": "! ", "：": ": ", "；": "; ",
        "「": "“", "」": "” ", "『": "‘", "』": "’ ", "（": " (", "）": ") ", "…": "…", "—": "—", "─": "—"]

    /// a word of a sentence's syllables (四川話: the dictionary word's 四川話 reading, when it has one)
    func pieceSyl(_ p: ZhPiece, _ place: Int) -> [String]? {
        if place == 2, let tw = p.tw, let s = scByWord[p.text.joined() + "\t" + tw.joined(separator: " ")] { return s }
        return p.syl(place)
    }

    /// a sentence's reading (0 拼音, 1 注音); `blank` = the word to leave out (例句填空)
    func sentence(_ ps: [ZhPiece], _ mode: Int, _ place: Int, blank: String? = nil, colours: Int = ToneColors.system) -> AttributedString {
        var out = AttributedString()
        var prevWord = false
        for p in ps {
            if let syl = pieceSyl(p, place) {
                if prevWord { out += AttributedString(" ") }
                if let blank, p.text.joined() == blank {
                    out += AttributedString("＿＿")
                } else {
                    // characters that aren't 漢字 inside a word (a comma in a saying) stay as they are
                    var word = AttributedString(), sy: [String] = []
                    func flush() { if !sy.isEmpty { word += reading(sy, mode, colours: colours); sy = [] } }
                    for (i, s) in syl.enumerated() {
                        if s == "_" {
                            flush()
                            let ch = i < p.text.count ? p.text[i] : ""
                            word += AttributedString(mode == 0 ? (Self.pinyinPunct[ch] ?? ch) : ch)
                        } else { sy.append(s) }
                    }
                    flush()
                    out += word
                }
                prevWord = true
            } else {
                let ch = p.text.joined()
                if mode == 0 {
                    if let q = Self.pinyinPunct[ch] { out += AttributedString(q); prevWord = false; continue }
                    if ch.allSatisfy({ $0.isNumber || $0.isLetter }) {
                        if prevWord { out += AttributedString(" ") }
                        out += AttributedString(ch); prevWord = true; continue
                    }
                }
                out += AttributedString(ch)
                prevWord = false
            }
        }
        // no space before punctuation; spaces not doubled
        var s = out
        while let r = s.range(of: "  ") { s.replaceSubrange(r, with: AttributedString(" ")) }
        for p in [" ,", " .", " ?", " !", " :", " ;", " )", " ”", " ’"] {
            while let r = s.range(of: p) { s.replaceSubrange(r, with: AttributedString(String(p.dropFirst()))) }
        }
        while let f = s.characters.first, f == " " { s.characters.removeFirst() }
        while let l = s.characters.last, l == " " { s.characters.removeLast() }
        // a sentence in 拼音 starts with a capital letter
        if mode == 0, lang == 1, let i = s.characters.firstIndex(where: { $0.isLetter }) {
            let ch = s.characters[i]
            s.characters.replaceSubrange(i...i, with: String(ch).uppercased())
        }
        return s
    }

    /// a sentence's 漢字, in tone colours when they're on
    func sentenceHan(_ ps: [ZhPiece], _ place: Int, base: Color, blank: String? = nil, colours: Int = ToneColors.system) -> AttributedString {
        var out = AttributedString()
        // 日語: kanji, hiragana and katakana each in their colour
        if isJa {
            for p in ps {
                if let blank, p.text.joined() == blank { var a = AttributedString("＿＿"); a.swiftUI.foregroundColor = base; out += a; continue }
                let t = p.text.joined()
                // (a particle in its colour, an ending word (です, ます) and a form's ending (食べ|ました) in theirs)
                if colours != 0 && p.jaKind != 0 {
                    var a = AttributedString(t); a.swiftUI.foregroundColor = p.jaKind == 1 ? JaColors.particle : JaColors.suffix; out += a
                } else if colours != 0, let b = p.base, t != b {
                    let tc = Array(t), bc = Array(b)
                    var k = 0
                    while k < tc.count && k < bc.count && tc[k] == bc[k] { k += 1 }
                    // (the stem stays the word's: 食べ of 食べました; a whole kana word's ending is what's after its stem)
                    if k == tc.count || k == 0 { out += hanText(t, [], base: base, colours: colours) }
                    else {
                        out += hanText(String(tc[..<k]), [], base: base, colours: colours)
                        var a = AttributedString(String(tc[k...])); a.swiftUI.foregroundColor = JaColors.suffix; out += a
                    }
                } else {
                    out += hanText(t, [], base: base, colours: colours)
                }
            }
            return out
        }
        for p in ps {
            if let blank, p.text.joined() == blank {
                var a = AttributedString("＿＿"); a.swiftUI.foregroundColor = base; out += a; continue
            }
            var last = 1, lastSyl = ""
            for (i, ch) in p.text.enumerated() {
                var a = AttributedString(Simp.show(ch))
                if let syl = pieceSyl(p, place), i < syl.count, syl[i] != "_" {
                    let t = syl[i] == "-" ? last : Zhuyin.tone(syl[i])
                    if syl[i] != "-" { lastSyl = syl[i] }
                    last = t
                    a.swiftUI.foregroundColor = tint(lastSyl, t, colours) ?? base
                } else {
                    a.swiftUI.foregroundColor = base
                }
                out += a
            }
        }
        return out
    }

    // MARK: cards

    /// the entry as a card (the same shape as a 台語 card)
    func card(_ i: Int, list: Int = Lang.zhList) -> Card {
        let e = entries[i]
        let defs0: [Def] = e.shownSenses.map(\.s).map { s in
            Def(p: "", t: s.text, x: s.ex.map { x in
                // (客語: the sentences aren't split into words; they're written for the word)
                let blankable = x.h != e.h && x.h.contains(e.h) && (isHak || isSv || Self.pieces(x).contains { $0.text.joined() == e.h })
                // (the reading is worked out when it's shown: Store.exampleRom)
                // (客語: no voice reads it, and the sentences have no reading word by word)
                return Example(h: Simp.show(x.h), r: [""], z: x.src, n: isHak ? "" : "tts:" + x.h,
                               bh: blankable ? Simp.show(x.h.replacingOccurrences(of: e.h, with: "＿＿")) : nil,
                               br: blankable ? [""] : nil, w: x.code.isEmpty ? nil : x.code)
            }, sy: nil, an: nil)
        }
        // 瑞典語: the Chinese meanings (when there are) before the English ones
        let zh = isSv ? e.svZh : []
        // (只有中文: the English meanings' sentences kept, without the English)
        let defs1 = isSv && e.svHideEnglish ? defs0.map { Def(p: $0.p, t: "", x: $0.x, sy: nil, an: nil) }.filter { !$0.x.isEmpty } : defs0
        var defs = defs1
        if isSv {
            // (瑞典語, 英語: the languages in the order 設定 says; 英語's Swedish words too)
            let parts: [(Int, [Def])] = [
                (0, zh.isEmpty ? [] : [Def(p: e.svZhGuessed ? "中≈" : "中", t: zh.joined(separator: isEn ? "；" : "、"), x: [], sy: nil, an: nil)]),
                (1, e.enSv.isEmpty ? [] : [Def(p: "瑞", t: e.enSv.joined(separator: "、"), x: [], sy: nil, an: nil)]),
                (2, defs1)]
            let first = e.firstLang
            defs = parts.filter { $0.0 == first }.flatMap { $0.1 } + parts.filter { $0.0 != first }.flatMap { $0.1 }
        }
        // 日語: the languages 設定 says, in its order (a word without any written: its English)
        if isJa {
            let langs = e.jaLangs
            let english = langs.contains(2) ? defs0 : defs0.map { Def(p: "", t: "", x: $0.x, sy: nil, an: nil) }.filter { !$0.x.isEmpty }
            defs = langs.filter { $0 != 2 }.map { l in Def(p: l == 0 ? "中" : "瑞", t: e.jaMeanings(l).joined(separator: l == 0 ? "；" : "、"), x: [], sy: nil, an: nil) }
            if langs.first == 2 { defs = english + defs } else { defs += english }
        }
        if (isSv || isJa) && e.own && e.ownIn >= 0, let d = defs0.first {
            // (a word of your own: its meaning, in the language you wrote it in)
            defs = [Def(p: ["中", "瑞", ""][e.ownIn], t: d.t, x: d.x, sy: nil, an: nil)]
        }
        if defs.isEmpty { defs = defs0 }
        let variant: [String: Variant]? = e.lu.map { lu in
            ["1": Variant(r: [readingPlain(lu, 0)], z: readingPlain(lu, 1))]
        }
        return Card(k: e.k, h: isJa ? JaLook.head(e) : Simp.show(e.h), r: [readingPlain(e.tw, 0)], z: isEn ? "" : readingPlain(e.tw, 1), a: nil, g: "", d: defs,
                    c: nil, zo: nil, v: variant, o: nil, s: nil,
                    t: e.spec == 1 ? "臺灣特有" : (e.spec == 2 ? "大陸特有" : (e.spec == Self.sichuanSpec ? "四川話" : nil)),
                    sy: nil, an: nil, cats: e.level(list) > 0 ? [e.level(list)] : nil, zs: e.tw, zl: e.lu, web: e.audio, zc: e.sc, zcKind: e.scKind)
    }

    // MARK: looking up

    struct Found {
        var words: [Int] = []          // the word itself (漢字 or reading)
        var starts: [Int] = []         // words starting with it
        var contains: [Int] = []       // words with it inside
        var defs: [Int] = []           // meanings that mention it
        var english: [Int] = []        // English meanings with the word
        var swedish: [Int] = []        // 華語: Swedish meanings with the word
        var swedishWord = ""           // … and the word they were found by (noggrant: noggrann)
        var swedishPlace = 2           // … shown 0 above everything else, 1 after the words themselves, 2 after the English
        var mandarin: [Int] = []       // 粵語: the words for this 華語 word (華語 → 粵語)
        var englishFirst = false       // the English meanings shown before the readings
        var tones: [Int] = []          // words with these tones
        var toneLabel = ""
        /// several words searched at once (陰謀論 → 陰謀, 論; or 陰謀 論): each word and its entries
        var parts: [String] = []
        var partWords: [[Int]] = []
        /// 結合鑲嵌: the expression (not a word of the dictionary) taken apart, its parts above
        var interleave: Interleave.Split? = nil
        /// 瑞典語: a compound the dictionary doesn't have, in its parts
        var svEst: SvEstimate? = nil
        /// 瑞典語: words found through the English of a 華語 word (汽車 → car → bil), and that English
        var svVia: [Int] = []
        var svViaEnglish = ""
        /// 瑞典語, 英語: no word found as it was searched (only a compound worked out, or words with it inside):
        /// Gemini is asked too
        /// only your own words found, nothing of the dictionary's (Gemini is asked too)
        var onlyOwn = false
        var weak: Bool { words.isEmpty && starts.isEmpty && svVia.isEmpty && mandarin.isEmpty && defs.isEmpty && english.isEmpty && swedish.isEmpty && parts.isEmpty && tones.isEmpty }
        var empty: Bool { svEst == nil && svVia.isEmpty && mandarin.isEmpty && parts.isEmpty && words.isEmpty && starts.isEmpty && contains.isEmpty && defs.isEmpty && english.isEmpty && swedish.isEmpty && tones.isEmpty }
    }

    /// the tones of a word as digits ("34", 0 = light tone)
    func toneDigits(_ e: ZhEntry, _ place: Int) -> String {
        e.syl(place).filter { $0 != "-" && $0 != "_" }.map { String(Zhuyin.tone($0)) }.joined()
    }

    /// (四川話's own words only when 讀音 = 四川話)
    /// your own words (自訂) whose word or meaning has the search (as typed, or in small letters): listed first, so a
    /// word you added always shows
    func ownHits(_ q0: String) -> [Int] {
        let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !Segmenter.isPattern(q), q.range(of: #"^[0-9\s-]+$"#, options: .regularExpression) == nil else { return [] }
        let low = q.lowercased()
        var out: [Int] = []
        var i = entries.count - 1
        while i >= 0, entries[i].own {
            let e = entries[i]
            if e.h.lowercased().contains(low) || (e.alt?.contains(q) ?? false) || e.senseTexts.contains(where: { $0.lowercased().contains(low) })
                || e.jp.contains(where: { $0.contains(q) }) || (e.en?.lowercased().contains(low) ?? false) { out.append(i) }
            i -= 1
        }
        return out.reversed()
    }

    func search(_ q1: String, place: Int = 0) -> Found {
        let q0 = Segmenter.tidy(q1)
        var f = searchSorted(q0, place: place)
        // (是嗎？: no word like that, so the ? was a question mark)
        if f.empty, Segmenter.isPattern(q0), Segmenter.endsAsking(q0) {
            let b = Segmenter.bare(q0)
            if !b.isEmpty, !Segmenter.isPattern(b) { return search(b, place: place) }
        }
        withOwn(&f, q0)
        let all = f.words + f.starts + f.contains + f.defs + f.english + f.swedish + f.mandarin + f.svVia + f.tones + f.partWords.joined()
        f.onlyOwn = !all.isEmpty && all.allSatisfy { $0 < entries.count && entries[$0].own } && f.svEst == nil
        return f
    }

    private func withOwn(_ f: inout Found, _ q0: String) {
        // (one found already stays in its place, moved to the front of its list; the others go first in 「…」)
        let own = ownHits(q0)
        guard !own.isEmpty else { return }
        let s = Set(own)
        func front(_ l: inout [Int]) { l = l.filter { s.contains($0) } + l.filter { !s.contains($0) } }
        front(&f.words); front(&f.english); front(&f.swedish); front(&f.svVia); front(&f.mandarin); front(&f.starts); front(&f.contains); front(&f.defs)
        let shown = Set(f.words + f.english + f.swedish + f.svVia + f.mandarin + f.starts + f.contains + f.defs + f.tones)
        let rest = own.filter { !shown.contains($0) }
        if !rest.isEmpty { f.words = rest + f.words }
    }

    private func searchSorted(_ q0: String, place: Int = 0) -> Found {
        var f = search0(q0, place: place)
        // the core order of what's found in the meanings: the more common the higher, the longer the meaning that
        // matched the lower
        do {
            let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
            let core: (String, Int) -> Double = { _, i in
                let e = self.entries[i]
                let len = (e.senses.first { $0.text.contains(q) }?.text.count) ?? 20
                return log2(Double(i) + 2) + 0.15 * Double(len)
            }
            if !q.isEmpty { f.defs = SearchOrder.sort(f.defs, ["c"], core) }
        }
        // (設定 → 詞典 → 搜尋結果的順序: 自己排)
        let keys = SearchOrder.chosen.filter { SearchOrder.usable($0, lang) }
        if !keys.isEmpty {
            let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
            let m: (String, Int) -> Double = { k, i in
                let e = self.entries[i]
                switch k {
                case "freq": return Double(i)
                case "exact": return e.h == q || e.alt == q || (e.senses.first?.text.components(separatedBy: "。").first ?? "") == q ? 0 : 1
                case "short": return Double(e.h.count)
                case "level":
                    let l = Lang.zhList == 1 ? e.tocfl : e.hsk
                    return l > 0 ? Double(l) : 99
                default: return 0
                }
            }
            f.words = SearchOrder.sort(f.words, keys, m); f.starts = SearchOrder.sort(f.starts, keys, m)
            f.contains = SearchOrder.sort(f.contains, keys, m); f.defs = SearchOrder.sort(f.defs, keys, m)
            f.english = SearchOrder.sort(f.english, lang == 1 ? keys.filter { $0 != "freq" } : keys, m); f.mandarin = SearchOrder.sort(f.mandarin, keys, m)
        }
        guard lang == 1, place != 2 else { return f }
        let keep: (Int) -> Bool = { self.entries[$0].spec != Self.sichuanSpec }
        f.words = f.words.filter(keep); f.starts = f.starts.filter(keep); f.contains = f.contains.filter(keep)
        f.defs = f.defs.filter(keep); f.english = f.english.filter(keep); f.swedish = f.swedish.filter(keep); f.tones = f.tones.filter(keep)
        f.partWords = f.partWords.map { $0.filter(keep) }
        f.mandarin = []
        return f
    }

    private func search0(_ q0: String, place: Int) -> Found {
        let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        var f = Found()
        guard !q.isEmpty else { return f }
        // 日語 (* and ? still go to the common search below)
        let pattern = Segmenter.isPattern(q)
        if isJa, !pattern { return searchJa(q) }
        if isSv, !pattern { return searchSv(q) }
        // only tone numbers: words with those tones, one per syllable (0 or 5 = light tone): 34、3-4、1 0
        if q.allSatisfy({ "012345678 -,，、".contains($0) }), q.contains(where: { $0.isNumber }) {
            let want = lang != 1 ? String(q.filter { $0.isNumber }) : String(q.filter { $0.isNumber }.map { $0 == "5" ? "0" : $0 })
            f.toneLabel = want.map(String.init).joined(separator: "-")
            for (i, e) in entries.enumerated() where !e.onlySee && e.senseCount > 0 {
                if toneDigits(e, place) == want { f.tones.append(i); if f.tones.count >= 500 { break } }
            }
            return f
        }
        // * = one or more characters, ? = exactly one (the same as in 台語): 人* 、*子、*水*、?子
        let wild = q.replacingOccurrences(of: "＊", with: "*").replacingOccurrences(of: "？", with: "?")
        if pattern {
            var pat = "^"
            for ch in wild {
                switch ch {
                case "*": pat += ".+"
                case "?": pat += "."
                default: pat += NSRegularExpression.escapedPattern(for: String(ch))
                }
            }
            pat += "$"
            guard let re = try? NSRegularExpression(pattern: pat) else { return f }
            func hit(_ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
            for (i, e) in entries.enumerated() where hit(e.h) || (e.alt.map(hit) ?? false) {
                f.words.append(i)
                if f.words.count >= 500 { break }
            }
            return f
        }
        let scalars = q.unicodeScalars
        // 粵語: the words for a 華語 word (聊天 → 傾偈, 吹水…); 四川話 too (聊天 → 擺龍門陣, 日白…)
        // 客語: the words whose meaning is that 華語 word (聊天 → 打嘴鼓…)
        if isYue || isHak || lang == 1, let ms = byMandarin[q] { f.mandarin = ms }
        // 結合鑲嵌 the dictionary doesn't have (憑心藉筆 → 憑藉 + 心 + 筆; 生龍活虎 → 生活 + 龍虎), before the words
        // one after another
        let woven = (isJa || isSv || isEn || byHan[q] != nil) ? nil : Interleave.split(q, isWord: { byHan[$0] != nil })
        if let ps = woven?.parts ?? Segmenter.parts(q, maxLen: maxLen, cut: lang == 1 && !isJa ? { [unowned self] in self.searchParts($0) } : nil,
                                                       isWord: { byHan[$0] != nil }) {
            f.parts = ps
            f.interleave = woven
            f.partWords = ps.map { byHan[$0] ?? byHan[$0.lowercased()] ?? [] }
            // (陰謀論 itself may still be inside longer words)
            if q.unicodeScalars.allSatisfy({ Zhuyin.isHan($0) }) {
                for (i, e) in entries.enumerated() where e.h.contains(q) || (e.alt?.contains(q) ?? false) {
                    f.contains.append(i); if f.contains.count >= 150 { break }
                }
            }
            return f
        }
        if scalars.contains(where: { Zhuyin.isHan($0) }) {
            f.words = byHan[q] ?? []
            var seen = Set(f.words)
            for (i, e) in entries.enumerated() where e.h != q {
                if e.h.hasPrefix(q) || (e.alt?.hasPrefix(q) ?? false) {
                    if f.starts.count < 150, seen.insert(i).inserted { f.starts.append(i) }
                } else if e.h.contains(q) || (e.alt?.contains(q) ?? false) {
                    if f.contains.count < 150, seen.insert(i).inserted { f.contains.append(i) }
                }
                if f.starts.count >= 150 && f.contains.count >= 150 { break }
            }
            // (the dictionary's SQLite copy: its meanings are searched there, not read one by one)
            if let sql = entries.first?.sql {
                for r in sql.rowsWithText(q, limit: 400) where r < entries.count && !seen.contains(r) {
                    f.defs.append(r); if f.defs.count >= 80 { break }
                }
                if f.defs.count < 80 {
                    for i in entries.indices where entries[i].sql == nil && !seen.contains(i) && !f.defs.contains(i) {
                        if entries[i].senseTexts.contains(where: { $0.contains(q) }) { f.defs.append(i); if f.defs.count >= 80 { break } }
                    }
                }
            } else {
                for (i, e) in entries.enumerated() where !seen.contains(i) {
                    if e.senseTexts.contains(where: { $0.contains(q) }) { f.defs.append(i); if f.defs.count >= 80 { break } }
                }
            }
            return f
        }
        if scalars.contains(where: { (0x3100...0x312F).contains($0.value) }) {
            let z = q.filter { !$0.isWhitespace }
            let toned = z.contains { "ˊˇˋ˙".contains($0) }
            f.words = (toned ? byZyToned[z] : byZy[Zhuyin.bare(z)]) ?? []
            return f
        }
        // 拼音: with or without tone numbers
        // (粵語: 粵拼, its tone numbers 1–6 are all kept)
        let p = lang != 1 ? Zhuyin.plain(q) : Zhuyin.plain(q).replacingOccurrences(of: "5", with: "").replacingOccurrences(of: "0", with: "")
        let toned = p.contains { $0.isNumber }
        f.words = (toned ? byToned[p] : byPlain[p]) ?? []
        // (lu, nu typed for lü, nü: those words after the lu ones)
        if lang == 1, !p.contains("v") {
            let alt = p.replacingOccurrences(of: "(^|[^a-z])?([ln])u(?![aeiou])", with: "$1$2v", options: .regularExpression)
            if alt != p, let more = (toned ? byToned[alt] : byPlain[alt]) {
                var seen = Set(f.words)
                for i in more where seen.insert(i).inserted { f.words.append(i) }
            }
        }
        if !toned && f.words.count < 30 {
            var seen = Set(f.words)
            for (_, v) in byPlain.prefixed(p) {
                for i in v where seen.insert(i).inserted { f.starts.append(i) }
                if f.starts.count > 120 { break }
            }
            f.starts.sort()
        }
        if !toned {
            let h = englishHits(q)
            f.english = h.list
            // an English word that's also spelled like a syllable ("me", "I"): the English first, when a meaning is
            // just that word
            f.englishFirst = h.best <= 1
            // 華語: Swedish too (allvarlig → 嚴重). A word of both languages (barn): the Swedish above the English when the
            // meanings are shown in Swedish; one that's also pinyin (man, ta): after the words read like that
            if lang == 1 {
                let s = swedishLook.hits(q)
                f.swedish = s.list
                f.swedishWord = s.word
                if s.exact, ZhMeaning.showSv || !f.englishFirst { f.swedishPlace = f.words.isEmpty ? 0 : 1 }
            }
        }
        return f
    }

    /// 日語: the word itself (kanji, kana or rōmaji), the dictionary word of a form (食べなかった → 食べる), the
    /// words starting with it, the words with it inside, and the English meanings (a meaning that is just the word
    /// first: "eat" → 食べる before 食う before 食事)
    /// 瑞典語: the word or one of its forms (bilarna → bil), words that start with it, words with it inside, English,
    /// and the Chinese meanings (汽車 → bil)
    /// 瑞典語: the entries of a word or one of its forms (bilarna → bil)
    func svIndices(_ word: String) -> [Int] { byPlain[word.lowercased()] ?? [] }
    /// 瑞典語: a word as written in a sentence, in its morphemes (Hittade → Hitt|ade); [] when it isn't here
    /// 瑞典語: a word the dictionary has without its parts (jobbigt, Arvsfonden), its parts worked out by the rules
    /// ("text:kind" each; [] when there's nothing to work out); kept, as lists and cards ask often
    func svWordSyl(_ w: String) -> [String] {
        guard isSv, !isEn, !svFinal, w.count >= 5, !w.contains(" ") else { return [] }
        svLock.lock()
        let had = svSylCache[w]
        svLock.unlock()
        if let had { return had }
        var out: [String] = []
        if let est = svEstimate(w, skipSelf: true), est.ms.count > 1 { out = est.ms.map(\.code) }
        svLock.lock()
        if svSylCache.count > 6000 { svSylCache.removeAll() }
        svSylCache[w] = out
        svLock.unlock()
        return out
    }

    /// (a compound the dictionary doesn't have: its parts', varning|s|område|t)
    func svMorphemes(ofWord w: String) -> [SvMorpheme] {
        let r = Self.svWordMorphemes(w, entries, byPlain[w.lowercased()] ?? [])
        if !r.isEmpty { return r }
        // (worked out once: the sentences ask again each time they're drawn)
        svLock.lock()
        let had = svCache[w]
        svLock.unlock()
        if let had { return had }
        var out: [SvMorpheme] = []
        if let est = svEstimate(w) { out = est.ms }
        else if let i = svInflected(w) { out = SvMorpheme.forForm(w, lemma: entries[i].h, SvMorpheme.parse(entries[i].tw)) }
        svLock.lock()
        if svCache.count > 4000 { svCache.removeAll() }
        svCache[w] = out
        svLock.unlock()
        return out
    }

    private func searchSv(_ q: String) -> Found {
        var f = Found()
        var seen = Set<Int>()
        func take(_ is_: [Int]) -> [Int] { is_.sorted().filter { seen.insert($0).inserted } }
        let low = q.lowercased()
        let han = q.unicodeScalars.contains { Zhuyin.isHan($0) }
        // a sentence, or words one after another: each on its own (not a phrase the dictionary has, nor one of its meanings')
        if !han, byPlain[low] == nil, case let ws = Segmenter.words(low), ws.count > 1,
           isEn ? !entries.contains(where: { $0.sw.contains { $0.lowercased() == low } }) : englishHits(q).list.isEmpty {
            DispatchQueue.main.async { SvVia.found = [:] }
            for w in ws where !f.parts.contains(w) && f.parts.count < 80 {
                f.parts.append(w)
                if let l = byPlain[w] { f.partWords.append(l.sorted()) }
                else if !isEn, let i = svInflected(w) { f.partWords.append([i]) }
                else { f.partWords.append([]) }
            }
            return f
        }
        DispatchQueue.main.async { SvVia.found = [:] }
        if han {
            // 華語 / Chinese: the words with it in their Chinese meanings (the ones that are just it first)
            var exact: [Int] = [], inside: [Int] = [], more: [Int] = []
            // (英語: the Chinese lines start with the class, "n. 跑、賽跑")
            let cls = try? NSRegularExpression(pattern: "^\\s*([a-z]+\\.\\s*)+")
            func bare(_ p: String) -> String {
                let t = p.trimmingCharacters(in: .whitespaces)
                guard isEn, let cls else { return t }
                return cls.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "")
            }
            for (i, e) in entries.enumerated() where e.svZhAll.contains(where: { $0.contains(q) }) {
                if e.svZhAll.contains(where: { $0 == q || SvChinese.plain($0) == q || $0.components(separatedBy: CharacterSet(charactersIn: "、，,；;")).contains { bare($0) == q } }) { exact.append(i) } else if inside.count < 200 { inside.append(i) }
            }
            // (瑞典語: the words it's one of the further synonyms of, 更多, after the ones that mean it first of all)
            if isSv && !isEn {
                for (i, e) in entries.enumerated() where e.svZhMore.contains(q) { more.append(i) }
                // (… and the ones whose word is its Swedish in the 華語 dictionary)
                for k in SvChinese.keys(also: q) { if let i = index[k] { more.append(i) } }
            }
            f.english = take(exact) + take(more) + take(inside)
            f.englishFirst = true
            // 華語 → English → 瑞典語 (汽車 → car → bil): marked as guessed
            if let en = svCE[q] {
                var terms: [String] = []
                for t in en.components(separatedBy: "; ") {
                    let x = t.hasPrefix("to ") ? String(t.dropFirst(3)) : t
                    if !x.isEmpty && !terms.contains(x) { terms.append(x) }
                }
                var via: [Int] = []
                for t in terms.prefix(3) { via += englishHits(t).list.prefix(15) }
                f.svVia = take(via)
                f.svViaEnglish = terms.prefix(3).joined(separator: "; ")
                // (their entries say how they were found: the ones found directly don't)
                let note = SvVia(zh: q, en: f.svViaEnglish)
                let direct = Set(f.english.map { entries[$0].k })
                var m: [String: SvVia] = [:]
                for i in f.svVia where !direct.contains(entries[i].k) { m[entries[i].k] = note }
                DispatchQueue.main.async { SvVia.found = m }
            }
            return f
        }
        f.words = take(byPlain[low] ?? [])
        // 英語: the words whose Swedish is it (springa → run), before the English meanings
        if isEn {
            var sv: [Int] = []
            for (i, e) in entries.enumerated() where e.sw.contains(where: { $0.lowercased() == low }) { sv.append(i); if sv.count >= 60 { break } }
            f.svVia = take(sv)
        }
        // (a form the dictionary doesn't list: its word; a compound it doesn't have: its parts)
        if !isEn, f.words.isEmpty, let est = svEstimate(q.trimmingCharacters(in: .whitespaces)) {
            f.svEst = est
            if est.parts.count == 1, let i = est.parts[0].entry { f.words = take([i]) }
        }
        if !isEn, f.words.isEmpty, f.svEst == nil, let i = svInflected(low) { f.words = take([i]) }
        var starts: [Int] = [], inside: [Int] = []
        for (i, e) in entries.enumerated() where !seen.contains(i) {
            let h = e.h.lowercased()
            if h.hasPrefix(low) { if starts.count < 150 { starts.append(i) } }
            else if low.count >= 3, h.contains(low), inside.count < 150 { inside.append(i) }
            if starts.count >= 150 && inside.count >= 150 { break }
        }
        f.starts = take(starts)
        f.contains = take(inside)
        if low.count >= 2 {
            let (list, best) = englishHits(q)
            f.english = list.filter { !seen.contains($0) }
            f.englishFirst = best <= 1 && (f.words.isEmpty || best == 0)
        }
        return f
    }

    private func searchJa(_ q: String) -> Found {
        var f = Found()
        var seen = Set<Int>()
        func take(_ is_: [Int]) -> [Int] { is_.sorted().filter { seen.insert($0).inserted } }
        let latin = q.unicodeScalars.allSatisfy { $0.isASCII }
        let letters = q.lowercased().filter { $0.isLetter }
        var kana = JaKana.hiragana(q)
        if latin, let k = JaKana.fromRomaji(letters) { kana = k }
        var exact = (byHan[q] ?? []) + (byPlain[kana] ?? [])
        if latin { exact += byPlain[letters] ?? [] }
        f.words = take(exact)
        // (a meaning written for the app, in Chinese or Swedish: 吃, äta)
        // (one in plain letters: when it isn't an English word, below)
        if !latin { f.words += take(JaData.find(q).compactMap { index[$0] }) }
        // a form of a word: its dictionary form (only words that conjugate)
        var forms: [Int] = []
        for key in Set([q, kana]) {
            for (base, _) in JaGrammar.deinflect(key) {
                for i in (byHan[base] ?? []) + (byPlain[base] ?? []) where JaGrammar.classOf(entries[i]) != nil { forms.append(i) }
            }
        }
        f.words += take(forms)
        // not a word: the sentence's words (食べたいものがある → 食べる, もの, が, ある)
        if f.words.isEmpty, !latin, q.count > 2 {
            var at = Set<String>()
            for p in convertJa(q) {
                guard p.tw != nil, let e = entry(for: p), let i = index[e.k] else { continue }
                let w = p.text.joined()
                if at.insert(w).inserted, f.parts.count < 80 { f.parts.append(w); f.partWords.append([i]) }
            }
            if f.parts.count > 1 || (f.parts.count == 1 && q != f.parts[0]) { return f }
            f.parts = []; f.partWords = []
        }
        // starting with it, then with it inside
        if !latin || JaKana.fromRomaji(letters) != nil {
            var starts: [Int] = [], inside: [Int] = []
            for (i, e) in entries.enumerated() where !seen.contains(i) {
                let r = i < jaKana.count ? jaKana[i] : ""
                if e.h.hasPrefix(q) || (!kana.isEmpty && r.hasPrefix(kana)) {
                    if starts.count < 150 { starts.append(i) }
                } else if !latin, e.h.contains(q), inside.count < 150 {
                    inside.append(i)
                }
                if starts.count >= 150 && (latin || inside.count >= 150) { break }
            }
            f.starts = take(starts)
            f.contains = take(inside)
        }
        if latin && letters.count >= 1 {
            let h = englishHits(q)
            f.english = h.list
            if h.best > 1 { f.words += take(JaData.find(q).compactMap { index[$0] }) }
            // an English word asked for (no word read that way, or a meaning that's exactly it): English first
            f.englishFirst = h.best <= 1 && (f.words.isEmpty || h.best == 0)
        }
        return f
    }

    /// words whose English meaning has the word(s): a meaning that is just the word first ("eat", "to eat"),
    /// then meanings that start with it, then the rest. Within each: words that give it as their first meaning
    /// first, then the more common words (the entries are in order of how common they are). A meaning with a
    /// note in brackets ("(computing) (coll.) slow") counts one step lower, so 慢 comes before 卡 for "slow".
    /// "to park" (a verb) puts "to park" before "park" (a noun), and the other way round.
    func english(_ q0: String) -> [Int] { englishHits(q0).list }

    /// (and how close the best one is: 0 = a meaning that's exactly the words)
    func englishHits(_ q0: String) -> (list: [Int], best: Int) {
        let q = q0.enFold.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 || q == "i" || q == "a" else { return ([], 9) }
        // (華語: the usual word first, EnglishRank.swift)
        if lang == 1 { return mandarinHits(q, englishTexts) }
        var hits: [(tier: Int, later: Int, i: Int)] = []
        let wantVerb = q.hasPrefix("to ")
        let bare = wantVerb ? String(q.dropFirst(3)) : q
        let inWord = #"[^a-z]"# + NSRegularExpression.escapedPattern(for: bare) + #"[^a-z]"#
        let texts = englishTexts
        for i in texts.indices {
            // (粵語: Wiktionary's meanings are the senses, CC-Canto's / CC-CEDICT's the English)
            let en = texts[i]
            guard !en.isEmpty, en.contains(bare) else { continue }
            var best = 9, bestPos = 1
            for (pos, g0) in en.components(separatedBy: ";").enumerated() {
                // without notes in brackets: "(bound form) to walk" → "to walk"
                var g = g0
                var noted = false
                while let r = g.range(of: #"\([^()]*\)"#, options: .regularExpression) { g.removeSubrange(r); noted = true }
                g = g.trimmingCharacters(in: .whitespaces)
                let isVerb = g.hasPrefix("to ")
                let v = isVerb ? String(g.dropFirst(3)) : g
                var t = 9
                if v == bare { t = 0 }
                else if v.hasPrefix(bare + " ") || v.hasPrefix(bare + ",") { t = 2 }
                else if (" " + v + " ").range(of: inWord, options: .regularExpression) != nil { t = 4 }
                // a verb asked for and a noun found (or the other way round): one step lower
                if t < 9 && isVerb != wantVerb && (wantVerb || t == 0) { t += wantVerb ? 2 : 1 }
                if t < 9 && noted { t += 1 }
                let p = pos == 0 ? 0 : 1
                if t < best || (t == best && p < bestPos) { best = t; bestPos = p }
            }
            if best <= 5 { hits.append((best, bestPos, i)) }
        }
        hits.sort { ($0.tier, $0.later, $0.i) < ($1.tier, $1.later, $1.i) }
        return (Array(hits.prefix(250).map { $0.i }), hits.first?.tier ?? 9)
    }

    /// the entry for a word of a sentence: the one read the way the sentence reads it
    func entry(for p: ZhPiece) -> ZhEntry? {
        if isJa { return (p.jaEntry ?? jaEntry(p.base ?? p.text.joined())).map { entries[$0] } }
        let text = p.text.joined()
        let cands = (byHan[text] ?? []).filter { entries[$0].h == text || entries[$0].alt == text }
        let tw = (p.tw ?? []).filter { $0 != "_" }
        if let i = cands.first(where: { entries[$0].tw.filter { $0 != "_" } == tw }) { return entries[i] }
        return usual(text).map { entries[$0] }
    }

    // MARK: 轉換: splitting text into words

    /// one character on its own in a sentence: the reading it usually has there
    static let aloneReading: [String: String] = [
        "的": "˙ㄉㄜ", "了": "˙ㄌㄜ", "著": "˙ㄓㄜ", "得": "˙ㄉㄜ", "們": "˙ㄇㄣ", "麼": "˙ㄇㄜ", "嗎": "˙ㄇㄚ",
        "呢": "˙ㄋㄜ", "吧": "˙ㄅㄚ", "啊": "˙ㄚ", "都": "ㄉㄡ", "還": "ㄏㄞˊ", "個": "ㄍㄜˋ", "沒": "ㄇㄟˊ",
        "給": "ㄍㄟˇ", "那": "ㄋㄚˋ", "哪": "ㄋㄚˇ", "誰": "ㄕㄟˊ", "會": "ㄏㄨㄟˋ", "要": "ㄧㄠˋ", "說": "ㄕㄨㄛ",
        "為": "ㄨㄟˋ", "中": "ㄓㄨㄥ", "好": "ㄏㄠˇ", "看": "ㄎㄢˋ", "只": "ㄓˇ", "長": "ㄔㄤˊ", "重": "ㄓㄨㄥˋ",
        "地": "ㄉㄧˋ", "大": "ㄉㄚˋ", "和": "ㄏㄜˊ", "把": "ㄅㄚˇ", "少": "ㄕㄠˇ", "種": "ㄓㄨㄥˇ", "行": "ㄒㄧㄥˊ", "更": "ㄍㄥˋ"]

    /// the usual entry for a word
    /// a word's 近義詞 and 反義詞 for this reading. The dictionary file gives them by the written word, so every
    /// reading of it had the same (睡覺 shuìjué, wake up, had 就寢 too): a word written the same with several readings
    /// keeps each 近 / 反 word only for the reading whose meanings share the most with that word's
    func links(_ e: ZhEntry) -> (syn: [String], ant: [String]) {
        guard !e.syn.isEmpty || !e.ant.isEmpty,
              let sibs = byHan[e.h]?.filter({ entries[$0].h == e.h && entries[$0].k != e.k && (!entries[$0].syn.isEmpty || !entries[$0].ant.isEmpty) }),
              !sibs.isEmpty else { return (e.syn, e.ant) }
        func hans(_ t: String) -> Set<Character> { Set(t.filter { $0.unicodeScalars.first.map(Zhuyin.isHan) ?? false }) }
        func meaning(_ x: ZhEntry) -> Set<Character> { hans(x.senses.map(\.text).joined()).subtracting(hans(e.h)) }
        let all = [e] + sibs.map { entries[$0] }
        let mine = all.map(meaning)
        func keep(_ w: String) -> Bool {
            guard let i = usual(w) else { return true }
            let other = meaning(entries[i]).union(hans(w))
            let scores = mine.map { $0.intersection(other).count }
            let best = scores.max() ?? 0
            // (nothing to tell them apart, or a tie: the word's usual reading keeps it)
            if best == 0 || scores.filter({ $0 == best }).count > 1 { return usual(e.h).map { entries[$0].k == e.k } ?? true }
            return scores[0] == best
        }
        return (e.syn.filter(keep), e.ant.filter(keep))
    }

    func usual(_ han: String) -> Int? {
        guard let is_ = byHan[han]?.filter({ entries[$0].h == han || entries[$0].alt == han }), !is_.isEmpty else { return nil }
        if is_.count == 1 { return is_[0] }
        if lang == 1, let want = Self.aloneReading[han], let i = is_.first(where: { entries[$0].tw.first == want }) { return i }
        return is_.max { entries[$0].senseCount < entries[$1].senseCount }
    }

    /// (華語) where a word is in the dictionary: 0 the most common (the entries are in that order)
    func rankOf(_ w: String) -> Int? { byHan[w]?.filter { entries[$0].h == w || entries[$0].alt == w }.min() }

    /// (華語) a search's words: each as the dictionary writes it (台灣 → 臺灣); a name's or number's characters each alone
    func searchParts(_ q: String) -> [String] {
        let cs = q.unicodeScalars.map { String($0) }
        return zhTokens(cs).flatMap { t -> [String] in
            if t.kind == .word, let f = t.form { return [f] }
            return Array(cs[t.start..<t.end])
        }
    }

    /// 華語's words (ZhSegment: the most likely words, as the add-on and Android; numbers together; 台灣 found as 臺灣;
    /// a foreign name whole)
    func zhTokens(_ chars: [String]) -> [ZhSegment.Token] {
        ZhSegment.split(chars, rank: { [unowned self] in self.rankOf($0) }, nc: cardCount, n: entries.count)
    }

    /// text split into the dictionary's words (華語: ZhSegment; the others: fewest words, then the more common ones),
    /// with readings
    func convert(_ text: String) -> [(text: String, entry: Int?)] {
        let chars = text.unicodeScalars.map { String($0) }
        let n = chars.count
        guard n > 0 else { return [] }
        if lang == 1 && !isJa {
            var out: [(text: String, entry: Int?)] = []
            for t in zhTokens(chars) {
                if t.kind == .word, let f = t.form {
                    out.append((chars[t.start..<t.end].joined(), usual(f)))
                } else {
                    for k in t.start..<t.end { out.append((chars[k], ZhSegment.isHan(chars[k]) ? usual(chars[k]) : nil)) }
                }
            }
            return out
        }
        var best = [(Int, Int)?](repeating: nil, count: n + 1)
        var back = [(Int, Int?)](repeating: (0, nil), count: n + 1)
        best[0] = (0, 0)
        for i in 0..<n {
            guard let cur = best[i] else { continue }
            let (cnt, sc) = cur
            var cands: [(Int, Int?)] = []
            if let u = chars[i].unicodeScalars.first, Zhuyin.isHan(u) {
                var L = min(maxLen, n - i)
                while L >= 1 {
                    let w = chars[i..<i + L].joined()
                    if let e = usual(w) { cands.append((i + L, e)) }
                    L -= 1
                }
            }
            if cands.isEmpty { cands.append((i + 1, nil)) }
            for (j, e) in cands {
                let ns = (cnt + 1, sc + (e ?? entries.count))
                if best[j] == nil || ns < best[j]! { best[j] = ns; back[j] = (i, e) }
            }
        }
        var out: [(text: String, entry: Int?)] = []
        var j = n
        while j > 0 { let (i, e) = back[j]; out.append((chars[i..<j].joined(), e)); j = i }
        return out.reversed()
    }

    /// 轉換: the text as pieces with readings (一 / 不 change their tone before another syllable)
    func convertPieces(_ text: String) -> [ZhPiece] {
        if isJa { return convertJa(text) }
        var ps: [ZhPiece] = []
        func add(_ t: String, _ e: Int?) {
            let chars = t.unicodeScalars.map { String($0) }
            if let e {
                let en = entries[e]
                // the entry's syllables, one per character (a comma inside a saying has none)
                var tw: [String] = [], lu: [String] = [], k = 0
                for ch in chars {
                    if let u = ch.unicodeScalars.first, Zhuyin.isHan(u), k < en.tw.count {
                        tw.append(en.tw[k]); lu.append(en.lu.map { k < $0.count ? $0[k] : en.tw[k] } ?? en.tw[k]); k += 1
                    } else { tw.append("_"); lu.append("_") }
                }
                ps.append(ZhPiece(text: chars, tw: tw, lu: en.lu == nil ? nil : lu))
            } else {
                for ch in chars { ps.append(ZhPiece(text: [ch], tw: nil, lu: nil)) }
            }
        }
        if lang == 1 {
            let chars = text.unicodeScalars.map { String($0) }
            for t in zhTokens(chars) {
                switch t.kind {
                case .word: add(chars[t.start..<t.end].joined(), t.form.flatMap { usual($0) })
                case .name:
                    // a foreign name: one piece, each character with its own reading (sounds, not words)
                    let cs = Array(chars[t.start..<t.end])
                    ps.append(ZhPiece(text: cs, tw: cs.map { ch in usual(ch).flatMap { entries[$0].tw.first } ?? "_" }, lu: nil))
                default:
                    for k in t.start..<t.end { add(chars[k], ZhSegment.isHan(chars[k]) ? usual(chars[k]) : nil) }
                }
            }
        } else {
            for (t, e) in convert(text) { add(t, e) }
        }
        if lang != 1 { return ps }      // (一 / 不 changing tone is 華語's)
        let num = Set("〇零一二三四五六七八九十百千萬億兩第".map { String($0) })
        for i in ps.indices where ps[i].text == ["一"] || ps[i].text == ["不"] {
            guard i + 1 < ps.count, let next = ps[i + 1].tw?.first, next != "_" else { continue }
            if ps[i].text == ["一"] && ((i > 0 && num.contains(ps[i - 1].text.last ?? "")) || num.contains(ps[i + 1].text.first ?? "")) { continue }
            let t = Zhuyin.tone(next)
            var new: String?
            if ps[i].text == ["不"] { if t == 4 { new = "ㄅㄨˊ" } }
            else if t == 4 { new = "ㄧˊ" } else if (1...3).contains(t) { new = "ㄧˋ" }
            if let new { ps[i] = ZhPiece(text: ps[i].text, tw: [new], lu: nil) }
        }
        return ps.indices.map { Self.reread(ps, $0) }
    }
}

// MARK: - reading aloud (the device's own 華語 voice)

@MainActor
final class ZhSpeech: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = ZhSpeech()
    private let synth = AVSpeechSynthesizer()
    var onFinish: (() -> Void)?
    /// what's being read now: a word stopped for this one tells that it stopped a moment later, and isn't its end
    private var now: AVSpeechUtterance?

    override init() {
        super.init()
        synth.delegate = self
    }

    /// the best voice the device has: 粵語 (香港 Cantonese), or 華語 (臺灣 / 大陸); nil = no Cantonese voice
    static func voice(yue: Bool) -> AVSpeechSynthesisVoice? {
        let want = yue ? ["zh-HK", "yue-CN", "yue-HK"] : [Lang.zhPlace >= 1 ? "zh-CN" : "zh-TW", "zh-TW", "zh-CN"]
        let all = AVSpeechSynthesisVoice.speechVoices()
        for w in want {
            if let best = all.filter({ $0.language == w }).max(by: { $0.quality.rawValue < $1.quality.rawValue }) { return best }
        }
        return yue ? nil : AVSpeechSynthesisVoice(language: "zh-TW")
    }

    func speak(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        if Lang.isEn {
            // 英語: the device's best British voice (American when 讀音 is 美式)
            let code = UserDefaults.standard.integer(forKey: Lang.enRomKey) == 1 ? "en-US" : "en-GB"
            let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == code }
            u.voice = all.max(by: { $0.quality.rawValue < $1.quality.rawValue }) ?? AVSpeechSynthesisVoice(language: code)
        } else if Lang.isSv {
            // 瑞典語: the device's best Swedish voice
            let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "sv-SE" }
            u.voice = all.max(by: { $0.quality.rawValue < $1.quality.rawValue }) ?? AVSpeechSynthesisVoice(language: "sv-SE")
        } else if Lang.isJa {
            // 日語: the device's best Japanese voice
            let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "ja-JP" }
            u.voice = all.max(by: { $0.quality.rawValue < $1.quality.rawValue }) ?? AVSpeechSynthesisVoice(language: "ja-JP")
        } else if Lang.isYue {
            // no Cantonese voice: say how to get one (instead of reading it in 華語)
            guard let v = Self.voice(yue: true) else {
                Store.shared.speechHint = tr("請先下載粵語語音：iOS 設定 → 輔助使用 → 朗讀內容 → 聲音 → 中文（香港）")
                onFinish?()
                return
            }
            u.voice = v
        } else {
            u.voice = Self.voice(yue: false)
        }
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        u.volume = Float(UserDefaults.standard.object(forKey: "volume") as? Double ?? 0.8)
        now = u
        synth.speak(u)
    }
    private func ended(_ id: ObjectIdentifier) { if let now, ObjectIdentifier(now) == id { onFinish?() } }

    func stop() { synth.stopSpeaking(at: .immediate) }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in self.ended(id) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in self.ended(id) }
    }
}


// MARK: - a quick copy of the entries (instant start)
//
// Reading zh.json (45 MB of JSON) takes seconds every time the app starts. The entries it makes are kept in a
// file of their own (Caches/ZhCache), written in a simple binary form that reads in a fraction of the time; it's
// made again whenever the dictionary file (or the app) changes.

struct BinOut {
    var d = Data()
    mutating func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    mutating func int(_ v: Int) { u32(UInt32(bitPattern: Int32(truncatingIfNeeded: v))) }
    mutating func str(_ v: String) { let u = Array(v.utf8); u32(UInt32(u.count)); d.append(contentsOf: u) }
    mutating func optStr(_ v: String?) { if let v { str(v) } else { u32(0xFFFF_FFFF) } }
    mutating func strs(_ v: [String]) { u32(UInt32(v.count)); for x in v { str(x) } }
    mutating func optStrs(_ v: [String]?) { if let v { strs(v) } else { u32(0xFFFF_FFFF) } }
}

struct BinIn {
    let p: UnsafeRawBufferPointer
    var o = 0
    init(_ p: UnsafeRawBufferPointer) { self.p = p }
    mutating func u32() throws -> UInt32 {
        guard o + 4 <= p.count else { throw CocoaError(.fileReadCorruptFile) }
        let v = p.loadUnaligned(fromByteOffset: o, as: UInt32.self)
        o += 4
        return UInt32(littleEndian: v)
    }
    mutating func int() throws -> Int { Int(Int32(bitPattern: try u32())) }
    /// a text passed over without reading it
    mutating func skipStr() throws {
        let n = Int(try u32())
        guard n >= 0, o + n <= p.count else { throw CocoaError(.fileReadCorruptFile) }
        o += n
    }
    mutating func count() throws -> Int {
        let n = Int(try u32())
        guard n <= p.count else { throw CocoaError(.fileReadCorruptFile) }
        return n
    }
    mutating func bytes(_ n: Int) throws -> UnsafeRawBufferPointer {
        guard n >= 0, o + n <= p.count else { throw CocoaError(.fileReadCorruptFile) }
        let r = UnsafeRawBufferPointer(rebasing: p[o..<(o + n)])
        o += n
        return r
    }
    mutating func str() throws -> String { let n = try count(); return String(decoding: try bytes(n), as: UTF8.self) }
    mutating func optStr() throws -> String? {
        let n = try u32()
        if n == 0xFFFF_FFFF { return nil }
        return String(decoding: try bytes(Int(n)), as: UTF8.self)
    }
    mutating func strs() throws -> [String] {
        let n = try count()
        var out: [String] = []
        out.reserveCapacity(n)
        for _ in 0..<n { out.append(try str()) }
        return out
    }
    mutating func optStrs() throws -> [String]? {
        let n = try u32()
        if n == 0xFFFF_FFFF { return nil }
        o -= 4
        return try strs()
    }
}

extension ZhDict {
    /// 3: the meanings in a part of their own, read when they're needed; the words in pieces, read side by side
    private static let quickVersion: UInt32 = 3
    private static let quickMagic: UInt32 = 0x3146_4646      // "FFF1"

    private static func quickURL(_ src: URL, _ accent: Int) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZhCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(src.deletingPathExtension().lastPathComponent + "-\(accent).bin")
    }

    /// what the quick copy was made from: the file (its name, size and date), the accent and how it's written
    private static func quickStamp(_ src: URL, _ accent: Int) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: src.path)
        let size = (a?[.size] as? NSNumber)?.int64Value ?? 0
        let date = Int64((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        // (not the app's own version, which goes up with every update: the copies would be made again each time. A change
        // to how they're written changes the version number beside them instead)
        let app = "1.0/1"
        let installed = src.path.contains("/Dictionaries/") ? "i" : "b"
        return "\(quickVersion)|\(src.lastPathComponent)|\(installed)|\(size)|\(date)|\(accent)|\(app)"
    }

    /// the entries: from the quick copy when it's there and up to date, otherwise from the file (and the quick copy
    /// is made, in the background, for next time)
    fileprivate static func readQuick(_ data: Data, accent: Int, from url: URL?) throws -> (obj: [String: Any], entries: [ZhEntry]) {
        guard let url else { return try readFile(data, accent: accent) }
        // 華語: its SQLite copy (ZhSQL.swift), made the first time; the other languages: the quick copy below
        // (off: the dictionaries are read the way they were before the SQLite copies; 華語 like the others)
        DictSQLJob.removeCopies()
        if DictSQLJob.useCopies, url.deletingPathExtension().lastPathComponent == "zh" {
            if let sql = ZhSQL.open(url, accent: accent), let r = try? sql.read() {
                // (the quick copy it had before isn't needed any more)
                try? FileManager.default.removeItem(at: quickURL(url, accent))
                return r
            }
            let made = try readFile(data, accent: accent)
            let marker = Data(",\"e\":[\n".utf8)
            if made.obj["lang"] == nil, let r = data.range(of: marker) {
                var head = Data(data[data.startIndex..<r.lowerBound])
                head.append(contentsOf: Array("}".utf8))
                let entries = made.entries
                DictSQLJob.run("zh") { ZhSQL.write(url, accent: accent, head: head, entries: entries) }
            }
            return made
        }
        let q = quickURL(url, accent)
        let stamp = quickStamp(url, accent)
        if let r = try? readQuickFile(q, stamp: stamp, accent: accent) { return r }
        CrashLog.shared.note("詞典：沒有快速的副本，讀整個檔案 " + url.lastPathComponent)
        let made = try readFile(data, accent: accent)
        // the head (everything before the entries), as it is in the file
        let marker = Data(",\"e\":[\n".utf8)
        if let r = data.range(of: marker) {
            var head = Data(data[data.startIndex..<r.lowerBound])
            head.append(contentsOf: Array("}".utf8))
            let entries = made.entries
            Task.detached(priority: .background) {
                writeQuickFile(q, stamp: stamp, head: head, entries: entries)
            }
        }
        return made
    }

    /// how many words in a piece of the quick copy (the pieces are read side by side, one per core)
    private static let quickChunk = 2048

    private static func writeQuickFile(_ q: URL, stamp: String, head: Data, entries: [ZhEntry]) {
        // the words (without their meanings), and the meanings apart, each word saying where its own are
        var e = BinOut(), b = BinOut()
        var chunkOffs: [UInt32] = []
        for (i, x) in entries.enumerated() {
            if i % quickChunk == 0 { chunkOffs.append(UInt32(e.d.count)) }
            e.str(x.k); e.str(x.h); e.strs(x.tw); e.optStrs(x.lu); e.int(x.spec); e.optStr(x.alt)
            let ss = x.senses
            e.u32(UInt32(ss.count))
            e.u32(ss.allSatisfy { $0.text.hasPrefix("參見") } ? 1 : 0)
            e.u32(UInt32(b.d.count))
            b.u32(UInt32(ss.count))
            for s in ss {
                b.str(s.raw)
                b.u32(UInt32(s.ex.count))
                for z in s.ex { b.str(z.h); b.str(z.src); b.str(z.code) }
            }
            e.optStr(x.en); e.int(x.hsk); e.int(x.tocfl); e.int(x.extra ? 1 : (x.moe ? 2 : 0))
            e.strs(x.pos); e.strs(x.syn); e.strs(x.ant); e.strs(x.eq); e.optStr(x.audio)
            if let acc = x.acc {
                e.u32(UInt32(acc.count))
                for a in acc { e.optStrs(a) }
            } else { e.u32(0xFFFF_FFFF) }
            let others = x.otherWords.sorted { $0.key < $1.key }
            e.u32(UInt32(others.count))
            for (k, v) in others { e.int(k); e.str(v) }
            e.strs(x.jp)
        }
        var w = BinOut()
        w.u32(quickMagic)
        w.str(stamp)
        w.u32(UInt32(head.count)); w.d.append(head)
        w.u32(UInt32(entries.count))
        w.u32(UInt32(chunkOffs.count))
        for o in chunkOffs { w.u32(o) }
        w.u32(UInt32(e.d.count)); w.d.append(e.d)
        w.u32(UInt32(b.d.count)); w.d.append(b.d)
        let tmp = q.appendingPathExtension("tmp")
        do {
            try w.d.write(to: tmp, options: .atomic)
            try? FileManager.default.removeItem(at: q)
            try FileManager.default.moveItem(at: tmp, to: q)
        } catch { try? FileManager.default.removeItem(at: tmp) }
    }

    /// the quick copy read: its head, then its words, a piece per core side by side; their meanings are left in the
    /// file (mapped, not read), each word knowing where its own are
    private static func readQuickFile(_ q: URL, stamp: String, accent: Int) throws -> (obj: [String: Any], entries: [ZhEntry]) {
        let data = try Data(contentsOf: q, options: .alwaysMapped)
        let source = ZhLazySenses(data)
        return try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> (obj: [String: Any], entries: [ZhEntry]) in
            var r = BinIn(raw)
            guard try r.u32() == quickMagic, try r.str() == stamp else { throw CocoaError(.fileReadCorruptFile) }
            let headBytes = try r.bytes(try r.count())
            guard let obj = try JSONSerialization.jsonObject(with: Data(bytes: headBytes.baseAddress!, count: headBytes.count)) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let n = try r.count()
            let nc = try r.count()
            var offs0: [Int] = []
            for _ in 0..<nc { offs0.append(Int(try r.u32())) }
            let offs = offs0
            let eLen = try r.count()
            let eStart = r.o
            guard eStart + eLen + 4 <= raw.count else { throw CocoaError(.fileReadCorruptFile) }
            let bStart = eStart + eLen + 4
            final class Parts: @unchecked Sendable {
                var parts: [[ZhEntry]]
                var failed = false
                let lock = NSLock()
                init(_ n: Int) { parts = Array(repeating: [], count: n) }
            }
            let box = Parts(nc)
            let chunk = quickChunk
            DispatchQueue.concurrentPerform(iterations: nc) { ci in
                var r = BinIn(raw)
                r.o = eStart + offs[ci]
                let count = min(chunk, n - ci * chunk)
                var local: [ZhEntry] = []
                local.reserveCapacity(max(0, count))
                do {
                    for _ in 0..<max(0, count) {
                        let k = try r.str(), h = try r.str(), tw = try r.strs(), lu = try r.optStrs(), spec = try r.int(), alt = try r.optStr()
                        let ns = try r.count(), see = try r.u32() == 1, sOff = try r.count()
                        let en = try r.optStr(), hsk = try r.int(), tocfl = try r.int(), src = try r.int()
                        let pos = try r.strs(), syn = try r.strs(), ant = try r.strs(), eq = try r.strs(), audio = try r.optStr()
                        var acc: [[String]?]? = nil
                        let na = try r.u32()
                        if na != 0xFFFF_FFFF {
                            var a: [[String]?] = []
                            for _ in 0..<Int(na) { a.append(try r.optStrs()) }
                            acc = a
                        }
                        var others: [Int: String] = [:]
                        for _ in 0..<(try r.count()) { let a = try r.int(); others[a] = try r.str() }
                        let jp = try r.strs()
                        var x = ZhEntry(k: k, h: h, tw: tw, lu: lu, spec: spec, alt: alt, sensesMem: [], en: en,
                                        hsk: hsk, tocfl: tocfl, extra: src == 1, pos: pos, syn: syn, ant: ant,
                                        eq: eq, audio: audio, acc: acc, otherWords: others, jp: jp).fromMoe(src == 2)
                        x.lazySrc = source
                        x.lazyOff = Int32(bStart + sOff)
                        x.nSenses = ns
                        x.seeOnly = see
                        local.append(x)
                    }
                } catch {
                    box.lock.lock(); box.failed = true; box.lock.unlock()
                }
                box.lock.lock(); box.parts[ci] = local; box.lock.unlock()
            }
            guard !box.failed else { throw CocoaError(.fileReadCorruptFile) }
            var out: [ZhEntry] = []
            out.reserveCapacity(n)
            for p in box.parts { out.append(contentsOf: p) }
            guard out.count == n else { throw CocoaError(.fileReadCorruptFile) }
            return (obj, out)
        }
    }
}

/// a dictionary's meanings, left in its quick copy (mapped into memory, not read): a word's read when it's needed
final class ZhLazySenses: @unchecked Sendable {
    private let data: Data
    init(_ data: Data) { self.data = data }

    func senses(_ off: Int) -> [ZhSense] {
        (try? data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> [ZhSense] in
            var r = BinIn(raw)
            r.o = off
            let ns = try r.count()
            var out: [ZhSense] = []
            out.reserveCapacity(ns)
            for i in 0..<ns {
                let text = try r.str()
                let nx = try r.count()
                var ex: [ZhEx] = []
                ex.reserveCapacity(nx)
                for _ in 0..<nx { ex.append(ZhEx(h: try r.str(), src: try r.str(), code: try r.str())) }
                out.append(ZhSense(n: i + 1, text: text, ex: ex))
            }
            return out
        }) ?? []
    }

    /// the meanings' texts only, their sentences passed over
    func texts(_ off: Int) -> [String] {
        (try? data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> [String] in
            var r = BinIn(raw)
            r.o = off
            let ns = try r.count()
            var out: [String] = []
            out.reserveCapacity(ns)
            for _ in 0..<ns {
                out.append(ZhSense.strip(try r.str()))
                let nx = try r.count()
                for _ in 0..<(nx * 3) { try r.skipStr() }
            }
            return out
        }) ?? []
    }
}


// MARK: - 華語: an HSK word the 兩岸 dictionary doesn't have

extension ZhDict {
    /// Its reading comes from CC-CEDICT, which reads it as 大陸 does (點擊率 diǎnjīlǜ: 擊 is jí in Taiwan). Each
    /// character is matched to the dictionary's own entry for it read the same way in 大陸, and takes that entry's
    /// Taiwan reading. Only then: a syllable that already is one of the character's Taiwan readings stays, and one
    /// the character has no such entry for (or more than one, with different Taiwan readings) stays too. The word's
    /// old reading is kept as its 大陸 one.
    /// two readings of one character that are the same word said two ways (擊 jí / jī, 垃 lè / lā): the same letters
    /// at the start, or the same at the end; not two different words (台 tái / yí)
    fileprivate static func alike(_ a: String, _ b: String) -> Bool {
        let p = Zhuyin.plainSyllable(a), q = Zhuyin.plainSyllable(b)
        if p == q { return true }
        let vowels = Set("aeiouvü")
        let ia = p.prefix { !vowels.contains($0) }, ib = q.prefix { !vowels.contains($0) }
        let fa = p.dropFirst(ia.count), fb = q.dropFirst(ib.count)
        return (!ia.isEmpty && ia == ib) || (!fa.isEmpty && fa == fb)
    }

    fileprivate static func fillTaiwan(_ out: inout [ZhEntry]) {
        // (character, its 大陸 syllable) → its Taiwan syllables; (character) → its Taiwan syllables
        var map: [String: Set<String>] = [:], own: [String: Set<String>] = [:]
        for e in out where !e.extra && e.tw.count == 1 && e.h.count == 1 {
            let t = e.tw[0]
            // (a character's readings under its simplified form too: 臺 ㄊㄞˊ is also 台's, so 電台 keeps ㄊㄞˊ)
            for c in Set([e.h] + (e.alt.map { [$0] } ?? [])) {
                own[c, default: []].insert(t)
                // (only a reading the dictionary says is said another way in 大陸)
                if let m = e.lu?.first, m != t { map[c + "\u{1}" + m, default: []].insert(t) }
            }
        }
        // (the words both dictionaries have, said differently: 星期 ㄒㄧㄥ ㄑㄧˊ, in 大陸 ㄒㄧㄥ ㄑㄧ, so 期 read ㄑㄧ
        // there is ㄑㄧˊ here. Counted: a character's single entry doesn't always say it, 期's doesn't)
        var words: [String: [String: Int]] = [:]
        for e in out where !e.extra && e.h.count > 1 {
            guard let lu = e.lu, lu.count == e.tw.count, lu.count == e.h.count else { continue }
            for (n, c) in e.h.map(String.init).enumerated() where lu[n] != e.tw[n] && Zhuyin.tone(e.tw[n]) != 0 {
                words[c + "\u{1}" + lu[n], default: [:]][e.tw[n], default: 0] += 1
            }
        }
        /// this character's Taiwan reading for the 大陸 syllable an 普通話-only word has
        func taiwan(_ c: String, _ syl: String) -> String? {
            if let ts = map[c + "\u{1}" + syl], ts.count == 1, let t = ts.first { return t }
            // (most of the words that say it so, at least two of them)
            if let counts = words[c + "\u{1}" + syl], let best = counts.max(by: { $0.value < $1.value }),
               best.value >= 2, Double(best.value) >= Double(counts.values.reduce(0, +)) * 0.8 { return best.key }
            // (the character has one reading here, only its tone different: that one; not a light tone, which a
            // word can have where the character alone doesn't)
            if Zhuyin.tone(syl) != 0, let mine = own[c], mine.count == 1, let t = mine.first,
               Zhuyin.plainSyllable(t) == Zhuyin.plainSyllable(syl) { return t }
            return nil
        }
        for i in out.indices where out[i].extra {
            let cs = out[i].h.map(String.init)
            var tw = out[i].tw
            guard cs.count == tw.count else { continue }
            var changed = false
            for n in cs.indices {
                let syl = tw[n]
                if own[cs[n]]?.contains(syl) == true { continue }
                guard let t = taiwan(cs[n], syl), t != syl, Self.alike(t, syl) else { continue }
                tw[n] = t; changed = true
            }
            guard changed else { continue }
            out[i] = retw(out[i], tw)
        }
    }

    /// a word with its Taiwan reading put in (the one it had kept as its 大陸 reading)
    static func retw(_ e: ZhEntry, _ tw: [String]) -> ZhEntry {
        ZhEntry(k: e.k, h: e.h, tw: tw, lu: e.lu ?? e.tw, sc: e.sc, scKind: e.scKind,
                spec: e.spec, alt: e.alt, sensesMem: e.senses, en: e.en, hsk: e.hsk,
                tocfl: e.tocfl, extra: e.extra, pos: e.pos, syn: e.syn, ant: e.ant,
                eq: e.eq, audio: e.audio, acc: e.acc, otherWords: e.otherWords, hakGuess: e.hakGuess,
                jp: e.jp)
    }
}

// MARK: - 客語: a word an accent doesn't have

extension ZhDict {
    /// a word the accent chosen doesn't have is shown in another accent's reading (`tw` is the first accent that has
    /// it). Instead, each character gets the reading this accent has for it: from the words both accents have,
    /// "惜 in 四縣 siag is xiag in this accent" (the most common one when there are several). A character no word tells
    /// keeps the other accent's reading.
    fileprivate static func fillAccent(_ out: inout [ZhEntry], accent: Int) {
        // (source accent, character, its syllable there) → this accent's syllables for it, counted
        var map: [String: [String: Int]] = [:]
        func chars(_ h: String) -> [String] { h.unicodeScalars.filter { Zhuyin.isHan($0) }.map { String($0) } }
        for e in out {
            guard let acc = e.acc, accent < acc.count, let mine = acc[accent] else { continue }
            let cs = chars(e.h)
            guard cs.count == mine.count else { continue }
            for (a, other) in acc.enumerated() where a != accent {
                guard let other, other.count == cs.count else { continue }
                for i in cs.indices { map["\(a)\u{1}\(cs[i])\u{1}\(other[i])", default: [:]][mine[i], default: 0] += 1 }
            }
        }
        for i in out.indices {
            guard let acc = out[i].acc, accent < acc.count, acc[accent] == nil else { continue }
            let cs = chars(out[i].h)
            var tw = out[i].tw
            guard cs.count == tw.count else { continue }
            var changed = false
            for n in cs.indices where Zhuyin.isHak(tw[n]) {
                let a = Zhuyin.hakParts(tw[n]).accent
                if let hits = map["\(a)\u{1}\(cs[n])\u{1}\(tw[n])"], let best = hits.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key {
                    tw[n] = best; changed = true
                }
            }
            if changed {
                out[i] = ZhEntry(k: out[i].k, h: out[i].h, tw: tw, lu: out[i].lu, sc: out[i].sc, scKind: out[i].scKind,
                                 spec: out[i].spec, alt: out[i].alt, sensesMem: out[i].senses, en: out[i].en, hsk: out[i].hsk,
                                 tocfl: out[i].tocfl, extra: out[i].extra, pos: out[i].pos, syn: out[i].syn, ant: out[i].ant,
                                 eq: out[i].eq, audio: out[i].audio, acc: out[i].acc, otherWords: out[i].otherWords, hakGuess: true,
                                 jp: out[i].jp)
            }
        }
    }
}


// MARK: - 日語 轉換

extension ZhDict {
    /// the entry for a word as it's written (kanji or kana; the more common one when there are several)
    func jaEntry(_ w: String) -> Int? {
        if let is_ = byHan[w], let i = is_.min() { return i }
        if w.allSatisfy({ JaKana.isHiragana($0) || JaKana.isKatakana($0) || $0 == "ー" }), let is_ = byPlain[JaKana.hiragana(w)], let i = is_.min() { return i }
        return nil
    }

    /// a word's whole reading in hiragana: kana words as they're written (katakana stays katakana)
    private func jaReading(_ surface: String, _ e: Int) -> String {
        if surface.allSatisfy({ !JaKana.isKanji($0) }) { return surface }
        return JaKana.hiragana(entries[e].tw.joined())
    }

    /// a form of a word (食べた): the reading of its dictionary form's kanji part (た of 食べる), then the form's own
    /// kana ending (べた)
    private func jaFormReading(_ surface: String, base: String, _ e: Int) -> String {
        if surface.allSatisfy({ !JaKana.isKanji($0) }) { return surface }
        let b = Array(base), rb = Array(JaKana.hiragana(entries[e].tw.joined()))
        var k = 0
        while k < b.count && k < rb.count && Character(JaKana.hiragana(String(b[b.count - 1 - k]))) == rb[rb.count - 1 - k] { k += 1 }
        let stem = String(rb.dropLast(k))
        let sf = Array(surface)
        let cut = min(sf.count, b.count - k)
        return stem + JaKana.hiragana(String(sf[cut...]))
    }

    /// the words read so (日語: hiragana), for JaSegmenter
    func jaReadAs(_ kana: String) -> [Int] { byPlain[kana] ?? [] }

    /// the text split into words (JaSegmenter): the dictionary's words written in kanji or kana, and forms of them
    /// (食べた, 書いて, 見なかった), particles on their own; each with its whole reading
    func convertJa(_ text: String) -> [ZhPiece] {
        var out: [ZhPiece] = []
        for p in JaSegmenter(self).split(text) {
            let t = Array(p.text).map(String.init)
            if let e = p.e {
                let reading = p.base.map { jaFormReading(p.text, base: $0, e) } ?? jaReading(p.text, e)
                if !reading.isEmpty {
                    // the whole reading on the first character, the others "-" (the reading isn't split by character)
                    let kind: UInt8 = p.kind == .p ? 1 : ((p.kind == .aux || p.kind == .cop) && p.text.allSatisfy(JaKana.isHiragana) ? 2 : 0)
                    out.append(ZhPiece(text: t, tw: [reading] + Array(repeating: "-", count: t.count - 1), lu: nil, base: p.base, jaKind: kind, jaEntry: e))
                    continue
                }
            }
            for ch in t { out.append(ZhPiece(text: [ch], tw: nil, lu: nil)) }
        }
        return out
    }
}


// MARK: - 華語: what's added to the words after they're read, kept

/// the 四川話 readings, the Taiwan readings filled in, the 華語 words for 四川話's and 四川話's own words: worked out
/// from zh_sc.json and every word once, then kept here (only what's different from the words as read) and put back on
/// the next start in a moment. Made again when the dictionary, zh_sc.json or the app changes.
struct ZhExtraCache {
    private static let version = "2"
    private static let magic: UInt32 = 0x3158_4546   // "FEX1"

    struct Patch { var i: Int; var sc: [String]?; var scKind: Int; var eq: [String]; var tw: [String]? }
    struct Word { var k, h: String; var tw, sc: [String]; var scKind: Int; var text: String; var en: String?; var eq: [String] }
    var baseCount = 0
    var patches: [Patch] = []
    var words: [Word] = []
    var scw: [(String, [String])] = []
    var scCount = 0, eqCount = 0, wordsCount = 0

    static func url(_ src: URL, _ accent: Int) -> URL {
        SQLiteFile.folder.appendingPathComponent(src.deletingPathExtension().lastPathComponent + "-\(accent)-extra.bin")
    }
    static func stamp(_ src: URL, _ accent: Int, count: Int) -> String {
        var sc = "none"
        if let u = DataFiles.url("zh_sc"), let a = try? FileManager.default.attributesOfItem(atPath: u.path) {
            sc = "\((a[.size] as? Int) ?? 0)|\(((a[.modificationDate] as? Date) ?? .distantPast).timeIntervalSince1970)"
        }
        return version + "|" + ZhSQL.stamp(src, accent) + "|" + sc + "|\(count)"
    }

    /// what's different between the words as read and as finished, written down
    @discardableResult
    static func write(_ u: URL, stamp: String, base: [ZhEntry], done: [ZhEntry], scw: [String: [String]],
                      counts: (Int, Int, Int)) -> Bool {
        var w = BinOut()
        w.u32(magic); w.str(stamp)
        w.int(base.count); w.int(counts.0); w.int(counts.1); w.int(counts.2)
        var ps: [Int] = []
        for i in 0..<min(base.count, done.count) {
            let a = base[i], b = done[i]
            if a.sc != b.sc || a.scKind != b.scKind || a.eq != b.eq || a.tw != b.tw { ps.append(i) }
        }
        w.int(ps.count)
        for i in ps {
            let a = base[i], b = done[i]
            w.int(i); w.optStrs(b.sc); w.int(b.scKind); w.strs(b.eq); w.optStrs(a.tw != b.tw ? b.tw : nil)
        }
        let more = done.count > base.count ? Array(done[base.count...]) : []
        w.int(more.count)
        for e in more {
            w.str(e.k); w.str(e.h); w.strs(e.tw); w.strs(e.sc ?? []); w.int(e.scKind)
            w.str(e.sensesMem.first?.text ?? ""); w.optStr(e.en); w.strs(e.eq)
        }
        w.int(scw.count)
        for (k, v) in scw { w.str(k); w.strs(v) }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try w.d.write(to: u, options: .atomic); return true } catch { return false }
    }

    static func read(_ u: URL, stamp: String) -> ZhExtraCache? {
        guard let d = try? Data(contentsOf: u, options: .alwaysMapped) else { return nil }
        return d.withUnsafeBytes { read(BinIn($0), stamp: stamp) }
    }
    private static func read(_ r0: BinIn, stamp: String) -> ZhExtraCache? {
        var r = r0
        do {
            guard try r.u32() == magic, try r.str() == stamp else { return nil }
            var c = ZhExtraCache()
            c.baseCount = try r.int(); c.scCount = try r.int(); c.eqCount = try r.int(); c.wordsCount = try r.int()
            let np = try r.count()
            c.patches.reserveCapacity(np)
            for _ in 0..<np {
                c.patches.append(Patch(i: try r.int(), sc: try r.optStrs(), scKind: try r.int(), eq: try r.strs(), tw: try r.optStrs()))
            }
            let nw = try r.count()
            for _ in 0..<nw {
                c.words.append(Word(k: try r.str(), h: try r.str(), tw: try r.strs(), sc: try r.strs(), scKind: try r.int(),
                                    text: try r.str(), en: try r.optStr(), eq: try r.strs()))
            }
            let ns = try r.count()
            c.scw.reserveCapacity(ns)
            for _ in 0..<ns { c.scw.append((try r.str(), try r.strs())) }
            return c
        } catch { return nil }
    }

    /// put on the words just read (false: they're not the words it was made from)
    func apply(_ out: inout [ZhEntry], _ scwOut: inout [String: [String]]) -> Bool {
        guard out.count == baseCount else { return false }
        for p in patches where p.i < out.count {
            if let tw = p.tw { out[p.i] = ZhDict.retw(out[p.i], tw) }
            out[p.i].sc = p.sc
            out[p.i].scKind = p.scKind
            out[p.i].eq = p.eq
        }
        for w in words {
            var e = ZhEntry(k: w.k, h: w.h, tw: w.tw, lu: nil, sc: w.sc, scKind: w.scKind,
                            spec: ZhDict.sichuanSpec, alt: nil, sensesMem: [ZhSense(n: 1, text: w.text, ex: [])])
            e.en = w.en
            e.eq = w.eq
            out.append(e)
        }
        scwOut.reserveCapacity(scw.count)
        for (k, v) in scw { scwOut[k] = v }
        return true
    }
}
