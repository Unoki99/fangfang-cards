import Foundation

// MARK: - 瑞典語's Chinese, written for the app
//
// sv_zh.txt: "word<tab>class (瑞nn)<tab>意思、意思（註）": written from the Swedish word, its English and its examples in Folkets
// lexikon (CC BY-SA), every word of it. Used instead of Wiktionary's and the ones guessed from the English;
// the guessed words that share a character with them stay as 更多.

enum SvChinese {
    private static let all: [String: String] = {
        guard let url = Bundle.main.url(forResource: "sv_zh", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var t: [String: String] = [:]
        t.reserveCapacity(56_000)
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            guard let i = line.lastIndex(of: "\t") else { continue }
            t[String(line[..<i])] = String(line[line.index(after: i)...])
        }
        return t
    }()

    /// key → the 華語 words whose Swedish is this word and that aren't among its own meanings (fjäska: 奉承), 、 between them:
    /// sv_zh_more.txt, made by tools/build_fill.py
    private static let filled: [String: [String]] = ZhSwedish.table("sv_zh_more", 9_000).mapValues { $0.components(separatedBy: "、") }
    static func also(_ key: String) -> [String] { filled[key] ?? [] }
    /// 華語 word → the keys it was added to, for searching
    private static let filledBy: [String: [String]] = {
        var t: [String: [String]] = [:]
        for (k, l) in filled { for z in l { t[z, default: []].append(k) } }
        return t
    }()
    static func keys(also z: String) -> [String] { filledBy[z] ?? [] }

    /// "東西、事物、（法院的）庭期" → its parts (a 、 in brackets doesn't divide)
    static func parts(_ s: String) -> [String] {
        if !s.contains("（") { return s.components(separatedBy: "、") }
        var out: [String] = [], cur = "", depth = 0
        for c in s {
            if c == "（" { depth += 1 }
            if c == "）" { depth -= 1 }
            if c == "、" && depth == 0 {
                out.append(cur)
                cur = ""
            } else { cur.append(c) }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// without its notes: 髮型師（男士） → 髮型師
    static func plain(_ s: String) -> String {
        guard s.contains("（") else { return s }
        var out = "", depth = 0
        for c in s {
            if c == "（" { depth += 1 } else if c == "）" { depth -= 1 } else if depth == 0 { out.append(c) }
        }
        return out
    }

    /// put on the dictionary's words
    static func fill(_ out: inout [ZhEntry]) {
        let t = all
        guard !t.isEmpty else { return }
        let small = Set<Character>("的了地得不是一…")
        for i in out.indices {
            guard let z = t[out[i].k] else { continue }
            let mine = parts(z)
            // (most words have no guessed ones to choose from)
            guard out[i].jp.contains(where: { $0.hasPrefix("＋") }) else {
                out[i].jp = mine
                continue
            }
            var letters = Set<Character>()
            for m in mine { letters.formUnion(plain(m)) }
            letters.subtract(small)
            let more = out[i].jp.filter { (x: String) -> Bool in
                guard x.hasPrefix("＋") else { return false }
                let w = String(x.dropFirst())
                return !mine.contains(w) && w.contains(where: { letters.contains($0) })
            }
            out[i].jp = mine + more
        }
    }
}
