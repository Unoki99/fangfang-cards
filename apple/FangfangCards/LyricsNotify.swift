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
    nonisolated static let earlyKey = "lyricsNotifyEarly"
    nonisolated static let stopAction = "lyricsStop"
    /// how much earlier than the line each notification comes (設定, 0 to 3 seconds; half a second at first)
    nonisolated static var early: Double { UserDefaults.standard.object(forKey: earlyKey) as? Double ?? 0.5 }
    /// (停止 pressed on a notification: none for this song)
    private static let stoppedKey = "lyricsNotifyStopped"

    private let center = UNUserNotificationCenter.current()
    /// what was handed to iOS: the song, where it was then and when, and the last line's time
    private var planned: (song: Int, pos: Double, at: Date, until: Double, more: Bool)?
    private var waiting: [String] = []
    /// the ones already shown, oldest first (all but the newest taken away)
    private var shownIds: [(id: String, t: Double)] = []
    private var lastCheck = Date.distantPast
    /// (planned without a translation, though one was wanted: planned again once it's made)
    private var noTrans = false
    private var catsSet = false
    /// (a line's reading and translation, worked out once a song)
    private var bodies: [String: String] = [:]
    private var bodiesFor = 0
    /// (the song's language and its lines marked in other languages, when planned: changed in the lyrics, the
    /// readings made again in the new one)
    private var plannedSig = ""
    private func langSig(_ song: LyricHit) -> String {
        "\(SongLanguage.shared.lang(song, Store.shared))|\(SongLanguage.shared.marks(song))"
    }

    /// asked for when the setting is turned on: notifications without sound or badge
    func ask() {
        center.requestAuthorization(options: [.alert]) { _, _ in }
        categories()
    }

    /// the 停止 button under each notification (press and hold, or pull it down)
    func categories() {
        let stop = UNNotificationAction(identifier: Self.stopAction, title: trs("關閉這首歌的通知"), options: [])
        let cat = UNNotificationCategory(identifier: "lyrics", actions: [stop], intentIdentifiers: [], options: [])
        center.getNotificationCategories { have in
            let others = have.filter { $0.identifier != "lyrics" }
            UNUserNotificationCenter.current().setNotificationCategories(others.union([cat]))
        }
    }

    /// 停止 pressed: the ones waiting taken back (all of them, also from before the app was closed), none again
    /// till another song
    func stopForSong(_ song: Int?) {
        let id = song ?? planned?.song ?? LyricsBridge.shared.song?.id
        if let id { UserDefaults.standard.set(id, forKey: Self.stoppedKey) }
        clear()
        center.getPendingNotificationRequests { reqs in
            let ids = reqs.map(\.identifier).filter { $0.hasPrefix("lyrics-") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
        center.getDeliveredNotifications { ns in
            let ids = ns.map(\.request.identifier).filter { $0.hasPrefix("lyrics-") }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        }
        CrashLog.shared.note("歌詞通知：這首歌停止")
    }

    /// (LyricsBridge's clock: about once a second it looks)
    func check(pos: Double, cues: [(t: Double, line: Int, marks: [(f: Double, t: Double)])], texts: [String], song: LyricHit?) {
        let now = Date()
        guard now.timeIntervalSince(lastCheck) >= 1 else { return }
        lastCheck = now
        guard Self.on, let song, !cues.isEmpty else { clear(); return }
        if !catsSet { catsSet = true; categories() }
        // (停止 pressed for this song: none till another)
        if let stopped = UserDefaults.standard.object(forKey: Self.stoppedKey) as? Int {
            if stopped == song.id { if planned != nil { clear() }; return }
            UserDefaults.standard.removeObject(forKey: Self.stoppedKey)
        }
        // (the app kept awake in the background: a jump in the song, a pause, another song seen and followed)
        if SongPlayer.shared.playing { LyricsIsland.shared.keepAwakeForNotify() }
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
            if langSig(song) != plannedSig { redo = true }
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
        let sig = langSig(song)
        if bodiesFor != song.id || sig != plannedSig { bodies = [:]; bodiesFor = song.id }
        plannedSig = sig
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
        // (a line sung soon after the one before: iOS doesn't show a notification that comes while the one before is
        // still sliding in, so the two come as one, at the first's time; at most three together)
        var groups: [(t: Double, last: Double, texts: [String])] = []
        for l in list {
            if var g = groups.last, l.t - g.last < Self.minGap, g.texts.count < 3 {
                g.texts.append(l.text); g.last = l.t
                groups[groups.count - 1] = g
            } else {
                groups.append((l.t, l.t, [l.text]))
            }
        }
        for (i, gr) in groups.enumerated() {
            let l = (t: gr.t, text: gr.texts.joined(separator: "　"))
            let c = UNMutableNotificationContent()
            c.title = l.text
            var lines: [String] = []
            if reading {
                var rs: [String] = []
                for t in gr.texts {
                    if bodies[t] == nil { bodies[t] = LyricsIsland.readingText(t, song: song) }
                    if let r = bodies[t], !r.isEmpty { rs.append(r) }
                }
                if !rs.isEmpty { lines.append(rs.joined(separator: "　")) }
            }
            // (the translation knows a line by its words without the spaces around them)
            let ts = gr.texts.compactMap { trans[$0.trimmingCharacters(in: .whitespaces)] }.filter { !$0.isEmpty }
            if !ts.isEmpty { lines.append(ts.joined(separator: " / ")) }
            c.body = lines.joined(separator: "\n")
            c.sound = nil
            c.threadIdentifier = "lyrics-\(song.id)"
            c.categoryIdentifier = "lyrics"
            c.userInfo = ["song": song.id]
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

    /// (closer than this to the one before: the two lines in one notification)
    static let minGap = 1.2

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
    @AppStorage(LyricsNotify.earlyKey) private var early = 0.5

    var body: some View {
        Section {
            Toggle(tr("歌詞通知"), isOn: $on).tip("歌詞通知")
                .onChange(of: on) { _, v in
                    if v { LyricsNotify.shared.ask() } else { LyricsNotify.shared.clear() }
                }
            if on {
                Toggle(tr("通知裡有讀音"), isOn: $reading).tip("通知裡有讀音")
                    .onChange(of: reading) { _, _ in LyricsNotify.shared.replan() }
                Toggle(tr("通知裡有翻譯"), isOn: $trans).tip("通知裡有翻譯")
                    .onChange(of: trans) { _, _ in LyricsNotify.shared.replan() }
                Stepper(value: $early, in: 0...3, step: 0.1) {
                    Text(tr("比歌詞早 \(String(format: "%.1f", early)) 秒"))
                }.tip("比歌詞早 {0}")
                .onChange(of: early) { _, _ in LyricsNotify.shared.replan() }
            }
        } footer: {
            HelpNote(tr("用 Apple Music 聽有對時歌詞的歌，每一行唱到的時候來一個沒有聲音的通知。通知是事先排好交給 iOS 的，所以 App 在背景睡著也會繼續來。為了跟著歌，App 在背景放一個沒有聲音的音檔保持醒著：跳到別的地方、暫停、換歌都會重新排（暫停一分半之後就不再保持醒著）。按住一個通知可以選「關閉這首歌的通知」。通知只能是一般的文字，沒有聲調顏色。翻譯如果還沒做，會自動用 AI 翻成在歌詞「譯」那裡選的語言。"))
        }
    }
}
