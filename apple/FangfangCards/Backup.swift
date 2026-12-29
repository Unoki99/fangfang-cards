import Foundation
import UIKit
import CryptoKit

/// Automatic backup to a folder the user picks once (e.g. iCloud Drive).
/// Each device writes its own file there; other devices' files are merged in,
/// so iPhone and iPad stay in step through the same folder.
extension Store {
    private static let bookmarkKey = "backupBookmark"
    /// (each user's own: the first user's are the old names, 方方詞卡-…; see Profiles)
    private static var prefix: String { Profiles.prefixNow }

    /// another user: the files merged last are theirs
    func resetSyncMerged() {
        SyncState.merged = SyncState.kept()
    }

    var syncDevices: Bool {
        get { UserDefaults.standard.object(forKey: "syncDevices") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "syncDevices") }
    }

    /// e.g. 方方詞卡-iPhone-3F2A.json
    private var ownFileName: String {
        let id = UIDevice.current.identifierForVendor?.uuidString.prefix(4) ?? "0000"
        #if targetEnvironment(macCatalyst)
        let model = "Mac"
        #else
        let model = UIDevice.current.model
        #endif
        return Self.prefix + model + "-" + id + ".json"
    }

    var backupFolderURL: URL? {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale, let fresh = try? url.bookmarkData() {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }
        return url
    }

    func restoreBackupState() {
        backupFolderName = backupFolderURL?.lastPathComponent
        if let t = UserDefaults.standard.object(forKey: "lastBackup") as? Double {
            lastBackup = Date(timeIntervalSince1970: t)
        }
    }

    /// called with the folder chosen in 設定
    func setBackupFolder(_ url: URL) -> String {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData() else { return tr("無法使用這個資料夾") }
        UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        backupFolderName = url.lastPathComponent
        // (the app installed again: this device's own file from before is read too, not written over)
        return syncNow(own: true)
    }

    func clearBackupFolder() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        backupFolderName = nil
    }

    /// the same as syncNow, with the folder's files read and written off the main thread: iCloud can make a file
    /// wait (not downloaded, another device writing it), and the app opening must not wait with it (iOS closes an app
    /// that doesn't open within 10 seconds). `done` is told what happened.
    func syncSoon(_ done: ((String) -> Void)? = nil) {
        guard loaded else { return }
        guard let folder = backupFolderURL else { done?(tr("尚未選擇備份資料夾")); return }
        // (asked by the app starting or coming to the front before the dictionary is usable: after, once)
        if SyncState.held && done == nil { SyncState.askedWhileHeld = true; return }
        if let done { SyncState.waiters.append(done) }
        if SyncState.running { SyncState.again = true; return }
        SyncState.running = true
        SyncState.again = false
        let devices = syncDevices
        let own = ownFileName
        let prefix = Self.prefix
        CrashLog.shared.note("備份與同步：開始")
        DictOpenInfo.mark("同步開始")
        // (the app sent to the background meanwhile: iOS gives it a little longer to finish)
        let bg = UIApplication.shared.beginBackgroundTask(withName: "sync") {}
        Task.detached(priority: .utility) {
            let ok = folder.startAccessingSecurityScopedResource()
            let others = devices ? Store.readOthers(folder, prefix: prefix, own: own) : []
            let lyrics = OwnLyrics.scan(folder)
            let users = Profiles.readShared(folder)
            if ok { folder.stopAccessingSecurityScopedResource() }
            // (the other devices' files read here, off the main thread: at start-up the app stood still meanwhile;
            // one that's the same as when it was last merged is left: nothing new in it)
            let prints = others.map { d in SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
            let before = await MainActor.run { SyncState.merged }
            let fresh = zip(others, prints).filter { !before.contains($0.1) }.map(\.0)
            let theirs = SendBox(fresh.compactMap { d -> [String: Any]? in
                guard let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      obj["app"] as? String == "fangfang-cards" else { return nil }
                return obj
            })
            // (every device's users: see Profiles)
            let usersOut = await MainActor.run { Profiles.shared.merge(users) }
            let (obj, plan, changed, came) = await MainActor.run { () -> (SendBox<[String: Any]>, OwnLyrics.Plan, Int, Int) in
                DictOpenInfo.mark("同步：合併其他裝置的（\(theirs.v.count) 個有改過）")
                var changed = 0
                for o in theirs.v { changed += self.mergeProgress(o) }
                if changed > 0 { self.save() }
                SyncState.merged = Set(prints)
                UserDefaults.standard.set(prints, forKey: "syncMergedFiles")
                UserDefaults.standard.set(SyncState.build, forKey: "syncMergedBuild")
                let r = OwnLyrics.shared.apply(lyrics)
                // (lyrics from another device for the song playing: used now)
                if r.came > 0 { OwnLyrics.shared.refreshPlaying() }
                DictOpenInfo.mark("同步：合併好了")
                let b = SendBox(self.backupObject())
                DictOpenInfo.mark("同步：備份資料做好了")
                return (b, r.plan, changed, r.came)
            }
            let data = Store.serialize(obj.v)
            let ok2 = folder.startAccessingSecurityScopedResource()
            OwnLyrics.perform(plan)
            let wrote = Store.writeOwn(data, folder: folder, own: own)
            if !usersOut.isEmpty { Profiles.writeShared(folder, usersOut) }
            if ok2 { folder.stopAccessingSecurityScopedResource() }
            await MainActor.run {
                let msg: String
                if !wrote {
                    msg = tr("備份失敗：無法寫入「\(folder.lastPathComponent)」，請重新選擇")
                } else {
                    self.lastBackup = Date()
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastBackup")
                    if came > 0 && changed == 0 { msg = tr("已同步：更新 \(String(came)) 首歌詞") }
                    else { msg = changed > 0 ? tr("已同步：更新 \(String(changed)) 個詞") : tr("已備份到「\(folder.lastPathComponent)」") }
                }
                CrashLog.shared.note("備份與同步：好了")
                let waiters = SyncState.waiters
                SyncState.waiters = []
                SyncState.running = false
                for w in waiters { w(msg) }
                if SyncState.again { self.syncSoon() }
                UIApplication.shared.endBackgroundTask(bg)
            }
        }
    }

    /// (off the main thread) the other devices' files, as they are
    nonisolated private static func readOthers(_ folder: URL, prefix: String, own: String) -> [Data] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
        var out: [Data] = []
        for u in items {
            let name = u.lastPathComponent
            if name.hasPrefix(".") && name.hasSuffix(".icloud") {
                // another device's file that iCloud hasn't downloaded yet: fetch it for next time
                let real = folder.appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count)))
                try? fm.startDownloadingUbiquitousItem(at: real)
                continue
            }
            guard name.hasPrefix(prefix), name.hasSuffix(".json"), name != own else { continue }
            var err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { v in
                if let d = try? Data(contentsOf: v) { out.append(d) }
            }
        }
        // (Safari 查詞's files: only the newest of each add-on is kept, as in syncNow)
        var addOn: [String: [(URL, Date)]] = [:]
        for u in items {
            let name = u.lastPathComponent
            guard name.hasPrefix(prefix + "查詞-"), name.hasSuffix(".json"),
                  let m = name.range(of: "^" + NSRegularExpression.escapedPattern(for: prefix) + "查詞-[^-]+-[0-9A-F]{4}", options: .regularExpression) else { continue }
            let t = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            addOn[String(name[m]), default: []].append((u, t))
        }
        for (_, fs) in addOn where fs.count > 1 {
            for (u, _) in fs.sorted(by: { $0.1 > $1.1 }).dropFirst() { try? fm.removeItem(at: u) }
        }
        return out
    }

    /// (off the main thread) our file, and one dated copy a day (the newest 14 kept)
    nonisolated private static func writeOwn(_ data: Data, folder: URL, own: String) -> Bool {
        func put(_ url: URL) -> Bool {
            var ok = false
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
                ok = (try? data.write(to: u, options: .atomic)) != nil
            }
            return ok
        }
        guard put(folder.appendingPathComponent(own)) else { return false }
        let fm = FileManager.default
        let old = folder.appendingPathComponent("方方詞卡舊備份", isDirectory: true)
        try? fm.createDirectory(at: old, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let base = String(own.dropLast(".json".count))
        _ = put(old.appendingPathComponent(base + "-" + f.string(from: Date()) + ".json"))
        if let all = try? fm.contentsOfDirectory(atPath: old.path) {
            let mine = all.filter { $0.hasPrefix(base + "-") && $0.hasSuffix(".json") }.sorted()
            for n in mine.dropLast(14) { try? fm.removeItem(at: old.appendingPathComponent(n)) }
        }
        return true
    }

    /// merge other devices' files, then write ours (+ one dated copy per day)
    @discardableResult
    func syncNow(own: Bool = false) -> String {
        guard loaded else { return "" }
        guard let folder = backupFolderURL else { return tr("尚未選擇備份資料夾") }
        let ok = folder.startAccessingSecurityScopedResource()
        defer { if ok { folder.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        var changed = 0

        if syncDevices || own {
            let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
            for u in items {
                let name = u.lastPathComponent
                if name.hasPrefix(".") && name.hasSuffix(".icloud") {
                    // another device's file that iCloud hasn't downloaded yet: fetch it for next time
                    let real = folder.appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count)))
                    try? fm.startDownloadingUbiquitousItem(at: real)
                    continue
                }
                guard name.hasPrefix(Self.prefix), name.hasSuffix(".json"), name == ownFileName ? own : syncDevices else { continue }
                if let d = coordinatedRead(u),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   obj["app"] as? String == "fangfang-cards" {
                    changed += mergeProgress(obj)
                }
            }
            if changed > 0 { save() }
            // (Safari 查詞 saves its file as a download: where one of that name is there already, Safari keeps both,
            // 方方詞卡-查詞-Safari-AB12-1.json. Merged above; only the newest of each add-on is kept)
            var addOn: [String: [(URL, Date)]] = [:]
            for u in items {
                let name = u.lastPathComponent
                guard name.hasPrefix(Self.prefix + "查詞-"), name.hasSuffix(".json"),
                      let m = name.range(of: "^" + NSRegularExpression.escapedPattern(for: Self.prefix) + "查詞-[^-]+-[0-9A-F]{4}", options: .regularExpression) else { continue }
                let t = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                addOn[String(name[m]), default: []].append((u, t))
            }
            for (_, fs) in addOn where fs.count > 1 {
                for (u, _) in fs.sorted(by: { $0.1 > $1.1 }).dropFirst() { try? fm.removeItem(at: u) }
            }
        }
        // 自己的歌詞: the 歌詞 folder beside the backups
        let lyricsIn = OwnLyrics.shared.sync(in: folder)
        // (every device's users: see Profiles)
        Profiles.writeShared(folder, Profiles.shared.merge(Profiles.readShared(folder)))

        let data = backupData()
        guard coordinatedWrite(data, to: folder.appendingPathComponent(ownFileName)) else {
            return tr("備份失敗：無法寫入「\(folder.lastPathComponent)」，請重新選擇")
        }

        // one dated copy per day in a sub-folder, keeping the newest 14
        let old = folder.appendingPathComponent("方方詞卡舊備份", isDirectory: true)
        try? fm.createDirectory(at: old, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let base = String(ownFileName.dropLast(".json".count))
        let dated = old.appendingPathComponent(base + "-" + f.string(from: Date()) + ".json")
        _ = coordinatedWrite(data, to: dated)
        if let all = try? fm.contentsOfDirectory(atPath: old.path) {
            let mine = all.filter { $0.hasPrefix(base + "-") && $0.hasSuffix(".json") }.sorted()
            for n in mine.dropLast(14) { try? fm.removeItem(at: old.appendingPathComponent(n)) }
        }

        lastBackup = Date()
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastBackup")
        if lyricsIn > 0 && changed == 0 { return tr("已同步：更新 \(String(lyricsIn)) 首歌詞") }
        return changed > 0 ? tr("已同步：更新 \(String(changed)) 個詞") : tr("已備份到「\(folder.lastPathComponent)」")
    }

    private func coordinatedRead(_ url: URL) -> Data? {
        var out: Data?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
            out = try? Data(contentsOf: u)
        }
        return out
    }

    private func coordinatedWrite(_ data: Data, to url: URL) -> Bool {
        var ok = false
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
            ok = (try? data.write(to: u, options: .atomic)) != nil
        }
        return ok
    }
}

/// (syncSoon: one at a time; asked again meanwhile: once more after)
@MainActor
private enum SyncState {
    static var running = false
    static var again = false
    static var waiters: [(String) -> Void] = []
    /// (the app starting: no sync until its dictionary can be used — merging held the main thread for seconds and
    /// the dictionary waited for it; asked for meanwhile: done once, then)
    static var held = true
    static var askedWhileHeld = false
    /// the other devices' files as they were when last put together with these (their fingerprints): one that
    /// hasn't changed isn't merged again
    static var merged: Set<String> = kept()
    /// (put together by another version of the app: read again, that one may not have known everything in them)
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    static func kept() -> Set<String> {
        guard UserDefaults.standard.string(forKey: "syncMergedBuild") == build else { return [] }
        return Set(UserDefaults.standard.stringArray(forKey: "syncMergedFiles") ?? [])
    }
}

extension Store {
    /// the app's dictionary can be used: the sync held back at the start goes now
    func releaseStartSync() {
        guard SyncState.held else { return }
        SyncState.held = false
        if SyncState.askedWhileHeld { SyncState.askedWhileHeld = false; syncSoon() }
    }
}


/// something handed between the main thread and the background as it is (the backup's JSON objects: read and made
/// on one side, used on the other, never both at once)
struct SendBox<T>: @unchecked Sendable {
    let v: T
    init(_ v: T) { self.v = v }
}
