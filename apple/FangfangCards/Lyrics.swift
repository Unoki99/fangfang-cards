import Foundation
import SwiftUI
import Combine
import UIKit

// 歌詞: the song a station is playing (from the name the station sends with its stream), its lyrics from LRCLIB
// (lrclib.net, a free lyrics database), shown in a window of their own: the 漢字 on the left, the reading on the right;
// tap a word for its meaning, save it, add it to 不熟. Nothing can be typed there. The lyrics are only shown, never
// kept (only the song shown last, on this device).

/// a song in LRCLIB
struct LyricHit: Decodable, Identifiable, Hashable {
    let id: Int
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double?
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?

    enum K: String, CodingKey { case id, trackName, artistName, albumName, duration, instrumental, plainLyrics, syncedLyrics }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(Int.self, forKey: .id)
        trackName = (try? c.decode(String.self, forKey: .trackName)) ?? ""
        artistName = (try? c.decode(String.self, forKey: .artistName)) ?? ""
        albumName = try? c.decode(String.self, forKey: .albumName)
        duration = try? c.decode(Double.self, forKey: .duration)
        instrumental = (try? c.decode(Bool.self, forKey: .instrumental)) ?? false
        plainLyrics = try? c.decode(String.self, forKey: .plainLyrics)
        syncedLyrics = try? c.decode(String.self, forKey: .syncedLyrics)
    }

    /// lyrics made here (自己的歌詞), not from LRCLIB
    init(id: Int, trackName: String, artistName: String, duration: Double?, plain: String?, synced: String?) {
        self.id = id
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = nil
        self.duration = duration
        self.instrumental = false
        self.plainLyrics = plain
        self.syncedLyrics = synced
    }

    /// the timed version's lines (LRC: "[01:23.45]words", a line may have several times): when each is sung, the
    /// empty ones (between verses) as "". nil when the song has no timed version.
    /// marks: word times inside the line ("<01:23.80>", enhanced LRC): how many letters come before each and its time
    var timedRows: [(times: [Double], text: String, marks: [(at: Int, t: Double)])]? {
        guard let s = syncedLyrics, !s.isEmpty else { return nil }
        var out: [(times: [Double], text: String, marks: [(at: Int, t: Double)])] = []
        for raw in s.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = Substring(raw)
            var times: [Double] = []
            while line.first == "[", let close = line.firstIndex(of: "]") {
                let stamp = line[line.index(after: line.startIndex)..<close]
                let parts = stamp.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) { times.append(m * 60 + sec) } else { break }
                line = line[line.index(after: close)...]
            }
            guard !times.isEmpty else { continue }
            var marks: [(at: Int, t: Double)] = []
            if line.contains("<") {
                // (the word times taken out of the words, each kept with the number of letters before it)
                var text = "", letters = 0
                var rest = line
                while let c = rest.first {
                    if c == "<", let close = rest.firstIndex(of: ">") {
                        let parts = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                        if parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) {
                            marks.append((letters, m * 60 + sec))
                            rest = rest[rest.index(after: close)...]
                            continue
                        }
                    }
                    text.append(c)
                    if c.isLetter || c.isNumber { letters += 1 }
                    rest = rest.dropFirst()
                }
                line = Substring(text)
            }
            out.append((times, line.trimmingCharacters(in: .whitespaces), marks))
        }
        return out.contains(where: { !$0.text.isEmpty }) ? out : nil
    }

    /// the words of the song, one line each (the timed version's lines when there is one, so the times fit them;
    /// else the plain words)
    var text: String? {
        if let rows = timedRows {
            let t = rows.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
            if !t.isEmpty { return t }
        }
        if let p = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty { return p }
        guard let s = syncedLyrics, !s.isEmpty else { return nil }
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            line.replacingOccurrences(of: #"^(\[[0-9:.]+\]\s*)+"#, with: "", options: .regularExpression)
        }
        let t = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

enum LyricsSource {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 10
        c.httpAdditionalHeaders = ["User-Agent": "FangfangCards/1.0 (https://github.com/)"]
        return URLSession(configuration: c)
    }()

    static func search(_ q: String) async throws -> [LyricHit] {
        var u = URLComponents(string: "https://lrclib.net/api/search")!
        u.queryItems = [URLQueryItem(name: "q", value: q)]
        let (d, r) = try await session.data(from: u.url!)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([LyricHit].self, from: d)
    }

    /// what a station says is playing ("周杰倫 - 晴天 (Live)", "StreamTitle: …") → what to search for: the whole
    /// of it, then each part on its own (artist and title can come in either order)
    static func queries(_ playing: String) -> [String] {
        var s = playing
        for junk in [#"\([^)]*\)"#, #"（[^）]*）"#, #"\[[^\]]*\]"#, #"【[^】]*】"#, #"(?i)\b(now playing|on air|live)\b:?"#] {
            s = s.replacingOccurrences(of: junk, with: " ", options: .regularExpression)
        }
        let parts = s.components(separatedBy: CharacterSet(charactersIn: "-–—/|")).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'「」『』《》")))
        }.filter { !$0.isEmpty }
        var out = [parts.joined(separator: " ")]
        if parts.count > 1 { out += parts.sorted { $0.count > $1.count } }
        var seen = Set<String>()
        return out.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// songs for what's playing: the first search that finds any with words
    static func find(_ playing: String) async -> [LyricHit] {
        for q in queries(playing) {
            if let r = try? await search(q) {
                let good = r.filter { !$0.instrumental && $0.text != nil }
                if !good.isEmpty { return good }
            }
            if Task.isCancelled { return [] }
        }
        return []
    }

    /// 簡體 → 繁體 (nil when the text doesn't change): character by character with the dictionaries' own pairs (the
    /// same as the Android and computer versions'), so a 正體 character is left as it is (法 stays 法). Lyrics that
    /// look 台語 are left as they are: 台語 writes 个 and 個 as two words.
    static func traditional(_ s: String) -> String? {
        guard Simp.canReverse, !looksTaiwanese(s) else { return nil }
        let t = String(s.map { Simp.reverse($0) ?? $0 })
        return t == s ? nil : t
    }

    /// (for comparing names only: the phone's own 簡 → 繁)
    static func traditionalForMatching(_ s: String) -> String? {
        guard let t = s.applyingTransform(StringTransform("Hans-Hant"), reverse: false), t != s else { return nil }
        return t
    }

    /// words only 台語 writes (佇, 毋, 袂, 恁, 阮, 咧 …): three or more of them, the lyrics are 台語
    static func looksTaiwanese(_ s: String) -> Bool {
        let marks: Set<Character> = ["佇", "毋", "袂", "恁", "阮", "咧", "佮", "媠", "攏", "矣", "囝", "遮", "遐", "閣"]
        var n = 0
        for c in s where marks.contains(c) { n += 1; if n >= 3 { return true } }
        return false
    }
}

/// where the song is: the line being sung (its number among the lines with words; -1 between them) and how far
/// into it (0…1). Kept apart from the lyrics, so only the words notice it changing.
@MainActor
final class LyricsBeat: ObservableObject {
    static let shared = LyricsBeat()
    /// (for words that don't follow a song)
    static let idle = LyricsBeat()
    @Published var line = -1
    @Published var frac = 0.0
    /// (卡拉 OK) the line coming up 0.3 seconds early: it's in place, at full size, before its first word is sung, so
    /// that word has time to grow
    @Published var lead = -1
    static let leadTime = 0.3
}

/// the song's lyrics for the 歌詞 window: each time the station says a new song is playing, its lyrics are looked up
@MainActor
final class LyricsBridge: ObservableObject {
    static let shared = LyricsBridge()
    /// 換歌的時候自己找歌詞: on by default
    static let autoKey = "lyricsAuto"
    /// 歌詞: the readings beside (or under) the 漢字, on or off (off: only the 漢字, lighter on memory)
    static let readingsKey = "lyricsReadings"
    /// the lyrics shown in the 歌詞 window (its own text: 轉換's is left alone)
    static let textKey = "lyricsText"
    /// a new song's lyrics (台語's 轉換 keeps its text itself, so it's told)
    static let changed = Notification.Name("ffLyricsChanged")
    /// the line being sung, for the lyrics bar shown over the rest of the app
    static let barKey = "lyricsBarText"
    /// the bar's two places for a line: the one being sung, and the next one made ready under it (so a new line
    /// flows up already drawn, instead of popping in)
    static let barKeys = [barKey, "lyricsBarText2"]
    /// which of the two is the line being sung
    @Published private(set) var barSlot = 0
    /// 歌詞條: the line being sung shown over the other pages too, on by default
    static let floatKey = "lyricsFloat"
    /// the lyrics shown this much ahead of the song (seconds): there's always a little delay before they're drawn
    static let early = 0.25
    /// the colours' glow in the lyrics (the page and the bar), apart from the rest of the app; on by default
    static let glowKey = "lyricsGlow"
    /// the word being sung also brighter; off by default
    static let brightKey = "lyricsBright"
    /// 歌詞條: the word being sung lights up (the rest of the line dimmer), as 卡拉 OK's 發光, instead of growing; on by default
    static let barLightKey = "lyricsBarLight"
    /// 歌詞頁: the word being sung lights up (every language) instead of growing; off by default
    static let pageLightKey = "lyricsPageLight"

    // ── following the song (timed lyrics): the song started when the station said so (or when it was chosen),
    // and the lines come at their times from then on; 對時 moves them earlier or later ──
    /// each time a line starts: (seconds into the song, the line's number among those with words, -1: none)
    /// (marks: the line's own word times, as (how far into its letters 0…1, seconds), when it was given them)
    private var cues: [(t: Double, line: Int, marks: [(f: Double, t: Double)])] = []
    /// the lines with words (as shown)
    private(set) var lineTexts: [String] = []
    /// when the song started
    private var started: Date?
    /// when the station said a new song was playing
    private var changedAt: Date?
    private var beatTimer: Timer?
    /// 找歌來聽: the player's own time (seconds into the song), instead of the time since the station said so
    var clock: (@MainActor () -> Double?)?
    /// 找歌來聽 (the whole song): 跳到 a line moves the song itself there
    var seeker: (@MainActor (Double) -> Void)?
    /// seconds into the song now (with 對時)
    private var songPos: Double? {
        guard let s = started else { return nil }
        let base = clock.map { $0() ?? 0 } ?? Date().timeIntervalSince(s)
        return base + offset
    }
    /// seconds into the song the lyrics are at now (with 對時), for 卡拉 OK's microphones
    var position: Double? { songPos }
    /// 對時: seconds the lyrics are moved (+: sooner)
    @Published private(set) var offset: Double = 0
    /// the lyrics follow the song (it has a timed version)
    @Published private(set) var timed = false
    /// the line after the one being sung (for the bar)
    @Published private(set) var nextLine = ""
    /// the bar closed for this song
    @Published var barHiddenFor: Int?
    /// 卡拉 OK open: the lyrics bar stays away
    @Published var karaoke = false
    /// something is open over the app's pages (a game, 設定…): the bar shows even on 轉換 → 歌詞
    @Published private(set) var appCovered = false

    /// 對時: the lyrics sooner (+) or later (−)
    func nudge(_ s: Double) { offset = ((offset + s) * 100).rounded() / 100; tick() }
    func resetOffset() { offset = 0; tick() }

    /// when a line is first sung (seconds into the song), for the list of lines
    func lineTime(_ n: Int) -> Double? { cues.first(where: { $0.line == n })?.t }

    /// to this line: 對時 moved so it's being sung now (a line sung more than once: the time nearest to now)
    func jump(toLine n: Int) {
        guard timed, let s = started, let pos = songPos else { return }
        guard let c = cues.filter({ $0.line == n }).min(by: { abs($0.t - pos) < abs($1.t - pos) }) else { return }
        if let seek = seeker { seek(c.t - offset + 0.05); tick(); return }
        let base = clock.map { $0() ?? 0 } ?? Date().timeIntervalSince(s)
        offset = ((c.t + 0.02 - base) * 100).rounded(.up) / 100
        tick()
    }

    /// the line before (−1) or after (+1) the one being sung
    func skipLine(_ d: Int) {
        guard timed, !lineTexts.isEmpty, let pos = songPos else { return }
        let cur = LyricsBeat.shared.line
        var target: Int
        if cur >= 0 { target = cur + d }
        else if d < 0 { target = cues.last(where: { $0.t <= pos && $0.line >= 0 })?.line ?? 0 }
        else { target = cues.first(where: { $0.t > pos && $0.line >= 0 })?.line ?? (lineTexts.count - 1) }
        target = min(max(target, 0), lineTexts.count - 1)
        jump(toLine: target)
    }

    private func follow(_ h: LyricHit, text: String, from start: Date) {
        beatTimer?.invalidate(); beatTimer = nil
        cues = []; lineTexts = text.components(separatedBy: "\n"); started = start; offset = 0
        if let rows = h.timedRows {
            var n = 0
            for row in rows {
                let line = row.text.isEmpty ? -1 : n
                if !row.text.isEmpty { n += 1 }
                // (word times: only for a line sung once)
                let letters = Double(row.text.filter { $0.isLetter || $0.isNumber }.count)
                let marks = row.times.count == 1 && row.marks.count >= 2 && letters > 0
                    ? row.marks.map { (f: min(1, Double($0.at) / letters), t: $0.t) } : []
                for t in row.times { cues.append((t, line, marks)) }
            }
            cues.sort { $0.t < $1.t }
        }
        timed = !cues.isEmpty
        // (歌詞通知: the last song's lines taken back; the new one's given at the next tick)
        LyricsNotify.shared.clear()
        LyricsBeat.shared.line = -1; LyricsBeat.shared.frac = 0; LyricsBeat.shared.lead = -1
        nextLine = ""
        for k in Self.barKeys { UserDefaults.standard.set("", forKey: k) }
        if timed {
            let t = Timer(timeInterval: 0.08, repeats: true) { _ in Task { @MainActor in LyricsBridge.shared.tick() } }
            RunLoop.main.add(t, forMode: .common)
            beatTimer = t
        }
    }

    /// 跳跳球: the line and the place in its letters (0…1) `lead` seconds from now
    func placeAhead(_ lead: Double) -> (line: Int, frac: Double)? {
        guard timed, let pos = songPos else { return nil }
        let p = placeAt(pos + lead)
        return (p.line, p.frac)
    }

    /// the cue, the line and the place in its letters at a time in the song
    private func placeAt(_ pos: Double) -> (k: Int, line: Int, frac: Double) {
        var lo = 0, hi = cues.count - 1, k = -1
        while lo <= hi { let m = (lo + hi) / 2; if cues[m].t <= pos { k = m; lo = m + 1 } else { hi = m - 1 } }
        let line = k >= 0 ? cues[k].line : -1
        var frac = 0.0
        if k >= 0 {
            let t0 = cues[k].t, t1 = k + 1 < cues.count ? cues[k + 1].t : t0 + 5
            let mk = cues[k].marks
            if mk.isEmpty {
                frac = min(1, max(0, (pos - t0) / max(0.5, t1 - t0)))
            } else {
                let pts = [(f: 0.0, t: t0)] + mk.filter { $0.f > 0 } + [(f: 1.0, t: max(t1, (mk.last?.t ?? t0) + 0.1))]
                frac = 1
                for j in 1..<pts.count where pos < pts[j].t {
                    let a = pts[j - 1], b = pts[j]
                    frac = a.f + (b.f - a.f) * min(1, max(0, (pos - a.t) / max(0.01, b.t - a.t)))
                    break
                }
            }
        }
        return (k, line, frac)
    }

    /// (every few hundredths of a second: the line and the place in it)
    private func tick() {
        // (動態島的歌詞: the app seen awake, for 設定)
        if LyricsIsland.on { LyricsIsland.shared.heartbeat(songPos) }
        // (歌詞對時 open: the lyrics behind it don't follow the song meanwhile; less to draw, less heat)
        guard timed, !SongPlayer.shared.editing, let raw = songPos else { return }
        // (every timed song a quarter of a second early: the words came a little late, after the sound)
        let pos = raw + Self.early
        // (歌詞通知: the lines handed to iOS ahead, checked against the song)
        if LyricsNotify.on { LyricsNotify.shared.check(pos: pos, cues: cues, texts: lineTexts, song: song) }
        var lo = 0, hi = cues.count - 1, k = -1
        while lo <= hi { let m = (lo + hi) / 2; if cues[m].t <= pos { k = m; lo = m + 1 } else { hi = m - 1 } }
        let line = k >= 0 ? cues[k].line : -1
        // (卡拉 OK's line, 0.3 seconds ahead: the next line's cue when it's that close, else this one)
        var lead = line
        if k + 1 < cues.count, cues[k + 1].t - pos <= LyricsBeat.leadTime, cues[k + 1].line >= 0 { lead = cues[k + 1].line }
        if LyricsBeat.shared.lead != lead { LyricsBeat.shared.lead = lead }
        var frac = 0.0
        if k >= 0 {
            let t0 = cues[k].t, t1 = k + 1 < cues.count ? cues[k + 1].t : t0 + 5
            let mk = cues[k].marks
            if mk.isEmpty {
                frac = min(1, max(0, (pos - t0) / max(0.5, t1 - t0)))
            } else {
                // (the line's own word times: the place in its letters goes faster where the words were sung faster)
                let pts = [(f: 0.0, t: t0)] + mk.filter { $0.f > 0 } + [(f: 1.0, t: max(t1, (mk.last?.t ?? t0) + 0.1))]
                frac = 1
                for j in 1..<pts.count where pos < pts[j].t {
                    let a = pts[j - 1], b = pts[j]
                    frac = a.f + (b.f - a.f) * min(1, max(0, (pos - a.t) / max(0.01, b.t - a.t)))
                    break
                }
            }
        }
        let q = (frac * 30).rounded(.down) / 30
        let beat = LyricsBeat.shared
        if beat.line != line {
            beat.line = line
            let text = line >= 0 && line < lineTexts.count ? lineTexts[line] : ""
            var next = ""
            var j = k + 1
            while j < cues.count { if cues[j].line >= 0 && cues[j].line != line { next = lineTexts.indices.contains(cues[j].line) ? lineTexts[cues[j].line] : ""; break }; j += 1 }
            // (the bar: the line made ready below comes up; the one going up is given the line after, once it's gone)
            let now = 1 - barSlot
            if UserDefaults.standard.string(forKey: Self.barKeys[now]) != text { UserDefaults.standard.set(text, forKey: Self.barKeys[now]) }
            barSlot = now
            nextLine = next
            NotificationCenter.default.post(name: Self.changed, object: nil)
            // (動態島的歌詞: the new line)
            if LyricsIsland.on { LyricsIsland.shared.line(text, next: next, song: song) }
            let other = Self.barKeys[1 - now]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.barSlot == now else { return }
                UserDefaults.standard.set(next, forKey: other)
                NotificationCenter.default.post(name: Self.changed, object: nil)
            }
        }
        // (卡拉 OK open: it follows only the line, so the words behind it don't swell: the lyrics page under it isn't
        // redrawn a dozen times a second)
        if !karaoke, beat.frac != q { beat.frac = q }
        let covered = LyricsOverlay.appCovered
        if covered != appCovered { appCovered = covered }
    }

    /// the song shown
    @Published private(set) var song: LyricHit?
    /// 找別的歌詞 opened from the lyrics bar (shown from the bar's own window, over everything)
    @Published var picking = false
    /// (bumped with each new song: the window draws its words again)
    @Published private(set) var version = 0
    /// looking up the song the station started playing
    @Published private(set) var looking = false
    /// what the station said was playing, when no lyrics were found for it
    @Published private(set) var notFound: String?
    /// what the station said was playing when these lyrics were found for it (nil: chosen by hand)
    private(set) var songFor: String?
    /// the lyrics as 簡體 (normally 繁體 like the app)
    @Published var keepSimplified = false { didSet { if let s = song { put(s) } } }

    private var job: Task<Void, Never>?
    private var lastPlaying: String?
    private var bag = Set<AnyCancellable>()

    private init() {
        RadioPlayer.shared.$nowPlaying
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] p in self?.stationSays(p) }
            .store(in: &bag)
        // (another language chosen: 繁體 or not depends on it)
        Store.shared.$lang
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in if let s = self?.song { self?.put(s) } }
            .store(in: &bag)
    }

    private func stationSays(_ p: String?) {
        guard let p, p != lastPlaying, UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true,
              RadioPlayer.shared.isOn else { return }
        lastPlaying = p
        changedAt = Date()
        job?.cancel()
        looking = true
        job = Task {
            let found = await LyricsSource.find(p)
            guard !Task.isCancelled else { return }
            looking = false
            if let first = found.first { put(first, from: changedAt); songFor = p } else { notFound = p }
        }
    }

    /// a saved song's lyrics (我的歌)
    func lookUp(_ q: String) {
        job?.cancel()
        looking = true
        job = Task {
            let found = await LyricsSource.find(q)
            guard !Task.isCancelled else { return }
            looking = false
            if let first = found.first { put(first) } else { song = nil; notFound = q }
        }
    }

    /// 找歌來聽: a song started; its lyrics are being looked for (the old ones go)
    func waitFor(_ q: String) {
        job?.cancel()
        beatTimer?.invalidate(); beatTimer = nil
        timed = false; cues = []; nextLine = ""
        LyricsBeat.shared.line = -1; LyricsBeat.shared.frac = 0; LyricsBeat.shared.lead = -1
        for k in Self.barKeys { UserDefaults.standard.set("", forKey: k) }
        song = nil
        notFound = nil
        looking = true
    }

    /// 找歌來聽: no lyrics found for the song
    func noneFound(_ q: String) {
        looking = false
        song = nil
        notFound = q
    }

    /// this song in the window (in the app's characters: 繁體, unless 簡體 is chosen)
    /// (from: when the song started: when the station said so; else now, when it's chosen by hand)
    func put(_ h: LyricHit, from: Date? = nil) {
        guard let text = h.text else { return }
        let simp = UserDefaults.standard.bool(forKey: Simp.key)
        var t = text
        // (華語, 粵語, 客語 only: 台語 writes some words with characters that look simplified, and keeps them)
        if (1...3).contains(Lang.current), !simp, !keepSimplified, let trad = LyricsSource.traditional(text) { t = trad }
        UserDefaults.standard.set(t, forKey: Self.textKey)
        // (the same song again, 簡 ⇄ 繁: it goes on where it was)
        if song?.id != h.id || started == nil { follow(h, text: t, from: from ?? Date()) }
        else { let keep = offset; let st = started ?? Date(); follow(h, text: t, from: st); offset = keep }
        if song?.id != h.id { songFor = nil }
        song = h
        notFound = nil
        looking = false
        version += 1
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// 歌詞, the whole page: in the 電台與音樂 window (opened if it isn't), over the radios. (It was 轉換's third tab.)
    @Published var pageOpen = false
    /// (iPad, Mac: 歌詞 takes the whole screen; iPhone: a page of the 電台與音樂 window)
    static let fullPage = UIDevice.current.userInterfaceIdiom != .phone
    static func showInConvert() {
        if !fullPage { RadioPlayer.shared.sheetOpen = true }
        shared.pageOpen = true
    }

    /// Apple Music's page (the 歌單, 找歌) in the 電台與音樂 window: the lyrics page closed first if it's open
    @Published var musicOpen = false
    static func showMusic() {
        // (the lyrics straight over the app: closed first, then the window opened)
        if fullPage && shared.pageOpen && !RadioPlayer.shared.sheetOpen {
            shared.pageOpen = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showMusic() }
            return
        }
        let wait = !RadioPlayer.shared.sheetOpen || shared.pageOpen
        RadioPlayer.shared.sheetOpen = true
        shared.pageOpen = false
        if wait {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { shared.musicOpen = true }
        } else {
            shared.musicOpen = true
        }
    }

    /// the lyrics are simplified characters the app shows as 繁體
    var canSwitchScript: Bool {
        guard let t = song?.text, (1...3).contains(Lang.current), !UserDefaults.standard.bool(forKey: Simp.key) else { return false }
        return LyricsSource.traditional(t) != nil
    }
}

/// 轉換 → 歌詞: the song's words, read only, the whole page: the 漢字 (in tone colours when they're on) on the left,
/// the chosen spelling on the right; tap a word for its meaning, to save it or add it to 不熟
struct LyricsWindow: View {
    /// (轉換's 歌詞 section: the page's own top bar has the spelling menu)
    var inConvert = false
    @ObservedObject private var songLangs = SongLanguage.shared
    @ObservedObject private var lyrics = LyricsBridge.shared
    @ObservedObject private var english = LyricsEnglish.shared
    @AppStorage(LyricsEnglish.onKey) private var englishOn = false
    @AppStorage(LyricsEnglish.langKey) private var transLang = "English"
    @ObservedObject private var songs = SongPlayer.shared
    @ObservedObject private var radio = RadioPlayer.shared
    @EnvironmentObject var store: Store
    @State private var picking = false
    @State private var lineList = false
    /// (how tall the controls over the lyrics are: the words start under them)
    @State private var headerHeight: CGFloat = 110
    @Environment(\.horizontalSizeClass) private var hSize
    /// (iPhone: which bar shows above the lyrics, 對時 or the tools)
    @AppStorage("lyricsBarPage") private var barPage = 0
    /// 自己的歌詞 opened from the tools: the editor, over the whole app
    @State private var editorSong: SongHit?
    @State private var karaokeOpen = false
    @AppStorage(LyricsBridge.readingsKey) private var readings = true
    @AppStorage(LyricsBridge.glowKey) private var lyricsGlow = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// (a keyboard: the keys come to the lyrics)
    @FocusState private var keys: Bool

    /// space: play / pause; ← →: 5 seconds back or on (the song playing: 找歌來聽's, else YouTube's)
    private func lyricsKey(_ k: KeyPress) -> KeyPress.Result {
        let yt = YtPlayer.shared
        let useYt = !songs.active && yt.following
        guard songs.active || useYt else { return .ignored }
        switch k.key {
        case .space: if useYt { yt.togglePause() } else { songs.togglePause() }; return .handled
        case .leftArrow, .rightArrow:
            let d: Double = k.key == .leftArrow ? -5 : 5
            if useYt { yt.seek(yt.position + d) } else { songs.seek(max(0, (songs.position ?? 0) + d)) }
            return .handled
        default: return .ignored
        }
    }

    var body: some View {
        VStack(spacing: 0) {
        SongPlayerBar()
        Group {
            if let h = lyrics.song {
                // (the controls float over the lyrics: the words scroll on under them, seen through the glass)
                ZStack(alignment: .top) {
                    // a new song: the old words burst into sparkles of their colours, the new ones fade in
                    ZStack {
                        words.id("\(lyrics.version)-\(store.lang)")
                            .environment(\.noToneGlow, !lyricsGlow)
                            // (英文翻譯 on: each line's English under it)
                            .environment(\.lyricsEnglish, englishOn ? english.lines(h, lang: LyricsEnglish.lang) : nil)
                            .transition(LyricsDissolve.transition(reduceMotion))
                    }
                    .frame(maxHeight: .infinity)
                    .contentMargins(.top, headerHeight, for: .scrollContent)
                    .animation(.linear(duration: LyricsDissolve.length), value: lyrics.version)
                    VStack(spacing: 4) {
                        header(h)
                        LyricsEnglishRow(song: h)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                }
                // (a keyboard, iPad and Mac: space plays or pauses the song (Apple Music or YouTube), ← → back or on 5 s)
                .focusable()
                .focusEffectDisabled()
                .focused($keys)
                .onKeyPress(phases: .down) { k in lyricsKey(k) }
                .onAppear { keys = true }
            } else if lyrics.looking {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(tr("找歌詞…")).ffFont(.footnote).foregroundStyle(T.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LyricsPage(embedded: true)
            }
        }
        .frame(maxHeight: .infinity)
        }
        .appBackground()
        .modifier(LyricsBar(on: !inConvert))
        .sheet(isPresented: $lineList) {
            NavigationStack { LyricsLineList() }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .fullScreenCover(isPresented: $karaokeOpen) {
            KaraokeView()
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .fullScreenCover(item: $editorSong) { song in
            LyricsEditor(song: song)
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .sheet(isPresented: $picking) {
            NavigationStack { LyricsPage(inSheet: true) }
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
    }

    /// the song (only when 音樂's player isn't showing it above), the lyrics' tools on glass, 對時 under them
    @ViewBuilder private func header(_ h: LyricHit) -> some View {
        if hSize == .regular {
            // (iPad, Mac: 對時 and the tools side by side)
            HStack(spacing: 12) {
                if lyrics.timed { LyricsNudge() }
                toolsRow(h, wide: true).layoutPriority(1)
            }
            .padding(.horizontal).padding(.vertical, 8)
        } else {
            // (iPhone: one bar at a time, swiped sideways: 對時 (timed lyrics), the song's name (when 音樂's player
            // isn't showing it above), the tools; a dot for each under them. The name and the tools apart: side by
            // side, the name took the room and the tools weren't seen)
            // (always the same three pages: a TabView whose pages come and go as songs change (YouTube → Apple Music:
            // the name's page went) froze the app)
            let pages = [0, 1, 2]
            VStack(spacing: 5) {
                TabView(selection: $barPage) {
                    ForEach(pages, id: \.self) { i in
                        Group {
                            if i == 0 {
                                if lyrics.timed { LyricsNudge() }
                                else { Text(tr("歌詞沒有時間資訊")).ffFont(.caption).foregroundStyle(T.muted).frame(maxWidth: .infinity) }
                            }
                            else if i == 1 { songName(h) }
                            else { toolsOnly(h) }
                        }
                        .padding(.horizontal).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 46)
                .onAppear { if !pages.contains(barPage) { barPage = 2 } }
                if pages.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(pages, id: \.self) { i in
                            Circle().fill(i == barPage ? T.btnInk : T.muted.opacity(0.45)).frame(width: 6, height: 6)
                                .onTapGesture { withAnimation { barPage = i } }
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 6)
        }
    }

    /// (iPhone) the song's name and singer, a bar of its own
    private func songName(_ h: LyricHit) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(h.trackName).ffFont(.subheadline, .semibold).lineLimit(1)
            Text(h.artistName).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// (iPhone) the tools, a bar of their own (scrolled sideways when they don't all fit)
    private func toolsOnly(_ h: LyricHit) -> some View {
        ViewThatFits(in: .horizontal) {
            tools(h)
            ScrollView(.horizontal, showsIndicators: false) { tools(h) }
        }
        .frame(maxWidth: .infinity)
    }

    /// the song (only when 音樂's player isn't showing it above) and the tools
    private func toolsRow(_ h: LyricHit, wide: Bool) -> some View {
        HStack(spacing: 10) {
            if !songs.active {
                VStack(alignment: .leading, spacing: 1) {
                    Text(h.trackName).ffFont(.subheadline, .semibold).lineLimit(1)
                    Text(h.artistName).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
                }
                // (a long name gives way: cut short with …, the tools always all in reach)
                .frame(minWidth: 60, alignment: .leading)
                Spacer(minLength: 4)
            }
            ViewThatFits(in: .horizontal) {
                tools(h)
                ScrollView(.horizontal, showsIndicators: false) { tools(h) }
            }
            .frame(maxWidth: songs.active && !wide ? .infinity : nil, alignment: songs.active && !wide ? .center : .trailing)
            .layoutPriority(1)
        }
    }

    /// 繁／簡, 讀音, 光暈, 自己的歌詞, 跳到哪一行, 存這首歌, 分享 (LRC 檔), 找別的歌詞: small round buttons on one strip of glass
    private func tools(_ h: LyricHit) -> some View {
        HStack(spacing: 2) {
            // (找別的歌詞 first: always in reach, not scrolled away at the end)
            Button { picking = true } label: { Image(systemName: "text.magnifyingglass").toolCircle() }.tip("其他歌詞")
                .buttonStyle(.fangPlain)
                .accessibilityLabel(tr("其他歌詞"))
            if lyrics.canSwitchScript {
                Button { lyrics.keepSimplified.toggle() } label: {
                    Text(lyrics.keepSimplified ? "簡" : "繁").ffFont(.subheadline, .bold).toolCircle()
                }.tip("簡體或繁體")
                .buttonStyle(.fangPlain)
                .accessibilityLabel(tr("簡體或繁體"))
            }
            // (the readings side: off makes a long song lighter on memory; 瑞典語 has none)
            if !(store.isSv && !store.isEn) {
            Button { readings.toggle() } label: {
                Text(tr("讀音")).ffFont(.caption, .semibold).opacity(readings ? 1 : 0.4)
                    .padding(.horizontal, 8).frame(minHeight: 34).contentShape(Rectangle())
            }.tip("隱藏讀音")
            .buttonStyle(.fangPlain)
            .accessibilityLabel(readings ? tr("隱藏讀音") : tr("顯示讀音"))
            }
            LyricsGlowToggle(circle: true).buttonStyle(.fangPlain)
            // (歌的語言: the lyrics read in the language the song is sung in)
            SongLanguageMenu(song: h)
            // (英文翻譯: the AI's English under each line)
            LyricsEnglishMenu(song: h)
            // (the song playing in 音樂: lyrics of your own, or these timed again)
            LyricsEditButton(plain: true) { editorSong = $0 }
            if lyrics.timed {
                Button { lineList = true } label: { Image(systemName: "list.number").toolCircle() }.tip("跳到哪一行")
                    .buttonStyle(.fangPlain)
                    .accessibilityLabel(tr("跳到哪一行"))
                // 卡拉 OK: the whole screen the lyrics, line by line
                Button { karaokeOpen = true } label: { Image(systemName: "music.mic").toolCircle() }.tip("卡拉 OK")
                    .buttonStyle(.fangPlain)
                    .accessibilityLabel(tr("卡拉 OK"))
            }
            // (速度: the song's, Apple Music's or YouTube's)
            if songs.active || YtPlayer.shared.following { SongSpeedMenu() }
            SaveSongButton(size: 16, song: h).toolCircle()
            // (分享: 打開 LRC 檔, 分享 LRC 檔)
            LyricsFileMenu(hit: h)
        }
        .foregroundStyle(T.btnInk)
        .padding(.horizontal, 6)
        .liquidGlass(Capsule())
    }

    /// the language's 轉換, in its 歌詞 form (no typing); a song tagged with another language: in that one
    @ViewBuilder private var words: some View {
        if !SongLanguage.shared.marks(lyrics.song).isEmpty {
            // (lines in other languages marked: each part read in its own)
            MixedLyricsPane()
        } else if SongLanguage.shared.lang(lyrics.song, store) != store.lang {
            // (the song's language: set by hand, or (自動) the one its words look like)
            LyricsLangPane(textKey: LyricsBridge.textKey)
        } else if store.isSv {
            ZhGate { z in SvConvertPane(dict: z, textKey: LyricsBridge.textKey, lyrics: true) }
        } else if store.isZh {
            ZhGate { z in ZhConvertPane(dict: z, textKey: LyricsBridge.textKey, lyrics: true) }
        } else {
            DictGate { d in ConvertPane(dict: d, textKey: LyricsBridge.textKey, lyrics: true) }
        }
    }
}

/// 找歌詞: search (filled in with what the station is playing); the song chosen is shown in the 歌詞 window
struct LyricsPage: View {
    var inSheet = false
    /// (inside the 歌詞 window, before there's a song)
    var embedded = false
    @ObservedObject private var radio = RadioPlayer.shared
    @ObservedObject private var lyrics = LyricsBridge.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LyricsBridge.autoKey) private var auto = true
    @AppStorage(LyricsBridge.floatKey) private var float = true
    @AppStorage(LyricsBridge.brightKey) private var bright = false
    @AppStorage(LyricsBridge.barLightKey) private var barLight = true
    @AppStorage(LyricsBridge.pageLightKey) private var pageLight = false
    @State private var query = ""
    @State private var hits: [LyricHit] = []
    @State private var busy = false
    @State private var searched = false
    @State private var failed = false
    @State private var job: Task<Void, Never>?
    @State private var songSearch = false
    @State private var ownPick = false
    @AppStorage(YtPlayer.lyricsSourceKey) private var ytSource = 0
    @ObservedObject private var yt = YtPlayer.shared
    /// 用這部影片的字幕: working, or the video had none
    @State private var subsBusy = false
    @State private var subsNone = false

    var body: some View {
        List {
            Section {
                Button { songSearch = true } label: {
                    Label(tr("搜尋 Apple Music"), systemImage: "play.circle")
                }.tip("搜尋 Apple Music")
                LyricsEditButton(label: true)
                // (your own lyrics, and the 歌詞 folder's files: for the song playing, a YouTube video's too)
                Button { ownPick = true } label: {
                    Label(tr("選自己的歌詞"), systemImage: "folder")
                }.tip("選自己的歌詞")
            } footer: {
                Text(tr("播放一首歌")).ffFont(.footnote)
            }
            // YouTube: the lyrics database or the video's own subtitles
            Section {
                Picker(tr("YouTube 歌詞來源"), selection: $ytSource) {
                    Text(tr("歌詞資料庫")).tag(0)
                    Text(tr("影片的字幕")).tag(1)
                }.tip("YouTube 歌詞來源")
                if yt.now != nil {
                    Button {
                        subsBusy = true; subsNone = false
                        Task {
                            let ok = await YtPlayer.shared.useSubtitles()
                            subsBusy = false
                            if ok { if inSheet { dismiss() } } else { subsNone = true }
                        }
                    } label: {
                        HStack {
                            Label(tr("使用影片字幕"), systemImage: "captions.bubble")
                            Spacer()
                            if subsBusy { ProgressView() }
                        }
                    }.tip("使用影片字幕")
                    .disabled(subsBusy)
                    if subsNone { Text(tr("影片沒有字幕")).ffFont(.footnote).foregroundStyle(T.muted) }
                }
            } footer: {
                Text(tr("找不到時改用另一來源")).ffFont(.footnote)
            }
            Section {
                HStack {
                    TextField(tr("歌名或歌手"), text: $query)
                        .submitLabel(.search)
                        .onSubmit { run() }
                    if busy { ProgressView() } else {
                        Button { run() } label: { Image(systemName: "magnifyingglass") }.tip("#搜尋")
                            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if let p = radio.nowPlaying, p != query {
                    Button { query = p; run() } label: {
                        Label(tr("電台播放中：\(p)"), systemImage: "dot.radiowaves.left.and.right").lineLimit(2)
                    }.tip("電台播放中：{0}")
                }
                Toggle(tr("自動搜尋歌詞"), isOn: $auto).tip("自動搜尋歌詞")
                Picker(tr("歌詞頁目前的詞"), selection: $pageLight) {
                    Text(tr("變大")).tag(false)
                    Text(tr("發光")).tag(true)
                }.tip("歌詞頁目前的詞")
                Toggle(tr("顯示歌詞條"), isOn: $float).tip("顯示歌詞條")
                if float {
                    Picker(tr("歌詞條目前的詞"), selection: $barLight) {
                        Text(tr("變大")).tag(false)
                        Text(tr("發光")).tag(true)
                    }.tip("歌詞條目前的詞")
                }
                // (only for words that grow: 發光 is bright already)
                if !pageLight || (float && !barLight) { Toggle(tr("目前的詞變亮"), isOn: $bright).tip("目前的詞變亮") }
            } footer: {
                HelpNote(tr("電台有送歌名的話會自己找。沒有的話可以自己打歌名（控制中心的「音樂辨識」可以聽出手機正在放的歌）。歌詞來自 LRCLIB（lrclib.net）。有時間的歌詞會跟著歌走，正在唱的詞會變大或發光；跟電台對不上的話，用「對時」的按鈕往前或往後調。"))
                    .ffFont(.footnote)
            }
            // 浮動歌詞: Picture in Picture, over the other apps
            LyricsPiPSection()
            if failed {
                Text(tr("無法連線 LRCLIB，請稍後再試")).foregroundStyle(T.muted)
            } else if searched && hits.isEmpty && !busy {
                Text(tr("找不到歌詞")).foregroundStyle(T.muted)
            }
            if !hits.isEmpty {
                Section {
                    ForEach(hits) { h in
                        Button { lyrics.put(h); YtPlayer.shared.remember(h); if inSheet { dismiss() } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.trackName).foregroundStyle(T.glyph).lineLimit(1)
                                    Text(detail(h)).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
                                }
                                Spacer()
                                if lyrics.song?.id == h.id { Image(systemName: "checkmark").foregroundStyle(T.btnInk) }
                            }
                        }.tip("#選這份歌詞")
                    }
                } footer: {
                    Text(tr("選擇一首歌")).ffFont(.footnote)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .modifier(LyricsTitle(title: embedded ? nil : tr("找歌詞")))
        .sheet(isPresented: $songSearch) {
            NavigationStack { SongSearchView() }
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .sheet(isPresented: $ownPick) {
            NavigationStack {
                LyricsFolderPicker { h in
                    lyrics.put(h)
                    // (a YouTube video: these lyrics for its song from now on)
                    YtPlayer.shared.remember(h)
                    if inSheet { dismiss() }
                }
            }
            .environmentObject(Store.shared)
            .preferredColorScheme(AppTheme.scheme)
            .tint(AppTint.accent)
        }
        .toolbar {
            if inSheet { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .onAppear {
            if hits.isEmpty {
                var yt: String?
                if let n = YtPlayer.shared.now { yt = YtPlayer.queries(n.title, n.artist, false).first ?? n.title }
                query = lyrics.song.map { $0.artistName + " " + $0.trackName } ?? radio.nowPlaying ?? lyrics.notFound ?? yt ?? ""
                if !query.isEmpty { run() }
            }
        }
    }

    private func detail(_ h: LyricHit) -> String {
        var p = [h.artistName]
        if let a = h.albumName, !a.isEmpty, a != h.trackName { p.append(a) }
        if let d = h.duration, d > 0 { p.append(String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)) }
        return p.joined(separator: " · ")
    }

    private func run() {
        job?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        busy = true; failed = false
        job = Task {
            var found: [LyricHit] = []
            var reached = true
            do { found = try await LyricsSource.search(q).filter { !$0.instrumental && $0.text != nil } } catch { reached = false }
            if reached && found.isEmpty { found = await LyricsSource.find(q) }
            if Task.isCancelled { return }
            hits = found
            failed = !reached
            searched = true
            busy = false
        }
    }
}

// MARK: - 我的歌: songs heard on the radio, kept to find again later

struct SavedSong: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var title: String
    var artist: String
    /// the station it was heard on
    var station: String?
    var lang: Int
    var date = Date()

    /// "周杰倫 晴天": to search with
    var query: String { [artist, title].filter { !$0.isEmpty }.joined(separator: " ") }
}

@MainActor
final class SongList: ObservableObject {
    static let shared = SongList()
    private let key = "savedSongs"
    private let goneKey = "savedSongsGone"
    @Published private(set) var songs: [SavedSong] = []
    /// the ones taken out (its name → when), so they stay out on the other devices
    private var gone: [String: Double] = [:]

    private init() {
        if let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode([SavedSong].self, from: d) { songs = s }
        gone = UserDefaults.standard.dictionary(forKey: goneKey) as? [String: Double] ?? [:]
    }
    private func write() {
        if let d = try? JSONEncoder().encode(songs) { UserDefaults.standard.set(d, forKey: key) }
        UserDefaults.standard.set(gone, forKey: goneKey)
    }
    /// (and into the backup folder)
    private func save() { write(); Store.shared.syncSoon() }

    // MARK: the backup (its "songs")

    private static func name(_ title: String, _ artist: String) -> String { title.lowercased() + "\u{1}" + artist.lowercased() }

    func syncObject() -> [String: Any] {
        let list = songs.map { s -> [String: Any] in
            var o: [String: Any] = ["title": s.title, "artist": s.artist, "lang": s.lang, "date": s.date.timeIntervalSince1970]
            if let st = s.station { o["station"] = st }
            return o
        }
        return ["songs": list, "gone": gone]
    }

    /// another device's (or an older backup's) put together with these: a song saved or taken out last wins
    func merge(_ any: Any?) {
        guard let o = any as? [String: Any] else { return }
        var list = songs, out = gone
        for (k, t) in o["gone"] as? [String: Double] ?? [:] where t > (out[k] ?? 0) { out[k] = t }
        for x in o["songs"] as? [[String: Any]] ?? [] {
            guard let title = x["title"] as? String, let t = x["date"] as? Double else { continue }
            let artist = x["artist"] as? String ?? ""
            let k = Self.name(title, artist)
            if let i = list.firstIndex(where: { Self.name($0.title, $0.artist) == k }) {
                if list[i].date.timeIntervalSince1970 < t { list[i].date = Date(timeIntervalSince1970: t) }
            } else {
                list.append(SavedSong(title: title, artist: artist, station: x["station"] as? String, lang: x["lang"] as? Int ?? 1,
                                      date: Date(timeIntervalSince1970: t)))
            }
        }
        list.removeAll { (out[Self.name($0.title, $0.artist)] ?? 0) > $0.date.timeIntervalSince1970 }
        list.sort { $0.date > $1.date }
        guard list != songs || out != gone else { return }
        songs = list; gone = out
        write()
    }

    /// the song playing now: the lyrics' names when they were found, else what the station says ("Artist - Title")
    static func current() -> (title: String, artist: String)? {
        let radio = RadioPlayer.shared
        if let h = LyricsBridge.shared.song, let p = radio.nowPlaying, LyricsBridge.shared.songFor == p {
            return (h.trackName, h.artistName)
        }
        guard let p = radio.nowPlaying?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else {
            if let h = LyricsBridge.shared.song { return (h.trackName, h.artistName) }
            return nil
        }
        for sep in [" - ", " – ", " — ", " / "] {
            if let r = p.range(of: sep) {
                let a = p[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                let t = p[r.upperBound...].trimmingCharacters(in: .whitespaces)
                if !a.isEmpty && !t.isEmpty { return (t, a) }
            }
        }
        return (p, "")
    }

    func has(_ title: String, _ artist: String) -> Bool {
        songs.contains { $0.title.lowercased() == title.lowercased() && $0.artist.lowercased() == artist.lowercased() }
    }

    /// the song (the one playing now, or the one given) in the list, or out of it again
    func toggle(_ given: (title: String, artist: String)? = nil) {
        guard let c = given ?? Self.current() else { return }
        if has(c.title, c.artist) {
            gone[Self.name(c.title, c.artist)] = Date().timeIntervalSince1970
            songs.removeAll { $0.title.lowercased() == c.title.lowercased() && $0.artist.lowercased() == c.artist.lowercased() }
        } else {
            let st = RadioPlayer.shared.current
            songs.insert(SavedSong(title: c.title, artist: c.artist, station: st?.name, lang: st?.lang ?? Lang.current), at: 0)
        }
        save()
    }



    func remove(_ s: SavedSong) {
        gone[Self.name(s.title, s.artist)] = Date().timeIntervalSince1970
        songs.removeAll { $0.id == s.id }
        save()
    }
}

/// ♡ for the song playing now: kept in 我的歌
struct SaveSongButton: View {
    @ObservedObject private var list = SongList.shared
    @ObservedObject private var radio = RadioPlayer.shared
    @ObservedObject private var lyrics = LyricsBridge.shared
    var size: CGFloat = 22
    /// the song whose lyrics are shown (nil: the one playing now)
    var song: LyricHit? = nil
    var body: some View {
        let target = song.map { (title: $0.trackName, artist: $0.artistName) } ?? SongList.current()
        let can = target != nil
        let saved = target.map { list.has($0.title, $0.artist) } ?? false
        Button { withAnimation(.snappy) { list.toggle(target) } } label: {
            Image(systemName: saved ? "bookmark.fill" : "bookmark")
                .font(.system(size: size))
                .foregroundStyle(saved ? T.btnInk : (can ? T.glyph : T.muted.opacity(0.5)))
        }.tip("從我的歌移除")
        .buttonStyle(.fangPlain)
        .disabled(!can)
        .accessibilityLabel(saved ? tr("從我的歌移除") : tr("加入我的歌"))
    }
}

/// 我的歌: the songs saved, newest first; tap one for its lyrics
struct SavedSongsView: View {
    @ObservedObject private var list = SongList.shared
    @Environment(\.openURL) private var openURL
    @State private var filter: Int? = nil
    @ObservedObject private var player = SongPlayer.shared
    /// the song being looked for in the catalogue
    @State private var finding: String?
    /// the songs the catalogue doesn't have (only their lyrics were shown)
    @State private var missing: Set<String> = []

    var body: some View {
        List {
            if list.songs.isEmpty {
                Text(tr("還沒有收藏的歌")).foregroundStyle(T.muted)
            } else {
                let langs = Array(Set(list.songs.map(\.lang))).sorted()
                if langs.count > 1 {
                    Picker(tr("語言"), selection: $filter) {
                        Text(tr("全部")).tag(Int?.none)
                        ForEach(langs, id: \.self) { Text(trs(Lang.names[min(max($0, 0), Lang.count - 1)])).tag(Int?.some($0)) }
                    }.tip("語言")
                }
                ForEach(list.songs.filter { filter == nil || $0.lang == filter }) { s in
                    Button { play(s) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).foregroundStyle(T.glyph).lineLimit(1)
                                Text(detail(s)).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if finding == s.id { ProgressView() }
                            else if missing.contains(s.id) {
                                Image(systemName: "text.alignleft").foregroundStyle(T.muted)
                                    .accessibilityLabel(tr("僅歌詞"))
                            } else {
                                Image(systemName: "play.circle").foregroundStyle(T.btnInk)
                            }
                        }
                    }.tip("僅歌詞")
                    .disabled(finding != nil)
                    .contextMenu {
                        Button { UIPasteboard.general.string = s.artist.isEmpty ? s.title : s.artist + " - " + s.title } label: {
                            Label(tr("複製歌名"), systemImage: "doc.on.doc")
                        }
                        Button { open("https://music.apple.com/search?term=", s) } label: { Label(tr("在 Apple Music 找"), systemImage: "music.note") }
                        Button { open("https://www.youtube.com/results?search_query=", s) } label: { Label(tr("在 YouTube 找"), systemImage: "play.rectangle") }
                        Button { LyricsBridge.shared.lookUp(s.query); LyricsBridge.showInConvert() } label: {
                            Label(tr("只看歌詞"), systemImage: "text.alignleft")
                        }
                        Button(role: .destructive) { list.remove(s) } label: { Label(tr("刪除"), systemImage: "trash") }
                    }
                    .swipeActions {
                        Button(role: .destructive) { list.remove(s) } label: { Label(tr("刪除"), systemImage: "trash") }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("我的歌"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !list.songs.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: list.songs.map { s in s.artist.isEmpty ? s.title : s.artist + " - " + s.title }.joined(separator: "\n")) {
                        Image(systemName: "square.and.arrow.up")
                    }.barTip("分享清單")
                    .accessibilityLabel(tr("分享清單"))
                }
            }
        }
    }

    /// the song from Apple's catalogue, playing, its lyrics following it; not there: only its lyrics, as before
    private func play(_ s: SavedSong) {
        finding = s.id
        Task {
            let hit = await player.find(title: s.title, artist: s.artist)
            finding = nil
            if let hit {
                player.play(hit)
            } else {
                missing.insert(s.id)
                LyricsBridge.shared.lookUp(s.query)
            }
            LyricsBridge.showInConvert()
        }
    }

    private func detail(_ s: SavedSong) -> String {
        var p: [String] = []
        if !s.artist.isEmpty { p.append(s.artist) }
        if let st = s.station { p.append(st) }
        p.append(s.date.formatted(date: .abbreviated, time: .omitted))
        return p.joined(separator: " · ")
    }

    private func open(_ base: String, _ s: SavedSong) {
        if let q = s.query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), let u = URL(string: base + q) { openURL(u) }
    }
}

/// the 歌詞 page's own title and spelling menu (not inside 轉換, whose top bar has them)
private struct LyricsBar: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content
                .navigationTitle(tr("歌詞"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { CompactReadingMenu().fixedSize() } }
        } else { content }
    }
}

private struct LyricsTitle: ViewModifier {
    let title: String?
    func body(content: Content) -> some View {
        if let title { content.navigationTitle(title).navigationBarTitleDisplayMode(.inline) } else { content }
    }
}

/// the 歌詞 page's two boxes: side by side (iPad, Mac), or the reading under the 漢字 (iPhone)
struct LyricsColumns<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        let layout = UIDevice.current.userInterfaceIdiom == .phone
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout { content }
    }
}

// MARK: - the old lyrics turning into sparkles

/// a song's words leaving: they fade and blur away while sparkles in their colours rise out of them
struct LyricsDissolve: ViewModifier, Animatable {
    /// 0: the words as they are … 1: gone
    var p: Double
    var animatableData: Double {
        get { p }
        set { p = newValue }
    }

    func body(content: Content) -> some View {
        content
            // (the words are gone in the first third; the sparkles stay on after them)
            .opacity(max(0, 1 - p * 3))
            .blur(radius: min(1, p * 3) * 9)
            .scaleEffect(1 + min(1, p * 3) * 0.03)
            .overlay {
                if p > 0.001 && p < 0.999 { SparkleDust(p: p).allowsHitTesting(false) }
            }
    }

    /// how long the sparkles last (seconds)
    static let length = 2.6

    /// leaving: sparkles; coming: fading in once the sparkles are mostly gone (Reduce Motion: only a fade)
    static func transition(_ reduce: Bool) -> AnyTransition {
        if reduce { return .opacity.animation(.easeInOut(duration: 0.35)) }
        return .asymmetric(
            insertion: .opacity.animation(.easeIn(duration: 0.9).delay(length * 0.55)),
            removal: .modifier(active: LyricsDissolve(p: 1), identity: LyricsDissolve(p: 0)).animation(.linear(duration: length)))
    }
}

/// the sparkles: scattered over the words, drifting up, twinkling, then gone
private struct SparkleDust: View {
    let p: Double
    @AppStorage(ToneColors.key) private var system = 0

    private struct Grain { let x, y, dx, dy, size, phase: Double; let color: Int; let star: Bool }
    /// (the same scattering every time: made once)
    private static let grains: [Grain] = {
        var g = SystemRandomNumberGenerator()
        return (0..<170).map { _ in
            Grain(x: Double.random(in: 0...1, using: &g), y: Double.random(in: 0...1, using: &g),
                  dx: Double.random(in: -0.06...0.06, using: &g), dy: Double.random(in: -0.22 ... -0.04, using: &g),
                  size: Double.random(in: 1.5...4.2, using: &g), phase: Double.random(in: 0...(2 * .pi), using: &g),
                  color: Int.random(in: 0..<64, using: &g), star: Double.random(in: 0...1, using: &g) < 0.3)
        }
    }()

    /// the words' colours: the tone colours when they're on, the text's own colours when not
    private var colors: [Color] { system != 0 ? StarField.colors : [T.glyph, T.btnInk, T.greenInk] }

    var body: some View {
        let cs = colors
        Canvas { ctx, size in
            // (in quickly while the words fade, bright for a while, then fading out as they rise)
            let alphaAll = min(1, p / 0.15) * min(1, (1 - p) / 0.45)
            guard alphaAll > 0.01 else { return }
            for g in Self.grains {
                let x = (g.x + g.dx * p) * size.width
                let y = (g.y + g.dy * p) * size.height
                let tw = 0.55 + 0.45 * sin(g.phase + p * 26)
                let a = alphaAll * tw
                let c = cs[g.color % cs.count]
                let r = g.size * (1.15 - 0.45 * p)
                // a soft halo, then the grain itself
                ctx.fill(Path(ellipseIn: CGRect(x: x - r * 2.2, y: y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                         with: .color(c.opacity(a * 0.22)))
                if g.star {
                    var s = Path()
                    let l = r * 2.4, w = r * 0.5
                    s.move(to: CGPoint(x: x, y: y - l))
                    s.addQuadCurve(to: CGPoint(x: x + l, y: y), control: CGPoint(x: x + w, y: y - w))
                    s.addQuadCurve(to: CGPoint(x: x, y: y + l), control: CGPoint(x: x + w, y: y + w))
                    s.addQuadCurve(to: CGPoint(x: x - l, y: y), control: CGPoint(x: x - w, y: y + w))
                    s.addQuadCurve(to: CGPoint(x: x, y: y - l), control: CGPoint(x: x - w, y: y - w))
                    ctx.fill(s, with: .color(c.opacity(a)))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r)), with: .color(c.opacity(a)))
                }
            }
        }
    }
}


// MARK: - 跟著唱: timed lyrics follow the song

/// 對時: the lyrics sooner or later by a quarter of a second or a second (the radio's sound comes later than the song's
/// start the station tells, by a different amount for each station)
struct LyricsNudge: View {
    @ObservedObject private var lyrics = LyricsBridge.shared
    var body: some View {
        HStack(spacing: 0) {
            icon("backward.end", tr("跳到上一行")) { lyrics.skipLine(-1) }
            step("−1", -1, tr("歌詞晚一秒"))
            step("−¼", -0.25, tr("歌詞延後 ¼ 秒"))
            Button { lyrics.resetOffset() } label: {
                Text(lyrics.offset == 0 ? tr("對時") : Self.shown(lyrics.offset))
                    .monospacedDigit().ffFont(.caption, .semibold).foregroundStyle(lyrics.offset == 0 ? T.muted : T.btnInk)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(minWidth: 50, maxWidth: .infinity, minHeight: 34)
                    .contentShape(Rectangle())
            }.tip("對時還原")
            .buttonStyle(.fangPlain)
            .accessibilityLabel(tr("對時還原"))
            step("+¼", 0.25, tr("歌詞提早 ¼ 秒"))
            step("+1", 1, tr("歌詞早一秒"))
            icon("forward.end", tr("跳到下一行")) { lyrics.skipLine(1) }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: 480)
        .liquidGlass(Capsule())
    }
    /// +0.25 s, −1.5 s, +2 s (no zeros at the end)
    static func shown(_ o: Double) -> String {
        var t = String(format: "%+.2f", o)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t + " s"
    }
    private func step(_ label: String, _ s: Double, _ name: String) -> some View {
        Button { lyrics.nudge(s) } label: {
            Text(label).ffFont(.subheadline, .semibold).monospacedDigit().foregroundStyle(T.glyph)
                .frame(minWidth: 34, maxWidth: .infinity, minHeight: 34)
                .contentShape(Rectangle())
        }.tip(name)
        .buttonStyle(.fangPlain)
        .accessibilityLabel(name)
    }
    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).ffFont(.subheadline, .semibold).foregroundStyle(T.btnInk)
                .frame(minWidth: 34, maxWidth: .infinity, minHeight: 34)
                .contentShape(Rectangle())
        }.tip(label)
        .buttonStyle(.fangPlain)
        .accessibilityLabel(label)
    }
}

/// the lyrics' controls: see-through panels, no blur (blurring the glowing words under them every frame made
/// scrolling lag)
struct LiquidGlass<S: Shape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        content
            .background(shape.fill(T.fn.opacity(0.82)))
            .overlay(shape.stroke(T.fnEdge.opacity(0.9), lineWidth: 1))
    }
}

extension View {
    func liquidGlass<S: Shape>(_ shape: S) -> some View { modifier(LiquidGlass(shape: shape)) }
}

/// a word of the lyrics swells while it's sung (its line's words are spread over the time to the next line, by
/// their length); the other lines a little dimmer
struct BeatSwell: ViewModifier {
    @ObservedObject var beat: LyricsBeat
    /// the word's line (-2: always the line being sung, the bar's)
    let line: Int
    let f0: Double, f1: Double
    /// (歌詞條 set to 發光) the word being sung lights up, the rest of its line dimmer, as 卡拉 OK's 發光: it doesn't grow
    var glow = false
    /// 設定: the word being sung also grows brighter (gently, as it swells)
    @AppStorage(LyricsBridge.brightKey) private var bright = false
    /// 歌詞條正在唱的詞 發光: the bar's words (line -2), whatever language draws them
    @AppStorage(LyricsBridge.barLightKey) private var barLight = true
    /// 歌詞頁正在唱的詞 發光: the lyrics page's words (a line of their own), whatever language draws them
    @AppStorage(LyricsBridge.pageLightKey) private var pageLight = false
    func body(content: Content) -> some View {
        let mine = line == -2 ? beat.line : line
        let inLine = beat.line >= 0 && beat.line == mine
        let on = inLine && f1 > f0 && beat.frac >= f0 && (beat.frac < f1 || f1 >= 0.999)
        if glow || (line == -2 && barLight) {
            content
                .brightness(on ? 0.35 : 0)
                .opacity(beat === LyricsBeat.idle || beat.line < 0 ? 1 : (on ? 1 : 0.55))
                .shadow(color: on ? Color.white.opacity(0.55) : .clear, radius: on ? 10 : 0)
                .zIndex(on ? 1 : 0)
                .animation(.easeInOut(duration: 0.18), value: on)
        } else if line >= 0 && pageLight {
            // (the whole song is on the page: the glow is made for the word being sung only, not a shadow kept on every
            // word. On 卷軸's paper the word keeps its ink and glows in its own colour: white wouldn't be seen)
            content
                .brightness(on && !AppTheme.paper ? 0.35 : 0)
                .background {
                    if on {
                        content
                            .brightness(AppTheme.paper ? 0 : 1)
                            .blur(radius: 8)
                            .opacity(0.75)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .opacity(beat.line < 0 || on ? 1 : (inLine ? 0.7 : 0.5))
                .zIndex(on ? 1 : 0)
                .animation(.easeInOut(duration: 0.18), value: on)
        } else {
            content
                .brightness(bright && on ? 0.3 : 0)
                .animation(.easeInOut(duration: 0.28), value: on)
                .scaleEffect(on ? 1.3 : 1, anchor: .bottom)
                .opacity(beat === LyricsBeat.idle || beat.line < 0 || inLine ? 1 : 0.6)
                .zIndex(on ? 1 : 0)
                .animation(.spring(response: 0.22, dampingFraction: 0.62), value: on)
        }
    }
}

/// 歌詞條: the line being sung over every page (above the tab bar), with the next one under it, the words in their
/// colours and tappable for their meaning; 對時 under them. Only while the radio plays a song with timed lyrics.
struct LyricsFloat: View {
    /// (the bar is moved by dragging its top row)
    var onDrag: (CGSize) -> Void = { _ in }
    var onDragEnd: (CGSize) -> Void = { _ in }
    @ObservedObject private var lyrics = LyricsBridge.shared
    @ObservedObject private var radio = RadioPlayer.shared
    @ObservedObject private var router = Router.shared
    @EnvironmentObject var store: Store
    @AppStorage(LyricsBridge.floatKey) private var on = true
    @AppStorage("convertTab") private var convertTab = 0
    @AppStorage(LyricsBridge.glowKey) private var lyricsGlow = true
    @ObservedObject private var songs = SongPlayer.shared
    /// (YouTube in the app: its songs' lyrics show here too)
    @ObservedObject private var yt = YtPlayer.shared
    /// (歌詞放在影片上: over YouTube's video the bar looks like 卡拉 OK)
    @AppStorage("ytLyricsOver") private var lyricsOver = false
    private var overVideo: Bool { lyricsOver && yt.open && yt.expanded }

    var body: some View {
        // (歌詞放在影片上, turned on in YouTube's window: shown there even with the floating bar turned off, or closed
        // for this song)
        if on || overVideo, lyrics.timed, radio.isOn || songs.active || yt.following, !songs.editing, !lyrics.karaoke, let h = lyrics.song,
           overVideo || lyrics.barHiddenFor != h.id, overVideo || !radio.sheetOpen {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal").foregroundStyle(T.muted).ffFont(.caption)
                        .accessibilityHidden(true)
                    Image(systemName: "music.note").foregroundStyle(T.btnInk).ffFont(.caption)
                    Text(h.trackName + " · " + h.artistName).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
                    Spacer(minLength: 4)
                    if songs.active {
                        // (音樂's songs: the one before (or back to the start of this one) and the next in the list)
                        Button { songs.previous() } label: { Image(systemName: "backward.fill") }.tip("上一首")
                            .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                            .accessibilityLabel(tr("上一首"))
                        Button { songs.togglePause() } label: { Image(systemName: songs.playing ? "pause.fill" : "play.fill") }.tip("暫停")
                            .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                            .accessibilityLabel(songs.playing ? tr("暫停") : tr("播放"))
                        Button { songs.next() } label: { Image(systemName: "forward.fill") }.tip("下一首")
                            .buttonStyle(.fangPlain).foregroundStyle(songs.hasNext ? T.btnInk : T.muted.opacity(0.4))
                            .disabled(!songs.hasNext)
                            .accessibilityLabel(tr("下一首"))
                    } else if yt.following {
                        Button { yt.togglePause() } label: { Image(systemName: yt.playing ? "pause.fill" : "play.fill") }.tip("暫停")
                            .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                            .accessibilityLabel(yt.playing ? tr("暫停") : tr("播放"))
                    }
                    LyricsGlowToggle().buttonStyle(.fangPlain)
                    Button { lyrics.picking = true } label: { Image(systemName: "text.magnifyingglass") }.tip("其他歌詞")
                        .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                        .accessibilityLabel(tr("其他歌詞"))
                    Button { LyricsBridge.showInConvert() } label: { Image(systemName: "text.alignleft") }.tip("打開歌詞")
                        .buttonStyle(.fangPlain).foregroundStyle(T.muted)
                        .accessibilityLabel(tr("打開歌詞"))
                    Button { lyrics.barHiddenFor = h.id } label: { Image(systemName: "xmark") }.tip("這首歌隱藏歌詞條")
                        .buttonStyle(.fangPlain).foregroundStyle(T.muted)
                        .accessibilityLabel(tr("這首歌隱藏歌詞條"))
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .onChanged { onDrag($0.translation) }
                    .onEnded { onDragEnd($0.translation) })
                // (over YouTube's video too: the same bar as everywhere else in the app)
                BarLines()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.noToneGlow, !lyricsGlow)
                if !lyrics.nextLine.isEmpty {
                    Text(lyrics.nextLine).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
                        .id(lyrics.nextLine)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                }
                LyricsNudge().frame(maxWidth: .infinity)
            }
            .animation(.easeInOut(duration: 0.4), value: lyrics.nextLine)
            .padding(12)
            .frame(maxWidth: 640)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.94)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            // (where it is: touches there go to the bar, everywhere else to the app under it)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { LyricsOverlay.barFrame = $0 }
            .onDisappear { LyricsOverlay.barFrame = .zero }
            .transition(.opacity)
        }
    }
}

/// the lyrics bar in a window of its own over the app, so it stays over the games and everything else opened full
/// screen too. It takes only the touches on the bar (and its word's sheet); the rest go to the app.
@MainActor
enum LyricsOverlay {
    /// the bar's place in the window (.zero: not shown)
    static var barFrame: CGRect = .zero
    private static var window: UIWindow?
    private static weak var appWindow: UIWindow?

    /// something open over the app's pages (a game, a sheet)
    static var appCovered: Bool { appWindow?.rootViewController?.presentedViewController != nil }

    /// over YouTube's window too (its lyrics on the video), or back under it (remembered: the window may be made after)
    private static var over = false
    static func raise(_ over: Bool) {
        self.over = over
        window?.windowLevel = over ? .normal + 3 : .normal + 1
    }

    static func install(_ store: Store) {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { install(store) }
            return
        }
        appWindow = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first
        let w = PassWindow(windowScene: scene)
        let host = UIHostingController(rootView: LyricsFloatHost().environmentObject(store))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.windowLevel = over ? .normal + 3 : .normal + 1
        w.backgroundColor = .clear
        w.overrideUserInterfaceStyle = .dark
        w.isHidden = false
        window = w
    }

    private final class PassWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // (a word's sheet open from the bar: this window takes everything until it's closed)
            if rootViewController?.presentedViewController != nil { return super.hitTest(point, with: event) }
            guard LyricsOverlay.barFrame.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
            return super.hitTest(point, with: event)
        }
    }
}

/// the bar's place: at the bottom (above the tab bar on iPhone) until it's dragged somewhere; remembered
struct LyricsFloatHost: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var lyrics = LyricsBridge.shared
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    /// (卷軸 亮 or 暗: everything drawn again when it changes)
    @AppStorage(AppTheme.scrollModeKey) private var scrollMode = 0
    @AppStorage(CustomColors.key) private var customColors = ""
    @Environment(\.horizontalSizeClass) private var hSize
    /// how far it's been moved from its place at the bottom
    @AppStorage("lyricsFloatX") private var fx = 0.0
    @AppStorage("lyricsFloatY") private var fy = 0.0
    @State private var drag: CGSize = .zero
    @State private var size: CGSize = .zero

    var body: some View {
        let _ = (scrollMode, AppTheme.sync(theme))
        let _ = CustomColors.sync(customColors)
        GeometryReader { geo in
            let bottom = hSize == .compact ? 58.0 : 16.0
            // (kept inside the window, whatever its size now)
            let mx = max(0, (geo.size.width - size.width) / 2)
            let up = max(0, geo.size.height - size.height - bottom)
            let clampX = { (v: Double) in min(mx, max(-mx, v)) }
            let clampY = { (v: Double) in min(bottom, max(-up, v)) }
            let x = clampX(fx + drag.width), y = clampY(fy + drag.height)
            Group {
                if store.loaded {
                    LyricsFloat(onDrag: { drag = $0 }, onDragEnd: { t in
                        fx = clampX(fx + t.width); fy = clampY(fy + t.height); drag = .zero
                    })
                    .padding(.horizontal, 12)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                }
            }
            .frame(width: geo.size.width)
            .position(x: geo.size.width / 2 + x, y: geo.size.height - bottom - size.height / 2 + y)
        }
        .sheet(isPresented: $lyrics.picking) {
            NavigationStack { LyricsPage(inSheet: true) }
                .environmentObject(store)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
                .macSheetSize()
        }
        .id(theme + customColors)
        .fontDesign((AppTheme(rawValue: theme) ?? .night).fontDesign)
        .preferredColorScheme(AppTheme.scheme)
        .tint(AppTint.accent)
        .macTextSize()
    }
}


/// the colours' glow in the lyrics only (the page and the bar), on or off; the rest of the app keeps its own setting.
/// Shown when the tone colours and their glow are on.
struct LyricsGlowToggle: View {
    @AppStorage(ToneColors.key) private var system = 0
    @AppStorage(ToneColors.glowKey) private var glow = ToneColors.glowStandard
    @AppStorage(LyricsBridge.glowKey) private var lyricsGlow = true
    /// (the lyrics' tools strip: a round button)
    var circle = false
    var body: some View {
        if system != 0 && glow {
            Button { lyricsGlow.toggle() } label: {
                Image(systemName: lyricsGlow ? "sparkles" : "sparkle")
                    .foregroundStyle(lyricsGlow ? AnyShapeStyle(T.btnInk) : AnyShapeStyle(T.muted))
                    .frame(width: circle ? 34 : nil, height: circle ? 34 : nil)
                    .contentShape(Rectangle())
            }.tip("關閉光暈")
            .accessibilityLabel(lyricsGlow ? tr("關閉光暈") : tr("開啟光暈"))
            .help(lyricsGlow ? tr("關閉光暈") : tr("開啟光暈"))
        }
    }
}


/// 跳到哪一行: the song's lines with when they're sung; tap one and the lyrics go on from there
struct LyricsLineList: View {
    @ObservedObject private var lyrics = LyricsBridge.shared
    @ObservedObject private var beat = LyricsBeat.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(lyrics.lineTexts.indices, id: \.self) { n in
                    Button {
                        lyrics.jump(toLine: n)
                        dismiss()
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(lyrics.lineTime(n).map(Self.time) ?? "")
                                .ffFont(.caption).monospacedDigit().foregroundStyle(T.muted)
                                .frame(minWidth: 40, alignment: .leading)
                            Text(lyrics.lineTexts[n])
                                .foregroundStyle(n == beat.line ? T.btnInk : T.glyph)
                                .fontWeight(n == beat.line ? .semibold : .regular)
                        }
                    }.tip("#跳到這行")
                    .id(n)
                }
            }
            .onAppear { if beat.line >= 0 { proxy.scrollTo(beat.line, anchor: .center) } }
        }
        .navigationTitle(tr("跳到哪一行"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
    }

    /// 1:05
    static func time(_ t: Double) -> String {
        let s = Int(max(0, t))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}


/// the bar's line: two places on top of each other. The one being sung in view; the next one already drawn below it,
/// unseen. When the line changes, the old one flows up and fades, the new one rises into place.
struct BarLines: View {
    @ObservedObject private var lyrics = LyricsBridge.shared
    @State private var shown = LyricsBridge.shared.barSlot
    /// each place's lift (− up, + below) and how much it shows
    @State private var lift: [CGFloat] = [0, 34]
    @State private var seen: [Double] = [1, 0]
    /// (the readings under the words make the line taller: the next one waits further down)
    @AppStorage(LyricsBridge.readingsKey) private var readings = true
    private var rise: CGFloat { readings ? 52 : 34 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { k in
                BarLine(key: LyricsBridge.barKeys[k])
                    .offset(y: lift[k])
                    .opacity(seen[k])
                    .allowsHitTesting(k == shown)
                    .accessibilityHidden(k != shown)
            }
        }
        // (room around the line before the cut, so the swelling word and the glow aren't cropped; the cut only
        // hides the line going up and the one waiting below)
        .padding(EdgeInsets(top: 16, leading: 8, bottom: 8, trailing: 8))
        .clipped()
        .padding(EdgeInsets(top: -16, leading: -8, bottom: -8, trailing: -8))
        .onAppear { place(lyrics.barSlot, animated: false) }
        .onChange(of: lyrics.barSlot) { _, s in place(s, animated: true) }
    }

    private func place(_ s: Int, animated: Bool) {
        let old = 1 - s
        shown = s
        if animated {
            // (the new one starts below, in case it was moved)
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { lift[s] = rise }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
                lift[s] = 0; seen[s] = 1
                lift[old] = -rise; seen[old] = 0
            }
            // (gone: back below, ready for the line after)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) {
                guard shown == s else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { lift[old] = rise }
            }
        } else {
            lift[s] = 0; seen[s] = 1
            lift[old] = rise; seen[old] = 0
        }
    }
}

/// one of the bar's places: its line in the language's colours, tappable ("♪" between lines)
private struct BarLine: View {
    let key: String
    @EnvironmentObject var store: Store
    @ObservedObject private var songLangs = SongLanguage.shared
    @AppStorage private var line: String

    init(key: String) {
        self.key = key
        _line = AppStorage(wrappedValue: "", key)
    }

    var body: some View {
        Group {
            if line.isEmpty {
                Text("♪").ffFont(.title3).foregroundStyle(T.muted)
            } else if case let t = songLangs.lineLang(text: line, LyricsBridge.shared.song) ?? songLangs.lang(LyricsBridge.shared.song, store),
                      t != store.lang {
                // (the song's language, or the line's own when it's marked as sung in another)
                LyricsLangPane(textKey: key, bar: true, lang: t)
            } else if store.isZh, !store.isSv, let z = store.zh {
                ZhConvertPane(dict: z, textKey: key, lyrics: true, bar: true).id(ObjectIdentifier(z))
            } else if !store.isZh, !store.isSv, let d = store.dict {
                ConvertPane(dict: d, textKey: key, lyrics: true, bar: true)
            } else {
                // (瑞典語, or the dictionary not read yet: the words as they are)
                Text(line).ffFont(.title3).foregroundStyle(T.glyph)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


extension View {
    /// (the lyrics' tools: each a round 34-point button)
    func toolCircle() -> some View {
        frame(width: 34, height: 34).contentShape(Circle())
    }
}

// MARK: - 歌的語言

/// 歌的語言: a song tagged with the language it's sung in. Its lyrics are read in that language (its readings, its
/// tone colours, its words to tap) whatever language the dictionary is on; the song also goes into a 歌單 named
/// after the language. Untagged: the dictionary's language, as before.
@MainActor
final class SongLanguage: ObservableObject {
    static let shared = SongLanguage()
    private static let key = "songLanguages"
    /// (title|singer, folded) → language (0 台語 … 5 瑞典語)
    @Published private(set) var tags: [String: Int]
    /// the other languages' dictionaries, read for lyrics (the one the app is on isn't read twice)
    @Published private(set) var dicts: [Int: ZhDict] = [:]
    private var loading = Set<Int>()

    private init() {
        tags = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
        allMarks = UserDefaults.standard.dictionary(forKey: Self.marksKey) as? [String: [[Int]]] ?? [:]
    }

    // MARK: lines sung in another language

    private static let marksKey = "songLanguageMarks"
    /// (title|singer, folded) → its lines sung in a language of their own: [first line, last line, language], the
    /// lines counted without the empty ones (間奏). The rest of the song: its 歌的語言 (or the app's)
    @Published private(set) var allMarks: [String: [[Int]]]

    func marks(_ h: LyricHit?) -> [[Int]] {
        guard let h else { return [] }
        return allMarks[Self.songKey(h.trackName, h.artistName)] ?? []
    }
    func marks(key k: String) -> [[Int]] { allMarks[k] ?? [] }

    func setMarks(key k: String, _ m: [[Int]]) {
        allMarks[k] = m.isEmpty ? nil : m
        UserDefaults.standard.set(allMarks, forKey: Self.marksKey)
    }

    /// line n's own language (n counted without the empty lines); nil: the song's
    func lineLang(_ n: Int, _ h: LyricHit?) -> Int? {
        marks(h).last { $0.count == 3 && $0[0] <= n && n <= $0[1] }?[2]
    }

    /// (the bar, which knows its line by its words): the language of the song's line with these words; nil: the song's
    func lineLang(text: String, _ h: LyricHit?) -> Int? {
        let ms = marks(h)
        guard !ms.isEmpty else { return nil }
        let want = text.trimmingCharacters(in: .whitespaces)
        var n = 0
        for l in LyricsBridge.shared.lineTexts {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            if t == want, let x = lineLang(n, h) { return x }
            n += 1
        }
        return nil
    }

    /// a range of lines given a language (nil: back to the song's), the marks around it cut to fit and the same
    /// language side by side joined
    static func mark(_ ms: [[Int]], from a: Int, to b: Int, _ l: Int?) -> [[Int]] {
        var out: [[Int]] = []
        for m in ms where m.count == 3 {
            if m[1] < a || m[0] > b { out.append(m); continue }
            if m[0] < a { out.append([m[0], a - 1, m[2]]) }
            if m[1] > b { out.append([b + 1, m[1], m[2]]) }
        }
        if let l { out.append([a, b, l]) }
        out.sort { $0[0] < $1[0] }
        var joined: [[Int]] = []
        for m in out {
            if let last = joined.last, last[2] == m[2], last[1] + 1 >= m[0] { joined[joined.count - 1][1] = max(last[1], m[1]) }
            else { joined.append(m) }
        }
        return joined
    }

    nonisolated static func songKey(_ title: String, _ artist: String) -> String {
        (title + "|" + artist).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    /// the song's 歌的語言 as set by hand: by its title and singer; else by its lyrics' id or its title alone (the same
    /// song came back under a slightly different name, from another source: it was read in the app's language again)
    func tag(_ h: LyricHit?) -> Int? {
        guard let h else { return nil }
        return tags[Self.songKey(h.trackName, h.artistName)] ?? tags["id:\(h.id)"] ?? tags[Self.songKey(h.trackName, "")]
    }

    /// the language the lyrics are read in: the song's own; else the one its words look like (自動); else the app's
    func lang(_ h: LyricHit?, _ store: Store) -> Int { tag(h) ?? guessed(h) ?? store.lang }

    /// (自動) the language the song's lyrics look like, for the song whose lyrics are shown; worked out once a song
    private var guessFor: (String, Int, Int?)?
    func guessed(_ h: LyricHit?) -> Int? {
        guard let h, LyricsBridge.shared.song?.id == h.id else { return nil }
        let k = Self.songKey(h.trackName, h.artistName), v = LyricsBridge.shared.version
        if let g = guessFor, g.0 == k, g.1 == v { return g.2 }
        var l = LyricsLangGuess.guess(LyricsBridge.shared.lineTexts)
        // (only a language whose dictionary is installed)
        if let x = l, x != 0, !DataFiles.has(["cards", "zh", "yue", "hak", "ja", "sv", "en"][x]) { l = nil }
        guessFor = (k, v, l)
        return l
    }

    /// a language's dictionary for the lyrics (台語's is the app's own Dict, not here); nil while it's read
    func dict(_ l: Int, _ store: Store) -> ZhDict? {
        if let z = store.zh, z.lang == l { return z }
        if let z = dicts[l] { return z }
        load(l)
        return nil
    }

    private func load(_ l: Int) {
        guard (1...6).contains(l), !loading.contains(l), let url = DataFiles.url(["zh", "zh", "yue", "hak", "ja", "sv", "en"][l]) else { return }
        loading.insert(l)
        let accent = Lang.hakAccent
        Task {
            let d = await Task.detached(priority: .userInitiated) { () -> ZhDict? in
                try? ZhDict(data: try Data(contentsOf: url, options: .mappedIfSafe), accent: accent, from: url)
            }.value
            loading.remove(l)
            if let d { dicts[l] = d }
        }
    }

    /// tags the song (nil: back to the app's language); with the song's 音樂 entry, it goes into the language's 歌單
    /// (and out of the one it was in before)
    func set(_ h: LyricHit, _ l: Int?) {
        let k = Self.songKey(h.trackName, h.artistName)
        let old = tag(h)
        tags[k] = l
        // (also by its lyrics' id and its title alone: found again when it comes back under another name)
        tags["id:\(h.id)"] = l
        tags[Self.songKey(h.trackName, "")] = l
        UserDefaults.standard.set(tags, forKey: Self.key)
        Task {
            let lib = MusicLibrary.shared
            var hit = SongPlayer.shared.song.flatMap { s in Self.songKey(s.trackName, s.artistName) == k ? s : nil }
            if hit == nil { hit = await SongPlayer.shared.find(title: h.trackName, artist: h.artistName) }
            guard let s = hit else { return }
            if let o = old, o != l, let p = lib.playlists.first(where: { $0.name == Lang.names[o] }),
               let i = p.songs.firstIndex(where: { $0.id == s.id }) {
                lib.remove(at: IndexSet(integer: i), from: p.id)
            }
            guard let l, Lang.names.indices.contains(l) else { return }
            let name = Lang.names[l]
            if let p = lib.playlists.first(where: { $0.name == name }) { lib.add(s, to: p.id) }
            else { _ = lib.newPlaylist(name, with: s) }
        }
    }
}

/// the lyrics' 轉換 in the song's language (the 歌詞 page; bar: the line in the lyrics bar)
struct LyricsLangPane: View {
    let textKey: String
    var bar = false
    /// (a part of the song in a language of its own: that one)
    var lang: Int? = nil
    @EnvironmentObject var store: Store
    @ObservedObject private var tags = SongLanguage.shared
    @ObservedObject private var lyrics = LyricsBridge.shared

    var body: some View {
        let l = lang ?? tags.lang(lyrics.song, store)
        Group {
            if l == 0 {
                if let d = store.dict {
                    ConvertPane(dict: d, textKey: textKey, lyrics: true, bar: bar)
                } else {
                    waiting.onAppear { store.loadDict() }
                }
            } else if let z = tags.dict(l, store) {
                if l == 5 || l == 6 {
                    if bar { Text(UserDefaults.standard.string(forKey: textKey) ?? "").ffFont(.title3).foregroundStyle(T.glyph) }
                    else { SvConvertPane(dict: z, textKey: textKey, lyrics: true).id(ObjectIdentifier(z)) }
                } else {
                    ZhConvertPane(dict: z, textKey: textKey, lyrics: true, bar: bar).id(ObjectIdentifier(z))
                }
            } else {
                waiting
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        if bar { Text("♪").ffFont(.title3).foregroundStyle(T.muted) }
        else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
    }
}

/// the 歌的語言 button in the lyrics' tools: which language this song is sung in
struct SongLanguageMenu: View {
    let song: LyricHit
    @EnvironmentObject var store: Store
    @ObservedObject private var tags = SongLanguage.shared

    var body: some View {
        let t = tags.tag(song)
        Menu {
            Picker(tr("歌曲語言"), selection: Binding(get: { t ?? -1 }, set: { tags.set(song, $0 < 0 ? nil : $0) })) {
                Text(tr("跟詞典一樣（") + trs(Lang.names[min(max(store.lang, 0), Lang.names.count - 1)]) + "）").tag(-1)
                ForEach(Lang.names.indices, id: \.self) { i in
                    if i == 0 ? DataFiles.has("dict") : DataFiles.has(["zh", "zh", "yue", "hak", "ja", "sv", "en"][i]) {
                        Text(trs(Lang.names[i])).tag(i)
                    }
                }
            }
            .pickerStyle(.inline)
        } label: {
            Text(t.map { String(trs(Lang.names[$0]).prefix(1)) } ?? "語")
                .ffFont(.subheadline, .bold)
                .opacity(t == nil ? 0.5 : 1)
                .toolCircle()
        }.tip("歌曲語言")
        .accessibilityLabel(tr("歌曲語言"))
    }
}


/// 速度: the speed of the song playing (Apple Music's or YouTube's), 0.5× to 1.5×; the lyrics follow
struct SongSpeedMenu: View {
    @ObservedObject private var songs = SongPlayer.shared
    @ObservedObject private var yt = YtPlayer.shared
    static let speeds: [Double] = [0.5, 0.6, 0.7, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5]

    private var now: Double { songs.active ? songs.speed : yt.speed }
    private func set(_ v: Double) { if songs.active { songs.speed = v } else { yt.speed = v } }
    private func name(_ v: Double) -> String {
        let t = v == v.rounded() ? String(Int(v)) : String(format: "%g", v)
        return t + "×"
    }

    var body: some View {
        Menu {
            Picker(tr("速度"), selection: Binding(get: { now }, set: { set($0) })) {
                ForEach(Self.speeds, id: \.self) { v in Text(name(v)).tag(v) }
            }
        } label: {
            Text(name(now)).ffFont(.caption, .semibold).monospacedDigit()
                .foregroundStyle(now == 1 ? T.btnInk : T.greenInk)
                .padding(.horizontal, 6).frame(minHeight: 34).contentShape(Rectangle())
        }.tip("速度")
        .buttonStyle(.fangPlain)
        .accessibilityLabel(tr("速度"))
    }
}


// MARK: - a song in more than one language

/// a part of the lyrics read in one language: its lines in a text of their own (the line it starts at, counted without
/// the empty lines, so the line being sung is still found)
struct LyricsPart: Identifiable, Equatable {
    let id: String
    let key: String
    let lang: Int
    let first: Int
}

private struct LyricsEmbeddedKey: EnvironmentKey { static let defaultValue = false }
private struct LyricsLineOffsetKey: EnvironmentKey { static let defaultValue = 0 }
extension EnvironmentValues {
    /// (the lyrics' 轉換 inside the page of a song in more than one language: no scrolling of its own)
    var lyricsEmbedded: Bool {
        get { self[LyricsEmbeddedKey.self] }
        set { self[LyricsEmbeddedKey.self] = newValue }
    }
    /// (that part's first line in the song, for the line being sung)
    var lyricsLineOffset: Int {
        get { self[LyricsLineOffsetKey.self] }
        set { self[LyricsLineOffsetKey.self] = newValue }
    }
}

/// the lyrics' scrolling: its own, unless it's one part of a song in more than one language
struct LyricsScroll<C: View>: View {
    @Environment(\.lyricsEmbedded) private var embedded
    let content: C
    init(@ViewBuilder _ c: () -> C) { content = c() }
    var body: some View {
        if embedded { content } else { ScrollView { content } }
    }
}

/// the 歌詞 page of a song with lines marked as sung in other languages: one after another, each part read in its
/// own language (its readings, its tone colours, its words to tap), the rest in the song's
struct MixedLyricsPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var tags = SongLanguage.shared
    @ObservedObject private var lyrics = LyricsBridge.shared
    @State private var parts: [LyricsPart] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(parts) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        // (which language, when it isn't the song's)
                        if p.lang != tags.lang(lyrics.song, store) {
                            let c = T.langColors(p.lang)
                            Text(trs(Lang.names[min(max(p.lang, 0), Lang.names.count - 1)]))
                                .ffFont(.caption2, .bold).foregroundStyle(c.ink)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(c.fill.opacity(0.6)))
                                .overlay(Capsule().stroke(c.edge.opacity(0.7), lineWidth: 1))
                                .padding(.leading, 16)
                        }
                        LyricsLangPane(textKey: p.key, lang: p.lang)
                            .environment(\.lyricsEmbedded, true)
                            .environment(\.lyricsLineOffset, p.first)
                            .id(p.id)
                    }
                }
            }
            .padding(.vertical)
        }
        .onAppear(perform: cut)
        .onReceive(NotificationCenter.default.publisher(for: LyricsBridge.changed)) { _ in cut() }
        .onChange(of: tags.allMarks) { cut() }
        .onChange(of: tags.tags) { cut() }
        .onChange(of: lyrics.song?.id) { cut() }
    }

    /// the lyrics cut into parts by language, each part's text put where its 轉換 reads it
    private func cut() {
        let text = UserDefaults.standard.string(forKey: LyricsBridge.textKey) ?? ""
        let base = tags.lang(lyrics.song, store)
        var groups: [(lang: Int, lines: [String], first: Int)] = []
        var n = 0
        for line in text.components(separatedBy: "\n") {
            let empty = line.trimmingCharacters(in: .whitespaces).isEmpty
            let l = empty ? (groups.last?.lang ?? base) : (tags.lineLang(n, lyrics.song) ?? base)
            if let last = groups.last, last.lang == l {
                groups[groups.count - 1].lines.append(line)
            } else {
                groups.append((l, [line], n))
            }
            if !empty { n += 1 }
        }
        var out: [LyricsPart] = []
        for (i, g) in groups.enumerated() {
            let t = g.lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if t.isEmpty { continue }
            let key = "lyricsPart\(i)"
            UserDefaults.standard.set(t, forKey: key)
            out.append(LyricsPart(id: "\(i)-\(g.lang)-\(g.first)-\(t.hashValue)", key: key, lang: g.lang, first: g.first))
        }
        parts = out
    }
}


// MARK: - the lyrics in English (AI)

private struct LyricsEnglishKey: EnvironmentKey { static let defaultValue: [String]? = nil }
extension EnvironmentValues {
    /// (the 歌詞 page with 英文翻譯 on: each line's English, the lines counted without the empty ones)
    var lyricsEnglish: [String]? {
        get { self[LyricsEnglishKey.self] }
        set { self[LyricsEnglishKey.self] = newValue }
    }
}

/// 英文翻譯: the song's lines in English, made by the AI once and kept on this device apart from the lyrics (their
/// times aren't touched). Each translation is of the lyrics' own words, whatever language or spelling they're read in;
/// lyrics that change (other words) need it made again
@MainActor
final class LyricsEnglish: ObservableObject {
    static let shared = LyricsEnglish()
    /// 英文翻譯 under the lines: on or off
    nonisolated static let onKey = "lyricsEnglish"
    private static let key = "lyricsEnglishLines"
    /// the language the lines are translated into (English by default; 台語 too)
    nonisolated static let langKey = "lyricsTransLang"
    nonisolated static let taigi = "Taiwanese Hokkien"
    /// the languages to pick: 台語 first, then those of 例句翻成
    nonisolated static var langs: [(String, String)] { [(taigi, "台語")] + Gemini.transLangs }
    nonisolated static var lang: String {
        let l = UserDefaults.standard.string(forKey: langKey) ?? ""
        return langs.contains(where: { $0.0 == l }) ? l : "English"
    }
    nonisolated static func langName(_ l: String) -> String { langs.first { $0.0 == l }?.1 ?? l }

    struct Saved: Codable { var src: String; var lines: [String]; var lang: String? = nil }
    @Published private(set) var saved: [String: Saved]
    @Published private(set) var busy = Set<String>()
    @Published private(set) var failed: [String: String] = [:]

    private init() {
        saved = (UserDefaults.standard.data(forKey: Self.key)).flatMap { try? JSONDecoder().decode([String: Saved].self, from: $0) } ?? [:]
    }

    nonisolated static var on: Bool { UserDefaults.standard.bool(forKey: onKey) }
    static func songKey(_ h: LyricHit) -> String { SongLanguage.songKey(h.trackName, h.artistName) }
    /// the lines with words (as the line being sung counts them)
    static func wordLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// (which lyrics a translation is of: FNV-1a of their lines)
    static func stamp(_ lines: [String]) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in lines.joined(separator: "\n").utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 36)
    }
    nonisolated static var text: String { UserDefaults.standard.string(forKey: "lyricsText") ?? "" }   // (LyricsBridge.textKey)

    /// (one song's translation in each language)
    private static func savedKey(_ h: LyricHit, _ lang: String) -> String { songKey(h) + "|" + lang }

    /// (which lyrics: the song's own words as they came, before they're shown in 正體 or 簡體; the same whatever the
    /// app's language or spelling, so a translation is found again however the lyrics are shown)
    private static func source(_ h: LyricHit) -> String? {
        guard let t = h.text, !t.isEmpty else { return nil }
        return stamp(wordLines(t))
    }

    /// each line of these lyrics in the language picked (nil: not made yet, or made for other words)
    func lines(_ h: LyricHit?, text: String = LyricsEnglish.text, lang: String = LyricsEnglish.lang) -> [String]? {
        guard let h else { return nil }
        let n = Self.wordLines(text).count
        // (the words as they came, or (made before) as they were shown)
        let want = Set([Self.source(h), Self.stamp(Self.wordLines(text))].compactMap { $0 })
        func fits(_ s: Saved) -> Bool { want.contains(s.src) && s.lines.count == n }
        if let s = saved[Self.savedKey(h, lang)] ?? (lang == "English" ? saved[Self.songKey(h)] : nil), fits(s) { return s.lines }
        // (the same words under another name: a live version, LRCLIB's spelling of the singer …)
        return saved.values.first { ($0.lang ?? "English") == lang && fits($0) }?.lines
    }

    /// (karaoke and the picture in picture, which know a line by its words): line words → English
    func byWords(_ h: LyricHit?) -> [String: String] {
        let t = Self.text
        guard let en = lines(h, text: t) else { return [:] }
        var m: [String: String] = [:]
        for (i, l) in Self.wordLines(t).enumerated() where i < en.count && m[l] == nil { m[l] = en[i] }
        return m
    }

    func isBusy(_ h: LyricHit) -> Bool { busy.contains(Self.savedKey(h, Self.lang)) }
    func failure(_ h: LyricHit) -> String? { failed[Self.savedKey(h, Self.lang)] }

    /// the AI translates the song's lines into the language picked, a line for each
    func make(_ h: LyricHit) {
        let lang = Self.lang
        let k = Self.savedKey(h, lang)
        let ls = Self.wordLines(Self.text)
        guard !ls.isEmpty, !busy.contains(k) else { return }
        busy.insert(k); failed[k] = nil
        Task {
            defer { busy.remove(k) }
            let target = lang == Self.taigi
                ? "Taiwanese Hokkien (台語), written in Han characters the way Taiwan's Ministry of Education dictionary (教育部臺灣台語常用詞辭典) writes them, with everyday spoken Taiwanese words and grammar (not Mandarin read aloud)"
                : lang
            let numbered = ls.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            let p = """
            These are the lyrics of the song "\(h.trackName)" by \(h.artistName), one line each, numbered. They may be in \
            Taiwanese Hokkien (台語), Mandarin, Cantonese, Hakka, Japanese or another language, or a mix.
            Translate each line into natural \(target) that keeps the meaning and feeling of the song (not word for \
            word). Use the lines around it to understand a line. A line that's only sounds (la la, oh) stays as it is.
            \(numbered)
            Reply with JSON only: {"lines": ["...", "..."]}: exactly \(ls.count) strings, the translation of line 1, \
            line 2 … in order, without the numbers.
            """
            do {
                let j = try await Gemini.ask(p)
                var en = (j["lines"] as? [Any] ?? []).map { ($0 as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
                guard !en.isEmpty else { throw Gemini.Failure.empty }
                if en.count < ls.count { en += Array(repeating: "", count: ls.count - en.count) }
                if en.count > ls.count { en = Array(en.prefix(ls.count)) }
                saved[k] = Saved(src: Self.source(h) ?? Self.stamp(ls), lines: en, lang: lang)
                if let d = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(d, forKey: Self.key) }
            } catch {
                failed[k] = Gemini.message(error)
            }
        }
    }
}

/// 英文翻譯 in the lyrics' tools: on or off, and made again
struct LyricsEnglishMenu: View {
    let song: LyricHit
    @AppStorage(LyricsEnglish.onKey) private var on = false
    @AppStorage(LyricsEnglish.langKey) private var lang = "English"
    @ObservedObject private var en = LyricsEnglish.shared

    var body: some View {
        Menu {
            Toggle(tr("翻譯"), isOn: $on)
            Picker(tr("翻成"), selection: Binding(get: { LyricsEnglish.lang }, set: { lang = $0 })) {
                ForEach(LyricsEnglish.langs.indices, id: \.self) { i in Text(LyricsEnglish.langs[i].1).tag(LyricsEnglish.langs[i].0) }
            }
            .pickerStyle(.menu)
            if on, en.lines(song, lang: LyricsEnglish.lang) != nil {
                Button { en.make(song) } label: { Label(tr("重新翻譯"), systemImage: "arrow.clockwise") }
            }
        } label: {
            Text("譯").ffFont(.subheadline, .bold)
                .opacity(on ? 1 : 0.4)
                .toolCircle()
        }.tip("歌詞翻譯")
        .accessibilityLabel(tr("歌詞翻譯"))
    }
}

/// under the lyrics' tools, with 英文翻譯 on and none made for this song yet: the button to make it
struct LyricsEnglishRow: View {
    let song: LyricHit
    @AppStorage(LyricsEnglish.onKey) private var on = false
    @AppStorage(Gemini.onKey) private var aiOn = false
    @AppStorage(Gemini.keyKey) private var key = ""
    @AppStorage(Gemini.sourceKey) private var source = 0
    @AppStorage(LyricsEnglish.langKey) private var lang = "English"
    @ObservedObject private var en = LyricsEnglish.shared
    @ObservedObject private var lyrics = LyricsBridge.shared

    var body: some View {
        if on, en.lines(song, lang: LyricsEnglish.lang) == nil {
            VStack(spacing: 4) {
                if en.isBusy(song) {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(tr("翻譯中…")).ffFont(.footnote).foregroundStyle(T.muted)
                    }
                } else if aiOn && Gemini.ready(apple: source == 1, key: key) {
                    Button { en.make(song) } label: {
                        Label(tr("AI 翻譯成\(LyricsEnglish.langName(LyricsEnglish.lang))"), systemImage: "sparkles")
                    }.tip("AI 翻譯成{0}")
                    .prominentButton()
                } else {
                    Text(tr("請先開啟 AI 功能（設定 → 詞典）")).ffFont(.caption).foregroundStyle(T.muted)
                }
                if let f = en.failure(song) { Text(f).ffFont(.caption).foregroundStyle(T.rustInk) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .liquidGlass(Capsule())
            .padding(.bottom, 4)
        }
    }
}

/// 歌的語言, 自動: which language a song's lyrics are in, from what they look like. Kana: 日語. Mostly letters: 瑞典語
/// (å ä ö, och, jag, inte…) or 英語 (the, and, you…). Mostly 漢字: 台語 when it has enough of 台語's own words (毋, 袂, 佇,
/// 阮, 咧, 攏, 按怎…) and more of them than 華語's (了, 們, 嗎, 什麼, 沒有…), else 華語. (粵語 and 客語 aren't guessed.)
enum LyricsLangGuess {
    private static let twStrong = ["毋", "袂", "𣍐", "佇", "恁", "阮", "𪜶", "怹", "咧", "矣", "遮", "遐", "攏", "嘛", "囝", "呣",
                                   "佮", "按怎", "啥物", "予", "閣", "欲", "抑", "汝", "佗", "這馬", "今仔日", "干焦", "煞", "毋通"]
    private static let twWeak = ["伊", "厝", "足", "較", "彼", "共", "食"]
    private static let zhMarks = ["了", "們", "嗎", "吧", "呢", "什麼", "沒有", "怎麼", "為什麼", "這麼", "她", "我們", "你們"]
    private static let svWords: Set<String> = ["och", "jag", "inte", "är", "det", "du", "som", "för", "att", "på", "med", "mig", "dig",
                                               "hon", "han", "vi", "ni", "de", "aldrig", "när", "kan", "vill", "min", "din", "allt", "nu", "bara"]
    private static let enWords: Set<String> = ["the", "and", "you", "i", "to", "is", "of", "my", "me", "love", "it", "in", "that", "your",
                                               "we", "don't", "can", "all", "be", "on", "for", "never", "with", "this", "oh"]

    static func guess(_ lines: [String]) -> Int? {
        let text = lines.joined(separator: "\n")
        var kana = 0, han = 0, latin = 0
        for u in text.unicodeScalars {
            let v = u.value
            if (0x3040...0x30FF).contains(v) { kana += 1 }
            else if (0x3400...0x9FFF).contains(v) || (0x20000...0x3134F).contains(v) || (0xF900...0xFAFF).contains(v) { han += 1 }
            else if u.properties.isAlphabetic && v < 0x250 { latin += 1 }
        }
        let all = kana + han + latin
        guard all >= 8 else { return nil }
        if kana >= 3 && Double(kana) >= Double(all) * 0.05 { return 4 }
        if latin > han {
            let words = text.lowercased().components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            var sv = text.lowercased().filter { "åäö".contains($0) }.count * 2, en = 0
            for w in words where !w.isEmpty {
                if svWords.contains(w) { sv += 1 }
                if enWords.contains(w) { en += 1 }
            }
            return sv > en ? 5 : 6
        }
        func count(_ s: String) -> Int { text.components(separatedBy: s).count - 1 }
        let tw = twStrong.reduce(0) { $0 + count($1) * 2 } + twWeak.reduce(0) { $0 + count($1) }
        let zh = zhMarks.reduce(0) { $0 + count($1) }
        return tw >= 4 && tw > zh ? 0 : 1
    }
}
