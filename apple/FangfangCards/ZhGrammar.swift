import SwiftUI
import SQLite3

// MARK: - 華語 語法檢查 (轉換 → 語法)
//
// Offline, no AI. Two kinds of checks:
// 1. rules for the mistakes learners of Mandarin make most (二 → 兩 before a measure word, 不有 → 沒有, 嗎 after a
//    question word, 比 … 很, 見面他 → 跟他見面, a time word after the verb …), each with why;
// 2. the data (zh_grammar.sqlite, made on the Mac with build-data.sh grammar): how often each word follows each
//    other one in Tatoeba's sentences and Chinese Wikipedia. A sentence is compared with the same sentence with one
//    character changed (的/地/得, 在/再, 做/作, 那/哪 …, or a character that sounds the same): when the changed one is
//    far more like what people write, it's shown. Without the data only the rules check.
// Everything is checked in 簡體 (each 正體 character has one 簡體 one, so the places stay the same) and shown in the
// characters you wrote.

struct GrammarIssue: Identifiable, Equatable {
    let id = UUID()
    /// where, in characters of the text
    var start: Int
    var end: Int
    /// what to put there instead (nil: nothing to put in by itself)
    var fix: String?
    var title: String
    var why: String
    /// a mistake (red), or worth a look (yellow)
    var sure: Bool
    /// found with the data (not a rule)
    var fromData = false
}

private func L(_ zh: String, _ en: String) -> String { UILang.english ? en : zh }

final class ZhGrammar: @unchecked Sendable {
    static let shared = ZhGrammar()
    private let lock = NSLock()
    private var opened = false
    private var db: SQLiteFile?
    private var t2s: [Character: Character] = [:]
    private var s2t: [Character: Character] = [:]
    private struct V { let id: Int64; let n: Double; let jb: Double; let pos: String }
    private var vcache: [String: V?] = [:]
    private var bcache: [Int64: Double] = [:]
    private var special: [String: V] = [:]
    private var total = 1.0, jbTotal = 1.0, words = 1.0
    private var bits: Int64 = 21
    private var py: [Character: [String]] = [:]
    private var bySound: [String: [Character]] = [:]
    /// what the data is: how many sentences, from where
    private(set) var sentences = 0
    private(set) var sources = ""

    /// the data: put in 詞典資料's folder, or in the app (install.sh puts it there)
    static var fileURL: URL? {
        let u = DataFiles.folder.appendingPathComponent("zh_grammar.sqlite")
        if FileManager.default.fileExists(atPath: u.path) { return u }
        return Bundle.main.url(forResource: "zh_grammar", withExtension: "sqlite")
    }

    /// (opens it the first time: call it off the main thread)
    var hasData: Bool { lock.lock(); defer { lock.unlock() }; openIfNeeded(); return db != nil }

    private func openIfNeeded() {
        guard !opened else { return }
        opened = true
        guard let u = Self.fileURL, let f = SQLiteFile(u, write: false) else { return }
        func meta(_ k: String) -> String { f.meta(k).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        guard Int(meta("v")) ?? 0 >= 1 else { return }
        db = f
        total = max(1, Double(meta("tokens")) ?? 1)
        jbTotal = max(1, Double(meta("jbtotal")) ?? 60_000_000)
        words = max(1, Double(meta("words")) ?? 500_000)
        bits = Int64(meta("bits")) ?? 21
        sentences = Int(meta("sentences")) ?? 0
        sources = meta("sources")
        f.with("SELECT t, s FROM t2s") { st in
            while sqlite3_step(st) == SQLITE_ROW {
                if let a = SQLiteFile.text(st, 0)?.first, let b = SQLiteFile.text(st, 1)?.first { t2s[a] = b }
            }
        }
        f.with("SELECT s, t FROM s2t") { st in
            while sqlite3_step(st) == SQLITE_ROW {
                if let a = SQLiteFile.text(st, 0)?.first, let b = SQLiteFile.text(st, 1)?.first { s2t[a] = b }
            }
        }
        for w in ["<s>", "</s>", "<NUM>", "<LAT>", "<unk>"] { if let v = vocab(w) { special[w] = v } }
    }

    private func vocab(_ w: String) -> V? {
        if let c = vcache[w] { return c }
        if vcache.count > 300_000 { vcache.removeAll(keepingCapacity: true) }
        var r: V?
        db?.with("SELECT id, n, jb, pos FROM vocab WHERE w = ?") { st in
            SQLiteFile.bind(st, 1, w)
            if sqlite3_step(st) == SQLITE_ROW {
                r = V(id: sqlite3_column_int64(st, 0), n: Double(sqlite3_column_int64(st, 1)),
                      jb: Double(sqlite3_column_int64(st, 2)), pos: SQLiteFile.text(st, 3) ?? "")
            }
        }
        vcache[w] = .some(r)
        return r
    }

    private func bigram(_ a: Int64, _ b: Int64) -> Double {
        let k = (a << bits) | b
        if let c = bcache[k] { return c }
        if bcache.count > 300_000 { bcache.removeAll(keepingCapacity: true) }
        var n = 0.0
        db?.with("SELECT n FROM bi WHERE k = ?") { st in
            sqlite3_bind_int64(st, 1, k)
            if sqlite3_step(st) == SQLITE_ROW { n = Double(sqlite3_column_int64(st, 0)) }
        }
        bcache[k] = n
        return n
    }

    private func measureWords(_ w: String) -> [String] {
        var r: [String] = []
        db?.with("SELECT c FROM cl WHERE w = ?") { st in
            SQLiteFile.bind(st, 1, w)
            if sqlite3_step(st) == SQLITE_ROW { r = (SQLiteFile.text(st, 0) ?? "").split(separator: " ").map(String.init) }
        }
        return r
    }

    private func loadSounds() {
        guard py.isEmpty else { return }
        db?.with("SELECT c, p FROM py") { st in
            while sqlite3_step(st) == SQLITE_ROW {
                guard let c = SQLiteFile.text(st, 0)?.first else { continue }
                let ps = (SQLiteFile.text(st, 1) ?? "").split(separator: " ").map(String.init)
                py[c] = ps
                for p in ps { bySound[p, default: []].append(c) }
            }
        }
    }

    // MARK: the whole check

    /// the text's mistakes, in order
    func check(_ text: String) -> [GrammarIssue] {
        lock.lock(); defer { lock.unlock() }
        openIfNeeded()
        let o = Array(text)
        let s = o.map { t2s[$0] ?? Self.t2sBasic[$0] ?? $0 }
        // (your characters: 正體 when anything was changed, or when nothing tells and the app shows 正體)
        let tradIn = zip(o, s).contains { $0 != $1 }
        let simpIn = s.contains { s2t[$0] != nil || Self.s2tBasic[$0] != nil }
        let trad = tradIn || (!simpIn && !Simp.on)
        let ctx = Ctx(o: o, s: s, trad: trad, s2t: s2t)
        var measure: ((String) -> [String])?
        var longest: ((Int) -> String?)?
        if db != nil {
            measure = { self.measureWords($0) }
            longest = { self.longestWord(s, from: $0) }
        }
        var out = Rules.run(ctx, measure: measure, longest: longest)
        if db != nil {
            for r in Self.clauses(s) where r.count >= 2 {
                for i in dataChecks(s, r, ctx) where !out.contains(where: { $0.start < i.end && i.start < $0.end }) {
                    out.append(i)
                }
            }
        }
        return out.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// (the noun after a measure word: the longest word there that has measure words)
    private func longestWord(_ s: [Character], from i: Int) -> String? {
        var best: String?
        var j = i + 1
        while j <= min(s.count, i + 4) {
            let w = String(s[i..<j])
            if let v = vocab(w), v.jb > 0, !measureWords(w).isEmpty { best = w }
            j += 1
        }
        return best
    }

    // MARK: the data's checks

    /// the characters often mixed up, each with the others it's mixed up with (簡體)
    static let confusions: [Character: [Character]] = {
        let sets: [[Character]] = [["的", "地", "得"], ["在", "再"], ["做", "作"], ["那", "哪"], ["已", "以"], ["已", "己"],
                                   ["带", "戴"], ["像", "象"], ["须", "需"], ["即", "既"], ["坐", "座"], ["到", "道"],
                                   ["很", "狠"], ["进", "近"], ["份", "分"], ["他", "她"], ["跟", "根"], ["们", "门"],
                                   ["象", "向"], ["练", "炼"], ["经", "径"], ["历", "厉"], ["意", "义"], ["买", "卖"]]
        var m: [Character: [Character]] = [:]
        for set in sets where set != ["他", "她"] {
            for c in set {
                let have = m[c] ?? []
                let more = set.filter { $0 != c && !have.contains($0) }
                m[c] = have + more
            }
        }
        return m
    }()

    /// why: for the sets that have something to say
    private static func confusionWhy(_ a: Character, _ b: Character) -> String {
        let set = Set([a, b])
        if set.isSubset(of: ["的", "地", "得"]) {
            return L("「的」放在名詞前面（我的書、漂亮的花）；「地」放在動詞前面，說怎麼做（慢慢地走、認真地學）；「得」放在動詞或形容詞後面，說做得怎麼樣（跑得很快、說得很好）。",
                     "的 goes before a noun (我的書); 地 goes before a verb, saying how it's done (慢慢地走); 得 goes after a verb or adjective, saying how well (跑得很快).")
        }
        if set == ["在", "再"] {
            return L("「在」是在哪裡、正在做；「再」是再一次、以後（明天再說、再見）。", "在 is 'at / in the middle of'; 再 is 'again / later' (明天再說, 再見).")
        }
        if set == ["做", "作"] {
            return L("「做」多半是動手做事（做飯、做功課、做朋友）；「作」多在固定的詞裡（工作、作業、作家、當作）。",
                     "做 is mostly doing or making things (做飯, 做功課); 作 is mostly inside set words (工作, 作業, 作家, 當作).")
        }
        if set == ["那", "哪"] {
            return L("「哪」用來問（哪裡？哪個？）；「那」是指那邊、那個。", "哪 asks (哪裡? 哪個?); 那 points (that, there).")
        }
        if set.isSubset(of: ["已", "以", "己"]) {
            return L("「已」是已經；「以」是以前、可以、所以；「己」是自己。", "已 is 已經 (already); 以 is in 以前, 可以, 所以; 己 is 自己 (self).")
        }
        if set.isSubset(of: ["带", "戴"]) {
            return L("「戴」是戴在身上（戴眼鏡、戴帽子）；「帶」是帶東西、帶人去。", "戴 is to wear (glasses, a hat); 帶 is to bring or take along.")
        }
        if set.isSubset(of: ["须", "需"]) {
            return L("「必須」是一定要；「需要」是要用到。", "必須 is 'must'; 需要 is 'to need'.")
        }
        if set.isSubset(of: ["即", "既"]) {
            return L("「既然、既…又…」用「既」；「即使、立即、即將」用「即」。", "既 in 既然 and 既…又…; 即 in 即使, 立即, 即將.")
        }
        if set.isSubset(of: ["坐", "座"]) {
            return L("「坐」是動作（坐下、坐車）；「座」是位子或量詞（座位、一座山）。", "坐 is the action (to sit, to ride); 座 is a seat or a measure word (座位, 一座山).")
        }
        return ""
    }

    private struct Tok { let start: Int; let end: Int; let v: V? }

    /// the clause cut into words (the most likely way, with jieba's word frequencies), numbers and letters one each
    private func tokens(_ s: [Character], _ r: Range<Int>) -> [Tok] {
        var out: [Tok] = []
        var i = r.lowerBound
        while i < r.upperBound {
            let c = s[i]
            if Self.isHan(c) {
                var j = i
                while j < r.upperBound, Self.isHan(s[j]) { j += 1 }
                out += segment(s, i..<j)
                i = j
            } else if c.isNumber {
                var j = i
                while j < r.upperBound, s[j].isNumber || s[j] == "." { j += 1 }
                out.append(Tok(start: i, end: j, v: special["<NUM>"]))
                i = j
            } else if c.isLetter {
                var j = i
                while j < r.upperBound, s[j].isLetter, !Self.isHan(s[j]) { j += 1 }
                out.append(Tok(start: i, end: j, v: special["<LAT>"]))
                i = j
            } else {
                i += 1
            }
        }
        return out
    }

    private func segment(_ s: [Character], _ r: Range<Int>) -> [Tok] {
        let n = r.count, a = r.lowerBound
        var best = [Double](repeating: -1e18, count: n + 1)
        var back = [Int](repeating: 0, count: n + 1)
        var word = [V?](repeating: nil, count: n + 1)
        best[0] = 0
        let unk = log(0.5 / jbTotal)
        for i in 0..<n where best[i] > -1e17 {
            for len in 1...min(7, n - i) {
                let v = vocab(String(s[(a + i)..<(a + i + len)]))
                let lp: Double
                if let v, v.jb > 0 { lp = log(v.jb / jbTotal) } else if len == 1 { lp = unk } else { continue }
                if best[i] + lp > best[i + len] { best[i + len] = best[i] + lp; back[i + len] = i; word[i + len] = v }
            }
        }
        var out: [Tok] = []
        var j = n
        while j > 0 { let i = back[j]; out.append(Tok(start: a + i, end: a + j, v: word[j])); j = i }
        return out.reversed()
    }

    /// how likely the words are, one after another (with what's seen in the sentences counted)
    private func score(_ toks: [Tok]) -> Double {
        guard var prev = special["<s>"], let end = special["</s>"] else { return 0 }
        let unk = special["<unk>"]
        var lp = 0.0
        for v in toks.map({ $0.v ?? unk }) + [Optional(end)] {
            guard let cur = v else { lp += log(0.4) + log(0.5 / (total + 0.5 * words)); continue }
            let c = bigram(prev.id, cur.id)
            if c > 0, prev.n > 0 { lp += log(min(1, c / prev.n)) } else { lp += log(0.4) + log((cur.n + 0.5) / (total + 0.5 * words)) }
            prev = cur
        }
        return lp
    }

    private func dataChecks(_ s: [Character], _ r: Range<Int>, _ ctx: Ctx) -> [GrammarIssue] {
        let toks = tokens(s, r)
        guard !toks.isEmpty else { return [] }
        let base = score(toks)
        var out: [GrammarIssue] = []
        var seen = Set<Int>()
        // 1. the characters often mixed up
        for i in r {
            guard let alts = Self.confusions[s[i]] else { continue }
            var best: (Character, Double)?
            for a in alts {
                var t = s; t[i] = a
                let d = score(tokens(t, r)) - base
                if d > (best?.1 ?? 4.5) { best = (a, d) }
            }
            if let b = best {
                let (a, d) = b
                seen.insert(i)
                let why = Self.confusionWhy(s[i], a)
                out.append(GrammarIssue(start: i, end: i + 1, fix: ctx.show(a),
                                        title: L("這裡大多寫「\(ctx.show(a))」", "Usually written 「\(ctx.show(a))」 here"),
                                        why: why.isEmpty ? L("在大量的句子裡，這個地方用「\(ctx.show(a))」的多得多。", "In a large number of sentences, 「\(ctx.show(a))」 is far more common here.") : why,
                                        sure: d > 9, fromData: true))
            }
        }
        // 2. a character that sounds like the one meant: two characters that are no word, where one with the same
        // sound makes a common word (以經 → 已經)
        loadSounds()
        for k in 0..<max(0, toks.count - 1) {
            let x = toks[k], y = toks[k + 1]
            guard x.end - x.start == 1, y.end - y.start == 1, y.start == x.end, Self.isHan(s[x.start]), Self.isHan(s[y.start]) else { continue }
            var best: (Int, Character, Double)?
            for (pos, other, first) in [(x.start, s[y.start], true), (y.start, s[x.start], false)] where !seen.contains(pos) {
                let c = s[pos]
                var cands = Set<Character>()
                for p in py[c] ?? [] { for h in bySound[p] ?? [] where h != c { cands.insert(h) } }
                for h in cands {
                    let w = first ? String([h, other]) : String([other, h])
                    guard let v = vocab(w), v.jb >= 300 else { continue }
                    var t = s; t[pos] = h
                    let d = score(tokens(t, r)) - base
                    if d > (best?.2 ?? 7) { best = (pos, h, d) }
                }
            }
            if let b = best {
                let (pos, h, d) = b
                seen.insert(pos)
                out.append(GrammarIssue(start: pos, end: pos + 1, fix: ctx.show(h),
                                        title: L("可能是「\(ctx.show(h))」（同音字）", "Probably 「\(ctx.show(h))」 (same sound)"),
                                        why: L("這兩個字連在一起很少見；換成同音的「\(ctx.show(h))」是常用的詞。", "These two characters rarely go together; with 「\(ctx.show(h))」, which sounds the same, they make a common word."),
                                        sure: d > 12, fromData: true))
            }
        }
        return out
    }

    // MARK: helpers

    static func isHan(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x4E00...0x9FFF).contains(u) || (0x3400...0x4DBF).contains(u) || (0x20000...0x2FFFF).contains(u) || (0xF900...0xFAFF).contains(u)
    }

    /// the clauses: between punctuation marks
    static func clauses(_ s: [Character]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var a = 0
        for (i, c) in s.enumerated() where isStop(c) || c.isNewline {
            if i > a { out.append(a..<i) }
            a = i + 1
        }
        if s.count > a { out.append(a..<s.count) }
        return out
    }
    static func isStop(_ c: Character) -> Bool { "，。！？；：、,.!?;:「」『』（）()…—\"“”'‘’".contains(c) }

    /// (without the data: the 正體 ↔ 簡體 pairs the rules need)
    static let t2sBasic: [Character: Character] = {
        let pairs = "個个 兩两 沒没 們们 嗎吗 麼么 為为 誰谁 幾几 這这 裡里 說说 話话 見见 結结 幫帮 畢毕 聊聊 氣气 歡欢 覺觉 問问 記记 學学 寫写 讀读 買买 賣卖 來来 門门 東东 長长 車车 書书 張张 隻只 條条 雙双 錢钱 點点 對对 會会 過过 還还 讓让 認认 從从 給给 鐘钟 週周 間间 時时 現现 後后 邊边 頭头 飯饭 樣样 種种 課课 節节 層层 級级 帶带 須须 進进 練练 經经 歷历 義义 這这 興兴 歲岁 塊块 杯杯 瓶瓶 碗碗 輛辆 臺台 篇篇 封封 顆颗 盞盏 幅幅 場场 號号 遠远 難难 熱热 貴贵 餓饿 渴渴 緊紧 舒舒 擔担 慢慢 無无 聊聊 髒脏 鹹咸 辣辣 剛刚 禮礼 週周 婚婚 業业 歡欢 覺觉 興兴 氣气 準准 備备 參参 加加 開开 關关 戲戏 簡简 輕轻 靜静 認认 聲声 熱热 漸渐 靜静 樂乐 錯错 誤误 語语 為为 謝谢 媽妈 爺爷 師师 闆板 歌歌 跳跳 電电 視视 腦脑 機机 筆笔 紙纸 魚鱼 鳥鸟 馬马 貓猫 衣衣 褲裤 鞋鞋 雞鸡 狗狗"
        var m: [Character: Character] = [:]
        for p in pairs.split(separator: " ") where p.count == 2 {
            let a = p.first!, b = p.last!
            if a != b { m[a] = b }
        }
        return m
    }()
    static let s2tBasic: [Character: Character] = {
        var m: [Character: Character] = [:]
        for (a, b) in t2sBasic where m[b] == nil { m[b] = a }
        m["里"] = "裡"; m["台"] = "台"; m["后"] = "後"; m["只"] = "隻"; m["板"] = nil; m["几"] = "幾"
        return m
    }()
}

/// the text, as written and in 簡體
struct Ctx {
    let o: [Character]
    let s: [Character]
    let trad: Bool
    let s2t: [Character: Character]
    /// a 簡體 piece shown in the characters you write
    func show(_ x: String) -> String { trad ? String(x.map { s2t[$0] ?? ZhGrammar.s2tBasic[$0] ?? $0 }) : x }
    func show(_ c: Character) -> String { show(String(c)) }
    /// what you wrote, from a to b
    func orig(_ a: Int, _ b: Int) -> String { a < b ? String(o[a..<b]) : "" }
}

// MARK: - the rules

enum Rules {
    /// a match: each group's place in characters (nil: not matched)
    private struct M { let g: [Range<Int>?] }

    private static func find(_ pattern: String, in str: String, u16: [Int]) -> [M] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: str, range: NSRange(location: 0, length: (str as NSString).length)).map { m in
            M(g: (0..<m.numberOfRanges).map { k in
                let r = m.range(at: k)
                return r.location == NSNotFound ? nil : u16[r.location]..<u16[r.location + r.length]
            })
        }
    }

    static let measureList = "个|本|张|只|位|件|条|次|天|年|岁|块|杯|瓶|碗|双|种|家|辆|台|部|篇|首|封|支|把|间|座|所|份|门|节|遍|口|头|匹|棵|朵|斤|公斤|点|名|对|套|层|句|个月|分钟|小时|周|星期|倍|样|顿|颗|片|枝|根|架|艘|盏|扇|幅|道|场|排|堂|集|段|号"
    static let verbs = "去|来|吃|喝|看|做|买|写|说|听|学|睡|见|回|玩|打|找|拿|走|跑|洗|告诉|完成|准备|参加|穿|唱|跳|上课|上班|工作|读|念|开车|旅行"
    static let pastWords = "昨天|前天|上个?星期|上个?礼拜|上个?月|上周|去年|前年|刚才|那天|上次|以前|小时候"

    static func run(_ c: Ctx, measure: ((String) -> [String])?, longest: ((Int) -> String?)?) -> [GrammarIssue] {
        let str = String(c.s)
        // (UTF-16 place → character place)
        var u16: [Int] = []
        for (i, ch) in c.s.enumerated() { for _ in 0..<ch.utf16.count { u16.append(i) } }
        u16.append(c.s.count)
        var out: [GrammarIssue] = []
        func add(_ i: GrammarIssue) {
            guard !out.contains(where: { $0.start < i.end && i.start < $0.end }) else { return }
            out.append(i)
        }
        func each(_ p: String, _ body: (M) -> Void) { for m in find(p, in: str, u16: u16) { body(m) } }
        let stop = "[，。！？；：、,.!?;:\\s]"
        let notStop = "[^，。！？；：、,.!?;:\\s]"

        // the same small word twice (的的, 了了 …)
        each("(的|了|是|在|和|也|都|就|把|被|吗|呢|吧|很|不)\\1") { m in
            guard let r = m.g[0] else { return }
            if c.s[r.lowerBound] == "了", r.lowerBound > 0, "不得".contains(c.s[r.lowerBound - 1]) { return }
            if c.s[r.lowerBound] == "是", r.upperBound < c.s.count, c.s[r.upperBound] == "是" { return }
            add(GrammarIssue(start: r.lowerBound + 1, end: r.upperBound, fix: "",
                             title: L("多打了一個「\(c.orig(r.lowerBound, r.lowerBound + 1))」", "「\(c.orig(r.lowerBound, r.lowerBound + 1))」 twice"),
                             why: L("同一個字連打了兩次，多半是打錯。", "The same word twice in a row is usually a typo."), sure: c.s[r.lowerBound] != "是"))
        }
        // 不有 → 沒有
        each("不有(?!趣|名|用|效|意思|关|利|害|益)") { m in
            guard let r = m.g[0] else { return }
            add(GrammarIssue(start: r.lowerBound, end: r.lowerBound + 1, fix: c.show("没"),
                             title: L("「有」的否定是「沒有」", "The negative of 有 is 沒有"),
                             why: L("「有」只能用「沒」否定：沒有時間、沒有錢，不說「不有」。", "有 is only negated with 沒: 沒有時間, never 不有."), sure: true))
        }
        // 沒是 → 不是, 沒會 → 不會
        each("没有?(是|会)(?![议场员长计话所社])") { m in
            guard let r = m.g[0], let v = m.g[1] else { return }
            let isShi = c.s[v.lowerBound] == "是"
            add(GrammarIssue(start: r.lowerBound, end: v.lowerBound, fix: c.show("不"),
                             title: L("用「不\(c.orig(v.lowerBound, v.upperBound))」", "Use 不\(c.orig(v.lowerBound, v.upperBound))"),
                             why: isShi ? L("「是」只能用「不」否定：不是。", "是 is only negated with 不: 不是.")
                                        : L("「會」（能力、可能）用「不」否定：不會。", "會 (can, will) is negated with 不: 不會."), sure: isShi))
        }
        // 二 → 兩 before a measure word
        each("(?<![一二三四五六七八九十百千万亿第零〇0-9.])二(?=(\(measureList)))") { m in
            guard let r = m.g[0] else { return }
            add(GrammarIssue(start: r.lowerBound, end: r.upperBound, fix: c.show("两"),
                             title: L("量詞前面用「兩」", "兩 before a measure word"),
                             why: L("說「兩個、兩本、兩天」，不說「二個」。「二」用在數數、號碼和十以上的數字（第二、十二個）。", "Say 兩個, 兩本, 兩天, not 二個. 二 is for counting, numbers and above ten (第二, 十二個)."), sure: true))
        }
        // a sentence: question word or A-not-A, then 嗎
        var sa = 0
        for (i, ch) in (c.s + ["。"]).enumerated() where "。！？!?\n".contains(ch) {
            defer { sa = i + 1 }
            guard i > sa else { continue }
            var e = i - 1
            while e > sa, ZhGrammar.isStop(c.s[e]) || c.s[e] == " " { e -= 1 }
            guard c.s[e] == "吗" else { continue }
            let sent = String(c.s[sa..<e])
            let embed = ["知道", "记得", "明白", "清楚", "确定", "告诉", "问", "想知道", "看看", "猜", "认识", "了解"].contains { sent.contains($0) }
            let anot = sent.range(of: "(\\p{Han})不\\1|有没有|(\\p{Han})没\\2", options: .regularExpression) != nil
            let strong = sent.range(of: "为什么|怎么|几|多少|是谁|叫什么|是什么|哪一|哪个|哪里|哪儿", options: .regularExpression) != nil
            let weak = sent.range(of: "什么|谁|哪", options: .regularExpression) != nil
            if anot {
                add(GrammarIssue(start: e, end: e + 1, fix: "", title: L("正反問句不加「嗎」", "No 嗎 after an A-not-A question"),
                                 why: L("「去不去、是不是、有沒有」本身就是問句，後面不再加「嗎」。", "去不去, 是不是, 有沒有 already ask; no 嗎 after them."), sure: true))
            } else if (strong || weak) && !embed {
                add(GrammarIssue(start: e, end: e + 1, fix: "", title: L("有疑問詞的問句不加「嗎」", "No 嗎 with a question word"),
                                 why: L("有「什麼、誰、哪裡、怎麼、為什麼、幾、多少」的問句，不再加「嗎」：你去哪裡？（「什麼、誰、哪裡」當「什麼東西、任何人、任何地方」的意思時可以有「嗎」：你想吃什麼嗎？）",
                                        "A question with 什麼, 誰, 哪裡, 怎麼, 為什麼, 幾 or 多少 takes no 嗎: 你去哪裡? (When 什麼, 誰, 哪裡 mean 'anything, anyone, anywhere', 嗎 is fine: 你想吃什麼嗎?)"),
                                 sure: strong && !weakOnlyIndefinite(sent)))
            }
        }
        // 比 … 很
        each("比(?!较|如|赛|例|方|喻|起|分|划|重|率)(\(notStop){1,10}?)(很|非常|十分|特别|挺|相当)(?!多)") { m in
            guard let a = m.g[2] else { return }
            add(GrammarIssue(start: a.lowerBound, end: a.upperBound, fix: c.show("更"),
                             title: L("「比」的句子不用「很、非常」", "No 很 / 非常 in a 比 sentence"),
                             why: L("比較的句子不用「很、非常」：說「他比我高」「他比我更高」或「他比我高得多」。", "A comparison with 比 takes no 很: 他比我高, 他比我更高 or 他比我高得多."), sure: true))
        }
        // 一點 → 有一點 before how something is (我一點累)
        each("(我|你|他|她|它|们|今天|天气|这|那|东西|菜|房间|身体|心里|这里|那里)(一点儿?)(?=冷|热|累|饿|渴|贵|难|远|忙|困|胖|瘦|紧张|不舒服|担心|害怕|麻烦|奇怪|难过|不好意思|头疼|疼|痛|怕|慢|无聊|不高兴|吵|脏|咸|辣|甜|酸)") { m in
            guard let a = m.g[2] else { return }
            add(GrammarIssue(start: a.lowerBound, end: a.lowerBound, fix: c.show("有"),
                             title: L("用「有一點」", "Use 有一點"),
                             why: L("說「有一點（有點）＋形容詞」：我有一點累。「一點」放在形容詞後面：便宜一點。", "有一點 (有點) + adjective: 我有一點累. 一點 goes after an adjective: 便宜一點."), sure: true))
        }
        // 沒 + a verb … 了
        each("没有?(\(verbs))(\(notStop){0,5}?)了(?=$|\(stop))") { m in
            guard let r = m.g[0] else { return }
            let before = String(c.s[max(0, r.lowerBound - 8)..<r.lowerBound])
            if before.range(of: "天|年|月|久|星期|小时|分钟|周|好几|半天|已经", options: .regularExpression) != nil { return }
            add(GrammarIssue(start: r.upperBound - 1, end: r.upperBound, fix: "",
                             title: L("「沒」的句子通常不加「了」", "沒 usually takes no 了"),
                             why: L("說沒做過的事：我昨天沒去。不說「我沒去了」。（說「已經很久沒…了」這樣的時間長度時可以有「了」。）", "For what didn't happen: 我昨天沒去, not 我沒去了. (With a length of time, 好久沒…了 is fine.)"), sure: false))
        }
        // a past time, then 不 + an action → 沒
        each("(\(pastWords))(\(notStop){0,8}?)不(\(verbs))") { m in
            guard let v = m.g[3] else { return }
            add(GrammarIssue(start: v.lowerBound - 1, end: v.lowerBound, fix: c.show("没"),
                             title: L("過去沒做的事用「沒」", "沒 for what didn't happen"),
                             why: L("說過去沒發生的事用「沒（有）」：昨天我沒去。「不」說不想、不會、習慣上不做。", "For what didn't happen in the past use 沒（有）: 昨天我沒去. 不 is for not wanting to, or not usually doing."), sure: false))
        }
        // a past time, then 再 … 了 → 又
        each("(\(pastWords))(\(notStop){0,8}?)再(\(notStop){1,6}?)了") { m in
            guard let r = m.g[3] else { return }
            add(GrammarIssue(start: r.lowerBound - 1, end: r.lowerBound, fix: c.show("又"),
                             title: L("已經又發生了：用「又」", "Already happened again: 又"),
                             why: L("「又」說已經再發生一次（他昨天又遲到了）；「再」說以後再一次（明天再來）。", "又 is 'again' for what already happened (他昨天又遲到了); 再 is 'again' later (明天再來)."), sure: false))
        }
        // a number, then a noun with 們
        each("(?:[一二两三四五六七八九十几]+|很多|许多|这些|那些|一些|好多|不少|好几)(?:个|位|名)?(\\p{Han}{1,3}?)们") { m in
            guard let n = m.g[1], let r = m.g[0], !"我你他她它咱".contains(c.s[n.lowerBound]),
                  !"我你他她它咱".contains(c.s[r.upperBound - 2]) else { return }
            add(GrammarIssue(start: r.upperBound - 1, end: r.upperBound, fix: "",
                             title: L("有數量就不加「們」", "No 們 with a number"),
                             why: L("前面已經說了多少（三個、很多、這些），名詞後面就不加「們」：三個學生、很多朋友。", "With a number or 很多 / 這些 before it, the noun takes no 們: 三個學生, 很多朋友."), sure: true))
        }
        // 離合詞 + someone: 見面他 → 跟他見面
        let sep: [(String, String, String)] = [("见面", "跟", ""), ("结婚", "跟", ""), ("聊天", "跟", ""), ("吵架", "跟", ""), ("握手", "跟", ""),
                                                ("道歉", "跟", ""), ("照相", "给", ""), ("帮忙", "帮", ""), ("生气", "生", "的气"), ("毕业", "从", "")]
        let who = "他们|她们|我们|你们|他|她|你|我|它|朋友|老师|妈妈|爸爸|男朋友|女朋友|同学|哥哥|姐姐|弟弟|妹妹|老板|大家|大学|学校|中学|高中"
        each("(" + sep.map { $0.0 }.joined(separator: "|") + ")(" + who + ")") { m in
            guard let r = m.g[0], let v = m.g[1], let o = m.g[2], let s = sep.first(where: { $0.0 == String(c.s[v]) }) else { return }
            let verb = c.orig(v.lowerBound, v.upperBound), obj = c.orig(o.lowerBound, o.upperBound)
            let fix: String
            switch s.0 {
            case "帮忙": fix = c.show("帮") + obj + c.show("的") + c.orig(v.lowerBound + 1, v.upperBound)
            case "生气": fix = c.show("生") + obj + c.show("的气")
            default: fix = c.show(s.1) + obj + verb
            }
            add(GrammarIssue(start: r.lowerBound, end: r.upperBound, fix: fix,
                             title: L("「\(verb)」後面不能直接加人", "「\(verb)」 takes no object"),
                             why: L("「\(verb)」是離合詞（動詞＋名詞），後面不能再接受詞：跟他見面、跟她結婚、幫我的忙、生他的氣、從大學畢業。", "「\(verb)」 is a separable verb (verb + noun) and can't take an object after it: 跟他見面, 跟她結婚, 幫我的忙, 生他的氣, 從大學畢業."), sure: true))
        }
        // a time word at the end, after the verb (我去學校今天)
        for r in ZhGrammar.clauses(c.s) {
            let cl = String(c.s[r])
            guard let t = cl.range(of: "(今天|明天|昨天|每天|晚上|早上|下午|上午|中午|现在|明年|去年|周末)$", options: .regularExpression) else { continue }
            let head = String(cl[..<t.lowerBound])
            guard head.count >= 2, head.range(of: "(\(verbs)|见)", options: .regularExpression) != nil,
                  let last = head.last, !"到至从等在是的了直".contains(last) else { continue }
            let tw = cl.distance(from: cl.startIndex, to: t.lowerBound) + r.lowerBound
            add(GrammarIssue(start: r.lowerBound, end: r.upperBound, fix: c.orig(tw, r.upperBound) + c.orig(r.lowerBound, tw),
                             title: L("時間放在動詞前面", "Time goes before the verb"),
                             why: L("華語說什麼時候，放在動詞前面（主語前後都可以）：我今天去學校／今天我去學校。", "In Mandarin the time comes before the verb (before or after the subject): 我今天去學校 / 今天我去學校."), sure: false))
        }
        // 在 + a place at the end, after the verb (我吃飯在家)
        for r in ZhGrammar.clauses(c.s) {
            let cl = Array(c.s[r])
            guard let z = cl.lastIndex(of: "在"), z >= 2, z < cl.count - 1 else { continue }
            let head = String(cl[..<z])
            guard let vr = head.range(of: "(吃|喝|看|学|念|读|做|买|写|玩|打|唱|跳|工作|上课|上班|见面|聊天)", options: .regularExpression) else { continue }
            if "住坐放站躺生写停挂睡掉落留画刻贴摆倒躲关藏".contains(cl[z - 1]) || "了着过".contains(cl[z + 1]) { continue }
            let vs = head.distance(from: head.startIndex, to: vr.lowerBound) + r.lowerBound
            let zz = z + r.lowerBound
            add(GrammarIssue(start: r.lowerBound, end: r.upperBound,
                             fix: c.orig(r.lowerBound, vs) + c.orig(zz, r.upperBound) + c.orig(vs, zz),
                             title: L("「在＋地方」放在動詞前面", "在 + place goes before the verb"),
                             why: L("在哪裡做事，「在＋地方」放在動詞前面：我在家吃飯、我在台灣學中文。（住在、坐在、放在這些動詞後面可以接「在」。）", "Where something is done goes before the verb: 我在家吃飯. (住在, 坐在, 放在 … are the exceptions.)"), sure: false))
        }
        // 和 between two actions
        each("(?<=\\p{Han}{2})和(去|看|吃|喝|学|做|玩|买|写|听|跑|唱|跳|睡|打|喜欢|觉得|工作|读)") { m in
            guard let r = m.g[0] else { return }
            add(GrammarIssue(start: r.lowerBound, end: r.lowerBound + 1, fix: nil,
                             title: L("「和」連接名詞，不連接動作", "和 joins nouns, not actions"),
                             why: L("「和」只用在名詞之間（我和你、蘋果和香蕉）。兩個動作或句子用逗號、「也」「還」「然後」或「而且」：我吃飯，然後看電視。", "和 only joins nouns (我和你). For two actions use a comma, 也, 還, 然後 or 而且: 我吃飯，然後看電視."), sure: false))
        }
        // 的 → 得 after a verb, before how well
        each("(跑|说|写|做|唱|跳|走|学|来|长|睡|讲|画|念|读|吃|起|过|弄|搞|玩|考|打|开|游|干|准备|学习|表演|回答|翻译)的(很|非常|太|真|特别|十分|比较|挺|不错|不好|好极|快|慢|清楚|流利|对)") { m in
            guard let v = m.g[1] else { return }
            add(GrammarIssue(start: v.upperBound, end: v.upperBound + 1, fix: c.show("得"),
                             title: L("說做得怎麼樣用「得」", "得 for how well"),
                             why: L("動詞後面說做得怎麼樣用「得」：跑得很快、說得很好、寫得很清楚。", "After a verb, how well it's done takes 得: 跑得很快, 說得很好."), sure: false))
        }
        // 的 → 地 before a verb, after how it's done
        each("(认真|慢慢|高兴|努力|仔细|大声|小心|快速|安静|轻轻|偷偷|开心|紧张|耐心|热情|不停|渐渐|悄悄|默默|好好|快乐|简单|清楚)的(?=学|看|说|做|写|走|跑|听|笑|工作|读|想|问|回答|吃|唱|练|准备|休息|开车|玩|离开|点头|跟|对)") { m in
            guard let a = m.g[1] else { return }
            add(GrammarIssue(start: a.upperBound, end: a.upperBound + 1, fix: c.show("地"),
                             title: L("說怎麼做用「地」", "地 for how it's done"),
                             why: L("放在動詞前面說怎麼做，用「地」：認真地學、慢慢地走。", "Before a verb, how it's done takes 地: 認真地學, 慢慢地走."), sure: false))
        }
        // 是 + 很 + an adjective, at the end (他是很高)
        for r in ZhGrammar.clauses(c.s) {
            let cl = String(c.s[r])
            guard let t = cl.range(of: "是(很|非常|特别|十分|挺)\\p{Han}{1,2}$", options: .regularExpression) else { continue }
            let at = cl.distance(from: cl.startIndex, to: t.lowerBound) + r.lowerBound
            if at > r.lowerBound, "真就还可倒算要若于但或总凡老自正确实只也都".contains(c.s[at - 1]) { continue }
            add(GrammarIssue(start: at, end: at + 1, fix: "",
                             title: L("形容詞前面不用「是」", "No 是 before an adjective"),
                             why: L("形容詞自己就是謂語，不用「是」：他很高、天氣很好。（「是…的」強調的時候可以：他是很好的。）", "An adjective is the predicate by itself, no 是: 他很高. (是…的 for emphasis is fine.)"), sure: false))
        }
        // 把 … with nothing after the verb (我把飯吃)
        for r in ZhGrammar.clauses(c.s) {
            let cl = String(c.s[r])
            guard cl.range(of: "把\\p{Han}{1,6}(吃|喝|看|写|做|买|洗|关|开|放|拿|打扫|收拾|带|送|还|卖|忘)$", options: .regularExpression) != nil else { continue }
            add(GrammarIssue(start: r.upperBound, end: r.upperBound, fix: c.show("完"),
                             title: L("「把」的句子動詞後面要有東西", "把 needs something after the verb"),
                             why: L("「把」的句子要說做了以後怎麼樣：把飯吃完、把門關上、把書放在桌上、把功課做好。", "A 把 sentence says what came of it: 把飯吃完, 把門關上, 把書放在桌上."), sure: false))
        }
        // a measure word that isn't the noun's (with the data: CC-CEDICT's measure words)
        if let measure, let longest {
            each("(?:[一两二三四五六七八九十几这那哪每某半]|[0-9]+)(只|本|张|条|件|位|头|匹|辆|台|架|把|支|枝|根|棵|朵|座|所|间|家|封|篇|首|部|门|双|对|副|块|片|颗|粒|口|顶|面|艘|节|份|盏|扇|幅|层|道|场|堂)") { m in
                guard let q = m.g[1], let noun = longest(q.upperBound) else { return }
                let ms = measure(noun)
                let mw = String(c.s[q])
                guard !ms.isEmpty, !ms.contains(mw), let best = ms.first(where: { $0 != "个" }) ?? ms.first else { return }
                add(GrammarIssue(start: q.lowerBound, end: q.upperBound, fix: c.show(best),
                                 title: L("「\(c.show(noun))」的量詞是「\(c.show(ms.joined(separator: "、")))」", "「\(c.show(noun))」 takes 「\(c.show(ms.joined(separator: "、")))」"),
                                 why: L("每個名詞有自己的量詞：一本書、一張紙、一隻狗、一條魚、一件衣服。不確定的時候說「個」也常聽到。", "Each noun has its own measure word: 一本書, 一張紙, 一隻狗, 一條魚. 個 is often heard when unsure."), sure: false))
            }
        }
        return out
    }

    /// (什麼 / 誰 / 哪 after 有 or a verb can mean anything / anyone / anywhere: 你有什麼問題嗎?)
    private static func weakOnlyIndefinite(_ s: String) -> Bool {
        s.range(of: "(有|没有|要|想|吃|喝|买|看|做|说|听|去|找|问)(什么|谁|哪)", options: .regularExpression) != nil
            && s.range(of: "为什么|怎么|几|多少|是谁|叫什么|是什么", options: .regularExpression) == nil
    }
}

// MARK: - AI, the second step

struct GrammarAIResult: Equatable {
    struct Point: Equatable, Hashable { let wrong: String; let right: String; let whyWrong: String; let whyRight: String }
    let good: Bool
    let corrected: String
    let points: [Point]
}

extension Gemini {
    /// the text checked by the AI, with what the offline check found to look at too
    static func grammar(_ text: String, found: [String]) async throws -> GrammarAIResult {
        let explain = UILang.english ? "English" : (Simp.on ? "Simplified Chinese" : "Traditional Chinese (Taiwan)")
        let p = """
        A learner of Mandarin Chinese wrote this text. Check its grammar, word choice and characters.
        Text: "\(text)"
        \(found.isEmpty ? "" : "An offline checker pointed at these (it can be wrong; say what you think):\n- " + found.joined(separator: "\n- "))
        Reply with JSON only: {"good": true or false, "corrected": "...", "issues": [{"wrong": "...", "right": "...", "whyWrong": "...", "whyRight": "..."}]}
        "good": whether the text is already correct and natural.
        "corrected": the whole text corrected, in the same characters (Traditional or Simplified) as the learner's, \
        keeping what the learner meant; the same text if it's right.
        "issues": each mistake, in the order it comes in the text: "wrong", the wrong part exactly as written (empty if \
        something is missing); "right", what it becomes in "corrected" (empty if it's taken away); "whyWrong", why the \
        learner's version is wrong or unnatural; "whyRight", why the correction is right, with the rule or pattern \
        behind it and, if it helps, a short example. Both in \(explain), one to three short sentences each, that a \
        learner can understand. Only real mistakes (an unnatural word choice counts); none if there are none.
        """
        let j = try await ask(p, think: true)
        let pts = (j["issues"] as? [[String: Any]] ?? []).compactMap { d -> GrammarAIResult.Point? in
            let w = (d["wrong"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let r = (d["right"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ww = (d["whyWrong"] as? String ?? d["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let wr = (d["whyRight"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return w.isEmpty && r.isEmpty ? nil : .init(wrong: w, right: r, whyWrong: ww, whyRight: wr)
        }
        let c = (j["corrected"] as? String ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        return GrammarAIResult(good: (j["good"] as? Bool ?? false) && pts.isEmpty, corrected: c.isEmpty ? text : c, points: pts)
    }
}

// MARK: - the page

struct GrammarPane: View {
    @AppStorage("zhGrammarText") private var text = ""
    @State private var issues: [GrammarIssue] = []
    /// the text the issues are for
    @State private var checked: String?
    @State private var task: Task<Void, Never>?
    @State private var hasData: Bool?
    @State private var dataInfo = ""
    @State private var ai: GrammarAIResult?
    @State private var aiFor: String?
    @State private var aiBusy = false
    @State private var aiError: String?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("華語語法檢查：在這台裝置上檢查，不用 AI。用大量句子算出來的資料和常見錯誤的規則，找出可能寫錯的地方。"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
                input
                if let checked, checked == text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    results
                }
                aiSection
                if let hasData {
                    Text(hasData ? dataInfo : tr("還沒有語法資料：現在只用規則檢查。在 Mac 上執行 install.sh（或 bash build-data.sh grammar）就會建立，放進 App。"))
                        .ffFont(.caption).foregroundStyle(T.muted)
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { run(now: true) }
        .onChange(of: text) { run(now: false) }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("完成")) { focused = false }
            }
        }
    }

    private var input: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(tr("輸入或貼上華語句子（正體或簡體都可以）…")).foregroundStyle(T.muted).padding(.horizontal, 5).padding(.vertical, 8)
            }
            TextEditor(text: $text)
                .scaledFont(18)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 110)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 6) {
                Button {
                    if let s = UIPasteboard.general.string { text = s }
                } label: { Image(systemName: "doc.on.clipboard") }
                if !text.isEmpty {
                    Button { text = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(tr("清除"))
                }
            }
            .scaledFont(18)
            .foregroundStyle(T.muted)
            .padding(10)
        }
    }

    @ViewBuilder private var results: some View {
        if issues.isEmpty {
            Label(tr("沒有找到問題"), systemImage: "checkmark.circle")
                .ffFont(.subheadline, .semibold).foregroundStyle(T.correctInk)
        } else {
            Text(marked).scaledFont(19).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
            HStack {
                Text(tr("找到 \(issues.count) 個地方")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                Spacer()
                if issues.contains(where: { $0.fix != nil }) {
                    Button(tr("全部改")) { applyAll() }.softButton()
                }
            }
            ForEach(issues) { i in card(i) }
        }
    }

    /// the text, each place found marked (red: a mistake; yellow: worth a look)
    private var marked: AttributedString {
        let o = Array(text)
        var a = AttributedString()
        var i = 0
        for x in issues.sorted(by: { $0.start < $1.start }) where x.start >= i && x.end <= o.count {
            if x.start > i { a += AttributedString(String(o[i..<x.start])) }
            var p = AttributedString(x.start == x.end ? "‸" : String(o[x.start..<x.end]))
            p.backgroundColor = x.sure ? T.wrongFill : T.unknownFill
            p.foregroundColor = x.sure ? T.wrongInk : T.unknownInk
            a += p
            i = x.end
        }
        if i < o.count { a += AttributedString(String(o[i...])) }
        return a
    }

    private func card(_ i: GrammarIssue) -> some View {
        let o = Array(text)
        let wrong = i.start < i.end && i.end <= o.count ? String(o[i.start..<i.end]) : ""
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(i.sure ? T.wrongInk : T.unknownInk).frame(width: 9, height: 9)
                Text(i.title).ffFont(.subheadline, .bold).foregroundStyle(T.glyph)
                Spacer(minLength: 0)
                if i.fromData {
                    Text(tr("資料")).ffFont(.caption2).foregroundStyle(T.muted)
                }
            }
            if let f = i.fix {
                HStack(spacing: 8) {
                    if !wrong.isEmpty { Text(wrong).strikethrough().foregroundStyle(T.wrongInk) }
                    if !wrong.isEmpty || !f.isEmpty { Image(systemName: "arrow.right").foregroundStyle(T.muted) }
                    Text(f.isEmpty ? tr("（拿掉）") : f).foregroundStyle(T.correctInk)
                    Spacer(minLength: 0)
                    Button(tr("改")) { apply(i) }.softButton()
                }
                .scaledFont(18)
            }
            Text(i.why).ffFont(.footnote).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke((i.sure ? T.wrongEdge : T.unknownEdge).opacity(0.6), lineWidth: 1))
    }

    @ViewBuilder private var aiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { askAI() } label: {
                Label(aiBusy ? tr("AI 檢查中…") : tr("用 AI 檢查"), systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .prominentButton()
            .disabled(aiBusy || !Gemini.on || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !Gemini.on {
                Text(tr("要先在 設定 → AI 查詞 打開「用 AI 幫忙」。")).ffFont(.caption).foregroundStyle(T.muted)
            }
            if let aiError { Text(aiError).ffFont(.footnote).foregroundStyle(T.rustInk) }
            if let ai, aiFor == text {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(Gemini.name, systemImage: "sparkles").ffFont(.caption, .bold).foregroundStyle(T.muted)
                        Spacer()
                        if !ai.good, ai.corrected != text {
                            Button(tr("用這個句子")) { text = ai.corrected }.softButton()
                        }
                    }
                    if ai.good {
                        Label(tr("AI 覺得沒有問題"), systemImage: "checkmark.circle").foregroundStyle(T.correctInk)
                    } else {
                        // your text, what's wrong crossed out in red and what's right put in, in green
                        Text(GrammarDiff.marked(text, ai.corrected)).scaledFont(20).lineSpacing(6)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
                if !ai.good {
                    ForEach(Array(ai.points.enumerated()), id: \.offset) { k, p in aiCard(k + 1, p) }
                }
            }
        }
    }

    /// one correction: what was written and what's right, why it was wrong and why this is right
    private func aiCard(_ n: Int, _ p: GrammarAIResult.Point) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(n)").ffFont(.caption, .bold).foregroundStyle(T.correctInk)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(T.correctFill))
                    .overlay(Circle().stroke(T.correctEdge, lineWidth: 1))
                if !p.wrong.isEmpty {
                    Text(p.wrong).strikethrough(color: T.wrongInk).foregroundStyle(T.wrongInk)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(T.wrongFill))
                }
                Image(systemName: "arrow.right").ffFont(.caption).foregroundStyle(T.muted)
                Text(p.right.isEmpty ? tr("（拿掉）") : p.right).foregroundStyle(T.correctInk)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6).fill(T.correctFill))
                Spacer(minLength: 0)
            }
            .scaledFont(18)
            if !p.whyWrong.isEmpty {
                whyLine(tr("為什麼不對"), p.whyWrong, T.wrongInk)
            }
            if !p.whyRight.isEmpty {
                whyLine(tr("為什麼這樣才對"), p.whyRight, T.correctInk)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.correctEdge.opacity(0.5), lineWidth: 1))
    }

    private func whyLine(_ title: String, _ body: String, _ ink: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(ink.opacity(0.7)).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).ffFont(.caption, .bold).foregroundStyle(ink)
                Text(body).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: doing

    private func run(now: Bool) {
        task?.cancel()
        let t = text
        task = Task {
            if !now { try? await Task.sleep(nanoseconds: 450_000_000) }
            if Task.isCancelled { return }
            let (r, has, n, src) = await Task.detached(priority: .userInitiated) { () -> ([GrammarIssue], Bool, Int, String) in
                let g = ZhGrammar.shared
                let r = g.check(t)
                let has = g.hasData
                let src = g.sources.split(separator: ";").map { $0.split(separator: "(").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "" }.joined(separator: "、")
                return (r, has, g.sentences, src)
            }.value
            if Task.isCancelled { return }
            issues = r; checked = t; hasData = has
            dataInfo = has ? tr("語法資料：\(n.formatted()) 句（\(src)）") : ""
        }
    }

    private func apply(_ i: GrammarIssue) {
        guard let f = i.fix else { return }
        var o = Array(text)
        guard i.start <= i.end, i.end <= o.count else { return }
        o.replaceSubrange(i.start..<i.end, with: Array(f))
        text = String(o)
    }

    private func applyAll() {
        var o = Array(text)
        // (from the end, so the places before stay right)
        for i in issues.sorted(by: { $0.start > $1.start }) {
            guard let f = i.fix, i.start <= i.end, i.end <= o.count else { continue }
            o.replaceSubrange(i.start..<i.end, with: Array(f))
        }
        text = String(o)
    }

    private func askAI() {
        let t = text
        let o = Array(t)
        let found = issues.map { i -> String in
            let w = i.start < i.end && i.end <= o.count ? String(o[i.start..<i.end]) : ""
            return "\"\(w)\"" + (i.fix.map { " → \"\($0)\"" } ?? "") + ": " + i.title
        }
        aiBusy = true; aiError = nil
        Task {
            do {
                let r = try await Gemini.grammar(t, found: found)
                ai = r; aiFor = t
            } catch {
                aiError = Gemini.message(error)
            }
            aiBusy = false
        }
    }
}

// MARK: - your text against the corrected one

enum GrammarDiff {
    /// your text with what the corrected one takes away crossed out in red, and what it puts in, in green: the
    /// characters both have, in the same order, are kept as they are (the longest such run)
    static func marked(_ a0: String, _ b0: String) -> AttributedString {
        let a = Array(a0), b = Array(b0)
        var out = AttributedString()
        func piece(_ s: [Character], _ kind: Int) {
            guard !s.isEmpty else { return }
            var p = AttributedString(String(s))
            switch kind {
            case 1:
                p.foregroundColor = T.wrongInk
                p.backgroundColor = T.wrongFill
                p.strikethroughStyle = Text.LineStyle(pattern: .solid, color: T.wrongInk)
            case 2:
                p.foregroundColor = T.correctInk
                p.backgroundColor = T.correctFill
                p.inlinePresentationIntent = .stronglyEmphasized
            default:
                p.foregroundColor = T.glyph
            }
            out += p
        }
        // (too long to compare: all of yours crossed out, then the corrected one)
        guard a.count * b.count <= 4_000_000 else { piece(a, 1); piece(b, 2); return out }
        let n = a.count, m = b.count
        var L = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    L[i][j] = a[i] == b[j] ? L[i + 1][j + 1] + 1 : max(L[i + 1][j], L[i][j + 1])
                }
            }
        }
        var i = 0, j = 0
        var same: [Character] = [], gone: [Character] = [], new: [Character] = []
        func flush() { piece(gone, 1); piece(new, 2); gone = []; new = [] }
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                if !gone.isEmpty || !new.isEmpty { piece(same, 0); same = []; flush() }
                same.append(a[i]); i += 1; j += 1
            } else {
                if !same.isEmpty { piece(same, 0); same = [] }
                if j < m, i == n || L[i][j + 1] >= L[i + 1][j] { new.append(b[j]); j += 1 } else { gone.append(a[i]); i += 1 }
            }
        }
        piece(same, 0); flush()
        return out
    }
}
