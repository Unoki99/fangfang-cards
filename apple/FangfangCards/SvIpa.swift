import SwiftUI

// MARK: - 瑞典語's IPA
//
// sv_ipa.txt: "word<tab>IPA", and "word<tab>IPA<tab>class" where a word's classes are said differently (jag: pronoun, noun; "-": the entry of a form).
// Made by tools/build_sv_ipa.py from Braxen 1.0 (Apache 2.0) and NST's lexicon (CC0): licenses/sv-ipa-data.txt.
// ˈ accent 1, ² accent 2, ˌ the second stress of a compound. A word it doesn't have shows none.

enum SvIpa {
    static let key = "svIpa"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// (read the first time it's asked for)
    private static let all: [String: String] = {
        guard let url = Bundle.main.url(forResource: "sv_ipa", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var t: [String: String] = [:]
        t.reserveCapacity(48_000)
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let c = line.split(separator: "\t")
            guard c.count >= 2 else { continue }
            t[c.count > 2 ? "\(c[0])\t\(c[2])" : String(c[0])] = String(c[1])
        }
        return t
    }()

    /// a word's ("betala\t瑞vb")
    static func of(_ k: String) -> String? {
        guard let i = k.range(of: "\t瑞") else { return nil }
        let h = String(k[..<i.lowerBound])
        let c = String(k[i.upperBound...].filter { $0 != "＊" })
        return all[h] ?? all[h + "\t" + (c.isEmpty ? "-" : c)]
    }

    /// the morphemes, then the IPA: "be-tal-a  /beˈtɑːla/"
    static func after(_ r: AttributedString, _ k: String) -> AttributedString {
        guard on, let p = of(k) else { return r }
        return r + AttributedString((r.characters.isEmpty ? "" : "\u{2003}") + "/" + p + "/")
    }
}
