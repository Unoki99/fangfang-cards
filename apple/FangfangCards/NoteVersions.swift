import SwiftUI

// MARK: - 備份: copies of a note to go back to (made by hand, and by themselves before it's written in, before the AI
// changes it, before a copy is brought back)

struct NoteVersion: Codable, Identifiable, Equatable {
    enum Why: Int, Codable { case manual = 0, edit = 1, ai = 2, restore = 3 }
    var id = UUID()
    var at = Date()
    var why: Why
    /// a name given to it (備份 made by hand)
    var name = ""
    var note: Note

    var title: String {
        if !name.isEmpty { return name }
        switch why {
        case .manual: return tr("備份")
        case .edit: return tr("編輯之前")
        case .ai: return tr("AI 編輯前")
        case .restore: return tr("還原前")
        }
    }
    var icon: String {
        switch why {
        case .manual: "tray.and.arrow.down"
        case .edit: "pencil"
        case .ai: "wand.and.stars"
        case .restore: "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class NoteVersions: ObservableObject {
    static let shared = NoteVersions()
    /// each note's copies, the newest first
    @Published private(set) var all: [String: [NoteVersion]] = [:]
    /// (kept on this device: the ones made by themselves, at most this many a note; the ones made by hand all kept)
    static let autoLimit = 30

    nonisolated private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("noteVersions.json")
    }

    init() {
        if let d = try? Data(contentsOf: Self.file), let a = try? JSONDecoder().decode([String: [NoteVersion]].self, from: d) { all = a }
    }

    /// another user: their copies read
    func reload() {
        all = [:]
        if let d = try? Data(contentsOf: Self.file), let a = try? JSONDecoder().decode([String: [NoteVersion]].self, from: d) { all = a }
    }

    private func save() {
        let a = all
        Task.detached(priority: .utility) {
            if let d = try? JSONEncoder().encode(a) { try? d.write(to: NoteVersions.file, options: .atomic) }
        }
    }

    func of(_ id: UUID) -> [NoteVersion] { all[id.uuidString] ?? [] }

    /// a copy of the note as it is now (not when nothing has changed since the last one made by itself)
    func keep(_ n: Note, why: NoteVersion.Why, name: String = "") {
        var list = all[n.id.uuidString] ?? []
        if why != .manual, let last = list.first, last.note.blocks == n.blocks, last.note.title == n.title { return }
        list.insert(NoteVersion(why: why, name: name, note: n), at: 0)
        // (the oldest made by themselves let go)
        var auto = 0
        list = list.filter { v in
            if v.why == .manual { return true }
            auto += 1
            return auto <= Self.autoLimit
        }
        all[n.id.uuidString] = list
        save()
    }

    func remove(_ v: NoteVersion, of id: UUID) {
        all[id.uuidString]?.removeAll { $0.id == v.id }
        save()
    }

    /// the note made as it was in a copy (the note as it is now kept first, so that can be gone back to too)
    func restore(_ v: NoteVersion) {
        guard let now = Notes.shared.note(v.note.id) else { return }
        keep(now, why: .restore)
        var n = v.note
        n.edited = Date()
        Notes.shared.update(n)
    }
}

/// a note's copies: make one now, look at one, go back to it
struct NoteVersionsSheet: View {
    let noteID: UUID
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var versions = NoteVersions.shared
    @ObservedObject private var notes = Notes.shared
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(tr("名稱（選填）"), text: $name)
                        Button(tr("立即備份")) {
                            if let n = notes.note(noteID) {
                                versions.keep(n, why: .manual, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                                name = ""
                            }
                        }.tip("立即備份")
                        .softButton()
                    }
                } footer: {
                    HelpNote(tr("編輯之前、AI 加東西之前也會自己備份一份（每篇最多 \(NoteVersions.autoLimit) 份；自己做的都會留著）。備份存在這台裝置上。"))
                }
                let list = versions.of(noteID)
                if !list.isEmpty {
                    Section(tr("備份")) {
                        ForEach(list) { v in
                            NavigationLink { NoteVersionPage(version: v) { dismiss() } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: v.icon).foregroundStyle(v.why == .manual ? T.greenInk : T.muted).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.title).foregroundStyle(T.glyph)
                                        Text(v.at.formatted(date: .abbreviated, time: .shortened)).ffFont(.caption).foregroundStyle(T.muted)
                                    }
                                }
                            }.tip("#筆記版本")
                            .swipeActions {
                                Button(tr("刪掉"), role: .destructive) { versions.remove(v, of: noteID) }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("備份"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
    }
}

/// a copy as it was, read like the note; go back to it
struct NoteVersionPage: View {
    let version: NoteVersion
    let onRestored: () -> Void
    @State private var jump: String?
    @State private var asking = false

    var body: some View {
        NoteEntryView(note: version.note, jump: $jump)
            .navigationTitle(version.at.formatted(date: .abbreviated, time: .shortened))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("還原此版本", en: "Restore")) { asking = true }.barTip("還原此版本")
                }
            }
            .confirmationDialog(tr("還原此版本？"), isPresented: $asking, titleVisibility: .visible) {
                Button(tr("還原此版本")) {
                    NoteVersions.shared.restore(version)
                    onRestored()
                }
                Button(tr("取消"), role: .cancel) {}
            } message: {
                Text(tr("目前的筆記會先備份"))
            }
    }
}
