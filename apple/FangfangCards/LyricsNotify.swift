import SwiftUI
import UserNotifications

// MARK: - 歌詞通知 (iPhone, iPad, Mac)
//
// Each line of a song's lyrics as a silent notification, at the moment it's sung. Apart from 動態島的歌詞: the lines
// are handed to iOS ahead of time (up to 60 at once, each with its own time), so they keep coming while the app sleeps
// in the background. While the app is awake it checks them: a jump in the song, a pause or another song and the ones
// waiting are taken back and given again from where the song is. (Paused while the app sleeps: the ones waiting still
// come, until the app wakes.) Notifications are plain text: no tone colours. Optionally the line's reading and its
// translation (one made before with 譯) under it.

@MainActor
final class LyricsNotify {
    static let shared = LyricsNotify()
    nonisolated static let key = "lyricsNotify"
    nonisolated static let readingKey = "lyricsNotifyReading"
    nonisolated static let transKey = "lyricsNotifyTrans"
    nonisolated static var on: Bool { UserDefaults.standard.bool(forKey: key) }

    private let center = UNUserNotificationCenter.current()
    /// what was handed to iOS: the song, where it was then and when, and the last line's time
    private var planned: (song: Int, pos: Double, at: Date, until: Double, more: Bool)?
    private var waiting: [String] = []
    /// the ones already shown, oldest first (all but the newest taken away)
    private var shownIds: [(id: String, t: Double)] = []
    private var lastCheck = Date.distantPast
    /// (planned without a translation, though one was wanted: planned again once it's made)
    private var noTrans = false
    /// (a line's reading and translation, worked out once a song)
    private var bodies: [String: String] = [:]
    private var bodiesFor = 0

    /// asked for when the setting is turned on: notifications without sound or badge
    func ask() {
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    /// (LyricsBridge's clock: about once a second it looks)
    func check(pos: Double, cues: [(t: Double, line: Int, marks: [(f: Double, t: Double)])], texts: [String], song: LyricHit?) {
        let now = Date()
        guard now.timeIntervalSince(lastCheck) >= 1 else { return }
        lastCheck = now
        guard Self.on, let song, !cues.isEmpty else { clear(); return }
        guard SongPlayer.shared.playing else {
            // (paused: none come meanwhile)
            if planned != nil { clear() }
            return
        }
        var redo = planned == nil || planned!.song != song.id
        if let p = planned, !redo {
            let expected = p.pos + now.timeIntervalSince(p.at)
            // (moved in the song, or the time ran out of lines handed over)
            if abs(expected - pos) > 1.5 || (p.more && p.until - pos < 120) { redo = true }
            if noTrans, !LyricsEnglish.shared.byWords(song).isEmpty { redo = true }
        }
        if redo { plan(pos: pos, cues: cues, texts: texts, song: song) }
        tidy(pos)
    }

    /// (a switch changed in 設定: the ones waiting given again with it, at the next check)
    func replan() {
        center.removePendingNotificationRequests(withIdentifiers: waiting)
        waiting = []
        planned = nil
        bodies = [:]
    }

    /// another song, no lyrics, turned off: the ones waiting taken back, the ones shown away
    func clear() {
        guard planned != nil || !waiting.isEmpty || !shownIds.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: waiting)
        center.removeDeliveredNotifications(withIdentifiers: waiting + shownIds.map(\.id))
        waiting = []
        shownIds = []
        planned = nil
    }

    private func plan(pos: Double, cues: [(t: Double, line: Int, marks: [(f: Double, t: Double)])], texts: [String], song: LyricHit) {
        center.removePendingNotificationRequests(withIdentifiers: waiting)
        // (the ones already shown of this song stay till the next one comes)
        if planned?.song != song.id {
            center.removeDeliveredNotifications(withIdentifiers: shownIds.map(\.id) + waiting)
            shownIds = []
        }
        waiting = []
        if bodiesFor != song.id { bodies = [:]; bodiesFor = song.id }
        // (the switches as 設定 shows them: on at first for the reading, until changed)
        let reading = UserDefaults.standard.object(forKey: Self.readingKey) as? Bool ?? true
        let wantTrans = UserDefaults.standard.object(forKey: Self.transKey) as? Bool ?? false
        let trans = wantTrans ? LyricsEnglish.shared.byWords(song) : [:]
        noTrans = wantTrans && trans.isEmpty
        // (none made yet for this song: made now, as 譯 would, in the language chosen there)
        if noTrans, !LyricsEnglish.shared.isBusy(song), LyricsEnglish.shared.failure(song) == nil { LyricsEnglish.shared.make(song) }

        // the line being sung now (shown at once), and the ones after it, each once where it starts
        var list: [(t: Double, text: String)] = []
        var lastLine = -2
        if let cur = cues.last(where: { $0.t <= pos }), cur.line >= 0, texts.indices.contains(cur.line) {
            list.append((pos, texts[cur.line]))
            lastLine = cur.line
        }
        var more = false
        for c in cues where c.t > pos + 0.2 {
            if c.line == lastLine { continue }
            lastLine = c.line
            guard c.line >= 0, texts.indices.contains(c.line) else { continue }
            let text = texts[c.line]
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if list.count >= 60 { more = true; break }
            list.append((c.t, text))
        }
        for (i, l) in list.enumerated() {
            let c = UNMutableNotificationContent()
            c.title = l.text
            var lines: [String] = []
            if reading {
                if bodies[l.text] == nil { bodies[l.text] = LyricsIsland.readingText(l.text, song: song) }
                if let r = bodies[l.text], !r.isEmpty { lines.append(r) }
            }
            // (the translation knows a line by its words without the spaces around them)
            if let t = trans[l.text.trimmingCharacters(in: .whitespaces)], !t.isEmpty { lines.append(t) }
            c.body = lines.joined(separator: "\n")
            c.sound = nil
            c.threadIdentifier = "lyrics-\(song.id)"
            c.interruptionLevel = .active
            c.relevanceScore = 1
            // (half a second early: it takes a moment to slide in, and is there as the line starts)
            let wait = l.t - pos - Self.early
            let trigger = wait < 0.5 ? nil : UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
            let id = "lyrics-\(song.id)-\(Int(l.t * 100))-\(i)"
            center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
            if trigger == nil { shownIds.append((id, l.t)) } else { waiting.append(id) }
        }
        planned = (song.id, pos, Date(), list.last?.t ?? pos, more)
    }

    /// the lines sung by now: shown; all but the newest taken away from the notifications, so they don't pile up
    private func tidy(_ pos: Double) {
        var done: [String] = []
        waiting.removeAll { id in
            guard let t = Self.time(id), t - Self.early <= pos else { return false }
            done.append(id)
            return true
        }
        shownIds += done.compactMap { id in Self.time(id).map { (id, $0) } }
        if shownIds.count > 1 {
            let old = shownIds.dropLast().map(\.id)
            center.removeDeliveredNotifications(withIdentifiers: Array(old))
            shownIds = Array(shownIds.suffix(1))
        }
    }

    /// how much earlier than the line each notification comes
    static let early = 0.5

    private static func time(_ id: String) -> Double? {
        let p = id.split(separator: "-")
        guard p.count >= 4, let n = Double(p[p.count - 2]) else { return nil }
        return n / 100
    }
}

/// 設定 → 聲音
struct LyricsNotifySettingsSection: View {
    @AppStorage(LyricsNotify.key) private var on = false
    @AppStorage(LyricsNotify.readingKey) private var reading = true
    @AppStorage(LyricsNotify.transKey) private var trans = false

    var body: some View {
        Section {
            Toggle(tr("歌詞通知"), isOn: $on)
                .onChange(of: on) { _, v in
                    if v { LyricsNotify.shared.ask() } else { LyricsNotify.shared.clear() }
                }
            if on {
                Toggle(tr("通知裡有讀音"), isOn: $reading)
                    .onChange(of: reading) { _, _ in LyricsNotify.shared.replan() }
                Toggle(tr("通知裡有翻譯"), isOn: $trans)
                    .onChange(of: trans) { _, _ in LyricsNotify.shared.replan() }
            }
        } footer: {
            Text(tr("用 Apple Music 聽有對時歌詞的歌，每一行唱到的時候來一個沒有聲音的通知。通知是事先排好交給 iOS 的，所以 App 在背景睡著也會繼續來。App 醒著的時候會跟著歌對時：跳到別的地方、暫停、換歌都會重新排；App 睡著的時候暫停，排好的還是會來，到 App 醒來為止。通知只能是一般的文字，沒有聲調顏色。翻譯如果還沒做，會自動用 AI 翻成在歌詞「譯」那裡選的語言。"))
        }
    }
}
