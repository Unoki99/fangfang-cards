import Foundation

// MARK: - English for 華語 words the dictionary made on the device has none for
//
// zh_en.txt: "漢字<tab>注音<tab>c or a<tab>English". c: CC-CEDICT's, for words it writes another way or only points from
// (複習 → 復習), which the converter misses; a: written (by AI) for this app, not from a dictionary. CC BY-SA 4.0, as CC-CEDICT.

enum ZhEnglishMore {
    private static let all: (en: [String: String], own: Set<String>) = {
        guard let url = Bundle.main.url(forResource: "zh_en", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return ([:], []) }
        var t: [String: String] = [:], own: Set<String> = []
        t.reserveCapacity(6_000)
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count == 4 else { continue }
            let k = f[0] + "\t" + f[1]
            t[String(k)] = String(f[3])
            if f[2] == "a" { own.insert(String(k)) }
        }
        return (t, own)
    }()

    /// put on the words that have none (or an older one of these, kept in the quick copy)
    static func fill(_ out: inout [ZhEntry]) {
        let t = all.en
        guard !t.isEmpty else { return }
        for i in out.indices where out[i].en == nil || out[i].en?.isEmpty == true {
            if let s = t[out[i].k] { out[i].en = s }
        }
    }
    /// written for the app, not CC-CEDICT's
    static func own(_ e: ZhEntry) -> Bool { all.own.contains(e.k) && e.en == all.en[e.k] }
}
