import SwiftUI

// Searching several words at once: 陰謀論 (not a word) → 陰謀 + 論, or typed with spaces: 陰謀 論.

/// the rainbow the app uses for things that need a colour each (red, orange, yellow, green, teal, blue, purple, pink),
/// from the colours in 選聲調顏色
enum Rainbow {
    private static let columns = [1, 2, 3, 4, 5, 6, 7, 0]
    static func shades(_ i: Int) -> [UInt32] { ToneColors.palette[columns[((i % columns.count) + columns.count) % columns.count]].shades }
    /// the fill, edge and text colours of a capsule
    static func fill(_ i: Int) -> Color { Color(hex: shades(i)[4]) }
    static func edge(_ i: Int) -> Color { Color(hex: shades(i)[2]) }
    static func ink(_ i: Int) -> Color { Color(hex: shades(i)[0]) }
}

enum Segmenter {
    /// how many words of a search are listed
    private static let most = 80
    /// (not the hyphen: 羅馬字 has it; not ' either: xi'an)
    private static let marks: Set<Character> = Set("，。、！？；：,.!?;:…⋯—–～~·・•「」『』（）()《》〈〉【】〔〕[]{}\"“”‘|｜／/\\")
    private static func isHan(_ c: Character) -> Bool { c.unicodeScalars.first.map { ConvertEngine.isHan($0.value) } ?? false }
    private static func hasMark(_ c: Character) -> Bool { marks.contains(c) || c.isWhitespace }

    /// * = one or more characters, ? = exactly one. A ? with other punctuation or a space in the search, or at the end
    /// of five characters or more, is a question mark
    static func isPattern(_ q: String) -> Bool {
        if q.contains(where: { $0 == "*" || $0 == "＊" }) { return true }
        let asks = q.filter { $0 == "?" || $0 == "？" }.count
        guard asks > 0 else { return false }
        if q.contains(where: { hasMark($0) && $0 != "?" && $0 != "？" }) { return false }
        return !(asks == 1 && endsAsking(q) && q.count > 5)
    }
    static func endsAsking(_ q: String) -> Bool { q.hasSuffix("?") || q.hasSuffix("？") }

    /// a search without the punctuation around it (你好！ → 你好)
    static func bare(_ q0: String) -> String {
        var q = Substring(q0.trimmingCharacters(in: .whitespacesAndNewlines))
        while let c = q.first, hasMark(c) { q.removeFirst() }
        while let c = q.last, hasMark(c) { q.removeLast() }
        return String(q)
    }
    /// (a pattern stays as it is; only punctuation: too)
    static func tidy(_ q0: String) -> String {
        let q = q0.trimmingCharacters(in: .whitespacesAndNewlines)
        if isPattern(q) { return q }
        let b = bare(q)
        return b.isEmpty ? q : b
    }

    /// written in letters: its words, without punctuation (Vad heter du? → Vad, heter, du)
    static func words(_ q: String) -> [String] {
        q.replacingOccurrences(of: "’", with: "'").split(whereSeparator: hasMark).map(String.init)
    }

    /// the words a search is made of, or nil when it's one search:
    /// - 漢字 typed with spaces or punctuation between them (羅馬字 with spaces is one word: tsiah png)
    /// - 漢字 that aren't a word, split into the longest words from the left (isWord says what's a word), or by cut
    ///   (華語: ZhSegment's words)
    /// - words in letters among the 漢字, each on its own
    static func parts(_ q0: String, maxLen: Int = 8, cut: ((String) -> [String])? = nil, isWord: (String) -> Bool) -> [String]? {
        let q = bare(q0)
        guard q.contains(where: isHan), !isWord(q) else { return nil }
        var runs: [(han: Bool, text: String)] = [], open = false
        for c in q {
            if hasMark(c) { open = false; continue }
            let h = isHan(c)
            if open, let last = runs.last, last.han == h { runs[runs.count - 1].text.append(c) } else { runs.append((h, String(c))) }
            open = true
        }
        var out: [String] = [], seen = Set<String>()
        func add(_ w: String) { if !w.isEmpty, seen.insert(w).inserted { out.append(w) } }
        for r in runs {
            guard r.han, r.text.count > 1, !isWord(r.text) else {
                add(r.han ? r.text : r.text.trimmingCharacters(in: CharacterSet(charactersIn: "-‑'")))
                continue
            }
            if let cut { cut(r.text).forEach(add); continue }
            let cs = Array(r.text)
            var i = 0
            while i < cs.count {
                var step = 1
                for L in stride(from: min(maxLen, cs.count - i), through: 2, by: -1) where isWord(String(cs[i..<i + L])) { step = L; break }
                add(String(cs[i..<i + step]))
                i += step
            }
        }
        return out.count > 1 || (runs.count > 1 && !out.isEmpty) ? Array(out.prefix(most)) : nil
    }
}

/// a word of a longer search the dictionary doesn't have
struct NoSuchWord: View {
    let word: String
    var body: some View {
        Section("「\(word)」") { Text(tr("查無此詞")).ffFont(.subheadline).foregroundStyle(T.muted) }
            .listRowBackground(T.fn.opacity(0.7))
    }
}

/// one capsule per word of the search, like the 皓羅 and 台・通行 buttons: grey until you tap one, then in its own colour
struct WordPickRow: View {
    let words: [String]
    @Binding var picked: Int?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(words.enumerated()), id: \.offset) { i, w in
                    let on = picked == i
                    Button { picked = on ? nil : i } label: {
                        Text(w)
                            .ffFont(.subheadline, .bold)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(on ? Rainbow.fill(i) : T.fn.opacity(0.8)))
                            .overlay(Capsule().stroke(on ? Rainbow.edge(i) : T.fnEdge, lineWidth: 2))
                            .foregroundStyle(on ? Rainbow.ink(i) : T.glyph)
                            .contentShape(Capsule())
                    }.tip("#只看這個詞")
                    .buttonStyle(.fangPlain)
                    .accessibilityLabel(w)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 3)
        }
    }
}

// MARK: - 日語借詞

extension Dict {
    /// words the dictionary says come from Japanese (源自日語「…」, 借自日語…), the more common first
    struct JapaneseWord: Hashable { let key: String; let from: String }
    func japaneseWords() -> [JapaneseWord] {
        let re = try! NSRegularExpression(pattern: "(?:源自|借自|來自|譯自|出自)日語|日語原作|日語外來語")
        let src = try! NSRegularExpression(pattern: "日語(?:原作)?「([^」]+)」")
        var out: [(key: String, from: String, s: Double)] = []
        let texts = Array(raw.defs.t)
        for (k, i) in raw.defs.m {
            let t = i >= 0 && i < texts.count ? texts[i] : ""
            let ns = NSRange(t.startIndex..., in: t)
            guard re.firstMatch(in: t, range: ns) != nil else { continue }
            var from = ""
            if let m = src.firstMatch(in: t, range: ns), let r = Range(m.range(at: 1), in: t) { from = String(t[r]) }
            out.append((k, from, score(Dict.hanOf(k), Dict.codesOf(k))))
        }
        return out.sorted { $0.s > $1.s }.map { JapaneseWord(key: $0.key, from: $0.from) }
    }
}

/// 查詞 → 日語借詞: every word from Japanese, with the Japanese word
struct JapaneseWordsPage: View {
    let dict: Dict
    @EnvironmentObject var store: Store
    @State private var list: [Dict.JapaneseWord]?
    var body: some View {
        List {
            if let list {
                Section(tr("\(list.count) 個詞")) {
                    ForEach(list, id: \.key) { w in
                        NavigationLink(value: DictKey(k: w.key)) {
                            VStack(alignment: .leading, spacing: 3) {
                                DictRow(dict: dict, key: w.key)
                                if !w.from.isEmpty {
                                    HStack(spacing: 6) {
                                        Chip(text: tr("日"), fill: T.rust, edge: T.rustEdge, ink: T.rustInk)
                                        Text(w.from).ffFont(.footnote).foregroundStyle(T.rustInk)
                                    }
                                }
                            }
                        }.tip("日")
                        .swipeActions(edge: .leading) {
                            if store.cardStatus(w.key) == 0 {
                                Button { store.toggleUnknown(w.key) } label: { Label(tr("加入不熟"), systemImage: "star") }.tint(T.rustEdge)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button { store.toggleSaved(w.key) } label: {
                                Label(store.isSaved(w.key) ? "取消收藏" : "收藏", systemImage: "bookmark")
                            }.tint(T.oliveEdge)
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("日語借詞"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        .task {
            guard list == nil else { return }
            let d = dict
            list = await Task.detached(priority: .userInitiated) { d.japaneseWords() }.value
        }
    }
}
