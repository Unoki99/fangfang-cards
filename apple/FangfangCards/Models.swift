import Foundation

/// One example sentence. `bh`/`br` are the fill-in-the-blank versions (word replaced by ＿＿).
struct Example: Decodable {
    let h: String          // 漢字
    let r: [String]        // 皓羅, 台羅, 白話字
    let z: String          // 華語
    let n: String          // audio name, e.g. "3139-1-1"
    let bh: String?
    let br: [String]?
    /// 華語: the sentence's reading, word by word (see Zh.swift)
    var w: String? = nil
}

struct Def: Decodable {
    let p: String          // word class
    let t: String          // meaning
    let x: [Example]
    let sy: [[String]]?    // synonyms: [漢字, 皓羅]
    let an: [[String]]?    // antonyms
}

/// the word as said in one place (腔口)
struct Variant: Decodable {
    let r: [String]        // 皓羅, 台羅, 白話字
    let z: String          // 方音
}

/// another reading: 又 / 俗 / 合
struct Other: Decodable {
    let l: String
    let r: [String]
    let z: String
}

struct Topic: Decodable, Identifiable, Hashable {
    let id: Int
    /// the name as it's made (中文)
    let rawName: String
    let count: Int
    /// the name in the app's language
    var name: String { UILang.label(rawName) }
    init(id: Int, name: String, count: Int) { self.id = id; self.rawName = name; self.count = count }
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        id = try c.decode(Int.self)
        rawName = try c.decode(String.self)
        count = try c.decode(Int.self)
    }
}

struct Card: Decodable, Identifiable, Hashable {
    let k: String          // "漢字\tcodes" (same key as the website / extension)
    let h: String          // 漢字
    let r: [String]        // 皓羅, 台羅, 白話字
    let z: String          // 方音
    let a: Int?            // MOE audio id
    let g: String          // 白 / 文 / 俗
    let d: [Def]
    let c: [String]?       // syllable codes
    let zo: String?        // 方音 when a place is chosen (Tâi-lô o shown as ㄛ)
    let v: [String: Variant]?   // place index -> reading there
    let o: [Other]?
    let s: Int?            // 1 = 替代字
    let t: String?         // 臺華共同 / 附錄
    let sy: [[String]]?
    let an: [[String]]?
    let cats: [Int]?
    /// 華語: the 注音 syllables (臺灣, and 大陸 where it differs)
    var zs: [String]? = nil
    var zl: [String]? = nil
    /// 粵語: a recording of the word (a web address, Wikimedia Commons)
    var web: String? = nil
    /// 華語: the 四川話 syllables (from Wiktionary), when there are
    var zc: [String]? = nil
    /// where the 四川話 syllables are from: 0 Wiktionary, 1 guessed from the characters, 2 predicted from the sound
    /// changes. Optional: cards.json doesn't have it, and a Decodable property that isn't optional has to be in the
    /// file (or the whole file can't be read)
    var zcKind: Int? = nil
    /// the syllables shown for 國語 (0), 普通話 (1) or 四川話 (2: 普通話's when there's no 四川話 reading)
    func zhSyl(_ place: Int) -> [String]? {
        guard let s = zs else { return nil }
        return place == 2 ? (zc ?? zl ?? s) : (place == 1 ? (zl ?? s) : s)
    }

    var id: String { k }
    var isZh: Bool { zs != nil }
    /// the word's recording (台語), or the device's voice (華語; 粵語 when the word has no recording)
    /// (客語: only a recording; no device has a 客語 voice)
    var audio: String? { isZh ? (Lang.isHakKey(k) ? web : (web ?? "tts:" + h)) : a.map { Audio.wordPath($0) } }
    static func == (l: Card, r: Card) -> Bool { l.k == r.k }
    func hash(into h: inout Hasher) { h.combine(k) }

    /// reading in 皓羅 / 台羅 / 白話字 (i), in a place (-1 = 通行)
    func rom(_ i: Int, _ place: Int = -1) -> String {
        let j = min(max(i, 0), r.count - 1)
        if place >= 0, let x = v?[String(place)] { return x.r[min(j, x.r.count - 1)] }
        return r[j]
    }
    func zy(_ place: Int = -1) -> String {
        guard place >= 0 else { return HongimTone1.apply(z) }
        if let x = v?[String(place)] { return HongimTone1.apply(x.z) }
        return HongimTone1.apply(zo ?? z)
    }
    func differs(in place: Int) -> Bool { place >= 0 && v?[String(place)] != nil }
    var syllables: Int { r[0].split(separator: "-").count }
    var firstMeaning: String { d.first?.t ?? "" }
    /// the meaning an example sentence belongs to (成 in 伊佮𪜶老爸生做誠成 → 相似, not 完成)
    func meaning(of x: Example) -> Def? { d.first { $0.x.contains { $0.n == x.n && $0.h == x.h } } }
    var blankExamples: [Example] { d.flatMap { $0.x }.filter { $0.bh != nil && $0.br != nil } }
    var firstExample: Example? { d.lazy.compactMap { $0.x.first }.first }
    /// examples for the swipe card: one from each of two different meanings (meaning number, example);
    /// with only one meaning that has examples, two of its examples
    var cardExamples: [(n: Int, x: Example)] {
        var out: [(n: Int, x: Example)] = []
        for (i, def) in d.enumerated() { if let x = def.x.first { out.append((i + 1, x)) }; if out.count == 2 { return out } }
        if out.count == 1, let i = d.firstIndex(where: { !$0.x.isEmpty }), d[i].x.count > 1 { out.append((i + 1, d[i].x[1])) }
        return out
    }
}

struct DeckFile: Decodable {
    let v: Int
    let cards: [Card]
    let syl: [String: [String]]?   // syllable code -> 皓羅, 台羅, 白話字 (incl. every tone, for 聲調練習)
    let places: [String]?
    let topics: [Topic]?
}

/// how well a word is known, as Progress.status keeps it. 熟悉 (passive: understood when it's seen or heard, not yet used)
/// counts as known everywhere, and is in 不熟 too, to be practised until it's 認識
enum WordMark {
    static let new = 0, known = 1, unknown = 2, familiar = 3
    /// 認識 or 熟悉
    static func knows(_ s: Int?) -> Bool { s == known || s == familiar }
    /// in 不熟 to be practised: 不熟 or 熟悉
    static func learns(_ s: Int?) -> Bool { s == unknown || s == familiar }
    static func name(_ s: Int?) -> String {
        switch s {
        case known?: return trs("認識")
        case familiar?: return trs("熟悉")
        case unknown?: return trs("不熟")
        default: return trs("未看過")
        }
    }
}

/// how much of a list of words is known: `known` counts the 熟悉 ones too, `familiar` is how many of them those are
struct MarkCount {
    var total = 0, known = 0, familiar = 0, unknown = 0
    mutating func add(_ s: Int?) {
        switch s {
        case WordMark.known?: known += 1
        case WordMark.familiar?: known += 1; familiar += 1
        case WordMark.unknown?: unknown += 1
        default: break
        }
    }
    var new: Int { total - known - unknown }
    /// known well (認識, not only 熟悉)
    var active: Int { known - familiar }
    private func part(_ n: Int) -> Double { total > 0 ? Double(n) / Double(total) : 0 }
    var k: Double { part(known) }
    var f: Double { part(familiar) }
    var u: Double { part(unknown) }
}

/// Saved progress. status: 1 = 認識 (known), 2 = 不熟 (unknown), 3 = 熟悉 (known passively): WordMark
struct Progress: Codable {
    var status: [String: Int] = [:]
    var added: [String: Double] = [:]
    var streak: [String: Int] = [:]
    /// 收藏 in 轉換: key -> time saved (negative = removed, so synced devices remove it too)
    var saved: [String: Double] = [:]
    /// 收藏 of one meaning of a word, or one example sentence of it: SavedSense.id -> time saved (negative = removed)
    var senses: [String: Double] = [:]
    /// 自訂: words you added yourself (key -> time added; negative = removed, so synced devices remove it too)
    var own: [String: Double] = [:]
    /// 自訂: a word's meaning and example sentence, when it has them (key -> [meaning, example])
    var ownInfo: [String: [String]] = [:]
    /// 今天要學的詞: the words picked (key -> time picked; negative = taken out)
    var week: [String: Double] = [:]
    /// (when the week of 本週學習, before 今天要學的詞, started; kept for the Android app)
    var weekStart: [String: Double] = [:]
    /// 複習: the words learned in practice, when they come back. key -> [due (time), interval (days), ease,
    /// times reviewed, times forgotten, last answered (time)]. (Words swiped to 認識 have none: they don't come back.)
    var srs: [String: [Double]] = [:]
    /// 練習統計: answers per day, "台語|2026-11-08" -> [right, wrong, learned]
    var log: [String: [Int]] = [:]
    /// Safari 查詞: the sentences a word was saved from (key → sentences, the newest last)
    var found: [String: [String]] = [:]
    /// a found sentence's other half, when it came from a video's subtitles: the same line in the second language
    /// (the English under the Chinese) and the 影片詞組 (video / episode) it's from (sentence → [translation, group id])
    var foundInfo: [String: [String]] = [:]
    /// a found sentence's sound, from the radio (sentence → "clip:<file>")
    var clips: [String: String] = [:]
    /// 練習統計: minutes listened to the radio and watched with the subtitle panel, per day
    /// ("2026-11-14" → [radio minutes, video minutes])
    var listen: [String: [Double]] = [:]
    /// 成就: the same by language, with music ("瑞典語|2026-12-30|<device>" → [radio, video, music minutes]; each device's
    /// apart, so they add up when they're synced), and the songs listened to ("瑞典語|<song>" → when)
    var heard: [String: [Double]] = [:]
    var heardSongs: [String: Double] = [:]
    /// 語法課程: "華語|<point>" → [level, due, last answered, right, wrong] (CourseState)
    var course: [String: [Double]] = [:]
    /// 程度: the estimate each day, "華語|2026-12-30" → [the whole, words, characters, grammar] (0–6: A1 is 1)
    var levels: [String: [Double]] = [:]
    /// 影片詞組: the words chosen from one video / episode in Safari 查詞, kept together. A group's id (the video's
    /// address, e.g. "yt:abc123") → when it was made (negative = deleted, so synced devices delete it too);
    /// its name and address; and its words ("id\u{1}key" → when added, negative = taken out)
    var groupTime: [String: Double] = [:]
    var groupInfo: [String: [String]] = [:]
    var groupWords: [String: Double] = [:]
    /// 影片懂多少: how much of a video's words you knew when you last watched it with Safari 查詞's subtitle panel
    /// (its 懂 %): the video's id (as a 影片詞組's) → [%, when in seconds]; its name and address in groupInfo
    var seen: [String: [Double]] = [:]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decodeIfPresent([String: Int].self, forKey: .status) ?? [:]
        added = try c.decodeIfPresent([String: Double].self, forKey: .added) ?? [:]
        streak = try c.decodeIfPresent([String: Int].self, forKey: .streak) ?? [:]
        saved = try c.decodeIfPresent([String: Double].self, forKey: .saved) ?? [:]
        senses = try c.decodeIfPresent([String: Double].self, forKey: .senses) ?? [:]
        week = try c.decodeIfPresent([String: Double].self, forKey: .week) ?? [:]
        weekStart = try c.decodeIfPresent([String: Double].self, forKey: .weekStart) ?? [:]
        own = try c.decodeIfPresent([String: Double].self, forKey: .own) ?? [:]
        srs = try c.decodeIfPresent([String: [Double]].self, forKey: .srs) ?? [:]
        log = try c.decodeIfPresent([String: [Int]].self, forKey: .log) ?? [:]
        found = try c.decodeIfPresent([String: [String]].self, forKey: .found) ?? [:]
        foundInfo = try c.decodeIfPresent([String: [String]].self, forKey: .foundInfo) ?? [:]
        clips = try c.decodeIfPresent([String: String].self, forKey: .clips) ?? [:]
        listen = try c.decodeIfPresent([String: [Double]].self, forKey: .listen) ?? [:]
        heard = try c.decodeIfPresent([String: [Double]].self, forKey: .heard) ?? [:]
        course = try c.decodeIfPresent([String: [Double]].self, forKey: .course) ?? [:]
        levels = try c.decodeIfPresent([String: [Double]].self, forKey: .levels) ?? [:]
        heardSongs = try c.decodeIfPresent([String: Double].self, forKey: .heardSongs) ?? [:]
        groupTime = try c.decodeIfPresent([String: Double].self, forKey: .groupTime) ?? [:]
        groupInfo = try c.decodeIfPresent([String: [String]].self, forKey: .groupInfo) ?? [:]
        groupWords = try c.decodeIfPresent([String: Double].self, forKey: .groupWords) ?? [:]
        ownInfo = try c.decodeIfPresent([String: [String]].self, forKey: .ownInfo) ?? [:]
        seen = try c.decodeIfPresent([String: [Double]].self, forKey: .seen) ?? [:]
    }
}

enum Audio {
    static let defaultBase = "https://unoki99.github.io/fangfang/"
    static func wordPath(_ id: Int) -> String { "audio/\(id / 1000)/\(id)(1).mp3" }
    static func examplePath(_ name: String) -> String {
        if name.hasPrefix("tts:") || name.hasPrefix("clip:") || name.isEmpty { return name }      // 華語: read by the device (客語: nothing); a radio clip
        let id = Int(name.split(separator: "-").first ?? "0") ?? 0
        return "leku/\(id / 1000)/\(name).mp3"
    }
}

/// a saved meaning of a word (sense = its number, from 0), with one of its example sentences or none
struct SavedSense: Hashable {
    let key: String          // the word ("漢字\tcodes")
    let sense: Int
    let ex: String           // the sentence: its recording name, or its 漢字 when it has none; "" = the meaning only

    var id: String { key + "\u{1}" + String(sense) + "\u{1}" + ex }
    init(key: String, sense: Int, ex: String = "") { self.key = key; self.sense = sense; self.ex = ex }
    init?(id: String) {
        let p = id.components(separatedBy: "\u{1}")
        guard p.count == 3, let n = Int(p[1]) else { return nil }
        key = p[0]; sense = n; ex = p[2]
    }
    /// how an example sentence ([漢字, template, 華語, audio]) is named here
    static func exID(_ e: [String]) -> String { e.count > 3 && !e[3].isEmpty ? e[3] : (e.first ?? "") }
}
