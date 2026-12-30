import SwiftUI

// MARK: - Gemini (your own API key, 設定 → 詞典 → Gemini)
//
// Only used when you turn it on and give it your own key (from Google AI Studio): nothing is sent anywhere otherwise.
// 1. A dictionary search that finds nothing asks it for the words you most likely meant (Chinese words; 日語 and 瑞典語:
//    words of that language), shown as the dictionary's words. 華語: a Chinese term it knows can be added to 自訂.
// 2. 今天要學的詞 → 造句: write a sentence with one of today's words; it corrects how the word is used, then shows
//    the whole sentence corrected.

enum Gemini {
    static let keyKey = "geminiKey"
    static let onKey = "geminiOn"
    static let modelKey = "geminiModel"
    static let defaultModel = "gemini-3.5-flash"
    /// the models to choose from: code, name (only these two; one chosen before that isn't is the default)
    static let models: [(String, String)] = [
        ("gemini-3.5-flash", "Gemini 3.5 Flash"),
        ("gemini-2.5-flash", "Gemini 2.5 Flash"),
    ]
    static var key: String { (UserDefaults.standard.string(forKey: keyKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    static var model: String {
        let m = (UserDefaults.standard.string(forKey: modelKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return models.contains(where: { $0.0 == m }) ? m : defaultModel
    }
    /// which AI answers: 0 Gemini (with your key, over the internet), 1 Apple 智慧 (on the device, offline too)
    static let sourceKey = "aiSource"
    static var useApple: Bool { UserDefaults.standard.integer(forKey: sourceKey) == 1 }
    /// its name, where it's said who answered
    static var name: String { useApple ? tr("Apple 智慧") : "Gemini" }
    /// ready to ask: Gemini with a key, or Apple 智慧 on this device
    static func ready(apple: Bool, key: String) -> Bool { apple ? AppleAI.available : !key.trimmingCharacters(in: .whitespaces).isEmpty }
    /// turned on, and ready
    static var on: Bool { UserDefaults.standard.bool(forKey: onKey) && ready(apple: useApple, key: key) }

    /// cut: the answer stopped before it was done (why, as Google says it: MAX_TOKENS, SAFETY…)
    enum Failure: Error, Equatable { case noKey, http(Int, String), empty, cut(String) }

    /// the model quick questions go to (looking a word up, translating an example): Flash-Lite answers in about
    /// half the time; when your key can't use it, the model chosen in 設定 is used instead
    static let fastModel = "gemini-3.5-flash-lite"
    nonisolated(unsafe) static var fastFailed = false

    /// one question; the answer is JSON (an object). think: let the model think it through (checking grammar,
    /// 造句); otherwise it answers with as little thinking as it can. fast: a quick question (Flash-Lite)
    /// hurry: somebody is waiting in the middle of a practice (two models asked, the first answer taken)
    static func ask(_ prompt: String, think: Bool = false, fast: Bool = false, hurry: Bool = false) async throws -> [String: Any] {
        // (Apple 智慧: the same question on the device; its answer read the same way)
        if useApple {
            let text = try await AppleAI.ask(prompt)
            guard let j = jsonObject(text) else { throw Failure.empty }
            return j
        }
        guard !key.isEmpty else { throw Failure.noKey }
        if hurry { return try await firstOf(prompt) }
        if fast && !think && !fastFailed && model != fastModel {
            do {
                return try await post(prompt, model: fastModel, think: false)
            } catch Failure.http(let c, _) where c == 400 || c == 403 || c == 404 {
                // (not a model this key can use: the chosen one from now on; a key that's wrong says so there too)
                fastFailed = true
            }
        }
        return try await patiently(prompt, think: think)
    }

    private enum Race: @unchecked Sendable { case answer([String: Any]), failed(String, Error), late }

    /// the chosen model asked, and when it hasn't answered in four seconds (or couldn't), Flash-Lite too: whichever
    /// answers first. Neither within 20 seconds of being asked: an error
    private static func firstOf(_ prompt: String) async throws -> [String: Any] {
        let main = model, spare = fastFailed || main == fastModel ? (models.map(\.0).first { $0 != main } ?? main) : fastModel
        @Sendable func one(_ m: String) async -> Race {
            do { return .answer(try await post(prompt, model: m, think: false, limit: 20)) } catch { return .failed(m, error) }
        }
        return try await withThrowingTaskGroup(of: Race.self) { g in
            g.addTask { await one(main) }
            g.addTask { try? await Task.sleep(nanoseconds: 4_000_000_000); return .late }
            var running = 1, both = false
            var last: Error = Failure.empty
            while let r = try await g.next() {
                switch r {
                case .answer(let j):
                    g.cancelAll()
                    return j
                case .failed(let m, let e):
                    running -= 1
                    CrashLog.shared.note("Gemini（\(m)，趕時間）沒成功：" + describe(e))
                    // (a key that's wrong is wrong for both; what's said about the chosen model is the one shown)
                    if m == main, case .http(let c, _)? = e as? Failure, c == 401 || c == 403 { g.cancelAll(); throw e }
                    if m == spare, case .http(let c, _)? = e as? Failure, c == 400 || c == 403 || c == 404 { fastFailed = true }
                    if !both || m == main { last = e }
                case .late: break
                }
                if !both { both = true; running += 1; g.addTask { await one(spare) } }
                if running == 0 { g.cancelAll(); throw last }
            }
            throw last
        }
    }

    /// Google's servers busy (503 "high demand", 500, 502, 504, an overloaded 429) or the answer too slow: asked
    /// again a moment later, then of the other model, and in the end with less thinking (a long answer thought
    /// through could take longer than the wait). A wrong key, the day's free uses gone: said at once
    /// one question about files (PDFs, read by Gemini itself; pdf: the mime type and the bytes); the answer JSON.
    /// Gemini only (Apple 智慧 can't read files this long). Thought through, with a long wait
    static func askAboutFiles(_ prompt: String, files: [(mime: String, data: Data)], think: Bool = true) async throws -> [String: Any] {
        guard !key.isEmpty else { throw Failure.noKey }
        return try await patiently(prompt, think: think, files: files, long: true)
    }

    private static func patiently(_ prompt: String, think: Bool, files: [(mime: String, data: Data)] = [], long: Bool = false) async throws -> [String: Any] {
        let other = models.map(\.0).first { $0 != model } ?? model
        var plan: [(m: String, think: Bool, wait: Double)] = [(model, think, 0), (model, think, 2), (other, think, 3)]
        if think { plan.append((other, false, 1)) }
        var last: Error = Failure.empty
        var i = 0
        while i < plan.count {
            let p = plan[i]
            if p.wait > 0 { try await Task.sleep(nanoseconds: UInt64(p.wait * 1_000_000_000)) }
            do {
                return try await post(prompt, model: p.m, think: p.think, files: files, long: long)
            } catch {
                last = error
                // (written down: 設定 → 用法及資料來源 → 當機紀錄 shows what went wrong)
                CrashLog.shared.note("Gemini（\(p.m)\(p.think ? "，想" : "")）沒成功：" + describe(error))
                if isTimeout(error) || error as? Failure == .cut("MAX_TOKENS") {
                    // (too slow: the same again would be too; straight to thinking less)
                    guard p.think else { throw error }
                    if let j = plan.indices.first(where: { $0 > i && !plan[$0].think }) { i = j } else { plan.append((model, false, 0)); i = plan.count - 1 }
                    continue
                }
                // (an answer that couldn't be read, or stopped: asked again too)
                guard isBusy(error) || error as? Failure == .empty || { if case .cut? = error as? Failure { return true }; return false }() else { throw error }
                i += 1
            }
        }
        throw last
    }

    private static func isTimeout(_ e: Error) -> Bool { (e as? URLError)?.code == .timedOut }

    /// an error as it is, for the log
    private static func describe(_ e: Error) -> String {
        if let u = e as? URLError { return "URLError \(u.code.rawValue) \(u.localizedDescription)" }
        guard let f = e as? Failure else { return String(describing: e) }
        switch f {
        case .noKey: return "沒有金鑰"
        case .http(let c, let m): return "HTTP \(c) " + String(m.prefix(160))
        case .empty: return "回答讀不懂"
        case .cut(let r): return "回答沒寫完（\(r)）"
        }
    }

    private static func isBusy(_ e: Error) -> Bool {
        if let u = e as? URLError { return u.code == .networkConnectionLost }
        guard case .http(let c, let m)? = e as? Failure else { return false }
        if [500, 502, 503, 504].contains(c) { return true }
        // (429: the free uses of the day gone is said at once; too many at a time, or overloaded, is waited out)
        let l = m.lowercased()
        return c == 429 && (l.contains("overload") || l.contains("demand") || l.contains("per minute") || l.contains("unavailable"))
    }

    private static func post(_ prompt: String, model m: String, think: Bool, files: [(mime: String, data: Data)] = [], long: Bool = false, limit: Double? = nil) async throws -> [String: Any] {
        let name = m.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? defaultModel
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/" + name + ":generateContent") else { throw Failure.empty }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        // (an answer thought through, as a grammar point's explanation in parts, can take over a minute)
        // (files to read: longer still)
        r.timeoutInterval = limit ?? (long ? 300 : (think ? 150 : 45))
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        // (room for a long answer: the thinking counts too, and an answer cut off is JSON that can't be read)
        var config: [String: Any] = ["responseMimeType": "application/json", "thinkingConfig": thinkingConfig(think, model: m),
                                     "maxOutputTokens": long ? 65536 : (think ? 32768 : 8192)]
        // (the newer models don't take a temperature any more)
        if m == "gemini-2.5-flash" || m == "gemini-3.5-flash" { config["temperature"] = 0.2 }
        let body: [String: Any] = [
            "contents": [["role": "user", "parts": files.map { f -> [String: Any] in
                ["inlineData": ["mimeType": f.mime, "data": f.data.base64EncodedString()]]
            } + [["text": prompt]]]],
            "generationConfig": config,
        ]
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (d, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            let msg = (o?["error"] as? [String: Any])?["message"] as? String ?? ""
            throw Failure.http(code, msg)
        }
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Failure.empty }
        guard let c = (o["candidates"] as? [[String: Any]])?.first else {
            // (refused before answering)
            if let b = (o["promptFeedback"] as? [String: Any])?["blockReason"] as? String { throw Failure.cut(b) }
            throw Failure.empty
        }
        let finish = c["finishReason"] as? String ?? "STOP"
        guard let parts = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] else {
            throw finish == "STOP" ? Failure.empty : Failure.cut(finish)
        }
        // (a thought, if one comes back, isn't the answer)
        var text = parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
        // (sometimes inside a ```json block)
        text = text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        guard let j = jsonObject(text) else { throw finish == "STOP" ? Failure.empty : Failure.cut(finish) }
        return j
    }

    /// how much the model thinks first: Gemini 2.5 by a budget (0: none; -1: as much as it needs), Gemini 3 by a level
    static func thinkingConfig(_ think: Bool, model m: String) -> [String: Any] {
        m.hasPrefix("gemini-2.") ? ["thinkingBudget": think ? -1 : 0] : ["thinkingLevel": think ? "medium" : "minimal"]
    }

    /// the JSON object in an answer (sometimes with words or a ``` block around it)
    static func jsonObject(_ t0: String) -> [String: Any]? {
        let t = t0.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        if let j = try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] { return j }
        guard let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(t[a...b].utf8)) as? [String: Any]
    }

    static func message(_ e: Error) -> String {
        if let a = e as? AppleAI.Failure {
            switch a {
            case .unavailable(let why): return why
            case .failed(let m): return tr("Apple 智慧沒有回應") + (m.isEmpty ? "" : "\n" + m)
            }
        }
        if useApple, e as? Failure == .empty { return tr("回應格式有誤，請重試") }
        if (e as? URLError)?.code == .timedOut { return tr("Gemini 逾時，請稍後再試") }
        guard let f = e as? Failure else { return tr("無法連線 Gemini：") + e.localizedDescription }
        switch f {
        case .noKey: return tr("未設定 API 金鑰（設定 → 詞典 → Gemini）")
        case .http(let c, let m):
            if c == 400 || c == 401 || c == 403 { return tr("API 金鑰無效（\(c)）") + (m.isEmpty ? "" : "\n" + m) }
            if c == 429 { return tr("Gemini 忙碌或免費額度已用完（429）") }
            if [500, 502, 503, 504].contains(c) { return tr("Gemini 忙碌中（\(c)），請稍後再試") }
            return tr("Gemini 沒有回應（\(c)）") + (m.isEmpty ? "" : "\n" + m)
        case .empty: return tr("回應格式有誤")
        case .cut(let r):
            if r == "MAX_TOKENS" { return tr("回應過長，未能完成") }
            return tr("回應未完成（\(r)）")
        }
    }

    /// what the dictionary is of, and what words to give
    private static func target(_ lang: Int) -> (dict: String, words: String) {
        let script = Simp.on ? "Simplified" : "Traditional"
        switch lang {
        case 4: return ("Japanese dictionary", "Japanese words (dictionary forms, written as a Japanese dictionary would list them)")
        case 5: return ("Swedish dictionary", "Swedish words (base forms, as a Swedish dictionary would list them: no article, no \"att\"; when the search is a meaning in Chinese, English or another language, the Swedish words for it)")
        case 6: return ("English dictionary", "English words (base forms, as an English dictionary would list them: no article, no \"to\"; when the search is a meaning in Chinese, Swedish or another language, the English words for it)")
        case 0: return ("Taiwanese Hokkien dictionary that can also be searched with Mandarin words", "Chinese words (Mandarin as used in Taiwan, \(script) characters)")
        case 2: return ("Cantonese dictionary that can also be searched with Mandarin words", "Chinese words (\(script) characters; Cantonese words or Mandarin ones)")
        case 3: return ("Taiwan Hakka dictionary that can also be searched with Mandarin words", "Chinese words (Mandarin as used in Taiwan, \(script) characters)")
        default: return ("Mandarin Chinese dictionary", "Chinese words (\(script) characters)")
        }
    }

    struct Suggestion {
        var words: [String] = []; var note = ""; var term: Term?
        /// 瑞典語, 英語: a phrase searched (久別的朋友), said as a whole (long-lost friend)
        var phrase = ""
        /// the phrase's own words worth looking up (not "a", "the", "en", "som"…, nor ones already in words)
        var phraseWords: [String] {
            let skip: Set<String> = ["a", "an", "the", "of", "to", "and", "or", "in", "on", "at", "for", "with", "by", "is", "be",
                                     "en", "ett", "och", "att", "som", "i", "på", "av", "för", "med", "till", "de", "det", "den", "är", "har", "man", "inte"]
            var seen = Set(words.map { $0.lowercased() }), out: [String] = []
            for w in phrase.split(whereSeparator: { $0 == " " || $0 == "-" }) {
                let c = String(w).trimmingCharacters(in: .punctuationCharacters)
                guard c.count > 1, !skip.contains(c.lowercased()), seen.insert(c.lowercased()).inserted else { continue }
                out.append(c)
            }
            return Array(out.prefix(6))
        }
    }

    /// 瑞典語, 英語: a word as a dictionary lists it, without the article or infinitive marker Gemini sometimes puts
    /// before it ("att springa" → springa, "to run" → run, "en bil" → bil)
    static func latinHeadword(_ w: String) -> String {
        var s = w.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;\"'")))
        for pre in ["att ", "en ", "ett ", "to ", "a ", "an ", "the "] where s.count > pre.count + 1 && s.lowercased().hasPrefix(pre) {
            s = String(s.dropFirst(pre.count)); break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
    /// 華語: the search itself, a term Gemini knows (for 自訂)
    struct Term { let h: String; let pinyin: String; let meaning: String }

    static func suggest(_ q: String, lang: Int) async throws -> Suggestion {
        let t = target(lang)
        let han = q.unicodeScalars.contains(where: Zhuyin.isHan)
        var p = """
        A learner searched a \(t.dict) for "\(q)" and it found nothing (or only rough matches). Work out what they most likely meant: it may be \
        misspelt, typed in a romanisation (pinyin, zhuyin, Jyutping, Tâi-lô, Hakka pinyin, rōmaji…), written in English \
        or another language, a description, slang, a name or a new expression.
        Reply with JSON only: {"words": [...], "note": "..."}
        "words": up to 8 \(t.words), the most likely first; each one a single dictionary word or set phrase, nothing else \
        (no readings, no explanations).
        "note": at most one short sentence in \(Simp.on ? "Simplified" : "Traditional") Chinese on what the search most likely was.
        """
        if lang == 5 || lang == 6 {
            let l = lang == 5 ? "Swedish" : "English"
            let ex = lang == 5 ? "en gammal vän man inte har träffat på länge" : "long-lost friend"
            p += """

            If the search is a phrase or sentence (more than one word, e.g. "久別的朋友"), also add "phrase": the whole of it \
            said in natural \(l), short, as a learner would write it on a card (e.g. "\(ex)"). If it's a single word, or \
            already \(l), "phrase": "".
            """
        }
        if han && (lang == 1 || lang == 0) {
            p += """

            If "\(q)" itself is a real Chinese word, expression, name or slang term, also add "term": {"pinyin": its \
            Mandarin reading in pinyin with tone numbers, one syllable per character separated by spaces (e.g. "chi1 fan4"), \
            "meaning": a short explanation in \(Simp.on ? "Simplified" : "Traditional") Chinese}. Otherwise "term": null.
            """
        }
        let j = try await ask(p, fast: true)
        var s = Suggestion()
        s.words = ((j["words"] as? [Any]) ?? []).compactMap { $0 as? String }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .map { lang == 5 || lang == 6 ? latinHeadword($0) : $0 }.filter { !$0.isEmpty && $0 != q }
        var seenWords = Set<String>()
        s.words = s.words.filter { seenWords.insert($0).inserted }
        s.note = j["note"] as? String ?? ""
        if lang == 5 || lang == 6 { s.phrase = (j["phrase"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        if let tm = j["term"] as? [String: Any], let py = tm["pinyin"] as? String, !py.isEmpty {
            s.term = Term(h: q, pinyin: py, meaning: tm["meaning"] as? String ?? "")
        }
        return s
    }

    struct Correction { let usage: String; let corrected: String; let good: Bool }
    /// 造句: how the word is used in the sentence, then the whole sentence corrected
    static func correct(word: String, reading: String, meaning: String, sentence: String, lang: Int) async throws -> Correction {
        let language = ["Taiwanese Hokkien (written in Han characters as the Taiwan Ministry of Education does)", "Mandarin Chinese",
                        "Cantonese", "Taiwan Hakka", "Japanese", "Swedish", "English"][min(max(lang, 0), 6)]
        let p = """
        A learner of \(language) wrote a sentence to practise the word "\(word)"\(reading.isEmpty ? "" : " (\(reading))")\
        \(meaning.isEmpty ? "" : ", meaning: \(meaning)").
        Sentence: "\(sentence)"
        Reply with JSON only: {"good": true or false, "usage": "...", "corrected": "..."}
        "good": whether "\(word)" is used correctly and naturally.
        "usage": 1–3 short sentences in \(Simp.on ? "Simplified" : "Traditional") Chinese, only about how "\(word)" is used \
        here: is it right, and if not, how it should be used (with a better way to say that part). Don't comment on \
        the rest of the sentence here.
        "corrected": the whole sentence corrected (grammar, word choice, punctuation) in \(language), as natural as \
        possible while keeping what the learner meant; the same sentence if it's already right.
        """
        let j = try await ask(p, think: true)
        guard let u = j["usage"] as? String else { throw Failure.empty }
        return Correction(usage: u, corrected: j["corrected"] as? String ?? sentence, good: j["good"] as? Bool ?? false)
    }
}

// MARK: 設定

struct GeminiSettingsSection: View {
    @AppStorage(Gemini.onKey) private var on = false
    @AppStorage(Gemini.sourceKey) private var source = 0
    @AppStorage(Gemini.keyKey) private var key = ""
    @AppStorage(Gemini.modelKey) private var model = ""
    @AppStorage(Gemini.transKey) private var transTo = ""
    @State private var testing = false
    @State private var result: String?

    var body: some View {
        Section {
            Toggle(tr("AI 功能"), isOn: $on).tip("AI 功能")
            Picker(tr("AI 服務"), selection: $source) {
                Text(tr("Gemini（網路）")).tag(0)
                Text(tr("Apple 智慧（裝置上）")).tag(1)
            }.tip("AI 服務")
            if source == 1 {
                if let why = AppleAI.whyNot { Text(why).ffFont(.footnote).foregroundStyle(T.rustInk) }
                else { Text(tr("可使用（離線）")).ffFont(.footnote).foregroundStyle(T.greenInk) }
            } else {
                SecureField(tr("API 金鑰"), text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                let current = Gemini.models.contains(where: { $0.0 == model }) ? model : Gemini.defaultModel
                Picker(tr("模型"), selection: Binding(get: { current }, set: { model = $0 })) {
                    ForEach(Gemini.models, id: \.0) { Text($0.1).tag($0.0) }
                }.tip("模型")
            }
            Picker(tr("例句翻成"), selection: Binding(get: { Gemini.transLang }, set: { transTo = $0 })) {
                ForEach(Gemini.transLangs, id: \.0) { Text($0.1).tag($0.0) }
            }.tip("例句翻成")
            Button(testing ? tr("測試中…") : tr("試試看")) { test() }.tip("測試中…")
                .disabled(testing || !Gemini.ready(apple: source == 1, key: key))
            if let result { Text(result).ffFont(.footnote).foregroundStyle(T.muted) }
        } header: {
            Text(tr("AI 查詞"))
        } footer: {
            HelpNote(tr("打開以後：查詞找不到的時候，AI 會猜你可能要找的詞，再用詞典找出來；華語可以把它認得的詞加到「自訂」；今天要學的詞多一個「造句」練習，AI 改你的句子；詞典的例句旁邊多一個黃色的「譯」，按了 AI 把例句翻成你選的語言。Gemini：用你自己的 Google Gemini API 金鑰（在 Google AI Studio 免費申請），只有用到的時候才把你查的字或寫的句子送給 Google，金鑰只存在這台裝置上。Apple 智慧：在這台裝置上回答，什麼都不送出去，沒有網路也能用（要 iOS 26 和支援 Apple 智慧的裝置；答得比 Gemini 簡單）。"))
        }
    }

    private func test() {
        testing = true; result = nil
        Task {
            do {
                let s = try await Gemini.suggest("chifan", lang: 1)
                result = tr("可以用了。（chifan → \(s.words.prefix(3).joined(separator: "、"))）")
            } catch { result = Gemini.message(error) }
            testing = false
        }
    }
}

// MARK: 查詞找不到 → Gemini

/// put in a search's List when it found nothing: the words Gemini thinks were meant. `row` shows a word the
/// dictionary has (nil: it hasn't, shown as a button that searches it); `addTerm`: 華語's add-to-自訂
struct GeminiSuggestSection: View {
    let query: String
    let lang: Int
    var search: (String) -> Void
    var row: (String) -> AnyView?
    var addTerm: ((Gemini.Term) -> Void)? = nil
    /// a word Gemini gave that the dictionary doesn't have: saved as your own word (自訂), its meaning what was searched
    var addOwn: ((String) -> Void)? = nil
    /// looks the words up (in the background) before they're shown, for `row` (台語: a search each)
    var prefetch: (([String]) async -> Void)? = nil
    @AppStorage(Gemini.onKey) private var on = false
    @AppStorage(Gemini.keyKey) private var key = ""
    @AppStorage(Gemini.sourceKey) private var source = 0
    @State private var got: Gemini.Suggestion?
    @State private var gotFor = ""
    @State private var failed: String?
    @State private var asking = false
    /// (the rows looked up after the words came: drawn again)
    @State private var looked = 0

    var body: some View {
        let _ = looked
        if on && Gemini.ready(apple: source == 1, key: key) {
            Section {
                if asking && gotFor != query {
                    HStack(spacing: 8) { ProgressView(); Text(source == 1 ? tr("問 Apple 智慧中…") : tr("問 Gemini 中…")).foregroundStyle(T.muted) }
                } else if let failed {
                    Text(failed).ffFont(.footnote).foregroundStyle(T.rustInk)
                } else if let g = got, gotFor == query {
                    if !g.note.isEmpty { Text(g.note).ffFont(.footnote).foregroundStyle(T.muted) }
                    // (瑞典語, 英語: the whole phrase said in the language, to keep as your own word; its words below)
                    if !g.phrase.isEmpty {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.phrase).scaledFont(19, weight: .semibold).foregroundStyle(T.glyph).textSelection(.enabled)
                                Text(tr("整句的講法")).ffFont(.caption).foregroundStyle(T.muted)
                            }
                            Spacer()
                            if let addOwn {
                                Button { addOwn(g.phrase) } label: {
                                    Label(tr("存成自訂詞"), systemImage: "plus.circle").labelStyle(.iconOnly).foregroundStyle(T.ownInk)
                                }.tip("存成自訂詞")
                                .buttonStyle(.borderless)
                                .accessibilityLabel(tr("存成自訂詞"))
                            }
                        }
                        ForEach(g.phraseWords, id: \.self) { w in if let r = row(w) { r } }
                    }
                    ForEach(g.words, id: \.self) { w in
                        if let r = row(w) { r } else {
                            HStack {
                                Button { search(w) } label: {
                                    HStack {
                                        Text(w).scaledFont(19, weight: .semibold).foregroundStyle(T.glyph)
                                        Spacer()
                                        Image(systemName: "magnifyingglass").foregroundStyle(T.btnInk)
                                    }
                                }.tip("#查這個詞")
                                .buttonStyle(.fangPlain)
                                // (not in the dictionary: kept as your own word, meaning what you searched)
                                if let addOwn {
                                    Button { addOwn(w) } label: {
                                        Label(tr("存成自訂詞"), systemImage: "plus.circle").labelStyle(.iconOnly).foregroundStyle(T.ownInk)
                                    }.tip("存成自訂詞")
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(tr("存成自訂詞"))
                                }
                            }
                        }
                    }
                    if g.words.isEmpty { Text(source == 1 ? tr("Apple 智慧沒有結果") : tr("Gemini 沒有結果")).foregroundStyle(T.muted) }
                    if let t = g.term, let addTerm {
                        Button { addTerm(t) } label: {
                            Label(tr("把「\(t.h)」加到自訂（\(t.pinyin)）"), systemImage: "plus.circle").foregroundStyle(T.ownInk)
                        }.tip("把「{0}」加到自訂（{1}）")
                    }
                }
            } header: {
                Text(source == 1 ? tr("Apple 智慧建議") : tr("Gemini 建議")).textCase(nil)
            } footer: {
                Text(addOwn == nil ? tr("AI 建議，非詞典內容")
                     : tr("AI 猜的，不是詞典的內容：點一個詞，再用詞典查。詞典沒有的詞，按旁邊的＋存成自訂詞（意思先填你查的「\(query)」）。"))
            }
            .listRowBackground(T.fn.opacity(0.7))
            .task(id: query) { await run() }
        }
    }

    private func run() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, gotFor != query else { return }
        failed = nil
        asking = true
        // (only once typing has stopped for a moment: a new query cancels this)
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        do {
            let s = try await Gemini.suggest(q, lang: lang)
            guard !Task.isCancelled else { return }
            // (shown right away; each word's dictionary rows come in as they're looked up)
            got = s; gotFor = query
            asking = false
            if let prefetch {
                await prefetch(s.words + s.phraseWords)
                looked += 1
            }
        } catch {
            if !Task.isCancelled { failed = Gemini.message(error) }
        }
        asking = false
    }
}

/// (for a sheet)
struct GeminiTermItem: Identifiable { let id = UUID(); let term: Gemini.Term }
/// (a word Gemini gave, to save as your own: the word and what was searched, as its meaning)
struct GeminiOwnItem: Identifiable { let id = UUID(); let word: String; let meaning: String }

// MARK: 今天要學的詞 → 造句

struct UsagePracticeView: View {
    let words: [Card]
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var i = 0
    @State private var sentence = ""
    @State private var result: Gemini.Correction?
    @State private var failed: String?
    @State private var asking = false
    @FocusState private var focused: Bool

    private var card: Card? { words.isEmpty ? nil : words[i % words.count] }

    var body: some View {
        NavigationStack {
            Form {
                if !Gemini.on {
                    Section {
                        Text(tr("需要 Gemini 金鑰（設定 → 詞典）")).foregroundStyle(T.muted)
                    }
                }
                if let c = card {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(c.h).scaledFont(34, weight: .bold).foregroundStyle(T.glyph)
                            Text(store.cardRom(c, rom, place)).latFont(18).foregroundStyle(T.readingInk)
                            ForEach(Array(c.d.prefix(2).enumerated()), id: \.offset) { n, d in
                                Text((c.d.count > 1 ? "\(n + 1). " : "") + d.t).ffFont(.subheadline).foregroundStyle(T.muted)
                            }
                            if let x = c.d.first?.x.first {
                                Text(tr("例：") + x.h).ffFont(.footnote).foregroundStyle(T.muted)
                            }
                        }
                        .padding(.vertical, 4)
                    } header: { Text(tr("造句（\(i % max(words.count, 1) + 1)／\(words.count)）")) }
                    Section {
                        TextField(tr("你的句子"), text: $sentence, axis: .vertical)
                            .focused($focused)
                            .lineLimit(2...5)
                        Button(asking ? tr("批改中…") : tr("批改")) { check(c) }.tip("批改中…")
                            .disabled(asking || sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !Gemini.on)
                    }
                    if let failed { Section { Text(failed).foregroundStyle(T.rustInk) } }
                    if let r = result {
                        Section(tr("這個詞的用法")) {
                            Label(r.good ? tr("用對了") : tr("用法需修正"), systemImage: r.good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(r.good ? T.greenInk : T.rustInk)
                            Text(r.usage).textSelection(.enabled)
                        }
                        Section(tr("修正後")) {
                            Text(r.corrected).scaledFont(20).foregroundStyle(T.glyph).textSelection(.enabled)
                        }
                        Section {
                            Button(tr("下一個詞")) { next() }.tip("下一個詞")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("造句"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") }
                ToolbarItem(placement: .topBarTrailing) { Button(tr("換一個詞")) { next() }.barTip("換一個詞").disabled(words.count < 2) }
            }
        }
    }

    private func next() { i += 1; sentence = ""; result = nil; failed = nil; focused = true }

    private func check(_ c: Card) {
        asking = true; failed = nil; result = nil
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let reading = String(store.cardRom(c, rom, place).characters)
        let meaning = c.d.prefix(2).map(\.t).joined(separator: "；")
        let lang = Lang.kind(c.k)
        Task {
            do { result = try await Gemini.correct(word: c.h, reading: reading, meaning: meaning, sentence: s, lang: lang) }
            catch { failed = Gemini.message(error) }
            asking = false
        }
    }
}

// MARK: 例句翻譯 (the yellow 譯 button beside an example sentence's ▶)

extension Gemini {
    /// 設定 → AI 查詞 → 例句翻成: the language example sentences are translated into (its English name, as told to the AI)
    static let transKey = "aiTransLang"
    /// the languages to choose from: the name told to the AI, the name shown
    static let transLangs: [(String, String)] = [
        ("English", "English"),
        ("Traditional Chinese (Taiwan Mandarin)", "繁體中文（華語）"),
        ("Simplified Chinese (Mandarin)", "简体中文（普通话）"),
        ("Japanese", "日本語"),
        ("Korean", "한국어"),
        ("Swedish", "Svenska"),
        ("Norwegian (Bokmål)", "Norsk"),
        ("Danish", "Dansk"),
        ("Finnish", "Suomi"),
        ("German", "Deutsch"),
        ("Dutch", "Nederlands"),
        ("French", "Français"),
        ("Spanish", "Español"),
        ("Portuguese", "Português"),
        ("Italian", "Italiano"),
        ("Polish", "Polski"),
        ("Czech", "Čeština"),
        ("Hungarian", "Magyar"),
        ("Greek", "Ελληνικά"),
        ("Russian", "Русский"),
        ("Ukrainian", "Українська"),
        ("Turkish", "Türkçe"),
        ("Arabic", "العربية"),
        ("Hebrew", "עברית"),
        ("Persian", "فارسی"),
        ("Hindi", "हिन्दी"),
        ("Bengali", "বাংলা"),
        ("Thai", "ไทย"),
        ("Vietnamese", "Tiếng Việt"),
        ("Indonesian", "Bahasa Indonesia"),
        ("Malay", "Bahasa Melayu"),
        ("Filipino (Tagalog)", "Filipino"),
    ]
    static var transLang: String {
        let l = UserDefaults.standard.string(forKey: transKey) ?? ""
        return transLangs.contains(where: { $0.0 == l }) ? l : "English"
    }
    /// the dictionary's languages, as told to the AI (0 台語 … 6 英語, as `correct`)
    static func sourceName(_ lang: Int) -> String {
        ["Taiwanese Hokkien (written in Han characters as the Taiwan Ministry of Education does)", "Mandarin Chinese",
         "Cantonese", "Taiwan Hakka", "Japanese", "Swedish", "English"][min(max(lang, 0), 6)]
    }

    /// an example sentence in the chosen language. `hint`: a translation the dictionary already gives (台語's 華語), to help
    static func translate(_ sentence: String, lang: Int, hint: String = "") async throws -> String {
        let to = transLang
        let p = """
        Translate this \(sourceName(lang)) example sentence from a dictionary into natural, everyday \(to).
        Sentence: "\(sentence)"\(hint.isEmpty ? "" : "\nIts Mandarin translation, for reference: \"\(hint)\"")
        Keep the meaning and the tone; don't explain anything, add no reading or romanisation.
        Reply with JSON only: {"translation": "..."}
        """
        let j = try await ask(p, fast: true)
        let t = (j["translation"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw Failure.empty }
        return t
    }
}

/// the translations asked for: kept (on this device too, so a sentence is translated once), and which are showing
@MainActor
final class SentenceTranslations: ObservableObject {
    static let shared = SentenceTranslations()
    private static let storeKey = "aiTransCache"
    @Published private(set) var done: [String: String]
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var failed: [String: String] = [:]
    /// showing under their sentences
    @Published private(set) var open: Set<String> = []

    private init() {
        done = (UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String]) ?? [:]
    }

    static func id(_ sentence: String) -> String { Gemini.transLang + "\u{1}" + sentence }

    func isOpen(_ s: String) -> Bool { open.contains(Self.id(s)) }

    /// the 譯 button: show (asking the AI the first time), or hide again
    func toggle(_ s: String, lang: Int, hint: String) {
        let k = Self.id(s)
        if open.contains(k) { open.remove(k); failed[k] = nil; return }
        open.insert(k)
        failed[k] = nil
        guard done[k] == nil, !busy.contains(k) else { return }
        busy.insert(k)
        Task {
            do {
                let t = try await Gemini.translate(s, lang: lang, hint: hint)
                if done.count > 600 { done = Dictionary(uniqueKeysWithValues: done.suffix(400).map { ($0.key, $0.value) }) }
                done[k] = t
                UserDefaults.standard.set(done, forKey: Self.storeKey)
            } catch {
                failed[k] = Gemini.message(error)
            }
            busy.remove(k)
        }
    }

    func state(_ s: String) -> (text: String?, busy: Bool, failed: String?) {
        let k = Self.id(s)
        return (done[k], busy.contains(k), failed[k])
    }
}

/// the round yellow 譯 button (the ▶ button's look): the sentence translated by the AI, shown under it. Only when AI 查詞
/// is turned on
struct TranslateButton: View {
    let sentence: String
    /// the dictionary's language (0 台語 … 6 英語)
    let lang: Int
    var hint: String = ""
    var size: CGFloat = 28
    @ObservedObject private var tr0 = SentenceTranslations.shared
    @AppStorage(Gemini.onKey) private var on = false
    @AppStorage(Gemini.sourceKey) private var source = 0
    @AppStorage(Gemini.keyKey) private var key = ""
    @AppStorage(Gemini.transKey) private var to = ""

    var body: some View {
        if on && Gemini.ready(apple: source == 1, key: key) && !sentence.isEmpty {
            let _ = to
            let st = tr0.state(sentence)
            let shown = tr0.isOpen(sentence)
            Button { tr0.toggle(sentence, lang: lang, hint: hint) } label: {
                ZStack {
                    if st.busy && shown { ProgressView().controlSize(.mini).tint(T.transInk) }
                    else { Text("譯").font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(T.transInk) }
                }
                .frame(width: size, height: size)
                .glassSurface(Circle(),
                              tint: shown ? T.transEdge.opacity(0.9) : T.transFill.opacity(0.75),
                              interactive: true,
                              fallback: shown ? T.transEdge : T.transFill,
                              edge: T.transEdge)
            }.tip("翻譯例句")
            .buttonStyle(.fangPlain)
            .accessibilityLabel(tr("翻譯例句"))
        }
    }
}

/// under the sentence: its translation (or that it's on its way, or why it couldn't be)
struct TranslationLine: View {
    let sentence: String
    @ObservedObject private var tr0 = SentenceTranslations.shared
    @AppStorage(Gemini.onKey) private var on = false
    @AppStorage(Gemini.transKey) private var to = ""

    var body: some View {
        let _ = to
        if on && tr0.isOpen(sentence) {
            let st = tr0.state(sentence)
            if let t = st.text {
                Text(t).ffFont(.subheadline).foregroundStyle(T.transInk).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            } else if let f = st.failed {
                Text(f).ffFont(.footnote).foregroundStyle(T.rustInk).fixedSize(horizontal: false, vertical: true)
            } else if st.busy {
                Text(tr("翻譯中…")).ffFont(.footnote).foregroundStyle(T.muted)
            }
        }
    }
}
