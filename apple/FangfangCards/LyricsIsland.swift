import ActivityKit
import AVFoundation
import Combine
import SwiftUI

// MARK: - 動態島的歌詞 (iPhone)
//
// The line being sung, in the Dynamic Island and on the Lock Screen (FangfangIsland draws it). Holding the island
// opens it wide: the line in its tone colours, its reading, each word to tap (詞典 opens on it), and the next line
// dimmed. The app sends each new line itself, so it has to keep running behind Apple Music: while a whole song plays,
// it plays a silent sound mixed with the music (iOS keeps an app that plays sound running). That's why it's a setting,
// off at first: it uses a little battery, and an app in the App Store couldn't do it.

@MainActor
final class LyricsIsland: ObservableObject {
    static let shared = LyricsIsland()
    /// 設定 → 聲音 → 動態島的歌詞
    nonisolated static let key = "lyricsIsland"
    nonisolated static var on: Bool { UserDefaults.standard.bool(forKey: key) }
    /// (iPhones with a Dynamic Island, and Live Activities allowed for the app)
    static var possible: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && ActivityAuthorizationInfo().areActivitiesEnabled
    }

    private var activity: Activity<LyricsIslandAttributes>?
    private var sent: LyricsIslandAttributes.ContentState?
    private var player: AVAudioPlayer?
    private var bag = Set<AnyCancellable>()
    private var stopJob: Task<Void, Never>?
    /// (the line now being sung: given to a new island as soon as the app is opened, without waiting for the next one)
    private var last: (text: String, next: String, song: LyricHit)?
    /// (設定: when the island was last given a line, and whether the app was in the background, with the silent sound
    /// playing: to see why it might not change)
    @Published private(set) var status = UserDefaults.standard.string(forKey: "lyricsIslandStatus") ?? "" {
        didSet { UserDefaults.standard.set(status, forKey: "lyricsIslandStatus") }
    }
    /// (設定: the app last seen awake, every few seconds while lyrics follow a song: the time, where the song was, and
    /// whether the silent sound played; kept after the app closes, to tell a sleeping app from a song clock stood still)
    @Published private(set) var alive = UserDefaults.standard.string(forKey: "lyricsIslandAlive") ?? "" {
        didSet { UserDefaults.standard.set(alive, forKey: "lyricsIslandAlive") }
    }
    private var aliveAt = Date.distantPast
    private var aliveLogged = Date.distantPast

    private init() {
        // (the music stopped for a while, or another song with no lyrics: the island goes)
        SongPlayer.shared.$playing
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] p in self?.playing(p) }
            .store(in: &bag)
        // (the silent sound stopped by a call, Siri, another app: played again once it's over)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] n in
                guard let self, let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
                let ended = AVAudioSession.InterruptionType(rawValue: v) == .ended
                if self.last != nil { CrashLog.shared.island(ended ? "聲音的中斷結束了" : "聲音被中斷（電話、Siri、別的 App）") }
                guard ended else { return }
                self.wake()
            }
            .store(in: &bag)
        // (headphones in or out, another app taking or giving back the sound, or iOS's sound restarted: the silent
        // sound may have stopped, or its player no longer works)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] n in
                guard let self else { return }
                if self.last != nil, let r = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt, r != 3 {
                    CrashLog.shared.island("聲音的路線變了（\(Self.routeReason(r))）")
                }
                self.wake()
            }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.player != nil else { return }
                CrashLog.shared.island("iOS 的聲音重新啟動了：新的靜音音檔")
                self.player = nil
                self.keepAwake()
            }
            .store(in: &bag)
        // (the island was swiped away, or never started from the background: a new one as soon as the app is open)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let l = self.last, SongPlayer.shared.playing, Self.on, Self.possible else { return }
                // (a new island each time the app is opened, the old one ended: iOS seems to give the wide place
                // beside the camera to the newest Live Activity, before Apple Music's; started only here, where iOS
                // allows it)
                let old = Activity<LyricsIslandAttributes>.activities
                let state = Self.state(l.text, next: l.next, song: l.song)
                let content = ActivityContent(state: state, staleDate: nil, relevanceScore: 100)
                do {
                    let a = try Activity.request(attributes: LyricsIslandAttributes(song: l.song.trackName, artist: l.song.artistName),
                                                 content: content, pushType: nil)
                    self.activity = a
                    self.sent = state
                    self.watch(a)
                    CrashLog.shared.island("App 打開：新的動態島（舊的 \(old.count) 個結束）")
                    Task { for x in old { await x.end(nil, dismissalPolicy: .immediate) } }
                } catch {
                    CrashLog.shared.island("App 打開：新的動態島不行：" + error.localizedDescription)
                }
            }
            .store(in: &bag)
    }

    /// a new line is being sung (LyricsBridge, as the song goes)
    func line(_ text: String, next: String, song: LyricHit?) {
        guard Self.on, Self.possible, let song else { return }
        last = (text, next, song)
        let state = Self.state(text, next: next, song: song)
        guard state != sent else { return }
        sent = state
        keepAwake()
        let bg = UIApplication.shared.applicationState == .background
        let quiet = player?.isPlaying == true ? "" : "・靜音音檔沒在播"
        let shown = String(text.prefix(12))
        status = Date().formatted(date: .omitted, time: .standard) + "・" + (bg ? trs("背景") : trs("App 開著"))
            + "・" + (player?.isPlaying == true ? trs("靜音音檔播放中") : trs("靜音音檔未播放"))
        // (high: before other Live Activities, where iOS lets it choose)
        let content = ActivityContent(state: state, staleDate: nil, relevanceScore: 100)
        // (one island for every song: iOS lets an app start a Live Activity only while it's open, so a new song, or
        // anything else, must not end it and ask for another from the background: the same one is given the new line)
        if activity?.activityState != .active {
            activity = Activity<LyricsIslandAttributes>.activities.first { $0.activityState == .active }
        }
        if let a = activity {
            CrashLog.shared.island("換行" + (bg ? "（背景）" : "") + quiet + "：" + shown)
            Task {
                await a.update(content)
                if a.activityState != .active { CrashLog.shared.island("動態島收到了，可是它的狀態是 \(Self.name(a.activityState))") }
            }
        } else if UIApplication.shared.applicationState == .active {
            do {
                let a = try Activity.request(attributes: LyricsIslandAttributes(song: song.trackName, artist: song.artistName),
                                             content: content, pushType: nil)
                activity = a
                watch(a)
                CrashLog.shared.island("新的動態島：" + shown)
            } catch {
                CrashLog.shared.island("新的動態島不行：" + error.localizedDescription)
            }
        } else {
            // (none, and the app in the background: tried again with the next line, and when the app is opened)
            CrashLog.shared.island("換行，可是沒有動態島，App 在背景不能開新的：" + shown)
            sent = nil
        }
    }

    /// (動態島紀錄: the island ended or swiped away)
    private func watch(_ a: Activity<LyricsIslandAttributes>) {
        Task { [weak self] in
            for await st in a.activityStateUpdates {
                CrashLog.shared.island("動態島變成 " + Self.name(st))
                if st != .active, self?.activity?.id == a.id { self?.activity = nil; self?.sent = nil }
            }
        }
    }

    private static func name(_ s: ActivityState) -> String {
        switch s {
        case .active: return "active"
        case .ended: return "ended（結束）"
        case .dismissed: return "dismissed（被滑掉）"
        case .stale: return "stale（過時）"
        case .pending: return "pending"
        @unknown default: return "?"
        }
    }

    private static func routeReason(_ r: UInt) -> String {
        switch AVAudioSession.RouteChangeReason(rawValue: r) {
        case .newDeviceAvailable: return "接上新的裝置"
        case .oldDeviceUnavailable: return "裝置拿掉了"
        case .categoryChange: return "聲音的種類換了"
        case .override: return "override"
        case .wakeFromSleep: return "醒來"
        case .noSuitableRouteForCategory: return "沒有合適的路線"
        case .routeConfigurationChange: return "設定變了"
        default: return "\(r)"
        }
    }

    /// (LyricsBridge's clock, many times a second: written down every 5 seconds)
    func heartbeat(_ pos: Double?) {
        let now = Date()
        guard now.timeIntervalSince(aliveAt) >= 5 else { return }
        aliveAt = now
        let bg = UIApplication.shared.applicationState == .background
        // (動態島紀錄: every 30 seconds, that the app is awake)
        if now.timeIntervalSince(aliveLogged) >= 30 {
            aliveLogged = now
            let p = pos.map { String(format: "%d:%02d", Int(max(0, $0)) / 60, Int(max(0, $0)) % 60) } ?? "–"
            CrashLog.shared.island("醒著・歌在 " + p + (bg ? "・背景" : "") + (player?.isPlaying == true ? "" : "・靜音音檔沒在播")
                                   + (SongPlayer.shared.playing ? "" : "・暫停") + (activity == nil ? "・沒有動態島" : ""))
        }
        let where_ = pos.map { String(format: "%d:%02d", Int(max(0, $0)) / 60, Int(max(0, $0)) % 60) } ?? "–"
        alive = now.formatted(date: .omitted, time: .standard) + "・" + trs("歌在") + " " + where_
            + "・" + (bg ? trs("背景") : trs("App 開著"))
            + "・" + (player?.isPlaying == true ? trs("靜音音檔播放中") : trs("靜音音檔未播放"))
            + "・" + (SongPlayer.shared.playing ? trs("播放中") : trs("暫停"))
    }

    /// (the silent sound checked while the island is up: SongPlayer's clock a few times a second, a word's sound done,
    /// the sound's route changed; without it the app sleeps in the background and the island stands still)
    func wake() {
        guard activity != nil || last != nil, player != nil else { return }
        keepAwake()
    }

    /// 動態島的歌詞 turned off, or nothing to show: the island and the silent sound go
    func stop() {
        if last != nil || activity != nil { CrashLog.shared.island("動態島收起來（關掉了，或暫停太久）") }
        stopJob?.cancel(); stopJob = nil
        sent = nil
        last = nil
        let a = activity
        activity = nil
        Task { await a?.end(nil, dismissalPolicy: .immediate) }
        // (any left from before the app was closed)
        Task { for x in Activity<LyricsIslandAttributes>.activities { await x.end(nil, dismissalPolicy: .immediate) } }
        if let p = player {
            p.stop()
            player = nil
            // (the app's sound as before: not mixed with other apps')
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        }
    }

    private func playing(_ p: Bool) {
        if last != nil { CrashLog.shared.island(p ? "歌在播" : "歌暫停了") }
        stopJob?.cancel(); stopJob = nil
        guard !p, activity != nil || player != nil else { return }
        // (paused: kept a minute and a half, in case it's played again)
        stopJob = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            guard !Task.isCancelled, !SongPlayer.shared.playing else { return }
            self?.stop()
        }
    }

    /// (歌詞通知: the app kept awake the same way, so it sees jumps, pauses and new songs while in the background)
    func keepAwakeForNotify() { keepAwake() }

    /// the silent sound that keeps the app running behind Apple Music (not needed while the app's own radio plays)
    private func keepAwake() {
        guard !RadioPlayer.shared.isOn else { return }
        if let p = player {
            // (stopped by another app, a word's sound, a call: played again)
            if !p.isPlaying {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                var err = ""
                do { try AVAudioSession.sharedInstance().setActive(true) } catch { err = "：" + error.localizedDescription }
                let ok = p.play()
                CrashLog.shared.island("靜音音檔停了，再播放：" + (ok ? "好了" : "不行") + err)
            }
            return
        }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)
        guard let p = try? AVAudioPlayer(data: Self.silence, fileTypeHint: AVFileType.wav.rawValue) else { return }
        p.numberOfLoops = -1
        // (the sound itself is silence: played at full volume, so iOS doesn't take it for a player turned down to
        // nothing and let the app sleep)
        p.volume = 1
        p.prepareToPlay()
        let ok = p.play()
        CrashLog.shared.island("靜音音檔開始" + (ok ? "" : "：不行"))
        player = p
    }

    /// one second of silence (WAV, 8 kHz, 16-bit, mono)
    private static let silence: Data = {
        let rate: UInt32 = 8000, n: UInt32 = rate * 2
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + n); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(n)
        d.append(Data(count: Int(n)))
        return d
    }()

    // MARK: what's shown

    private typealias Run = LyricsIslandAttributes.Run

    private static func hex(_ c: Color?) -> String? {
        guard let c else { return nil }
        return String(format: "#%06X", CustomColors.hex(c) & 0xFFFFFF)
    }

    /// an AttributedString's pieces in their colours (the same colour side by side: one piece)
    private static func runs(_ a: AttributedString) -> [Run] {
        var out: [Run] = []
        for r in a.runs {
            let t = String(a[r.range].characters)
            let col: Color? = r.foregroundColor
            let c = hex(col)
            if let last = out.last, last.c == c { out[out.count - 1].t += t } else { out.append(Run(t: t, c: c)) }
        }
        return out
    }

    /// the line: its words in their tone colours (what each looks up), its reading, the next line
    /// (歌詞通知) a line's reading as plain text
    static func readingText(_ text: String, song: LyricHit) -> String {
        state(text, next: "", song: song).reading.map(\.t).joined().trimmingCharacters(in: .whitespaces)
    }

    private static func state(_ text: String, next: String, song: LyricHit) -> LyricsIslandAttributes.ContentState {
        let store = Store.shared
        let sys = ToneColors.system
        let n = SongLanguage.shared.lineLang(text: text, song) ?? SongLanguage.shared.lang(song, store)
        var words: [LyricsIslandAttributes.Word] = []
        var reading: [Run] = []
        if !text.trimmingCharacters(in: .whitespaces).isEmpty {
            if n == 0, let d = store.dict {
                let e = ConvertEngine(dict: d)
                e.songKey = SongLanguage.songKey(song.trackName, song.artistName)
                let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
                let rom = min(max(UserDefaults.standard.integer(forKey: "rom"), 0), 3)
                let items = e.convert(text).items
                let tones = d.convItemTones(items, place)
                for p in e.pieces(items, mode: 0, rom: rom, place: place) {
                    let t = p.text.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { continue }
                    let a: AttributedString
                    if sys != 0, let i = p.item, i >= 0, let tt = tones[i] {
                        a = d.hanToneText(t, tones: tt.tones, system: sys, base: T.glyph)
                    } else { a = AttributedString(t) }
                    words.append(.init(runs: runs(a), q: t))
                }
                for p in e.pieces(items, mode: rom == 3 ? 2 : 1, rom: rom, place: place) {
                    var t = p.text
                    var a: AttributedString
                    if t.hasPrefix(" ") { reading.append(Run(t: " ", c: nil)); t.removeFirst() }
                    if sys != 0, let i = p.item, i >= 0, let tt = tones[i] {
                        a = d.toneText(tt.tokens, rom == 3 ? 3 : rom, place, tones: tt.tones, system: sys)
                    } else { a = AttributedString(t) }
                    reading += runs(a)
                }
            } else if (1...4).contains(n), let z = SongLanguage.shared.dict(n, store) {
                let ps = z.convertPieces(text)
                for p in ps {
                    let t = p.text.joined()
                    guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                    let a = sys != 0 ? z.sentenceHan([p], store.zhPlace, base: T.glyph, colours: sys) : AttributedString(t)
                    words.append(.init(runs: runs(a), q: p.base ?? t))
                }
                reading = runs(z.sentence(ps, min(max(store.zhRom, 0), 1), store.zhPlace, colours: sys))
            } else {
                for w in text.split(separator: " ") { words.append(.init(runs: [Run(t: String(w) + " ", c: nil)], q: String(w))) }
            }
        }
        var s = LyricsIslandAttributes.ContentState(words: Array(words.prefix(40)), reading: reading, next: next)
        // (a Live Activity is kept under 4 KB: the colours of the reading go first, then the reading)
        if let d = try? JSONEncoder().encode(s), d.count > 3500 { s.reading = [Run(t: reading.map(\.t).joined(), c: nil)] }
        if let d = try? JSONEncoder().encode(s), d.count > 3500 { s.reading = [] }
        return s
    }
}

/// 設定 → 聲音: 動態島的歌詞
struct LyricsIslandSettingsSection: View {
    @AppStorage(LyricsIsland.key) private var on = false
    @ObservedObject private var island = LyricsIsland.shared

    var body: some View {
        Section {
            Toggle(tr("動態島的歌詞"), isOn: $on).tip("動態島的歌詞")
                .onChange(of: on) { _, v in if !v { LyricsIsland.shared.stop() } }
            if on, !island.status.isEmpty {
                Text(tr("最後換行：\(island.status)")).ffFont(.caption).foregroundStyle(T.muted)
                if !island.alive.isEmpty {
                    Text(tr("最後醒著：\(island.alive)")).ffFont(.caption).foregroundStyle(T.muted)
                }
            }
        } header: {
            Text(tr("歌詞"))
        } footer: {
            HelpNote(tr("用 Apple Music 聽整首歌的時候，正在唱的那一行出現在動態島和鎖定畫面。按住動態島會打開：這一行的讀音和聲調顏色、下一行；點一個詞就在詞典打開它。為了在背景一行一行換，App 會放一個沒有聲音的音檔（跟音樂混在一起，聽不到），所以比較耗一點電。音樂停了一分半，動態島的歌詞就收起來。App 開著的時候 iOS 不在動態島顯示 App 自己的內容；Apple Music 也在動態島的時候，iOS 可能把歌詞縮成小圓點，按住才看得到。"))
        }
    }
}
