import SwiftUI
import Combine

// 卡拉 OK: the whole screen the song's lyrics. The line being sung lit and large, the others dim; the lines move up
// by themselves as the song goes (no scrolling). Tap the screen for the controls: close, Aa (size, font, colours,
// readings), play / pause, 對時.

enum KaraokeSettings {
    static let sizeKey = "karaokeSize"
    static let fontKey = "karaokeFont"
    static let coloursKey = "karaokeColours"
    static let readingsKey = "karaokeReadings"
    /// 跳跳球: a ball hopping onto each syllable of the line being sung, `ballLeadKey` seconds ahead of it
    static let ballKey = "lyricsBall"
    static let ballLeadKey = "lyricsBallLead"
    /// the 字 being sung grows (as on the lyrics page)
    static let swellKey = "karaokeSwell"
    /// the word being sung lights up instead of growing: the standard
    static let lightKey = "karaokeLight"
    /// (日語 with readings) each word's reading under it, the words spaced apart; off: the reading under the line
    static let spacedKey = "karaokeSpaced"
}

/// one line, made once per song (and again when the colours, readings or language change)
struct KaraokeLine {
    let text: AttributedString
    let reading: AttributedString?
    /// (英文翻譯 on: the line in English, under the reading)
    var english: String? = nil
    /// the line in syllables (a 漢字 each; a word in letters each, with the space after it), for the ball
    let pieces: [AttributedString]
    /// how many letters each piece has (0: punctuation, spaces)
    let letters: [Int]
    /// (日語) each piece's reading, to light up under it as it's sung
    var readingPieces: [AttributedString]? = nil

    /// words: (日語) how many characters each word of the line has, as the lyrics page splits it (the same pieces,
    /// one each)
    init(text: AttributedString, reading: AttributedString?, words: [Int]? = nil) {
        self.text = text
        self.reading = reading
        if let words, words.reduce(0, +) == text.characters.count {
            var ps: [AttributedString] = []
            var i = text.characters.startIndex
            for n in words where n > 0 {
                let j = text.characters.index(i, offsetBy: n)
                ps.append(AttributedString(text[i..<j]))
                i = j
            }
            pieces = ps
            letters = ps.map { String($0.characters).filter { $0.isLetter || $0.isNumber }.count }
            return
        }
        var ps: [AttributedString] = []
        let chars = text.characters
        var run: AttributedString.Index? = nil
        var i = chars.startIndex
        while i < chars.endIndex {
            let c = chars[i]
            let next = chars.index(after: i)
            let han = c.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0x20000...0x3FFFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) }
            if han {
                if let r = run { ps.append(AttributedString(text[r..<i])); run = nil }
                ps.append(AttributedString(text[i..<next]))
            } else if c == " " {
                if let r = run { ps.append(AttributedString(text[r..<next])); run = nil }
                else if !ps.isEmpty { ps[ps.count - 1] += AttributedString(text[i..<next]) }
                else { ps.append(AttributedString(text[i..<next])) }
            } else if run == nil {
                run = i
            }
            i = next
        }
        if let r = run { ps.append(AttributedString(text[r..<chars.endIndex])) }
        pieces = ps
        letters = ps.map { String($0.characters).filter { $0.isLetter || $0.isNumber }.count }
    }
}

@MainActor
enum KaraokeLines {
    /// the song's lines: in the tone colours (or plain), with their readings when asked for
    static func make(_ lines: [String], colours: Bool, readings: Bool) -> [KaraokeLine] {
        var out = makeLines(lines, colours: colours, readings: readings)
        // (英文翻譯 on: each line's English, found by its words)
        if LyricsEnglish.on {
            let en = LyricsEnglish.shared.byWords(LyricsBridge.shared.song)
            if !en.isEmpty {
                for i in out.indices where i < lines.count {
                    if let e = en[lines[i].trimmingCharacters(in: .whitespaces)], !e.isEmpty { out[i].english = e }
                }
            }
        }
        return out
    }

    private static func makeLines(_ lines: [String], colours: Bool, readings: Bool) -> [KaraokeLine] {
        let store = Store.shared
        let tags = SongLanguage.shared
        let song = LyricsBridge.shared.song
        // (the song's own language when it's tagged with one: 歌的語言; lines marked as sung in another, in that one)
        let base = tags.lang(song, store)
        guard !tags.marks(song).isEmpty else { return make(lines, lang: base, colours: colours, readings: readings) }
        // (the picture in picture's line and the next: each known by its words)
        if lines.count <= 2 {
            return lines.flatMap { make([$0], lang: tags.lineLang(text: $0, song) ?? base, colours: colours, readings: readings) }
        }
        var langs: [Int] = []
        var n = 0
        for line in lines {
            let empty = line.trimmingCharacters(in: .whitespaces).isEmpty
            langs.append(empty ? (langs.last ?? base) : (tags.lineLang(n, song) ?? base))
            if !empty { n += 1 }
        }
        var out: [KaraokeLine] = []
        var i = 0
        while i < lines.count {
            var j = i
            while j < lines.count && langs[j] == langs[i] { j += 1 }
            out += make(Array(lines[i..<j]), lang: langs[i], colours: colours, readings: readings)
            i = j
        }
        return out
    }

    /// the lines in one language
    private static func make(_ lines: [String], lang l: Int, colours: Bool, readings: Bool) -> [KaraokeLine] {
        let store = Store.shared
        let sys = colours ? ToneColors.system : 0
        if l == 0, let d = store.dict {
            let e = ConvertEngine(dict: d)
            // (the readings picked for this song in its lyrics)
            e.songKey = LyricsBridge.shared.song.map { SongLanguage.songKey($0.trackName, $0.artistName) }
            let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
            let rom = min(max(UserDefaults.standard.integer(forKey: "rom"), 0), 3)
            return lines.map { line in
                let items = e.convert(line).items
                let tones = d.convItemTones(items, place)
                func build(_ mode: Int) -> AttributedString {
                    var out = AttributedString()
                    for p in e.pieces(items, mode: mode, rom: rom, place: place) {
                        var t = p.text
                        if t.hasPrefix(" ") { out += AttributedString(" "); t.removeFirst() }
                        if sys != 0, let i = p.item, i >= 0, let tt = tones[i] {
                            out += mode == 0 ? d.hanToneText(t, tones: tt.tones, system: sys, base: T.glyph)
                                             : d.toneText(tt.tokens, mode == 2 ? 3 : rom, place, tones: tt.tones, system: sys)
                        } else {
                            out += AttributedString(t)
                        }
                    }
                    return out
                }
                return KaraokeLine(text: build(0), reading: readings ? build(rom == 3 ? 2 : 1) : nil)
            }
        }
        if (1...4).contains(l), let z = SongLanguage.shared.dict(l, store) {
            let romIndex = min(max(store.zhRom, 0), 1)
            return lines.map { line in
                let ps = z.convertPieces(line)
                let han = sys != 0 ? z.sentenceHan(ps, store.zhPlace, base: T.glyph, colours: sys) : AttributedString(line)
                guard z.isJa else {
                    return KaraokeLine(text: han, reading: readings ? z.sentence(ps, romIndex, store.zhPlace, colours: sys) : nil)
                }
                // (日語: the line's words as the lyrics page has them, each a piece; a word in letters (Catch) one
                // piece, not a letter each)
                var groups: [[ZhPiece]] = []
                func latin(_ p: ZhPiece) -> Bool {
                    p.tw == nil && p.text.allSatisfy { t in t.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "'") } }
                }
                for p in ps {
                    if latin(p), let l = groups.last?.last, latin(l) { groups[groups.count - 1].append(p) } else { groups.append([p]) }
                }
                var l = KaraokeLine(text: han, reading: readings ? z.sentence(ps, romIndex, store.zhPlace, colours: sys) : nil,
                                    words: groups.map { $0.reduce(0) { $0 + $1.text.joined().count } })
                if readings { l.readingPieces = groups.map { z.sentence($0, romIndex, store.zhPlace, colours: sys) } }
                return l
            }
        }
        // (瑞典語, or the dictionary not read yet: the words as they are)
        return lines.map { KaraokeLine(text: AttributedString($0), reading: nil) }
    }
}

struct KaraokeView: View {
    /// (a microphone joined to a karaoke device: its song, following its clock; no lyrics of its own to pick here, no
    /// microphones of its own; the microphone's controls at the bottom)
    var micMode = false
    var footer: AnyView? = nil
    @ObservedObject private var lyrics = LyricsBridge.shared
    @ObservedObject private var songs = SongPlayer.shared
    @ObservedObject private var yt = YtPlayer.shared
    @ObservedObject private var songLangs = SongLanguage.shared
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @AppStorage(KaraokeSettings.sizeKey) private var size = 1.0
    @AppStorage(KaraokeSettings.fontKey) private var fontStyle = 0
    @AppStorage(KaraokeSettings.coloursKey) private var colours = true
    @AppStorage(KaraokeSettings.readingsKey) private var readings = false
    @AppStorage(LyricsEnglish.onKey) private var englishOn = false
    @AppStorage(LyricsEnglish.langKey) private var transLang = "English"
    /// the line being sung (only when it changes: not the word, the whole page isn't redrawn a dozen times a second)
    @State private var current = -1
    /// the last line sung, kept lit dimly through the music between lines
    @State private var last = -1
    @State private var controls = true
    @State private var hideJob: Task<Void, Never>?
    @State private var settings = false
    /// 麥克風: other devices as microphones
    @State private var micSheet = false
    @ObservedObject private var micHost = KaraokeMicHost.shared
    /// 找別的歌詞
    @State private var picking = false
    @State private var lines: [KaraokeLine] = []
    @AppStorage(KaraokeSettings.ballKey) private var ball = false
    @AppStorage(KaraokeSettings.ballLeadKey) private var ballLead = 0.3
    @AppStorage(KaraokeSettings.swellKey) private var swell = false
    @AppStorage(KaraokeSettings.lightKey) private var glow = true
    @AppStorage(KaraokeSettings.spacedKey) private var spaced = true
    /// (跳跳球) where each syllable of the line being sung is
    @State private var pieceFrames: [Int: CGRect] = [:]

    var body: some View {
        let big: CGFloat = (hSize == .regular ? 46 : 30) * size
        let small: CGFloat = (hSize == .regular ? 30 : 20) * size
        let font = DictFont.font(big, weight: .bold, style: fontStyle) ?? .system(size: big, weight: .bold)
        let rfont = DictFont.font(big * 0.5, weight: .medium, style: fontStyle) ?? .system(size: big * 0.5, weight: .medium)
        ZStack {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: (hSize == .regular ? 26 : 18) * size) {
                        // (room above the first line and below the last, so every line can sit in the middle)
                        Color.clear.frame(height: 320)
                        ForEach(lines.indices, id: \.self) { i in
                            lineView(i, font: font, rfont: rfont, big: big, small: small)
                        }
                        Color.clear.frame(height: 420)
                    }
                    .animation(.easeInOut(duration: 0.45), value: current)
                }
                .scrollDisabled(true)
                .onReceive(LyricsBeat.shared.$lead.removeDuplicates()) { l in
                    if l != current { pieceFrames = [:] }
                    current = l
                    if l >= 0 { last = l }
                    guard last >= 0 else { return }
                    withAnimation(.easeInOut(duration: 0.6)) { proxy.scrollTo(last, anchor: UnitPoint(x: 0.5, y: 0.42)) }
                }
                .onChange(of: lyrics.version) { _, _ in
                    current = -1; last = -1
                    rebuild()
                    proxy.scrollTo(0, anchor: .center)
                }
                .onChange(of: size) { _, _ in
                    if last >= 0 { proxy.scrollTo(last, anchor: UnitPoint(x: 0.5, y: 0.42)) }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { show() }

            if controls { controlsView.transition(.opacity) }
            if let footer {
                VStack { Spacer(); footer }
            }
        }
        .appBackground()
        .statusBarHidden(true)
        // (what makes the lines again: on a view of its own, so the page's body stays small enough for the compiler)
        .background { rebuildTriggers }
        .sheet(isPresented: $picking) {
            NavigationStack { LyricsPage(inSheet: true) }
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
                .macSheetSize()
        }
        .sheet(isPresented: $micSheet) {
            KaraokeMicSheet()
                .macSheetSize()
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .sheet(isPresented: $settings) {
            // (a full-size sheet, like the app's other settings: the old half-height one was cramped)
            KaraokeSettingsView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .macSheetSize()
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .onAppear {
            lyrics.karaoke = true
            UIApplication.shared.isIdleTimerDisabled = true
            rebuild()
            current = LyricsBeat.shared.lead
            last = current
            show()
        }
        .onDisappear {
            lyrics.karaoke = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// the lines made again when the colours, readings, translation, the song's languages or the dictionaries change
    private var rebuildTriggers: some View {
        Color.clear
            .onChange(of: colours) { _, _ in rebuild() }
            .onChange(of: readings) { _, _ in rebuild() }
            // (翻譯: on or off, another language, or just made; lines marked as sung in another language)
            .onChange(of: englishOn) { _, _ in rebuild() }
            .onChange(of: transLang) { _, _ in rebuild() }
            .onReceive(LyricsEnglish.shared.$saved) { _ in rebuild() }
            .onReceive(SongLanguage.shared.$allMarks) { _ in rebuild() }
            .onChange(of: store.lang) { _, _ in rebuild() }
            .onChange(of: songLangs.tags) { _, _ in rebuild() }
            .onChange(of: songLangs.dicts.count) { _, _ in rebuild() }
    }

    /// one line: the one being sung full size (in its syllables for 跳跳球 / 字變大), the others smaller and dim.
    /// (one size for every line, the others made smaller by scaling: the change between them glides instead of
    /// jumping. Its own function: all of it in the page's body was too much for the compiler)
    @ViewBuilder private func lineView(_ i: Int, font: Font, rfont: Font, big: CGFloat, small: CGFloat) -> some View {
        let on = i == current
        let dim: Double = on ? 1 : (i == last && current < 0 ? 0.75 : 0.38)
        let ink: Color = colours ? T.glyph : (on ? T.glyph : T.muted)
        // (日語: each word's reading right under it, as on the lyrics page)
        let ruby = spaced ? lines[i].readingPieces.flatMap { $0.count == lines[i].pieces.count ? $0 : nil } : nil
        // (room between the line and its reading under it: they ran into each other)
        VStack(spacing: big * 0.2) {
            lineText(i, on: on, font: font, big: big, ruby: ruby, rfont: rfont)
            if ruby == nil, let r = lines[i].reading { Text(r).font(rfont).foregroundStyle(T.muted) }
            if let e = lines[i].english { Text(e).font(rfont).italic().foregroundStyle(T.muted.opacity(0.85)) }
        }
        .foregroundStyle(ink)
        .multilineTextAlignment(.center)
        .scaleEffect(on ? 1 : small / big)
        .opacity(dim)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .id(i)
    }

    @ViewBuilder private func lineText(_ i: Int, on: Bool, font: Font, big: CGFloat, ruby: [AttributedString]?, rfont: Font) -> some View {
        if let ruby {
            // (日語 with readings: the words with their readings under them; the one being sung grows (字變大) and its
            // reading lights up, on the same timing)
            KaraokePieces(line: i, pieces: lines[i].pieces, letters: lines[i].letters, font: font, swell: swell && !glow && on,
                          glow: glow && on, readings: ruby, rfont: rfont, light: on, rheight: big * 0.5 * 1.35, rgap: big * 0.16) { k, r in
                if on { pieceFrames[k] = r }
            }
            .padding(.top, ball && on ? big * 0.6 : 0)
            .overlay { if ball && on { KaraokeBall(line: i, letters: lines[i].letters, frames: pieceFrames, lead: ballLead, size: big) } }
            .coordinateSpace(.named("karaokeLine"))
        } else if (ball || swell || glow) && on {
            // (跳跳球 / 字變大: the line in its syllables, each where the ball can find it, the one being sung growing;
            // room above for the ball)
            KaraokePieces(line: i, pieces: lines[i].pieces, letters: lines[i].letters, font: font, swell: swell && !glow, glow: glow) { k, r in
                pieceFrames[k] = r
            }
            .padding(.top, ball ? big * 0.6 : 0)
            .overlay { if ball { KaraokeBall(line: i, letters: lines[i].letters, frames: pieceFrames, lead: ballLead, size: big) } }
            .coordinateSpace(.named("karaokeLine"))
        } else {
            Text(lines[i].text).font(font)
        }
    }

    private func rebuild() {
        lines = KaraokeLines.make(lyrics.lineTexts, colours: colours, readings: readings)
    }

    /// close, the song's name and Aa on top; play / pause and 對時 at the bottom (gone again after a few seconds)
    private var controlsView: some View {
        VStack {
            // (one row when it fits; on a phone the tools go to a second row under it)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    closeButton
                    songTitle
                    Spacer(minLength: 4)
                    tools
                    playButton
                }
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 8) {
                        closeButton
                        songTitle
                        Spacer(minLength: 4)
                        playButton
                    }
                    HStack(spacing: 8) { Spacer(minLength: 0); tools }
                }
            }
            .padding(.horizontal).padding(.top, 8)
            Spacer()
            LyricsNudge()
                .padding(.horizontal).padding(.bottom, 12)
                .simultaneousGesture(TapGesture().onEnded { show() })
        }
    }

    private var closeButton: some View {
        Button { dismiss() } label: { Image(systemName: "xmark").karaokeTool() }.tip("關閉")
            .softButton().buttonBorderShape(.circle)
            .accessibilityLabel(tr("關閉"))
    }

    @ViewBuilder private var songTitle: some View {
        if let h = lyrics.song {
            VStack(alignment: .leading, spacing: 1) {
                Text(h.trackName).ffFont(.subheadline, .semibold).lineLimit(1)
                Text(h.artistName).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
            }
            .layoutPriority(-1)
        }
    }

    @ViewBuilder private var tools: some View {
        // (歌的語言: the lyrics read in another language; 英文翻譯 under the lines)
        if let h = lyrics.song {
            SongLanguageMenu(song: h)
                .foregroundStyle(T.btnInk)
                .simultaneousGesture(TapGesture().onEnded { show() })
            LyricsEnglishMenu(song: h)
                .foregroundStyle(T.btnInk)
                .simultaneousGesture(TapGesture().onEnded { show() })
        }
        if !micMode {
        // 找別的歌詞
        Button { picking = true; show() } label: { Image(systemName: "text.magnifyingglass").karaokeTool() }.tip("其他歌詞")
            .softButton().buttonBorderShape(.circle)
            .accessibilityLabel(tr("其他歌詞"))
        // 麥克風: other iPhones and iPads sing into this one
        Button { micSheet = true; show() } label: {
            Image(systemName: micHost.on ? "music.mic.circle.fill" : "music.mic").karaokeTool()
                .overlay(alignment: .topTrailing) {
                    if !micHost.mics.isEmpty {
                        Text("\(micHost.mics.count)").font(.system(size: 9, weight: .bold)).foregroundStyle(T.btnInk)
                            .padding(2).background(Circle().fill(T.greenInk)).offset(x: 6, y: -6)
                    }
                }
        }.tip("麥克風")
        .softButton().buttonBorderShape(.circle)
        .accessibilityLabel(tr("麥克風"))
        }
        // (文 / Aa: the system's symbol showed 大小 on a phone set to Chinese)
        Button { settings = true; show() } label: { Text(UILang.english ? "Aa" : "文").karaokeTool() }.tip("文字樣式")
            .softButton().buttonBorderShape(.circle)
            .accessibilityLabel(tr("文字樣式"))
    }

    @ViewBuilder private var playButton: some View {
        if micMode {
            // (the karaoke device's song is played and paused from its microphone too)
        } else if songs.active {
            Button { songs.togglePause(); show() } label: { Image(systemName: songs.playing ? "pause.fill" : "play.fill").karaokeTool() }.tip("暫停")
                .softButton().buttonBorderShape(.circle)
                .accessibilityLabel(songs.playing ? tr("暫停") : tr("播放"))
        } else if yt.following {
            // (YouTube in the app)
            Button { yt.togglePause(); show() } label: { Image(systemName: yt.playing ? "pause.fill" : "play.fill").karaokeTool() }.tip("暫停")
                .softButton().buttonBorderShape(.circle)
                .accessibilityLabel(yt.playing ? tr("暫停") : tr("播放"))
        }
    }

    /// the controls shown, then hidden after 4 seconds without a tap (not while the settings are open)
    private func show() {
        withAnimation(.easeInOut(duration: 0.25)) { controls = true }
        hideJob?.cancel()
        hideJob = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled && !settings && !picking { withAnimation(.easeInOut(duration: 0.4)) { controls = false } }
        }
    }
}

/// the lyrics bar over YouTube's video (its 歌詞放在影片上): the lines as 卡拉 OK shows them, the one being sung big and
/// lit in the tone colours, the next one under it small and dim; with 卡拉 OK's own Aa settings (size, font, colours,
/// readings) and 英文翻譯
struct KaraokeBarLines: View {
    @ObservedObject private var lyrics = LyricsBridge.shared
    @EnvironmentObject var store: Store
    @Environment(\.horizontalSizeClass) private var hSize
    @AppStorage(KaraokeSettings.sizeKey) private var size = 1.0
    @AppStorage(KaraokeSettings.fontKey) private var fontStyle = 0
    @AppStorage(KaraokeSettings.coloursKey) private var colours = true
    @AppStorage(KaraokeSettings.readingsKey) private var readings = false
    @AppStorage(LyricsEnglish.onKey) private var englishOn = false
    @State private var current = -1
    @State private var last = -1
    @State private var lines: [KaraokeLine] = []

    var body: some View {
        let big: CGFloat = (hSize == .regular ? 36 : 24) * size
        let font = DictFont.font(big, weight: .bold, style: fontStyle) ?? .system(size: big, weight: .bold)
        let rfont = DictFont.font(big * 0.5, weight: .medium, style: fontStyle) ?? .system(size: big * 0.5, weight: .medium)
        // (between lines: the last one sung, dimmer)
        let shown = current >= 0 ? current : last
        VStack(spacing: 8) {
            if shown >= 0 && shown < lines.count {
                VStack(spacing: 3) {
                    Text(lines[shown].text).font(font)
                    if let r = lines[shown].reading { Text(r).font(rfont).foregroundStyle(T.muted) }
                    if let e = lines[shown].english { Text(e).font(rfont).italic().foregroundStyle(T.muted.opacity(0.9)) }
                }
                .foregroundStyle(T.glyph)
                .opacity(current >= 0 ? 1 : 0.6)
                .id("now\(shown)")
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
            if shown + 1 < lines.count, shown + 1 >= 0 {
                Text(lines[shown + 1].text).font(font)
                    .scaleEffect(0.55)
                    .frame(height: big * 0.8)
                    .opacity(0.45)
                    .id("next\(shown + 1)")
                    .transition(.opacity)
            }
        }
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity)
        // (readable over any picture)
        .shadow(color: .black.opacity(0.9), radius: 4)
        .shadow(color: .black.opacity(0.6), radius: 10)
        .animation(.easeInOut(duration: 0.4), value: shown)
        .onReceive(LyricsBeat.shared.$lead.removeDuplicates()) { l in
            current = l
            if l >= 0 { last = l }
        }
        .onAppear { rebuild(); current = LyricsBeat.shared.lead; if current >= 0 { last = current } }
        .onChange(of: lyrics.version) { _, _ in current = -1; last = -1; rebuild() }
        .onChange(of: colours) { _, _ in rebuild() }
        .onChange(of: readings) { _, _ in rebuild() }
        .onChange(of: englishOn) { _, _ in rebuild() }
        .onChange(of: store.lang) { _, _ in rebuild() }
    }

    private func rebuild() { lines = KaraokeLines.make(lyrics.lineTexts, colours: colours, readings: readings) }
}

/// 卡拉 OK's Aa: the size, the font, the colours, the readings
private struct KaraokeSettingsView: View {
    @AppStorage(KaraokeSettings.sizeKey) private var size = 1.0
    @AppStorage(KaraokeSettings.fontKey) private var fontStyle = 0
    @AppStorage(KaraokeSettings.coloursKey) private var colours = true
    @AppStorage(KaraokeSettings.readingsKey) private var readings = false
    @AppStorage(KaraokeSettings.ballKey) private var ball = false
    @AppStorage(KaraokeSettings.ballLeadKey) private var ballLead = 0.3
    @AppStorage(KaraokeSettings.swellKey) private var swell = false
    @AppStorage(KaraokeSettings.lightKey) private var glow = true
    @AppStorage(KaraokeSettings.spacedKey) private var spaced = true
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("字體大小")) {
                    HStack(spacing: 12) {
                        Image(systemName: "textformat.size.smaller").foregroundStyle(T.muted)
                        Slider(value: $size, in: 0.6...1.8, step: 0.05)
                        Image(systemName: "textformat.size.larger").foregroundStyle(T.muted)
                    }
                    Text("\(Int((size * 100).rounded()))%").ffFont(.caption).foregroundStyle(T.muted).monospacedDigit()
                }
                Section(tr("字體")) {
                    Picker(tr("字體"), selection: $fontStyle) {
                        ForEach(DictFont.names.indices, id: \.self) { i in
                            Text(trs(DictFont.names[i])).tag(i)
                        }
                    }.tip("字體")
                    .fitSegments()
                }
                Section {
                    // (the word being sung: as it is, bigger, or lit up)
                    Picker(tr("目前的字"), selection: Binding(get: { glow ? 2 : (swell ? 1 : 0) },
                                                          set: { swell = $0 == 1; glow = $0 == 2 })) {
                        Text(tr("不變")).tag(0)
                        Text(tr("變大")).tag(1)
                        Text(tr("亮起來")).tag(2)
                    }.tip("目前的字")
                    .fitSegments()
                }
                Section {
                    Toggle(tr("跳跳球"), isOn: $ball).tip("跳跳球")
                    if ball {
                        Stepper(value: $ballLead, in: 0...3, step: 0.05) {
                            Text(tr("提早 \(String(format: "%.2f", ballLead)) 秒"))
                        }.tip("提早 {0}")
                    }
                }
                Section {
                    Toggle(tr("聲調顏色"), isOn: $colours).tip("聲調顏色")
                    if !store.isSv { Toggle(tr("讀音"), isOn: $readings).tip("讀音") }
                    if !store.isSv && readings {
                        Picker(tr("讀音"), selection: $spaced) {
                            Text(tr("每個詞下面")).tag(true)
                            Text(tr("整句下面")).tag(false)
                        }.tip("讀音")
                        .fitSegments()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("卡拉 OK"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(tr("完成")).ffFont(.headline) }.barTip("完成")
                }
            }
        }
    }
}

/// pieces in rows, wrapping like text, each row in the middle
struct CenterWrap: Layout {
    var spacing: CGFloat = 0
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        let w = rows.map(\.width).max() ?? 0
        let h = rows.reduce(0) { $0 + $1.height }
        return CGSize(width: min(w, proposal.width ?? w), height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for r in arrange(bounds.width, subviews) {
            var x = bounds.minX + max(0, (bounds.width - r.width) / 2)
            for i in r.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (r.height - s.height)), proposal: .unspecified)
                x += s.width + spacing
            }
            y += r.height
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var cur: [Int] = [], w: CGFloat = 0, h: CGFloat = 0
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            if !cur.isEmpty && w + spacing + s.width > width {
                rows.append((cur, w, h)); cur = []; w = 0; h = 0
            }
            w += (cur.isEmpty ? 0 : spacing) + s.width
            h = max(h, s.height)
            cur.append(i)
        }
        if !cur.isEmpty { rows.append((cur, w, h)) }
        return rows
    }
}

/// 跳跳球: a ball bouncing from syllable to syllable of the line being sung, landing on each `lead` seconds before
/// it's sung; squashed a little as it lands and takes off
struct KaraokeBall: View {
    let line: Int
    let letters: [Int]
    let frames: [Int: CGRect]
    let lead: Double
    let size: CGFloat

    var body: some View {
        TimelineView(.animation) { _ in
            let spotNow = spot()
            Canvas { ctx, _ in
                guard let p = spotNow else { return }
                let r = size * 0.16
                let air = 4 * p.f * (1 - p.f)
                let squash = (1 - min(1, air * 3)) * 0.28
                let w = r * (1 + squash), h = r * (1 - squash)
                let cy = p.y - h - 3
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 1.7, y: cy - r * 1.7, width: r * 3.4, height: r * 3.4)), with: .color(T.btnEdge.opacity(0.35)))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - w, y: cy - h, width: w * 2, height: h * 2)), with: .color(T.btnInk))
            }
        }
        .allowsHitTesting(false)
    }

    /// where the ball is now: (x, the top of the syllables it's between, how far between them 0…1)
    @MainActor private func spot() -> (x: CGFloat, y: CGFloat, f: CGFloat)? {
        let syl = letters.indices.filter { letters[$0] > 0 }
        guard !syl.isEmpty else { return nil }
        let total = Double(letters.reduce(0, +))
        var frac = 0.0
        if let p = LyricsBridge.shared.placeAhead(lead) {
            frac = p.line > line ? 1 : (p.line < line ? 0 : p.frac)
        }
        let at = frac * total
        // (each syllable starts after the letters before it)
        var starts: [Double] = []
        var acc = 0.0
        for k in syl { starts.append(acc); acc += Double(letters[k]) }
        var s = 0
        for j in starts.indices where starts[j] <= at { s = j }
        guard let a = frames[syl[s]] else { return nil }
        if s == syl.count - 1 || at >= total { return (a.midX, a.minY, 0) }
        guard let b = frames[syl[s + 1]] else { return (a.midX, a.minY, 0) }
        let f = CGFloat(min(1, max(0, (at - starts[s]) / max(0.001, starts[s + 1] - starts[s]))))
        let hop = size * 0.5
        return (a.midX + (b.midX - a.midX) * f, a.minY + (b.minY - a.minY) * f - hop * 4 * f * (1 - f), f)
    }
}

/// the line being sung in its syllables (for 跳跳球 and 字變大): each piece's place told back; with swell, the
/// syllable being sung grows, as on the lyrics page
struct KaraokePieces: View {
    let line: Int
    let pieces: [AttributedString]
    let letters: [Int]
    let font: Font
    let swell: Bool
    /// the piece being sung lights up (the others dimmer) instead of growing
    var glow = false
    /// (日語) each piece's reading, under it; light: the one being sung lights up
    var readings: [AttributedString]? = nil
    var rfont: Font = .body
    var light = false
    /// (with readings) the room under the line for them
    var rheight: CGFloat = 0
    /// (with readings) the room between a word and its reading
    var rgap: CGFloat = 6
    let frame: (Int, CGRect) -> Void

    var body: some View {
        if swell || light || glow {
            TimelineView(.periodic(from: .now, by: 0.05)) { _ in row(sungPiece()) }
        } else {
            row(-1)
        }
    }

    /// the line written together as usual; each piece's reading centred under it, without pushing the pieces apart
    private func row(_ cur: Int) -> some View {
        CenterWrap(spacing: 0) {
            ForEach(pieces.indices, id: \.self) { k in
                // (the reading stacked under its word, in no width of its own: it doesn't push the words apart; an
                // overlay placed by an alignment guide was ignored on some phones and put it on the word's lower half)
                VStack(spacing: rgap) {
                    Text(pieces[k]).font(font)
                        .scaleEffect(swell && k == cur ? 1.3 : 1, anchor: .bottom)
                        .brightness(swell && k == cur ? 0.12 : (glow && k == cur ? 0.35 : 0))
                        .opacity(glow && cur >= 0 && k != cur ? 0.55 : 1)
                        .shadow(color: glow && k == cur ? Color.white.opacity(0.55) : .clear, radius: glow && k == cur ? 10 : 0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: cur)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("karaokeLine")) } action: { frame(k, $0) }
                    if let r = readings {
                        Text(k < r.count ? r[k] : AttributedString(" ")).font(rfont)
                            .fixedSize()
                            .foregroundStyle(light && k == cur ? T.glyph : T.muted)
                            .opacity(light ? (k == cur ? 1 : 0.65) : 1)
                            .brightness(light && k == cur ? 0.25 : 0)
                            .animation(.easeInOut(duration: 0.15), value: cur)
                            .frame(width: 0)
                    }
                }
                .zIndex(k == cur ? 1 : 0)
            }
        }
    }

    @MainActor private func sungPiece() -> Int { Self.sung(line: line, letters: letters) }

    /// the syllable being sung now (-1: none)
    @MainActor static func sung(line: Int, letters: [Int]) -> Int {
        guard let p = LyricsBridge.shared.placeAhead(0), p.line == line else { return -1 }
        let total = Double(letters.reduce(0, +))
        guard total > 0 else { return -1 }
        let at = p.frac * total
        var acc = 0.0, cur = -1
        for k in letters.indices where letters[k] > 0 {
            if acc <= at { cur = k }
            acc += Double(letters[k])
        }
        return p.frac >= 0.999 ? -1 : cur
    }
}

extension View {
    /// 卡拉 OK's small round tool buttons
    func karaokeTool() -> some View { font(.system(size: 15, weight: .semibold)).frame(width: 28, height: 28) }
}
