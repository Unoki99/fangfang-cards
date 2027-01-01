import SwiftUI

// MARK: - 華語 words' Swedish
//
// zh_sv.txt: Swedish for CC-CEDICT's English, written for this app (the words of HSK and TOCFL first; "漢字<tab>注音<tab>Swedish").
// It's a translation of CC-CEDICT, so it's shared as CC-CEDICT is: CC BY-SA 4.0. A word it doesn't have is translated by
// the AI chosen in 設定 when its entry is opened (from CC-CEDICT's English too), kept on this device and marked 推測.

enum ZhSwedish {
    /// key → Swedish, "; " between the meanings (read the first time it's asked for)
    private static let written: [String: String] = {
        guard let url = Bundle.main.url(forResource: "zh_sv", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var t: [String: String] = [:]
        t.reserveCapacity(16_000)
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            guard let i = line.lastIndex(of: "\t") else { continue }
            t[String(line[..<i])] = String(line[line.index(after: i)...])
        }
        return t
    }()

    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: String] = load()
    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("zh-sv-ai.json")
    }
    private static func load() -> [String: String] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }
    private static func aiText(_ key: String) -> String? { lock.lock(); defer { lock.unlock() }; return made[key] }
    private static func keep(_ key: String, _ text: String) {
        lock.lock()
        made[key] = text
        let all = made
        lock.unlock()
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: file, options: .atomic) }
    }

    /// a word's Swedish meanings, one each
    static func meanings(_ key: String) -> [String] {
        guard let s = written[key] ?? aiText(key) else { return [] }
        return s.components(separatedBy: "; ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// by AI, not one of those written for the app
    static func guessed(_ key: String) -> Bool { written[key] == nil && aiText(key) != nil }

    /// asks the AI for a word's Swedish, and tells the pages showing it when it's there
    @MainActor final class Made: ObservableObject {
        static let shared = Made()
        @Published private(set) var version = 0
        private var asked: Set<String> = []

        func make(_ e: ZhEntry) async {
            let en = e.enList
            guard Gemini.on, !en.isEmpty, ZhSwedish.meanings(e.k).isEmpty, asked.insert(e.k).inserted else { return }
            let prompt = """
            Translate this entry of the Chinese–English dictionary CC-CEDICT into Swedish, as a Chinese–Swedish dictionary would \
            write it: short natural Swedish equivalents, verbs in the infinitive without "att", nouns in the indefinite form \
            without article, one string for each English sense, in the same order. Keep notes short, in parentheses. Translate \
            only the English given; add no meanings of your own.
            Word: \(e.h)
            English: \(en.joined(separator: "; "))
            Answer with JSON only: {"sv": ["…", "…"]}
            """
            guard let j = try? await Gemini.ask(prompt, fast: true), let l = j["sv"] as? [String] else { asked.remove(e.k); return }
            let out = l.map { $0.replacingOccurrences(of: ";", with: ",").trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !out.isEmpty else { return }
            ZhSwedish.keep(e.k, out.joined(separator: "; "))
            version += 1
        }
    }
}
