import SwiftUI

// MARK: - 日語: how its words are shown (設定 → 語言與讀音 → 日語)
//
// The reading over the kanji (振り仮名), under the word or hidden; the pitch as light and dark (high morae bright, low ones
// dark); a word usually written in kana written so; the 活用 open, folded or left out; the meanings in Chinese, Swedish
// and English. The data: tools/build_ja_extra.py.

enum JaLook {
    /// 0 under the word, 1 over the kanji, 2 hidden until tapped
    static let readingKey = "jaReading"
    static var reading: Int { UserDefaults.standard.integer(forKey: readingKey) }
    /// the pitch shown in the reading's shades
    static let pitchKey = "jaPitch"
    static var pitch: Bool { UserDefaults.standard.object(forKey: pitchKey) as? Bool ?? true }
    /// words usually written in kana (有難う) written in kana (ありがとう)
    static let kanaKey = "jaKanaWords"
    static var kana: Bool { UserDefaults.standard.bool(forKey: kanaKey) }
    /// 活用: 0 open, 1 folded, 2 left out
    static let formsKey = "jaForms"

    /// the meanings' languages, the first one first: 0 中文, 1 瑞典文, 2 英文 ("2,0")
    static let langsKey = "jaMeaningLangs"
    static let langsStandard = "2,0"
    static func langs(_ s: String) -> [Int] {
        var out: [Int] = []
        for p in s.split(separator: ",") { if let i = Int(p), (0...2).contains(i), !out.contains(i) { out.append(i) } }
        return out.isEmpty ? [2] : out
    }
    static var langs: [Int] { langs(UserDefaults.standard.string(forKey: langsKey) ?? langsStandard) }

    /// a word as it's written: in kana when that's usual and 設定 says so
    static func head(_ e: ZhEntry) -> String { kana && JaData.kanaWords.contains(e.k) ? e.tw.joined() : e.h }
}

/// the files: read the first time they're asked for (as the dictionary opens, away from the screen)
enum JaData {
    private static func lines(_ name: String) -> [Substring] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").filter { !$0.hasPrefix("#") }
    }
    /// key → the mora after which the pitch falls (0: it doesn't)
    static let accents: [String: UInt8] = {
        var t: [String: UInt8] = [:]
        t.reserveCapacity(80_000)
        for l in lines("ja_pitch") {
            guard let i = l.lastIndex(of: "\t"), let n = UInt8(l[l.index(after: i)...]) else { continue }
            t[String(l[..<i])] = n
        }
        return t
    }()
    static let kanaWords: Set<String> = Set(lines("ja_kana").map { String($0) })
    /// key → its Chinese and its Swedish, "；" and "; " between the meanings
    static let meanings: [String: (zh: String, sv: String)] = {
        var t: [String: (zh: String, sv: String)] = [:]
        t.reserveCapacity(4_000)
        for l in lines("ja_meanings") {
            let c = l.split(separator: "\t")
            if c.count == 4 { t["\(c[0])\t\(c[1])"] = (String(c[2]), String(c[3])) }
        }
        return t
    }()
    static func warm() { _ = (accents.count, kanaWords.count, meanings.count) }

    /// the words with this meaning in Chinese or Swedish (吃, äta), for 查詞
    private static let byMeaning: [String: [String]] = {
        var t: [String: [String]] = [:]
        for (k, m) in meanings {
            var ws = Set<String>()
            for p in m.zh.components(separatedBy: CharacterSet(charactersIn: "；、")) + m.sv.components(separatedBy: CharacterSet(charactersIn: ";,")) {
                let w = p.replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces).lowercased()
                if !w.isEmpty { ws.insert(w) }
            }
            for w in ws { t[w, default: []].append(k) }
        }
        return t
    }()
    static func find(_ q: String) -> [String] { byMeaning[q.trimmingCharacters(in: .whitespaces).lowercased()] ?? [] }
}

extension ZhEntry {
    /// 日語: the meanings in one language
    func jaMeanings(_ lang: Int) -> [String] {
        // (a word of your own: as you wrote it)
        if own { return ownIn < 0 ? [senses.first?.text ?? ""] : lang == ownIn ? ownMeanings : [] }
        if lang == 2 { return enList }
        guard let m = JaData.meanings[k] else { return [] }
        return lang == 0 ? m.zh.components(separatedBy: "；") : m.sv.components(separatedBy: "; ")
    }
    /// 日語: the languages shown that the word has (none of them: English)
    var jaLangs: [Int] {
        if own { return [ownIn < 0 ? 2 : ownIn] }
        let l = JaLook.langs.filter { !jaMeanings($0).isEmpty }
        return l.isEmpty ? [2] : l
    }
}

// MARK: the pitch

enum JaPitch {
    /// for each character of a reading: high or not (a small ょ with the mora it belongs to)
    static func highs(_ reading: String, _ accent: Int) -> [Bool] {
        var out: [Bool] = [], m = -1
        for c in reading {
            if !"ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ".contains(c) || m < 0 { m += 1 }
            out.append(accent == 1 ? m == 0 : accent == 0 ? m > 0 : m > 0 && m < accent)
        }
        return out
    }
    /// a colour's bright shade (high) and dark one (low)
    static func shade(_ c: Color, high: Bool) -> Color {
        let u = UIColor(c)
        return Color(uiColor: UIColor { t in
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard u.resolvedColor(with: t).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return u }
            return high ? UIColor(hue: h, saturation: s, brightness: min(1, b * 1.15), alpha: a)
                        : UIColor(hue: h, saturation: min(1, s * 1.25), brightness: b * 0.5, alpha: a)
        })
    }
}

/// a part of a word: its text, and the reading over it
struct JaCell: Identifiable {
    let id: Int
    var text: AttributedString
    var over: AttributedString?
}

extension ZhDict {
    /// a word's accent, when its pitch is shown
    private func jaAccent(_ e: ZhEntry) -> Int? { JaLook.pitch ? JaData.accents[e.k].map(Int.init) : nil }

    /// kana (or its rōmaji, mode 0) from place `from` of the whole reading, in the script's colours and the pitch's shades
    private func jaInk(_ kana: String, from: Int, highs: [Bool]?, mode: Int) -> AttributedString {
        let cs = Array(kana)
        var out = AttributedString(), before = ""
        for (i, c) in cs.enumerated() {
            var t = String(c)
            if mode == 0 {
                // (rōmaji: what this kana adds; a small one joins the one before it)
                if i + 1 < cs.count, "ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ".contains(cs[i + 1]) { continue }
                let now = JaKana.romaji(String(cs[...i]))
                t = String(now.dropFirst(before.count))
                before = now
                if t.isEmpty { continue }
            }
            var a = AttributedString(t)
            let base = ToneColors.system != 0 ? JaColors.of(c) : T.readingInk
            if let highs, from + i < highs.count { a.swiftUI.foregroundColor = JaPitch.shade(base, high: highs[from + i]) }
            else if ToneColors.system != 0 { a.swiftUI.foregroundColor = base }
            out += a
        }
        return out
    }

    /// a word's reading as one line
    func jaReadingLine(_ e: ZhEntry, _ mode: Int) -> AttributedString {
        let r = e.tw.filter { $0 != "-" && $0 != "_" }.joined()
        return jaInk(r, from: 0, highs: jaAccent(e).map { JaPitch.highs(r, $0) }, mode: mode)
    }

    /// (is there anything to write over: a word with kanji)
    static func jaHasKanji(_ s: String) -> Bool { s.contains { JaKana.isKanji($0) } }

    /// the word cut where its kanji and kana meet, each kanji part with its own reading (食べる: 食 た, べる);
    /// over: the readings written; the kana in the pitch's shades with them
    func jaCells(_ word: String, reading r: String, entry e: ZhEntry?, over: Bool, mode: Int, base: Color) -> [JaCell] {
        let highs = e.flatMap { jaAccent($0) }.map { JaPitch.highs(r, $0) }
        var out: [JaCell] = []
        for p in JaFurigana.split(word, r) {
            let ink = hanText(p.text, [], base: base)
            if p.reading == nil {
                // (kana: shaded as the reading over the kanji is)
                out.append(JaCell(id: out.count, text: over && highs != nil ? jaShaded(p.text, from: p.at, highs: highs, base: base) : ink, over: nil))
            } else {
                out.append(JaCell(id: out.count, text: ink, over: over ? jaInk(p.reading!, from: p.at, highs: highs, mode: mode) : nil))
            }
        }
        return out
    }
    private func jaShaded(_ t: String, from: Int, highs: [Bool]?, base: Color) -> AttributedString {
        var out = AttributedString()
        for (i, c) in t.enumerated() {
            var a = AttributedString(String(c))
            let own = ToneColors.system != 0 ? JaColors.of(c) : base
            if let highs, from + i < highs.count { a.swiftUI.foregroundColor = JaPitch.shade(own, high: highs[from + i]) }
            else { a.swiftUI.foregroundColor = own }
            out += a
        }
        return out
    }

    /// a sentence's piece (as it's inked already) cut the same way, for the readings over its kanji
    func jaPieceCells(_ p: ZhPiece, _ ink: AttributedString, mode: Int) -> [JaCell] {
        let t = p.text.joined()
        guard let r = p.tw?.first, Self.jaHasKanji(t) else { return [JaCell(id: 0, text: ink, over: nil)] }
        var out: [JaCell] = [], at = ink.characters.startIndex
        for x in JaFurigana.split(t, r) {
            let end = ink.characters.index(at, offsetBy: x.text.count)
            out.append(JaCell(id: out.count, text: AttributedString(ink[at..<end]), over: x.reading.map { jaInk($0, from: 0, highs: nil, mode: mode) }))
            at = end
        }
        return out
    }

    /// an entry's word as it's written large
    func jaHeadCells(_ e: ZhEntry, base: Color, over: Bool, mode: Int) -> [JaCell] {
        jaCells(JaLook.head(e), reading: e.tw.joined(), entry: e, over: over, mode: mode, base: base)
    }
}

enum JaFurigana {
    struct Part { let text: String; let reading: String?; let at: Int }

    /// a word's kanji parts with their readings, its kana without: 食べる たべる → 食 (た), べる. When they don't go
    /// together (a reading that isn't the word's): the whole reading over the whole word
    static func split(_ word: String, _ reading: String) -> [Part] {
        var runs: [(t: [Character], kana: Bool)] = []
        for c in word {
            let k = JaKana.isHiragana(c) || JaKana.isKatakana(c) && c != "ヶ" && c != "ヵ"
            if let l = runs.last, l.kana == k { runs[runs.count - 1].t.append(c) } else { runs.append(([c], k)) }
        }
        if runs.allSatisfy({ $0.kana }) { return [Part(text: word, reading: nil, at: 0)] }
        let r = Array(reading), plain = Array(JaKana.hiragana(reading))
        guard r.count == plain.count, !r.isEmpty else { return [Part(text: word, reading: reading, at: 0)] }
        func go(_ i: Int, _ at: Int) -> [Part]? {
            if i == runs.count { return at == r.count ? [] : nil }
            let run = runs[i]
            if run.kana {
                let k = Array(JaKana.hiragana(String(run.t)))
                guard at + k.count <= plain.count, Array(plain[at..<(at + k.count)]) == k, let rest = go(i + 1, at + k.count) else { return nil }
                return [Part(text: String(run.t), reading: nil, at: at)] + rest
            }
            // (at least one kana for each kanji when it can be, 大人 as it is)
            var n = min(run.t.count, max(1, r.count - at))
            while at + n <= r.count {
                if let rest = go(i + 1, at + n) { return [Part(text: String(run.t), reading: String(r[at..<(at + n)]), at: at)] + rest }
                n += 1
            }
            return nil
        }
        return go(0, 0) ?? [Part(text: word, reading: reading, at: 0)]
    }
}

// MARK: the word with its reading over it

struct JaWord: View {
    let cells: [JaCell]
    let size: CGFloat
    var weight: Font.Weight = .semibold
    /// a word too long for one line goes on to the next
    var wrap = false
    var body: some View {
        if wrap { FlowLayout(spacing: 0, lineSpacing: 2) { parts } } else { HStack(alignment: .bottom, spacing: 0) { parts } }
    }
    @ViewBuilder private var parts: some View {
        let some = cells.contains { $0.over != nil }
        ForEach(cells) { c in
            VStack(spacing: size * 0.03) {
                if some {
                    Text(c.over ?? AttributedString(" ")).scaledFont(max(9, size * 0.36), weight: .medium).lineLimit(1).fixedSize()
                }
                Text(c.text).scaledFont(size, weight: weight).lineLimit(1).fixedSize()
            }
        }
    }
}

/// the word on a card: as large as there's room for
struct JaCardWord: View {
    let cells: [JaCell]
    let size: CGFloat
    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([1, 0.85, 0.7, 0.58, 0.47, 0.38, 0.3] as [CGFloat], id: \.self) { f in JaWord(cells: cells, size: size * f, weight: .medium) }
        }
    }
}

/// an entry's word: the reading over it, under it, or behind a tap
struct JaEntryHead: View {
    let dict: ZhDict
    let entry: ZhEntry
    let mode: Int
    @AppStorage(JaLook.readingKey) private var place = 0
    @AppStorage(JaLook.pitchKey) private var pitch = true
    @AppStorage(JaLook.kanaKey) private var kana = false
    @AppStorage(ToneColors.key) private var toneSys = 0
    @State private var shown = false
    var body: some View {
        let over = place == 1 || (place == 2 && shown)
        let cells = dict.jaHeadCells(entry, base: T.glyph, over: over, mode: mode)
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                JaWord(cells: cells, size: 44)
                JaWord(cells: cells, size: 32)
                JaWord(cells: cells, size: 32, wrap: true)
            }
            .toneGlow()
            if place == 0 {
                Text(dict.jaReadingLine(entry, mode)).toneGlow().latFont(22).foregroundStyle(T.readingInk).textSelection(.enabled)
            } else if place == 2 && !shown {
                Button { withAnimation(.snappy) { shown = true } } label: { Text(tr("顯示讀音")).ffFont(.subheadline) }.tip("顯示讀音")
                    .softButton()
            }
        }
    }
}

// MARK: 設定's sample: 可愛い, usually written in kana

struct JaMeaningSample: View {
    @EnvironmentObject var store: Store
    @AppStorage(JaLook.langsKey) private var langs = JaLook.langsStandard
    @AppStorage(JaLook.readingKey) private var place = 0
    @AppStorage(JaLook.pitchKey) private var pitch = true
    @AppStorage(JaLook.kanaKey) private var kana = false
    @AppStorage(Lang.jaRomKey) private var rom = 1
    @AppStorage(ToneColors.key) private var toneSys = 0

    private static let meanings = [0: ["可愛"], 1: ["söt", "gullig"], 2: ["cute", "adorable"]]
    private static let said = "かわいい"
    /// (it falls after the first い: か low, わい high, い low)
    private static let highs = JaPitch.highs(said, 3)

    private func ink(_ t: String, from: Int, base: Color, shaded: Bool) -> AttributedString {
        var out = AttributedString()
        for (i, c) in t.enumerated() {
            var a = AttributedString(String(c))
            let own = toneSys != 0 ? JaColors.of(c) : base
            a.swiftUI.foregroundColor = shaded && pitch ? JaPitch.shade(own, high: Self.highs[from + i]) : own
            out += a
        }
        return out
    }
    private func reading(_ t: String, from: Int) -> AttributedString {
        if rom == 1 { return ink(t, from: from, base: T.readingInk, shaded: true) }
        var out = AttributedString()
        for (i, c) in t.enumerated() {
            var a = AttributedString(JaKana.romaji(String(c)))
            let own = toneSys != 0 ? JaColors.hira : T.readingInk
            a.swiftUI.foregroundColor = pitch ? JaPitch.shade(own, high: Self.highs[from + i]) : own
            out += a
        }
        return out
    }
    private var cells: [JaCell] {
        let over = place == 1
        if kana { return [JaCell(id: 0, text: ink(Self.said, from: 0, base: T.linkInk, shaded: over), over: nil)] }
        return [JaCell(id: 0, text: ink("可愛", from: 0, base: T.linkInk, shaded: false), over: over ? reading("かわい", from: 0) : nil),
                JaCell(id: 1, text: ink("い", from: 3, base: T.linkInk, shaded: over), over: nil)]
    }

    var body: some View {
        MeaningSampleCard(word: ink(kana ? Self.said : "可愛い", from: 0, base: T.linkInk, shaded: false),
                          reading: place == 0 ? reading(Self.said, from: 0) : AttributedString(),
                          large: AnyView(JaWord(cells: cells, size: 46, weight: .medium)),
                          langs: Array(JaLook.langs(langs).prefix(2)), all: [0, 1, 2], canHide: true,
                          name: { [trs("中文"), trs("瑞典文"), trs("英文")][$0] }, meanings: { Self.meanings[$0] ?? [] },
                          choose: { l in
                              withAnimation(.snappy) { langs = l.map { "\($0)" }.joined(separator: ",") }
                              if store.lang == 4 { store.simplifiedChanged() } else { store.objectWillChange.send() }
                          }) { EmptyView() }
    }
}
