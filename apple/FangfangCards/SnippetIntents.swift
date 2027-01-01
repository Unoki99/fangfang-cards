import AppIntents
import SwiftUI
import AVFoundation

// 方方查詞（小視窗）: a Shortcuts action that shows the dictionary entries for a word in a small card on top
// of whatever app you're in (iOS / iPadOS / macOS 26). The card has buttons to play the recording,
// save to 收藏, add to 不熟, or open the entry in the app.

/// the dictionaries, loaded once per launch for Shortcuts actions
@MainActor
final class IntentDict {
    static let shared = IntentDict()
    private var dict: Dict?
    private var zh: [Int: ZhDict] = [:]
    func get() throws -> Dict {
        if let d = dict { return d }
        if let d = Store.shared.dict { dict = d; return d }
        guard let url = DataFiles.url("dict") else { throw CocoaError(.fileNoSuchFile) }
        let d = try Dict.read(url)
        dict = d
        return d
    }
    /// 華語 (1), 粵語 (2) or 客語 (3)
    func zhDict(_ kind: Int) throws -> ZhDict {
        if let d = zh[kind] { return d }
        if let d = Store.shared.zh, d.lang == kind { zh[kind] = d; return d }
        guard (1...6).contains(kind), let url = DataFiles.url(["zh", "zh", "yue", "hak", "ja", "sv", "en"][kind]) else { throw CocoaError(.fileNoSuchFile) }
        let accent = min(max(UserDefaults.standard.integer(forKey: Lang.hakPlaceKey), 0), Lang.hakAccents.count - 1)
        let d = try ZhDict(data: try Data(contentsOf: url, options: .mappedIfSafe), accent: accent, from: url)
        zh[kind] = d
        return d
    }
}

/// the language the small window looks the word up in (chosen on the window; -1 = not chosen yet)
enum SnippetLanguage {
    static let key = "snippetLanguage"
    static var current: Int { UserDefaults.standard.object(forKey: key) as? Int ?? -1 }
    static func set(_ l: Int) { UserDefaults.standard.set(l, forKey: key) }
}

/// one entry on the card
struct SnippetRow: Identifiable {
    let key: String
    let han: String
    let rom: AttributedString
    let zy: AttributedString
    let gloss: String
    let audio: String?
    let saved: Bool
    let status: Int?            // nil = not a card, 0 new, 1 認識, 2 不熟, 3 熟悉
    var id: String { key }
}

@available(iOS 26.0, *)
struct PopupLookUpIntent: AppIntent {
    static let title: LocalizedStringResource = "方方查詞（小視窗）"
    static let description = IntentDescription("在畫面上用小視窗查這個詞：先選語言（台語、華語、粵語、客語），漢字、讀音或英文都可以查。可以聽發音、收藏、加到「不熟」，不用打開 App。")

    @Parameter(title: "詞")
    var word: String

    static var parameterSummary: some ParameterSummary {
        Summary("用小視窗查 \(\.$word)")
    }

    func perform() async throws -> some IntentResult & ShowsSnippetIntent {
        // (a new word: the language is chosen again on the window)
        SnippetLanguage.set(-1)
        return .result(snippetIntent: LookUpSnippetIntent(word: word.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}

/// the window's language buttons: picks the language and the window looks the word up in it
@available(iOS 26.0, *)
struct ChooseSnippetLanguageIntent: AppIntent {
    static let title: LocalizedStringResource = "選語言"
    static let isDiscoverable = false
    @Parameter var language: Int
    init() {}
    init(language: Int) { self.language = language }
    func perform() async throws -> some IntentResult {
        SnippetLanguage.set(language)
        return .result()
    }
}

@available(iOS 26.0, *)
struct LookUpSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource = "方方查詞結果"
    static let isDiscoverable = false

    @Parameter(title: "詞")
    var word: String

    init() {}
    init(word: String) { self.word = word }

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let lang = SnippetLanguage.current
        guard (0..<Lang.names.count).contains(lang) else {
            return .result(view: LookUpSnippetView(word: word, lang: -1, rows: [], more: false))
        }
        let store = Store.shared
        await store.ready()
        let rows: [SnippetRow]
        var total = 0
        if lang == 0 {
            let d = try IntentDict.shared.get()
            let rom = UserDefaults.standard.object(forKey: "rom") as? Int ?? 0
            let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
            let r = Lookup.run(d, word)
            var keys: [String] = []
            for k in r.taigi + r.exact + r.pattern + r.contains + r.patternZh + r.gloss + r.defs where !keys.contains(k) { keys.append(k) }
            // (English: Wiktionary's meanings)
            for k in TwEnglish.search(word, in: d, limit: 10) where !keys.contains(k) { keys.append(k) }
            total = keys.count
            rows = keys.prefix(4).map { k -> SnippetRow in
                var gloss = ""
                if ZhMeaning.english(0), case let en = TwEnglish.meanings(k), !en.isEmpty { gloss = en.prefix(3).joined(separator: "; ") }
                else if let g = d.gl[k], !g.isEmpty { gloss = g.prefix(5).map { $0.t }.joined(separator: "、") }
                else if let t = d.defText(k) {
                    gloss = t.replacingOccurrences(of: #"\d+\.\s*"#, with: "", options: .regularExpression)
                        .replacingOccurrences(of: "\n", with: "／")
                }
                return SnippetRow(key: k, han: Dict.hanOf(k), rom: d.wordText(k, TwRom.lat(rom), place),
                                  zy: rom == 3 ? AttributedString() : d.wordText(k, 3, place), gloss: gloss,
                                  audio: d.raw.au[k].map { Audio.wordPath($0) },
                                  saved: store.isSaved(k), status: store.cardStatus(k))
            }
        } else {
            let d = try IntentDict.shared.zhDict(lang)
            let romKey = lang == 2 ? Lang.yueRomKey : (lang == 3 ? Lang.hakRomKey : "zhRom")
            let rom = UserDefaults.standard.integer(forKey: romKey)
            let place = lang == 1 ? UserDefaults.standard.integer(forKey: "zhPlace") : 0
            let f = d.search(word, place: place)
            var idx: [Int] = []
            for i in f.mandarin + f.words + f.english + f.starts + f.parts.indices.flatMap({ f.partWords[$0] }) + f.contains + f.defs where !idx.contains(i) { idx.append(i) }
            total = idx.count
            rows = idx.prefix(4).map { i -> SnippetRow in
                let e = d.entries[i]
                let syl = e.syl(place)
                let gloss = (ZhMeaning.english(lang) || e.senses.isEmpty) && e.en != nil
                    ? e.foreign.prefix(3).joined(separator: "; ") : (e.senses.first?.text ?? "")
                return SnippetRow(key: e.k, han: e.h, rom: d.reading(syl, rom),
                                  zy: lang == 1 ? d.reading(syl, rom == 0 ? 1 : 0) : AttributedString(), gloss: gloss,
                                  audio: lang == 1 ? "tts:" + e.h : e.audio,
                                  saved: store.isSaved(e.k), status: store.cardStatus(e.k))
            }
        }
        return .result(view: LookUpSnippetView(word: word, lang: lang, rows: rows, more: total > rows.count))
    }
}

@available(iOS 26.0, *)
struct LookUpSnippetView: View {
    let word: String
    /// -1: choosing the language
    let lang: Int
    let rows: [SnippetRow]
    let more: Bool
    /// the chosen language's glass: one piece, which slides (and wobbles) from the old language to the new one
    @Namespace private var glass

    /// Liquid Glass, drawn by hand: the window is the system's glass, and this view draws no box of its own on it.
    /// (The system's .glass button styles and lazy grids aren't drawn in a Shortcuts window: with them it came out
    /// empty.) Its pieces are glass of their own: see-through, a bright edge at the top, a soft glow in the
    /// language's colour
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            languageButtons
            if lang >= 0 {
                if rows.isEmpty {
                    Text(tr("找不到「\(word)」")).ffFont(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(rows) { row in entry(row) }
                if more {
                    Button(intent: OpenLookUpIntent(word: word)) {
                        Label(tr("在 App 查看"), systemImage: "arrow.up.forward.app")
                            .ffFont(.subheadline, .semibold)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .snippetGlass(Capsule(), tint: .white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }

    /// one word, on a pane of glass edged in its language's colour
    private func entry(_ row: SnippetRow) -> some View {
        let c = T.langColors(lang)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(row.han).ffFont(.title2, .semibold).foregroundStyle(.primary)
                Text(row.rom).latFont(17).foregroundStyle(c.edge)
                    // (the glow as a soft shadow: a Shortcuts window draws that for sure)
                    .shadow(color: c.edge.opacity(0.6), radius: 4)
                if !row.zy.characters.isEmpty {
                    Text(row.zy).ffFont(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !row.gloss.isEmpty {
                Text(row.gloss).ffFont(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            buttons(row, tint: c.edge)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .snippetPane(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: c.edge)
    }

    /// the languages, four to a row, each a glass pill in its colour; the one chosen filled with it, and glowing
    private var languageButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            if lang < 0 {
                Text(tr("查詢「\(word)」的語言")).ffFont(.headline).foregroundStyle(.primary)
            }
            let all = Array(0..<Lang.names.count)
            ForEach(Array(stride(from: 0, to: all.count, by: 4)), id: \.self) { s in
                HStack(spacing: 8) {
                    ForEach(all[s..<min(s + 4, all.count)], id: \.self) { l in languageButton(l) }
                    // (the last row filled out, so its pills are as wide as the others)
                    ForEach(0..<(4 - min(4, all.count - s)), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        // (a language chosen: the window is drawn again with it, and the glass moves over in a soft spring)
        .animation(.spring(response: 0.5, dampingFraction: 0.68), value: lang)
    }

    private func languageButton(_ l: Int) -> some View {
        let c = T.langColors(l)
        let on = l == lang
        return Button(intent: ChooseSnippetLanguageIntent(language: l)) {
            Text(trs(Lang.names[l]))
                .ffFont(.subheadline, .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(on ? Color.white : c.edge)
                .contentTransition(.interpolate)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                // the others: clear glass, edged in their colour
                .snippetGlass(Capsule(), tint: c.edge, glow: false)
                // the chosen one: the coloured glass on top, the same piece wherever it is
                .background {
                    if on {
                        Capsule().fill(Color.clear)
                            .snippetGlass(Capsule(), tint: c.edge, filled: true, glow: true)
                            .matchedGeometryEffect(id: "chosen", in: glass)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func buttons(_ row: SnippetRow, tint: Color) -> some View {
        FitRow(spacing: 8) {
            if let a = row.audio {
                Button(intent: PlayRecordingIntent(path: a)) {
                    Image(systemName: "play.fill").foregroundStyle(tint).glassPill(tint)
                }
                .buttonStyle(.plain)
            }
            Button(intent: ToggleSavedIntent(key: row.key)) {
                Label(row.saved ? trs("已收藏") : trSaveVerb(), systemImage: row.saved ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(.primary).glassPill(tint)
            }
            .buttonStyle(.plain)
            if let st = row.status {
                if WordMark.knows(st) {
                    Label(WordMark.name(st), systemImage: st == 1 ? "checkmark" : "eye").foregroundStyle(.secondary)
                } else {
                    Button(intent: ToggleUnknownIntent(key: row.key)) {
                        Label(st == 2 ? tr("學習中", en: "Learning") : tr("加入不熟", en: "Learn"), systemImage: st == 2 ? "star.fill" : "star")
                            .foregroundStyle(.primary).glassPill(tint)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
            Button(intent: OpenLookUpIntent(word: row.han)) {
                Image(systemName: "arrow.up.forward.app").foregroundStyle(.primary).glassPill(tint)
            }
            .buttonStyle(.plain)
        }
        .ffFont(.footnote, .semibold)
        .labelStyle(.titleAndIcon)
    }
}

extension View {
    /// glass drawn by hand (for the Shortcuts window): a see-through fill (in the colour when filled), a bright edge
    /// fading from the top, and a soft glow in the colour
    func snippetGlass<S: InsettableShape>(_ shape: S, tint: Color, filled: Bool = false, glow: Bool = true) -> some View {
        background(
            ZStack {
                shape.fill(filled ? AnyShapeStyle(tint.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(0.1)))
                shape.fill(LinearGradient(colors: [Color.white.opacity(filled ? 0.28 : 0.16), Color.white.opacity(0)],
                                          startPoint: .top, endPoint: .center))
            }
        )
        .overlay(
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.55), tint.opacity(0.35), Color.white.opacity(0.12)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        )
        .shadow(color: glow ? tint.opacity(filled ? 0.55 : 0.3) : .clear, radius: glow ? 8 : 0)
    }

    /// a pane (a word's): even, clear glass, no light from the top: a faint fill, and a thin rim that catches the
    /// light at two opposite corners (as Liquid Glass's edges do), tinged with the language's colour
    func snippetPane<S: InsettableShape>(_ shape: S, tint: Color) -> some View {
        background(shape.fill(Color.white.opacity(0.07)))
            .overlay(
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.42), tint.opacity(0.18), Color.white.opacity(0.06),
                                                           tint.opacity(0.18), Color.white.opacity(0.32)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
    }

    /// a small glass button
    fileprivate func glassPill(_ tint: Color) -> some View {
        padding(.horizontal, 11).padding(.vertical, 7).snippetGlass(Capsule(), tint: tint, glow: false)
    }
}

// MARK: - the card's buttons

@available(iOS 26.0, *)
struct PlayRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "播放發音"
    static let isDiscoverable = false
    @Parameter var path: String
    init() {}
    init(path: String) { self.path = path }

    @MainActor
    func perform() async throws -> some IntentResult {
        // play over whatever app is on screen (needs the "audio" background mode, see FangfangCards-Info.plist)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        Player.shared.play(path)
        // wait for the download to start playing, then for it to finish
        try? await Task.sleep(nanoseconds: 300_000_000)
        // stay until the recording has played, so it isn't cut off
        for _ in 0..<50 {
            if Player.shared.playing != path { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        return .result()
    }
}

@available(iOS 26.0, *)
struct ToggleSavedIntent: AppIntent {
    static let title: LocalizedStringResource = "收藏／取消收藏"
    static let isDiscoverable = false
    @Parameter var key: String
    init() {}
    init(key: String) { self.key = key }

    @MainActor
    func perform() async throws -> some IntentResult {
        let s = Store.shared
        await s.ready()
        s.toggleSaved(key)
        s.saveNow()
        return .result()
    }
}

@available(iOS 26.0, *)
struct ToggleUnknownIntent: AppIntent {
    static let title: LocalizedStringResource = "加入不熟"
    static let isDiscoverable = false
    @Parameter var key: String
    init() {}
    init(key: String) { self.key = key }

    @MainActor
    func perform() async throws -> some IntentResult {
        let s = Store.shared
        await s.ready()
        s.toggleUnknown(key)
        s.saveNow()
        return .result()
    }
}

@available(iOS 26.0, *)
struct OpenLookUpIntent: AppIntent {
    static let title: LocalizedStringResource = "在方方詞卡打開"
    static let isDiscoverable = false
    static let openAppWhenRun = true
    @Parameter var word: String
    init() {}
    init(word: String) { self.word = word }

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.lookUp(word)
        return .result()
    }
}

extension View {
    /// a reading in a rounded box of its own colour, matching the card's buttons
    func pill(_ c: Color) -> some View {
        padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(c.opacity(0.14)))
            .overlay(Capsule().stroke(c.opacity(0.55), lineWidth: 1))
    }
}
