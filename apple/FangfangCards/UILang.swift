import Foundation

/// The app's own language, for buttons, menus and explanations: 中文 (as the code is written) or English (from
/// ui_en.json, keyed by the Chinese text), or 中文 in 簡體 (made from the same text, character by character: ui_hans.txt).
/// The dictionaries' content (meanings, examples) stays as it is.
enum UILang {
    /// 0 = 正體中文, 1 = English, 2 = 简体中文
    static let key = "uiLanguage"
    /// (read each time: it changes as soon as 設定 changes it)
    static var english: Bool { UserDefaults.standard.integer(forKey: key) == 1 }
    static var hans: Bool { UserDefaults.standard.integer(forKey: key) == 2 }
    nonisolated(unsafe) private static var table: [String: String]?

    /// 正體 character → 簡體 (two lines of the same length in ui_hans.txt)
    private static let pairs: [Character: Character] = {
        guard let u = Bundle.main.url(forResource: "ui_hans", withExtension: "txt"), let t = try? String(contentsOf: u, encoding: .utf8) else { return [:] }
        let l = t.split(separator: "\n")
        guard l.count >= 2 else { return [:] }
        return Dictionary(zip(l[0], l[1]), uniquingKeysWith: { a, _ in a })
    }()
    /// words that aren't one character for one (著 is 着 except in these)
    private static let words: [(String, String)] = [
        ("着作", "著作"), ("着名", "著名"), ("着者", "著者"), ("显着", "显著"), ("原着", "原著"), ("名着", "名著"), ("土着", "土著"),
        ("编着", "编著"), ("译着", "译著"), ("了望", "瞭望"), ("干坤", "乾坤"), ("计画", "计划"), ("规画", "规划"), ("回覆", "回复"), ("答覆", "答复"),
    ]
    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: String] = [:]
    /// the app's own 中文, in 簡體 when that's chosen. (The language's own words in an explanation, between ⟦ and ⟧, stay as they are.)
    static func zh(_ s: String) -> String { hans ? toHans(s) : s }
    static func toHans(_ s: String) -> String {
        lock.lock(); defer { lock.unlock() }
        if let m = made[s] { return m }
        var out = "", keep = false
        for c in s {
            if c == "⟦" { keep = true } else if c == "⟧" { keep = false }
            out.append(keep ? c : pairs[c] ?? c)
        }
        for (a, b) in words where out.contains(a) { out = out.replacingOccurrences(of: a, with: b) }
        if made.count > 6000 { made = [:] }
        made[s] = out
        return out
    }

    /// the English for a piece of text (with {0} {1}… where the values go), or nil
    static func english(for key: String) -> String? {
        if table == nil {
            if let u = Bundle.main.url(forResource: "ui_en", withExtension: "json"),
               let d = try? Data(contentsOf: u),
               let t = try? JSONDecoder().decode([String: String].self, from: d) { table = t } else { table = [:] }
        }
        return table?[key]
    }
}

/// a piece of the app's text, with the values put into it (`tr("有「\(ch)」的詞")`); in English it's looked up
/// with {0} {1}… in place of the values
struct TR: ExpressibleByStringInterpolation {
    var key = ""
    var args: [String] = []
    /// which values are text of the app's own (those are translated too)
    var own: [Bool] = []

    init(stringLiteral v: String) { key = v }
    init(stringInterpolation i: Interp) { key = i.key; args = i.args; own = i.own }

    struct Interp: StringInterpolationProtocol {
        var key = "", args: [String] = [], own: [Bool] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s }
        private mutating func put(_ s: String, _ o: Bool) { key += "{\(args.count)}"; args.append(s); own.append(o) }
        /// (a value that's the app's own text is translated where it's made: `trs("…")`; values aren't looked up,
        /// so a word or character from the dictionary never turns into English by accident)
        mutating func appendInterpolation(_ v: String) { put(v, false) }
        mutating func appendInterpolation<T: BinaryInteger>(_ v: T) { put(Int(v).formatted(), false) }
        mutating func appendInterpolation<T>(_ v: T) { put("\(v)", false) }
    }

    var text: String {
        let en = UILang.english
        var s = (en ? UILang.english(for: key) : nil) ?? UILang.zh(key)
        for (i, a) in args.enumerated() {
            let v = en && own[i] ? (UILang.english(for: a) ?? a) : a
            s = s.replacingOccurrences(of: "{\(i)}", with: v)
        }
        return s
    }
}

/// the app's text in the language chosen (設定 → 介面語言)
func tr(_ t: TR) -> String { t.text }

/// 收藏 on a button, before the word is saved: "Save" in English (the tab 收藏 is "Saved")
func trSaveVerb() -> String { UILang.english ? "Save" : "收藏" }

/// a piece of the app's text that isn't written out where it's shown (a title passed along, a name from a list)
func trs(_ s: String) -> String { UILang.english ? (UILang.english(for: s) ?? s) : UILang.zh(s) }

extension UILang {
    /// a name the app puts together (the 新詞 groups, the HSK/TOCFL levels), in the app's language
    static func label(_ s: String) -> String {
        guard english else { return zh(s) }
        if let e = english(for: s) { return e }
        var t = s
        for (a, b) in parts { t = t.replacingOccurrences(of: a, with: b) }
        return t
    }
    private static let parts: [(String, String)] = [
        ("漢字・更多常用字", "Characters · more common ones"), ("漢字・", "Characters · "),
        ("常用字 ", "Common characters "), ("常用詞 ", "Common words "),
        // (TOCFL in English: the 7 levels numbered 1–7; "TOCFL" comes before them)
        ("準備一級", "1"), ("準備二級", "2"), ("入門級", "3"), ("基礎級", "4"),
        ("進階級", "5"), ("高階級", "6"), ("流利級", "7"),
    ]
}
