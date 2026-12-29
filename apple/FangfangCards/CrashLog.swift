import MetricKit
import os
import SwiftUI

// MARK: - 當機紀錄 (設定 → 用法及資料來源)
//
// Three kinds of entries, kept in the app's own folder (not synced, not backed up):
// - 當機: iOS's own crash report (MetricKit), given to the app the next time it opens: the kind of crash, the reason,
//   and where in the app it happened (the addresses; Xcode can turn them into lines).
// - 突然結束: the app was open, and the next time it opened it hadn't been closed or sent to the background (a crash,
//   or iOS closing it for using too much memory, which iOS doesn't report as a crash).
// - 在背景被關掉: with 動態島的歌詞 on, the app was closed while in the background (iOS freeing memory; or you swiped
//   it away yourself).
// Each has the last things the app did before (its steps: the screen opened, a dictionary read, Safari's words…).

final class CrashLog: NSObject, MXMetricManagerSubscriber, ObservableObject, @unchecked Sendable {
    static let shared = CrashLog()

    struct Entry: Codable, Identifiable, Hashable {
        var id = UUID()
        let date: Date
        /// crash, ended, background
        let kind: String
        let title: String
        let text: String
    }

    @Published private(set) var entries: [Entry] = []

    private let lock = NSLock()
    private var steps: [String] = []
    private var started = false

    private static let runningKey = "crashLogRunning"
    private static let phaseKey = "crashLogPhase"
    private static let islandKey = "crashLogIsland"

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CrashLogs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private static var entriesFile: URL { folder.appendingPathComponent("entries.json") }
    private static var stepsFile: URL { folder.appendingPathComponent("steps.txt") }
    private static var islandFile: URL { folder.appendingPathComponent("island.txt") }
    private var islandLines: [String]?

    /// 動態島紀錄: what the island was given and when, the silent sound, the app opened, closed and sent to the
    /// background (with 動態島的歌詞 on; the last 600 lines). A gap in the times: the app was asleep, or closed.
    func island(_ s: String) {
        guard LyricsIsland.on else { return }
        let line = Date().formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute().second()) + "  " + s
        lock.lock()
        if islandLines == nil {
            islandLines = ((try? String(contentsOf: Self.islandFile, encoding: .utf8)) ?? "")
                .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        }
        islandLines!.append(line)
        if islandLines!.count > 600 { islandLines!.removeFirst(islandLines!.count - 600) }
        let text = islandLines!.joined(separator: "\n")
        lock.unlock()
        try? text.write(to: Self.islandFile, atomically: true, encoding: .utf8)
    }

    var islandText: String {
        lock.lock(); defer { lock.unlock() }
        if let l = islandLines { return l.joined(separator: "\n") }
        return (try? String(contentsOf: Self.islandFile, encoding: .utf8)) ?? ""
    }

    func clearIsland() {
        lock.lock(); islandLines = []; lock.unlock()
        try? FileManager.default.removeItem(at: Self.islandFile)
        objectWillChange.send()
    }

    /// at launch (FangfangCardsApp)
    func start() {
        guard !started else { return }
        started = true
        if let d = try? Data(contentsOf: Self.entriesFile), let e = try? JSONDecoder().decode([Entry].self, from: d) {
            entries = e
        }
        let ud = UserDefaults.standard
        let before = (try? String(contentsOf: Self.stepsFile, encoding: .utf8)) ?? ""
        // (the last time: still running when it ended, and how)
        let lastPhase = ud.string(forKey: Self.phaseKey) ?? ""
        let wasRunning = ud.bool(forKey: Self.runningKey)
        if wasRunning {
            let phase = ud.string(forKey: Self.phaseKey) ?? ""
            if phase == "active" || phase == "inactive" {
                add(Entry(date: Date(), kind: "ended", title: trs("App 意外結束"),
                          text: trs("上次 App 開著，沒有關掉也沒有到背景就結束了：可能是當機，或是 iOS 因為用太多記憶體把它關掉。iOS 的當機報告如果有，會另外出現在這裡（有時候要等一下）。")
                            + "\n\n" + trs("結束前：") + "\n" + before))
            } else if phase == "background", ud.bool(forKey: Self.islandKey) {
                add(Entry(date: Date(), kind: "background", title: trs("在背景被關掉"),
                          text: trs("動態島的歌詞開著，App 在背景的時候結束了：iOS 為了記憶體把它關掉，或是你自己滑掉的。")
                            + "\n\n" + trs("結束前：") + "\n" + before))
            }
        }
        ud.set(true, forKey: Self.runningKey)
        ud.set("active", forKey: Self.phaseKey)
        lock.lock(); steps = []; lock.unlock()
        let info = Bundle.main.infoDictionary
        note("打開 App " + (info?["CFBundleShortVersionString"] as? String ?? "") + " (" + (info?["CFBundleVersion"] as? String ?? "") + ")")
        island("打開 App" + (!wasRunning ? "" : lastPhase == "background" ? "（上次在背景的時候被關掉）" : "（上次開著的時候突然結束）"))
        MXMetricManager.shared.add(self)
        // (iOS asking for memory back: often what comes before being closed)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            CrashLog.shared.note("iOS：記憶體不夠")
            CrashLog.shared.island("iOS：記憶體不夠")
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            UserDefaults.standard.set(false, forKey: CrashLog.runningKey)
        }
        // (the Mac: a scroll that would have ended the app: ScrollGuard.m)
        NotificationCenter.default.addObserver(forName: Notification.Name("ffScrollCaught"), object: nil, queue: .main) { n in
            let text = n.userInfo?["text"] as? String ?? ""
            CrashLog.shared.note("捲動的例外")
            CrashLog.shared.add(Entry(date: Date(), kind: "caught", title: trs("已攔截的捲動當機"), text: text))
        }
        NSSetUncaughtExceptionHandler { e in
            CrashLog.shared.note("例外：" + e.name.rawValue + " " + (e.reason ?? ""))
        }
    }

    /// the app open, in the background…
    func phase(_ p: ScenePhase) {
        let s: String
        switch p {
        case .active: s = "active"
        case .inactive: s = "inactive"
        default: s = "background"
        }
        UserDefaults.standard.set(s, forKey: Self.phaseKey)
        UserDefaults.standard.set(LyricsIsland.on, forKey: Self.islandKey)
        note((s == "active" ? "App 開著" : s == "inactive" ? "App 暫停" : "App 到背景") + Self.memory)
        watch(s == "active")
        island(s == "active" ? "App 開著" : s == "inactive" ? "App 暫停" : "App 到背景")
    }

    /// the memory iOS still lets the app have, for a step ("" where it can't be told: the Mac)
    static var memory: String {
        let left = os_proc_available_memory()
        return left > 0 ? "（記憶體還有 \(left / 1_048_576) MB）" : ""
    }

    private var watcher: DispatchSourceTimer?
    private let watchQueue = DispatchQueue(label: "crashlog.watch", qos: .utility)

    /// while the app is open: whether the screen still answers, asked every 2 seconds. One that doesn't for 4 seconds is
    /// written down (it stopped, it answered again), so a freeze can be told from a crash
    private func watch(_ on: Bool) {
        watchQueue.async { [self] in
            watcher?.cancel(); watcher = nil
            guard on else { return }
            let state = WatchState()
            let t = DispatchSource.makeTimerSource(queue: watchQueue)
            t.schedule(deadline: .now() + 2, repeating: 2)
            t.setEventHandler { [weak self] in
                guard let self else { return }
                if let since = state.asked {
                    if !state.told, Date().timeIntervalSince(since) >= 4 {
                        state.told = true
                        self.note("畫面沒有反應" + Self.memory)
                    }
                    return
                }
                state.asked = Date()
                DispatchQueue.main.async { [weak self] in
                    self?.watchQueue.async {
                        if state.told, let since = state.asked {
                            self?.note(String(format: "畫面又有反應了：%.0f 秒", Date().timeIntervalSince(since)))
                        }
                        state.asked = nil; state.told = false
                    }
                }
            }
            t.resume()
            watcher = t
        }
    }
    /// (used on watchQueue only)
    private final class WatchState: @unchecked Sendable {
        var asked: Date?
        var told = false
    }

    /// one step the app took (kept: the last 200, written down at once, so they're there after a crash)
    func note(_ s: String) {
        let line = Date().formatted(.dateTime.hour().minute().second()) + "  " + s
        lock.lock()
        steps.append(line)
        if steps.count > 200 { steps.removeFirst(steps.count - 200) }
        let text = steps.joined(separator: "\n")
        lock.unlock()
        try? text.write(to: Self.stepsFile, atomically: true, encoding: .utf8)
    }

    // MARK: iOS's crash reports

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for p in payloads {
            for c in p.crashDiagnostics ?? [] {
                var lines: [String] = []
                lines.append(trs("版本：") + c.applicationVersion)
                if let t = c.exceptionType { lines.append("Exception Type: \(t) (\(Self.exceptionName(t.intValue)))") }
                if let code = c.exceptionCode { lines.append("Exception Code: \(code)") }
                if let s = c.signal { lines.append("Signal: \(s) (\(Self.signalName(s.intValue)))") }
                if let r = c.terminationReason { lines.append("Termination Reason: " + r) }
                if let v = c.virtualMemoryRegionInfo { lines.append("VM Region: " + v) }
                if #available(iOS 17.0, *), let e = c.exceptionReason {
                    lines.append("Exception: " + e.exceptionName + " " + e.composedMessage)
                }
                lines.append("")
                lines.append("Call stack:")
                lines.append(Self.frames(c.callStackTree))
                let kind = c.signal.map { Self.signalName($0.intValue) } ?? c.exceptionType.map { Self.exceptionName($0.intValue) } ?? ""
                let entry = Entry(date: p.timeStampEnd, kind: "crash", title: trs("當機") + (kind.isEmpty ? "" : "：" + kind),
                                  text: lines.joined(separator: "\n"))
                DispatchQueue.main.async { CrashLog.shared.add(entry) }
            }
        }
    }

    /// the crashed thread's frames, one a line: the file of code (the app, or iOS's) and the place in it
    private static func frames(_ tree: MXCallStackTree) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: tree.jsonRepresentation()) as? [String: Any],
              let stacks = obj["callStacks"] as? [[String: Any]] else {
            return String(data: tree.jsonRepresentation(), encoding: .utf8) ?? ""
        }
        var out: [String] = []
        for (i, st) in stacks.enumerated() {
            let crashed = st["threadAttributed"] as? Bool ?? false
            guard crashed || stacks.count == 1 else { continue }
            out.append("Thread \(i)\(crashed ? " (crashed)" : ""):")
            var frame = (st["callStackRootFrames"] as? [[String: Any]])?.first
            var n = 0
            while let f = frame, n < 60 {
                let name = f["binaryName"] as? String ?? "?"
                let off = f["offsetIntoBinaryTextSegment"] as? Int ?? 0
                let addr = f["address"] as? Int ?? 0
                out.append(String(format: "%2d  %@  0x%llx + %d", n, name, addr, off))
                frame = (f["subFrames"] as? [[String: Any]])?.first
                n += 1
            }
        }
        return out.isEmpty ? (String(data: tree.jsonRepresentation(), encoding: .utf8) ?? "") : out.joined(separator: "\n")
    }

    private static func signalName(_ s: Int) -> String {
        switch s {
        case 4: return "SIGILL"
        case 5: return "SIGTRAP"
        case 6: return "SIGABRT"
        case 9: return "SIGKILL"
        case 10: return "SIGBUS"
        case 11: return "SIGSEGV"
        default: return "signal \(s)"
        }
    }

    private static func exceptionName(_ t: Int) -> String {
        switch t {
        case 1: return "EXC_BAD_ACCESS"
        case 2: return "EXC_BAD_INSTRUCTION"
        case 3: return "EXC_ARITHMETIC"
        case 6: return "EXC_BREAKPOINT"
        case 10: return "EXC_CRASH"
        case 11: return "EXC_RESOURCE"
        case 12: return "EXC_GUARD"
        default: return "exception \(t)"
        }
    }

    // MARK: the list

    private func add(_ e: Entry) {
        entries.insert(e, at: 0)
        if entries.count > 30 { entries.removeLast(entries.count - 30) }
        save()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(entries) { try? d.write(to: Self.entriesFile, options: .atomic) }
    }
}

/// 設定 → 用法及資料來源 → 當機紀錄
struct CrashLogView: View {
    @ObservedObject private var log = CrashLog.shared
    @State private var asking = false

    var body: some View {
        List {
            Section {
                HelpNote(tr("App 當機或突然結束的時候，下次打開會記在這裡，連同結束前做的事。iOS 自己的當機報告有時候隔一下才會給 App。點一筆可以複製或分享，傳給開發的人。"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
            }
            if LyricsIsland.on || !log.islandText.isEmpty {
                Section {
                    NavigationLink {
                        CrashLogEntryView(entry: CrashLog.Entry(date: Date(), kind: "island", title: trs("動態島紀錄"),
                                                                text: log.islandText.isEmpty ? trs("還沒有紀錄。") : log.islandText),
                                          clear: { log.clearIsland() })
                    } label: {
                        Text(tr("動態島紀錄")).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                    }.tip("動態島紀錄")
                } footer: {
                    HelpNote(tr("動態島的歌詞每一次換行、App 打開或到背景、靜音音檔停了又播放，都記在這裡。歌詞停住的時候，看那個時間前後：中間沒有紀錄，表示 App 在睡或被關掉了。"))
                }
            }
            if log.entries.isEmpty {
                Section {
                    Text(tr("沒有當機紀錄")).ffFont(.subheadline).foregroundStyle(T.muted)
                }
            } else {
                Section {
                    ForEach(log.entries) { e in
                        NavigationLink { CrashLogEntryView(entry: e) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(e.title).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                                Text(e.date.formatted(date: .abbreviated, time: .standard)).ffFont(.caption).foregroundStyle(T.muted)
                            }
                        }.tip("#紀錄")
                    }
                    .onDelete { ix in for i in ix { log.remove(log.entries[i].id) } }
                }
                Section {
                    Button(role: .destructive) { asking = true } label: { Text(tr("清除當機紀錄")) }.tip("清除當機紀錄")
                        .confirmationDialog(tr("清除當機紀錄"), isPresented: $asking) {
                            Button(tr("清除"), role: .destructive) { log.clear() }
                        }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("當機紀錄"))
    }
}

private struct CrashLogEntryView: View {
    let entry: CrashLog.Entry
    var clear: (() -> Void)? = nil
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss

    private var full: String {
        entry.title + "\n" + entry.date.formatted(date: .abbreviated, time: .standard) + "\n\n" + entry.text
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = full
                        copied = true
                    } label: { Label(copied ? tr("已複製") : tr("複製"), systemImage: copied ? "checkmark" : "doc.on.doc") }.tip("已複製")
                    .softButton()
                    ShareLink(item: full) { Label(tr("分享"), systemImage: "square.and.arrow.up") }.tip("分享")
                        .softButton()
                    if let clear {
                        Button { clear(); dismiss() } label: { Label(tr("清除"), systemImage: "trash") }.tip("清除")
                            .softButton()
                    }
                }
                Text(full)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(T.glyph)
                    .textSelection(.enabled)
            }
            .padding()
        }
        .appBackground()
        .navigationTitle(entry.title)
    }
}
