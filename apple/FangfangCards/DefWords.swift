import SwiftUI
import NaturalLanguage

// The words of the explanations, in every dictionary: a 華語 word opens its 華語 entry, an English one its 英語 entry (a
// Swedish one, in 英語's 瑞 column, its 瑞典語 entry), in a sheet, whatever language the dictionary is on. That
// language's dictionary is read the first time one of its words is tapped.

/// a word tapped in an explanation, and the language it's in (1 華語, 5 瑞典語, 6 英語)
struct DefWord: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let lang: Int
}

@MainActor
final class DefOpener: ObservableObject {
    @Published var word: DefWord?
}

private struct DefOpenerKey: EnvironmentKey { static let defaultValue: DefOpener? = nil }
extension EnvironmentValues {
    /// (in an entry: the explanations' words can be tapped; nil, on the cards: they can't)
    var defOpener: DefOpener? { get { self[DefOpenerKey.self] } set { self[DefOpenerKey.self] = newValue } }
}

private struct DefWordsOpen: ViewModifier {
    @StateObject private var opener = DefOpener()
    func body(content: Content) -> some View {
        content
            .environment(\.defOpener, opener)
            .sheet(item: $opener.word) { DefWordSheet(word: $0).environmentObject(Store.shared) }
    }
}

extension View {
    /// the explanations' words in here can be tapped
    func defWordsOpen() -> some View { modifier(DefWordsOpen()) }
}

@MainActor
enum DefWords {
    /// an explanation in pieces: each its text, and the language it opens in (nil: not a word)
    typealias Piece = (text: String, lang: Int?)
    private static let inner: Set<Unicode.Scalar> = ["'", "\u{2019}", "-"]
    private static var cache: [String: [Piece]] = [:]

    static func pieces(_ s: String, latin: Int) -> [Piece] {
        let z = ZhSynonyms.dict.flatMap { $0.lang == 1 ? $0 : nil }
        let key = (z == nil ? "0" : "1") + String(latin) + s
        if let c = cache[key] { return c }
        var out: [Piece] = []
        let us = Array(s.unicodeScalars)
        func isHan(_ u: Unicode.Scalar) -> Bool { Zhuyin.isHan(u) }
        // (English: plain letters only, so 拼音 with its marks isn't taken for it)
        func isLatin(_ u: Unicode.Scalar) -> Bool {
            u.isASCII ? CharacterSet.letters.contains(u) : (u.value < 0x250 && CharacterSet.letters.contains(u))
        }
        var i = 0, plain = String.UnicodeScalarView()
        func flush() { if !plain.isEmpty { out.append((String(plain), nil)); plain = String.UnicodeScalarView() } }
        while i < us.count {
            var j = i
            if isHan(us[i]) {
                while j < us.count, isHan(us[j]) { j += 1 }
                flush()
                out += chinese(string(us[i..<j]), z)
            } else if isLatin(us[i]) {
                // (don't, well-known: one word)
                while j < us.count {
                    if isLatin(us[j]) { j += 1; continue }
                    guard inner.contains(us[j]), j + 1 < us.count, isLatin(us[j + 1]) else { break }
                    j += 1
                }
                let w = string(us[i..<j])
                let plainLetters = w.unicodeScalars.allSatisfy { $0.isASCII || $0.value == 0x2019 || $0.value == 0xE9 }
                let numbered = j < us.count && CharacterSet.decimalDigits.contains(us[j])      // (CC-CEDICT's tai2)
                let word = (latin == 5 || plainLetters) && !numbered
                if word { flush(); out.append((w, latin)) } else { plain.append(contentsOf: us[i..<j]) }
            } else {
                plain.append(us[i])
                j = i + 1
            }
            i = j
        }
        flush()
        if cache.count > 3000 { cache = [:] }
        cache[key] = out
        return out
    }

    private static func string(_ us: ArraySlice<Unicode.Scalar>) -> String {
        var v = String.UnicodeScalarView()
        v.append(contentsOf: us)
        return String(v)
    }

    /// 漢字 in words: the 華語 dictionary's when it's read, else the system's
    private static func chinese(_ s: String, _ z: ZhDict?) -> [Piece] {
        if let z { return z.convertPieces(s).map { p -> Piece in (text: p.text.joined(), lang: p.tw == nil ? nil : 1) } }
        let t = NLTokenizer(unit: .word)
        t.string = s
        t.setLanguage(.traditionalChinese)
        var out: [Piece] = [], at = s.startIndex
        t.enumerateTokens(in: s.startIndex..<s.endIndex) { r, _ in
            if at < r.lowerBound { out.append((String(s[at..<r.lowerBound]), 1)) }
            out.append((String(s[r]), 1))
            at = r.upperBound
            return true
        }
        if at < s.endIndex { out.append((String(s[at...]), 1)) }
        return out
    }

    static func file(_ lang: Int) -> String { ["cards", "zh", "yue", "hak", "ja", "sv", "en"][lang] }

    /// the language's dictionary; nil while it's read
    static func dict(_ lang: Int, _ store: Store) -> ZhDict? {
        if lang == 1, let z = ZhSynonyms.dict, z.lang == 1 { return z }
        return SongLanguage.shared.dict(lang, store)
    }

    /// the word's entry: itself, the word it's a form of (graduated → graduate), or the first word in it
    static func key(_ w: DefWord, _ d: ZhDict) -> String? {
        if w.lang == 1 {
            return d.seeKey(w.text) ?? d.convertPieces(w.text).lazy.compactMap { d.entry(for: $0)?.k }.first
        }
        let t = w.text.replacingOccurrences(of: "\u{2019}", with: "'")
        var tries = [t, t.lowercased()]
        if t.lowercased().hasSuffix("'s") { tries.append(String(t.dropLast(2)).lowercased()) }
        tries += t.lowercased().split(separator: "-").map(String.init).filter { $0.count > 1 }
        return tries.lazy.compactMap { d.svKey($0) }.first
    }
}

/// a word of an explanation: its entry in its own language's dictionary
struct DefWordSheet: View {
    let word: DefWord
    @EnvironmentObject var store: Store
    @ObservedObject private var dicts = SongLanguage.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let d = DefWords.dict(word.lang, store) {
                    if let k = DefWords.key(word, d) {
                        ZhEntryView(dict: d, key: k).zhEntryPages(d)
                    } else {
                        note(tr("找不到「\(word.text)」"))
                    }
                } else if !DataFiles.has(DefWords.file(word.lang)) {
                    note(tr("未安裝\(trs(Lang.names[word.lang]))詞典（設定 → 詞典資料）"))
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).appBackground()
                }
            }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }

    private func note(_ t: String) -> some View {
        Text(t).ffFont(.body).foregroundStyle(T.muted).multilineTextAlignment(.center).padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .appBackground()
            .navigationTitle(word.text)
            .navigationBarTitleDisplayMode(.inline)
    }
}
