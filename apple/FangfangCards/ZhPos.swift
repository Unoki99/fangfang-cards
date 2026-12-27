import Foundation

// MARK: - 華語: the word class of each meaning
//
// 《兩岸常用詞典》 has the word classes of a word (from the HSK / TOCFL lists), but not which meaning is which. Here each
// meaning gets its own: from its own words when it says so ("連詞。用於連接…"), else worked out from how it's written, its
// sentences and the English (zh_pos.json: weights learned from 《重編國語辭典修訂本》, whose meanings are classed).

/// a class written at the start of a meaning ("連詞。用於連接句子…"): taken off, to be shown as a tag
enum ZhClassLead {
    /// (longest first: 指示代詞 before 代詞)
    private static let names: [(String, String)] = [
        ("指示代詞", "代詞"), ("人稱代詞", "代詞"), ("疑問代詞", "代詞"), ("語尾助詞", "助詞"),
        ("擬聲詞", "擬聲詞"), ("感嘆詞", "嘆詞"), ("形容詞", "形容詞"), ("助動詞", "助動詞"), ("語氣詞", "助詞"), ("語助詞", "助詞"), ("代名詞", "代詞"),
        ("量詞", "量詞"), ("連詞", "連詞"), ("介詞", "介詞"), ("助詞", "助詞"), ("嘆詞", "嘆詞"), ("代詞", "代詞"), ("數詞", "數詞"),
        ("副詞", "副詞"), ("動詞", "動詞"), ("名詞", "名詞"), ("詞綴", "詞綴"), ("前綴", "前綴"), ("後綴", "後綴")]

    static func split(_ t: String) -> (pos: String, text: String) {
        var rest = Substring(t), lead = ""
        // (〈書〉, 〔大陸〕 in front of it: kept, in front of the meaning)
        for _ in 0..<3 {
            guard let f = rest.first, f == "〈" || f == "〔",
                  let e = rest.prefix(8).firstIndex(of: f == "〈" ? "〉" : "〕") else { break }
            lead += String(rest[rest.startIndex...e])
            rest = rest[rest.index(after: e)...]
        }
        for (name, cls) in names where rest.hasPrefix(name) {
            let after = rest.dropFirst(name.count)
            guard let p = after.first, "。：，；".contains(p) else { return ("", t) }
            let r = after.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
            return r.isEmpty ? ("", t) : (cls, lead + r)
        }
        return ("", t)
    }

    static func tagged(_ s: ZhSense) -> ZhSense {
        guard !s.raw.hasPrefix("\u{1}") else { return s }
        let x = split(s.raw)
        return x.pos.isEmpty ? s : ZhSense(n: s.n, text: x.text, pos: x.pos, ex: s.ex)
    }
}

/// which of 名詞, 動詞, 形容詞 and 副詞 a meaning is
@MainActor
enum ZhPos {
    private struct Table: Decodable {
        let classes: [String]
        let base: [Int]
        let w: [String: [Int]]
    }
    private static let table: Table? = {
        guard let u = Bundle.main.url(forResource: "zh_pos", withExtension: "json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Table.self, from: d)
    }()

    /// (the words opened last, kept: a page is drawn many times)
    private static var kept: [String: [(no: Int, s: ZhSense)]] = [:]

    /// an entry's meanings as they're shown, each with its class where it's known or can be worked out
    static func shown(_ dict: ZhDict, _ e: ZhEntry) -> [(no: Int, s: ZhSense)] {
        let plain = e.shownSenses
        guard dict.lang == 1, !e.pos.isEmpty, plain.contains(where: { $0.s.pos.isEmpty }) else { return plain }
        if let k = kept[e.k], k.count == plain.count, zip(k, plain).allSatisfy({ $0.s.text == $1.s.text }) { return k }
        let out = plain.map { x -> (no: Int, s: ZhSense) in
            guard x.s.pos.isEmpty, let c = classOf(dict, e, x.s) else { return x }
            return (no: x.no, s: ZhSense(n: x.s.n, text: x.s.text, pos: c, ex: x.s.ex))
        }
        if kept.count > 200 { kept = [:] }
        kept[e.k] = out
        return out
    }

    private static func classOf(_ dict: ZhDict, _ e: ZhEntry, _ s: ZhSense) -> String? {
        guard let t = table, t.base.count == t.classes.count else { return nil }
        // (參見, "see another word": nothing to go by)
        guard !s.text.isEmpty, !s.text.hasPrefix("參見") else { return nil }
        // (a word that's none of the four: its one class, or not known)
        guard e.pos.contains(where: { t.classes.contains($0) }) else { return e.pos.count == 1 ? e.pos[0] : nil }
        var score = t.base
        for f in features(dict, e, s) {
            guard let w = t.w[f], w.count == score.count else { continue }
            for i in w.indices { score[i] += w[i] }
        }
        // (the lists' classes for the word count for a lot: more for a longer word, whose classes they have in full)
        let more = e.h.count > 1 ? 100 : 25
        for (i, c) in t.classes.enumerated() where e.pos.contains(c) { score[i] += more }
        guard let top = score.max(), let i = score.firstIndex(of: top) else { return nil }
        return t.classes[i]
    }

    /// 〈書〉, 〔大陸〕 and （…） taken out
    private static func clean(_ t: String) -> String {
        t.replacingOccurrences(of: "〈.*?〉|〔.*?〕|（.*?）", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// the lists' classes of another word (one of the four), in their order
    private static func classes(_ dict: ZhDict, _ w: String) -> [String] {
        var out: [String] = []
        for i in dict.byHan[w] ?? [] where dict.entries[i].h == w {
            for c in dict.entries[i].pos where ["名詞", "動詞", "形容詞", "副詞"].contains(c) && !out.contains(c) { out.append(c) }
        }
        return out
    }

    /// what the weights are for (the same names as when they were learned)
    private static func features(_ dict: ZhDict, _ e: ZhEntry, _ s: ZhSense) -> Set<String> {
        var F = Set<String>()
        let h = e.h, text = clean(s.text)
        guard let hLast = h.last, let hFirst = h.first else { return F }
        func cut(_ x: String, _ at: String) -> [String] { x.split(whereSeparator: { at.contains($0) }).map(String.init) }

        let first = cut(text, "。；").first ?? ""
        let parts = cut(first, "，：")
        let head = parts.first ?? "", tail = parts.last ?? ""
        for n in 1...3 {
            F.insert("b\(n)" + String(head.prefix(n)))
            F.insert("e\(n)" + String(tail.suffix(n)))
            F.insert("h\(n)" + String(head.suffix(n)))
        }
        let cs = Array(first)
        for c in cs { F.insert("u" + String(c)) }
        if cs.count > 1 { for i in 0..<(cs.count - 1) { F.insert("g" + String(cs[i...(i + 1)])) } }
        F.insert("l\(min(cs.count / 3, 6))")
        if !first.isEmpty, tail.last == hLast { F.insert("same") }

        for x in s.ex.prefix(4) {
            guard let r = x.h.range(of: h) else { continue }
            F.insert("p" + (r.lowerBound > x.h.startIndex ? String(x.h[x.h.index(before: r.lowerBound)]) : "^"))
            F.insert("n" + (r.upperBound < x.h.endIndex ? String(x.h[r.upperBound]) : "$"))
            if x.h == h { F.insert("xsame") }
        }
        F.insert("L\(min(h.count, 4))")
        F.insert("z" + String(hLast))
        F.insert("a" + String(hFirst))

        // words in the meaning that have a class of their own (an explanation is often a word like it)
        for c in cut(text, "。；，").prefix(4) where c != h {
            let k = classes(dict, c)
            for x in k { F.insert("c" + x) }
            if k.count == 1 { F.insert("C" + k[0]) }
        }
        let start = String(text.prefix(while: { !"。；，：".contains($0) }))
        for n in [4, 3, 2] where start.count > n {
            let w = String(start.suffix(n))
            if w != h, let c = classes(dict, w).first { F.insert("t" + c); break }
        }
        for n in [3, 2] where start.count > n {
            let w = String(start.prefix(n))
            if w != h, let c = classes(dict, w).first { F.insert("s" + c); break }
        }
        // the English
        let en = e.enList
        if !en.isEmpty {
            let to = en.filter { $0.hasPrefix("to ") }.count
            F.insert("E" + (to == en.count ? "a" : to == 0 ? "n" : "m"))
            if en.contains(where: { $0.hasSuffix("ly") }) { F.insert("Ely") }
            if en.contains(where: { $0.hasPrefix("a ") || $0.hasPrefix("an ") || $0.hasPrefix("the ") }) { F.insert("Ea") }
        }
        return F
    }
}
