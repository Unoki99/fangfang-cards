import SwiftUI
import UIKit

// MARK: - 使用者: several people on one device, each with their own progress, notes and settings
//
// No accounts: a user is a name and one of the app's eight colours (the highlighter colours), shown on the circle at
// the top left of every page. There's always one: the app asks for the first before anything else (the data already
// on the device becomes that user's).
//
// How it's kept: the user using the app has their files where the app has always kept them (progress.json, the notes,
// the 語法點, …) and their settings in the app's settings. Switching user puts those away into
// Application Support/Profiles/<id>/ (the settings as settings.plist) and brings the other user's back. So everything
// in the app works as before, for whoever is using it.
//
// 備份與同步: the first user ("main") keeps the backup files' old names (方方詞卡-<device>.json), the others have
// their own (方方詞卡@<id>-<device>.json), so one user's words never go into another's. The users themselves are
// in 方方詞卡-使用者.json in the same folder, so every device has the same users.
// Safari 查詞 / the browser add-on have the same users: what's chosen there comes with its user's id (p=…), and the
// app switches to that user before taking it in.

struct UserProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// 0–7: NoteMarkStyle's colours
    var color: Int
    /// last changed (seconds): the newest one wins between devices
    var at: Double = 0
    /// deleted (kept as a mark, so other devices delete it too)
    var gone: Bool? = nil
}

@MainActor
final class Profiles: ObservableObject {
    static let shared = Profiles()
    nonisolated static let listKey = "profilesList"
    nonisolated static let currentKey = "profileCurrent"
    nonisolated static let mainId = "main"
    /// the file in the backup folder with every device's users
    nonisolated static let sharedFile = "方方詞卡-使用者.json"

    @Published private(set) var list: [UserProfile] = []
    @Published private(set) var currentId = ""
    /// changes on every switch: every page is made again
    @Published private(set) var version = 0

    var visible: [UserProfile] { list.filter { $0.gone != true } }
    var current: UserProfile? { visible.first { $0.id == currentId } }
    /// no user yet: the app asks for one before anything else
    var needsFirst: Bool { current == nil }

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.listKey), let l = try? JSONDecoder().decode([UserProfile].self, from: d) { list = l }
        currentId = UserDefaults.standard.string(forKey: Self.currentKey) ?? ""
    }

    private func write() {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: Self.listKey) }
        UserDefaults.standard.set(currentId, forKey: Self.currentKey)
    }

    static func colour(_ i: Int) -> Color { NoteMarkStyle.base(i) }
    static var colourCount: Int { NoteMarkStyle.colours.count }

    /// the backup files' names start with this (the first user's are the old names)
    nonisolated static func backupPrefix(_ id: String) -> String { id.isEmpty || id == mainId ? "方方詞卡-" : "方方詞卡@" + id + "-" }
    /// the user using the app's (read from the settings: also off the main thread)
    nonisolated static var prefixNow: String { backupPrefix(UserDefaults.standard.string(forKey: currentKey) ?? "") }

    // MARK: making, changing, deleting

    /// a new user, used from now on. The first one takes the data already on the device.
    func create(name: String, color: Int) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date().timeIntervalSince1970
        if currentId.isEmpty {
            // (the data on this device is the first user's: they're made now, or are known from the backup folder)
            if visible.contains(where: { $0.id == Self.mainId }) {
                currentId = Self.mainId
            } else {
            // (a user of this id may be known from the backup folder, deleted: made again)
            list.removeAll { $0.id == Self.mainId }
            list.append(UserProfile(id: Self.mainId, name: n, color: color, at: now))
            currentId = Self.mainId
            write()
            version += 1
            Store.shared.syncSoon()
            return
            }
        }
        var id = ""
        repeat { id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)).lowercased() } while list.contains { $0.id == id }
        list.append(UserProfile(id: id, name: n, color: color, at: now))
        write()
        switchTo(id)
    }

    /// the first start on this device, with users known from the backup folder: one of them chosen (the data on
    /// this device is the first user's)
    func choose(_ id: String) {
        if currentId.isEmpty {
            currentId = Self.mainId
            if id == Self.mainId { write(); version += 1; Store.shared.syncSoon(); return }
        }
        switchTo(id)
    }

    /// a user that came with a word list from the browser add-on, not known here yet
    func adopt(id: String, name: String, color: Int) {
        guard !id.isEmpty, !list.contains(where: { $0.id == id && $0.gone != true }) else { return }
        list.removeAll { $0.id == id }
        list.append(UserProfile(id: id, name: name.isEmpty ? id : name, color: color, at: Date().timeIntervalSince1970))
        write()
    }

    func update(_ id: String, name: String, color: Int) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { list[i].name = n }
        list[i].color = color
        list[i].at = Date().timeIntervalSince1970
        write()
        objectWillChange.send()
        Store.shared.syncSoon()
    }

    /// another user's everything taken away (not the one using the app)
    func delete(_ id: String) {
        guard id != currentId, let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].gone = true
        list[i].at = Date().timeIntervalSince1970
        try? FileManager.default.removeItem(at: Self.stash(id))
        write()
        Store.shared.syncSoon()
    }

    // MARK: switching

    /// the files that belong to a user (where the app keeps them)
    private static var files: [URL] {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let sup = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return [docs.appendingPathComponent("progress.json")]
            + ["notes.json", "notesDeleted.json", "noteVersions.json", "grammarPoints.json", "grammarPointsDeleted.json",
               "videoWords.json", "background.jpg"].map { sup.appendingPathComponent($0) }
    }
    /// where a user's things are kept while someone else uses the app
    private static func stash(_ id: String) -> URL {
        let sup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return sup.appendingPathComponent("Profiles", isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }

    /// the settings that are the device's, not a user's (the users themselves, the backup folder, the crash log)
    private static let deviceKeys: Set<String> = [listKey, currentKey, "backupBookmark", "syncDevices",
                                                  "crashLogIsland", "crashLogPhase", "crashLogRunning"]
    /// the app's own settings (the system's start with a capital letter, or com.apple…)
    private static func isUsers(_ key: String) -> Bool {
        guard let c = key.unicodeScalars.first, CharacterSet.lowercaseLetters.contains(c), c.isASCII else { return false }
        return !key.hasPrefix("com.") && !deviceKeys.contains(key)
    }

    func switchTo(_ id: String) {
        guard id != currentId, visible.contains(where: { $0.id == id }) || id == Self.mainId else { return }
        let store = Store.shared
        store.saveNow()
        let fm = FileManager.default
        // 1. the user leaving: their files and settings put away
        if !currentId.isEmpty {
            let out = Self.stash(currentId)
            try? fm.createDirectory(at: out, withIntermediateDirectories: true)
            for f in Self.files {
                let to = out.appendingPathComponent(f.lastPathComponent)
                try? fm.removeItem(at: to)
                if fm.fileExists(atPath: f.path) { try? fm.moveItem(at: f, to: to) }
            }
            let dom = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
            let mine = dom.filter { Self.isUsers($0.key) }
            if let d = try? PropertyListSerialization.data(fromPropertyList: mine, format: .binary, options: 0) {
                try? d.write(to: out.appendingPathComponent("settings.plist"), options: .atomic)
            }
            for k in mine.keys { UserDefaults.standard.removeObject(forKey: k) }
        }
        // 2. the user coming: theirs brought back (a new user: nothing, the app as it is when first installed)
        let from = Self.stash(id)
        for f in Self.files {
            try? fm.removeItem(at: f)
            let src = from.appendingPathComponent(f.lastPathComponent)
            if fm.fileExists(atPath: src.path) { try? fm.moveItem(at: src, to: f) }
        }
        if let d = try? Data(contentsOf: from.appendingPathComponent("settings.plist")),
           let s = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] {
            for (k, v) in s where Self.isUsers(k) { UserDefaults.standard.set(v, forKey: k) }
        }
        try? fm.removeItem(at: from.appendingPathComponent("settings.plist"))
        currentId = id
        write()
        // 3. everything read again
        Notes.shared.reload()
        NoteVersions.shared.reload()
        GrammarPoints.shared.reload()
        VideoWords.shared.reload()
        LookupHistory.shared.reload()
        store.reloadForProfile()
        version += 1
        store.syncSoon()
    }

    // MARK: every device's users (備份與同步)

    /// (off the main thread) the users in the backup folder
    nonisolated static func readShared(_ folder: URL) -> [UserProfile] {
        let u = folder.appendingPathComponent(sharedFile)
        var out: [UserProfile] = []
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { v in
            guard let d = try? Data(contentsOf: v),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let l = o["users"], let dd = try? JSONSerialization.data(withJSONObject: l),
                  let ps = try? JSONDecoder().decode([UserProfile].self, from: dd) else { return }
            out = ps
        }
        return out
    }

    /// (off the main thread) this device's users written into the folder
    nonisolated static func writeShared(_ folder: URL, _ list: [UserProfile]) {
        guard !list.isEmpty, let l = try? JSONEncoder().encode(list), let arr = try? JSONSerialization.jsonObject(with: l) else { return }
        let o: [String: Any] = ["app": "fangfang-profiles", "users": arr]
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted]) else { return }
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(sharedFile), options: .forReplacing, error: &err) { u in
            try? d.write(to: u, options: .atomic)
        }
    }

    /// the folder's users merged in (each user as it was changed last) → the list to write back
    func merge(_ theirs: [UserProfile]) -> [UserProfile] {
        var changed = false
        for p in theirs {
            if let i = list.firstIndex(where: { $0.id == p.id }) {
                if p.at > list[i].at {
                    // (the one using the app isn't deleted from under them)
                    if p.gone == true && p.id == currentId { continue }
                    list[i] = p; changed = true
                }
            } else { list.append(p); changed = true }
        }
        if changed { write(); objectWillChange.send() }
        return list
    }
}

// MARK: - the circle

/// the user's circle: their colour, the first letter of their name
struct ProfileCircle: View {
    let profile: UserProfile?
    var size: CGFloat = 26
    var body: some View {
        let c = Profiles.colour(profile?.color ?? 2)
        ZStack {
            Circle().fill(c)
            Text(String((profile?.name ?? "").prefix(1)))
                .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.black.opacity(0.75))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - choosing and making users (at the top of 我的進度)

struct ProfileSwitcher: View {
    @ObservedObject private var profiles = Profiles.shared
    @State private var editing: UserProfile?
    @State private var adding = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(profiles.visible) { p in
                    let on = p.id == profiles.currentId
                    // (the one in use, tapped again: its name and colour to change)
                    Button { if on { editing = p } else { profiles.switchTo(p.id) } } label: {
                        VStack(spacing: 4) {
                            ProfileCircle(profile: p, size: 44)
                                .padding(3)
                                .overlay(Circle().stroke(on ? Profiles.colour(p.color) : .clear, lineWidth: 2.5))
                                .overlay(alignment: .bottomTrailing) {
                                    if on {
                                        Image(systemName: "pencil").font(.system(size: 10, weight: .bold)).foregroundStyle(T.glyph)
                                            .frame(width: 20, height: 20)
                                            .background(Circle().fill(T.fn))
                                            .overlay(Circle().stroke(T.fnEdge, lineWidth: 1))
                                    }
                                }
                            Text(p.name).ffFont(.caption, on ? .semibold : .regular).foregroundStyle(on ? T.glyph : T.muted).lineLimit(1)
                        }
                        .frame(width: 64)
                    }.tip("#使用者")
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { editing = p } label: { Label(tr("編輯"), systemImage: "pencil") }
                        if !on {
                            Button(role: .destructive) { profiles.delete(p.id) } label: { Label(tr("刪除"), systemImage: "trash") }
                        }
                    }
                }
                Button { adding = true } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.glyph)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(T.fn.opacity(0.8)))
                            .overlay(Circle().stroke(T.fnEdge, lineWidth: 1))
                            .padding(3)
                        Text(tr("新增")).ffFont(.caption).foregroundStyle(T.muted)
                    }
                    .frame(width: 64)
                }.tip("新增")
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
        }
        .sheet(item: $editing) { p in
            ProfileEditor(name: p.name, color: p.color) { n, c in profiles.update(p.id, name: n, color: c) }
        }
        .sheet(isPresented: $adding) {
            ProfileEditor(name: "", color: profiles.visible.count % Profiles.colourCount) { n, c in profiles.create(name: n, color: c) }
        }
    }
}

/// a user's name and colour
struct ProfileEditor: View {
    @State var name: String
    @State var color: Int
    var first = false
    let done: (String, Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 22) {
            ProfileCircle(profile: UserProfile(id: "", name: name, color: color), size: 84)
            TextField(trs("名字"), text: $name)
                .ffFont(.title3)
                .multilineTextAlignment(.center)
                .padding(.vertical, 10).padding(.horizontal, 16)
                .glassSurface(Capsule())
                .frame(maxWidth: 280)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 12), count: 4), spacing: 12) {
                ForEach(0..<Profiles.colourCount, id: \.self) { i in
                    Button { color = i } label: {
                        Circle().fill(Profiles.colour(i)).frame(width: 36, height: 36)
                            .padding(3)
                            .overlay(Circle().stroke(color == i ? T.glyph : .clear, lineWidth: 2.5))
                    }.tip("#選顏色")
                    .buttonStyle(.plain)
                    .accessibilityLabel(trs(NoteMarkStyle.names[i]))
                }
            }
            Button {
                done(name, color)
                if !first { dismiss() }
            } label: {
                Text(first ? tr("開始") : tr("好")).ffFont(.headline).frame(maxWidth: 240).padding(.vertical, 6)
            }.tip("開始")
            .prominentButton()
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appBackground()
    }
}

/// the first start: who's using the app (the users of the other devices, from the backup folder, to choose from;
/// or a new one)
struct ProfileFirstView: View {
    @ObservedObject private var profiles = Profiles.shared
    var body: some View {
        VStack(spacing: 0) {
            if !profiles.visible.isEmpty {
                HStack(spacing: 16) {
                    ForEach(profiles.visible) { p in
                        Button { profiles.choose(p.id) } label: {
                            VStack(spacing: 4) {
                                ProfileCircle(profile: p, size: 50)
                                Text(p.name).ffFont(.caption).foregroundStyle(T.glyph).lineLimit(1)
                            }
                            .frame(width: 70)
                        }.tip("#使用者")
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 48)
            }
            ProfileEditor(name: "", color: profiles.visible.count % Profiles.colourCount, first: true) { n, c in
                profiles.create(name: n, color: c)
            }
        }
        .appBackground()
    }
}
