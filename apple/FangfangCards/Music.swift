import Foundation
import SwiftUI
#if !targetEnvironment(macCatalyst)
import MediaPlayer
#endif

// 音樂: songs from Apple's catalogue (找歌來聽), kept apart from 電台 in the same window. Songs can be 收藏 (saved)
// and put in 歌單 (playlists); a list plays one song after the other. The lyrics show in 轉換 → 歌詞, like the radio's.

struct Playlist: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    var songs: [SongHit] = []
}

/// 收藏的歌 and 歌單, kept on this device and in the backup (its "music")
@MainActor
final class MusicLibrary: ObservableObject {
    static let shared = MusicLibrary()
    private let key = "musicLibrary"
    @Published private(set) var saved: [SongHit] = []
    @Published private(set) var playlists: [Playlist] = []

    private struct Stored: Codable {
        var saved: [SongHit]
        var playlists: [Playlist]
        /// when each was saved or changed ("s<song>", "p<歌單>"), and when one was taken out
        var times: [String: Double]?
        var gone: [String: Double]?
    }
    private var times: [String: Double] = [:]
    private var gone: [String: Double] = [:]

    private init() {
        if let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(Stored.self, from: d) {
            saved = s.saved
            playlists = s.playlists
            times = s.times ?? [:]
            gone = s.gone ?? [:]
        }
        was = marks()
    }

    private var stored: Stored { Stored(saved: saved, playlists: playlists, times: times, gone: gone) }
    private func write() {
        if let d = try? JSONEncoder().encode(stored) { UserDefaults.standard.set(d, forKey: key) }
        was = marks()
    }

    /// what was there at the last save, to tell what changed
    private var was: [String: Int] = [:]
    private func marks() -> [String: Int] {
        var m: [String: Int] = [:]
        for h in saved { m["s\(h.id)"] = 0 }
        for p in playlists { m["p" + p.id] = p.hashValue }
        return m
    }

    /// (and into the backup folder)
    private func save() {
        let t = Date().timeIntervalSince1970, now = marks()
        for (k, v) in now where was[k] != v { times[k] = t }
        for k in was.keys where now[k] == nil { gone[k] = t }
        write()
        Store.shared.syncSoon()
    }

    // MARK: the backup

    func syncObject() -> Any {
        guard let d = try? JSONEncoder().encode(stored), let o = try? JSONSerialization.jsonObject(with: d) else { return [String: Any]() }
        return o
    }

    /// another device's (or an older backup's) put together with these: each song and 歌單 as it was changed last
    func merge(_ any: Any?) {
        guard let any, JSONSerialization.isValidJSONObject(any), let d = try? JSONSerialization.data(withJSONObject: any),
              let o = try? JSONDecoder().decode(Stored.self, from: d) else { return }
        let before = stored
        let ot = o.times ?? [:]
        for (k, t) in o.gone ?? [:] where t > (gone[k] ?? 0) { gone[k] = t }
        for h in o.saved {
            let k = "s\(h.id)"
            if !saved.contains(where: { $0.id == h.id }) { saved.append(h) }
            times[k] = max(times[k] ?? 0, ot[k] ?? 0)
        }
        for p in o.playlists {
            let k = "p" + p.id, t = ot[k] ?? 0
            if let i = playlists.firstIndex(where: { $0.id == p.id }) {
                if t > (times[k] ?? 0) { playlists[i] = p; times[k] = t }
            } else { playlists.append(p); times[k] = t }
        }
        saved.removeAll { (gone["s\($0.id)"] ?? -1) > (times["s\($0.id)"] ?? 0) }
        playlists.removeAll { (gone["p" + $0.id] ?? -1) > (times["p" + $0.id] ?? 0) }
        if saved != before.saved || playlists != before.playlists || times != before.times ?? [:] || gone != before.gone ?? [:] { write() }
    }

    // MARK: 收藏

    func isSaved(_ h: SongHit) -> Bool { saved.contains { $0.id == h.id } }

    func toggleSave(_ h: SongHit) {
        if isSaved(h) { saved.removeAll { $0.id == h.id } } else { saved.insert(h, at: 0) }
        save()
    }

    func removeSaved(at offsets: IndexSet) { saved.remove(atOffsets: offsets); save() }
    func moveSaved(from: IndexSet, to: Int) { saved.move(fromOffsets: from, toOffset: to); save() }

    // MARK: 歌單

    func playlist(_ id: String) -> Playlist? { playlists.first { $0.id == id } }

    @discardableResult
    func newPlaylist(_ name: String, with h: SongHit? = nil) -> String {
        newPlaylist(name, songs: h.map { [$0] } ?? [])
    }

    @discardableResult
    func newPlaylist(_ name: String, songs: [SongHit]) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<Int>()
        let p = Playlist(name: n.isEmpty ? trs("新歌單") : n, songs: songs.filter { seen.insert($0.id).inserted })
        playlists.append(p)
        save()
        return p.id
    }

    func contains(_ h: SongHit, in id: String) -> Bool { playlist(id)?.songs.contains { $0.id == h.id } ?? false }

    /// added at the end (once)
    func add(_ h: SongHit, to id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }), !playlists[i].songs.contains(where: { $0.id == h.id }) else { return }
        playlists[i].songs.append(h)
        save()
    }

    func remove(at offsets: IndexSet, from id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].songs.remove(atOffsets: offsets)
        save()
    }

    func move(from: IndexSet, to: Int, in id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].songs.move(fromOffsets: from, toOffset: to)
        save()
    }

    func rename(_ id: String, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].name = n
        save()
    }

    func deletePlaylists(at offsets: IndexSet) { playlists.remove(atOffsets: offsets); save() }
    func movePlaylists(from: IndexSet, to: Int) { playlists.move(fromOffsets: from, toOffset: to); save() }
}

// MARK: - 電台 / 音樂

/// the radio button's window: 電台 and 音樂, side by side like 詞典's sections
struct MediaTabs: View {
    @ObservedObject private var lyrics = LyricsBridge.shared
    var body: some View {
        // (the main page in tiles: what is playing, YouTube, Apple Music, 歌詞, 卡拉 OK, the microphones, the radios)
        MediaHome()
            .navigationDestination(isPresented: Binding(get: { lyrics.pageOpen && !LyricsBridge.fullPage }, set: { if !LyricsBridge.fullPage { lyrics.pageOpen = $0 } })) {
                LyricsWindow(inConvert: true).appBackground().navigationTitle(tr("歌詞")).navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(isPresented: $lyrics.musicOpen) {
                MusicView().appBackground().navigationTitle("Apple Music").navigationBarTitleDisplayMode(.inline)
            }
            .appBackground()
    }
}

/// 歌詞 on iPad and Mac: the whole screen, over the 電台與音樂 window or straight over the app
struct LyricsFullPage: View {
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    var body: some View {
        NavigationStack {
            LyricsWindow(inConvert: true)
                .navigationTitle(tr("歌詞"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { LyricsBridge.shared.pageOpen = false } label: { Image(systemName: "chevron.left") }.barTip("返回")
                            .keyboardShortcut(.cancelAction)
                            .accessibilityLabel(tr("返回"))
                    }
                }
        }
        .environmentObject(Store.shared)
        .macTextSize()
        .fontDesign((AppTheme(rawValue: theme) ?? .night).fontDesign)
        .preferredColorScheme(AppTheme.scheme)
        .tint(AppTint.accent)
    }
}

/// the two places music comes from, the same at the top of the radios and of Apple Music's page: YouTube (opens its
/// window) over Apple Music (its page: your songs, 找歌, the songs given a language)
struct MediaSources: View {
    var showAppleMusic = true
    @ObservedObject private var yt = YtPlayer.shared
    @ObservedObject private var songs = SongPlayer.shared
    var body: some View {
        Section {
            Button { YtPlayer.shared.show() } label: {
                sourceRow("play.rectangle.fill", "YouTube", yt.open ? yt.now?.title : nil, Color(hex: 0xff6b6b))
            }.tip("YouTube")
            .buttonStyle(.fangPlain)
            if showAppleMusic {
                NavigationLink { MusicView().appBackground().navigationTitle("Apple Music").navigationBarTitleDisplayMode(.inline) } label: {
                    sourceRow("music.note", "Apple Music", songs.song?.trackName, Color(hex: 0xff8cc6))
                }.tip("Apple Music")
            }
        }
    }
    private func sourceRow(_ icon: String, _ title: String, _ now: String?, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(tint).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).ffFont(.headline).foregroundStyle(T.glyph)
                if let now { Text(now).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1) }
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// 音樂: the song playing, 找歌, 收藏的歌, 歌單
struct MusicView: View {
    @ObservedObject private var player = SongPlayer.shared
    @ObservedObject private var library = MusicLibrary.shared
    @ObservedObject private var lyrics = LyricsBridge.shared
    @State private var searching = false
    @State private var naming = false
    @State private var namingSong: SongHit?
    @State private var dragging: Double?
    @State private var importing = false

    var body: some View {
        List {
            nowSection
            // (YouTube has its own button on the page before: not repeated here)
            Section {
                Button { searching = true } label: { Label(tr("找歌"), systemImage: "magnifyingglass") }.tip("找歌")
            } footer: {
                HelpNote(tr("有 Apple Music 的話整首歌都可以聽，歌詞會自己跟著歌走。沒有的話可以聽 30 秒的試聽。歌來自 Apple 的音樂目錄，歌詞來自 LRCLIB。"))
                    .ffFont(.footnote)
            }
            Section {
                NavigationLink { SongListView(source: .saved) } label: {
                    HStack {
                        Label(tr("收藏的歌"), systemImage: "bookmark")
                        Spacer()
                        Text("\(library.saved.count)").foregroundStyle(T.muted).monospacedDigit()
                    }
                }.tip("收藏的歌")
            }
            Section {
                ForEach(library.playlists) { p in
                    NavigationLink { SongListView(source: .playlist(p.id)) } label: {
                        HStack {
                            Label(p.name, systemImage: "music.note.list")
                            Spacer()
                            Text("\(p.songs.count)").foregroundStyle(T.muted).monospacedDigit()
                        }
                    }.tip("#歌單")
                }
                .onDelete { library.deletePlaylists(at: $0) }
                .onMove { library.movePlaylists(from: $0, to: $1) }
                Button { namingSong = nil; naming = true } label: { Label(tr("新歌單"), systemImage: "plus") }.tip("新歌單")
                #if !targetEnvironment(macCatalyst)
                Button { importing = true } label: { Label(tr("匯入 Apple Music 歌單"), systemImage: "square.and.arrow.down") }.tip("匯入 Apple Music 歌單")
                #endif
            } header: {
                Text(tr("歌單"))
            } footer: {
                Text(tr("自動播放下一首")).ffFont(.footnote)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("音樂"))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(PlaylistNaming(open: $naming, song: namingSong))
        #if !targetEnvironment(macCatalyst)
        .sheet(isPresented: $importing) {
            NavigationStack { PlaylistImportView() }
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        #endif
        .sheet(isPresented: $searching) {
            NavigationStack { SongSearchView() }
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
    }

    @ViewBuilder private var nowSection: some View {
        if let s = player.song {
            Section {
                HStack(spacing: 12) {
                    SongArt(url: s.art, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.trackName).ffFont(.headline).lineLimit(2)
                        Text(player.mode == .preview ? s.artistName + " · " + trs("試聽") : s.artistName)
                            .ffFont(.subheadline).foregroundStyle(T.muted).lineLimit(1)
                        if player.queue.count > 1 {
                            Text(tr("\(player.index + 1)／\(player.queue.count)")).ffFont(.caption).foregroundStyle(T.muted)
                        }
                    }
                    Spacer(minLength: 4)
                    Button { library.toggleSave(s) } label: {
                        Image(systemName: library.isSaved(s) ? "bookmark.fill" : "bookmark").font(.system(size: 22))
                    }.tip("取消收藏")
                    .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                    .accessibilityLabel(library.isSaved(s) ? tr("取消收藏") : trSaveVerb())
                }
                .padding(.vertical, 4)
                // 上一首 · 播放 / 暫停 · 下一首
                HStack(spacing: 28) {
                    Spacer()
                    Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 22)) }.tip("上一首")
                        .accessibilityLabel(tr("上一首"))
                    Button { player.togglePause() } label: {
                        Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 44))
                    }.tip("暫停")
                    .accessibilityLabel(player.playing ? tr("暫停") : tr("播放"))
                    Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 22)) }.tip("下一首")
                        .disabled(!player.hasNext)
                        .opacity(player.hasNext ? 1 : 0.35)
                        .accessibilityLabel(tr("下一首"))
                    Spacer()
                }
                .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                SongProgress()
                if player.mode == .preview, let w = player.why {
                    Text(w).ffFont(.caption).foregroundStyle(T.muted)
                }
                // the lyrics: 轉換 → 歌詞, the same place as the radio's
                Button { LyricsBridge.showInConvert() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "music.note.list").foregroundStyle(T.btnInk)
                        if let h = lyrics.song {
                            Text(tr("歌詞：\(h.trackName)")).lineLimit(1)
                        } else if lyrics.looking {
                            Text(tr("找歌詞…")).foregroundStyle(T.muted)
                        } else {
                            Text(tr("歌詞")).foregroundStyle(T.muted)
                        }
                    }
                }.tip("歌詞：{0}")
                LyricsEditButton(label: true)
                Menu {
                    SongMenuItems(song: s, showSave: false) { namingSong = s; naming = true }
                } label: {
                    Label(tr("加入歌單"), systemImage: "text.badge.plus")
                }.tip("加入歌單")
                Button(role: .destructive) { player.stop() } label: { Label(tr("停止播放"), systemImage: "stop.fill") }.tip("停止播放")
            } header: { Text(tr("正在聽")) }
        }
    }
}

/// 收藏的歌, or one 歌單: tap a song and the list plays from there
struct SongListView: View {
    enum Source: Hashable { case saved, playlist(String) }
    let source: Source
    @ObservedObject private var player = SongPlayer.shared
    @ObservedObject private var library = MusicLibrary.shared
    @State private var naming = false
    @State private var namingSong: SongHit?
    @State private var renaming = false
    @State private var newName = ""

    private var songs: [SongHit] {
        switch source {
        case .saved: return library.saved
        case .playlist(let id): return library.playlist(id)?.songs ?? []
        }
    }

    private var title: String {
        switch source {
        case .saved: return trs("收藏的歌")
        case .playlist(let id): return library.playlist(id)?.name ?? trs("歌單")
        }
    }

    var body: some View {
        List {
            if songs.isEmpty {
                Text(source == .saved
                     ? tr("還沒有收藏的歌")
                     : tr("歌單是空的"))
                    .foregroundStyle(T.muted)
            } else {
                Section {
                    Button {
                        if let f = songs.first { player.play(f, in: songs); LyricsBridge.showInConvert() }
                    } label: { Label(tr("全部播放"), systemImage: "play.fill") }.tip("全部播放")
                    Button {
                        let mixed = songs.shuffled()
                        if let f = mixed.first { player.play(f, in: mixed); LyricsBridge.showInConvert() }
                    } label: { Label(tr("隨機播放"), systemImage: "shuffle") }.tip("隨機播放")
                }
                Section {
                    ForEach(songs) { h in
                        Button { player.play(h, in: songs); LyricsBridge.showInConvert() } label: { SongRow(song: h) }.tip("#播這首")
                            .contextMenu { SongMenuItems(song: h) { namingSong = h; naming = true } }
                    }
                    .onDelete { offs in
                        switch source {
                        case .saved: library.removeSaved(at: offs)
                        case .playlist(let id): library.remove(at: offs, from: id)
                        }
                    }
                    .onMove { from, to in
                        switch source {
                        case .saved: library.moveSaved(from: from, to: to)
                        case .playlist(let id): library.move(from: from, to: to, in: id)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if case .playlist(let id) = source {
                    Button { newName = library.playlist(id)?.name ?? ""; renaming = true } label: { Image(systemName: "pencil") }.barTip("重新命名歌單")
                        .accessibilityLabel(tr("重新命名歌單"))
                }
                if !songs.isEmpty { EditButton() }
            }
        }
        .modifier(PlaylistNaming(open: $naming, song: namingSong))
        .alert(tr("重新命名歌單"), isPresented: $renaming) {
            TextField(tr("歌單名稱"), text: $newName)
            Button(tr("好")) { if case .playlist(let id) = source { library.rename(id, to: newName) } }
            Button(tr("取消"), role: .cancel) {}
        }
    }
}

/// a song in a list: cover, name, singer · album · length; a sound mark on the one playing
struct SongRow: View {
    let song: SongHit
    @ObservedObject private var player = SongPlayer.shared
    var body: some View {
        HStack(spacing: 12) {
            SongArt(url: song.art, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.trackName).foregroundStyle(player.song?.id == song.id ? T.btnInk : T.glyph).lineLimit(1)
                Text(detail).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            if player.song?.id == song.id {
                Image(systemName: player.playing ? "speaker.wave.2.fill" : "speaker.fill").foregroundStyle(T.btnInk)
            }
        }
    }
    private var detail: String {
        var p = [song.artistName]
        if let a = song.collectionName, !a.isEmpty, a != song.trackName { p.append(a) }
        if let d = song.seconds, d > 0 { p.append(String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)) }
        return p.joined(separator: " · ")
    }
}

/// a song's menu: 收藏, 加到歌單 (each 歌單, or a new one)
struct SongMenuItems: View {
    let song: SongHit
    var showSave = true
    /// 新歌單… (the view showing the menu asks for the name)
    let onNew: () -> Void
    @ObservedObject private var library = MusicLibrary.shared
    var body: some View {
        if showSave {
            Button { library.toggleSave(song) } label: {
                Label(library.isSaved(song) ? tr("取消收藏") : trSaveVerb(), systemImage: library.isSaved(song) ? "bookmark.slash" : "bookmark")
            }
        }
        Menu {
            ForEach(library.playlists) { p in
                Button { library.add(song, to: p.id) } label: {
                    if library.contains(song, in: p.id) { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                }
            }
            Divider()
            Button { onNew() } label: { Label(tr("新歌單…"), systemImage: "plus") }
        } label: {
            Label(tr("加入歌單"), systemImage: "text.badge.plus")
        }
    }
}

/// 新歌單: its name asked for (with the song to put in it first, if there is one)
struct PlaylistNaming: ViewModifier {
    @Binding var open: Bool
    var song: SongHit?
    @State private var name = ""
    func body(content: Content) -> some View {
        content.alert(tr("新歌單"), isPresented: $open) {
            TextField(tr("歌單名稱"), text: $name)
            Button(tr("建立")) { MusicLibrary.shared.newPlaylist(name, with: song); name = "" }
            Button(tr("取消"), role: .cancel) { name = "" }
        } message: {
            if let s = song { Text(tr("將加入「\(s.trackName)」")) }
        }
    }
}


#if !targetEnvironment(macCatalyst)
/// 從 Apple Music 匯入歌單: the playlists in your Apple Music library (the Music app's 資料庫), copied in here as 歌單
struct PlaylistImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lists: [MPMediaPlaylist] = []
    @State private var allowed: Bool?
    /// the playlists checked
    @State private var picked: Set<UInt64> = []
    @State private var working = false
    @State private var progress = ""
    @State private var done: [String] = []

    var body: some View {
        List {
            if allowed == false {
                Text(tr("請允許 Apple Music：設定 → 方方詞卡 → 媒體與 Apple Music")).foregroundStyle(T.muted)
                if let u = URL(string: UIApplication.openSettingsURLString) {
                    Button(tr("打開設定")) { UIApplication.shared.open(u) }.tip("打開設定")
                }
            } else if allowed == true && lists.isEmpty {
                Text(tr("音樂資料庫沒有歌單")).foregroundStyle(T.muted)
            }
            if working {
                Section { HStack(spacing: 10) { ProgressView(); Text(progress).foregroundStyle(T.muted) } }
            } else if !done.isEmpty {
                Section { ForEach(done, id: \.self) { Text($0).foregroundStyle(T.btnInk) } }
            }
            if !lists.isEmpty {
                Section {
                    ForEach(lists, id: \.persistentID) { p in
                        Button { toggle(p.persistentID) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: picked.contains(p.persistentID) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(picked.contains(p.persistentID) ? T.btnInk : T.muted)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name ?? trs("歌單")).foregroundStyle(T.glyph).lineLimit(1)
                                    Text(tr("\(p.count) 首")).ffFont(.caption).foregroundStyle(T.muted)
                                }
                                Spacer()
                            }
                        }.tip("歌單")
                        .disabled(working)
                    }
                } header: {
                    FitRow {
                        Text(tr("選擇歌單"))
                        Spacer()
                        Button(picked.count == lists.count ? tr("全部不選") : tr("全選")) {
                            picked = picked.count == lists.count ? [] : Set(lists.map(\.persistentID))
                        }.tip("全部不選")
                        .textCase(nil)
                        .disabled(working)
                    }
                } footer: {
                    HelpNote(tr("勾好按「匯入」，每個歌單都會變成這裡的歌單（之後在「音樂」改了，不會跟著變，可以再匯入一次）。只有 Apple Music 裡有的歌會帶過來，自己放進去的音樂檔不會。"))
                        .ffFont(.footnote)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("匯入 Apple Music 歌單", en: "Import a playlist"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") }
            ToolbarItem(placement: .topBarTrailing) {
                Button(picked.isEmpty ? tr("匯入") : tr("匯入（\(picked.count)）")) { bring() }.barTip("匯入")
                    .fontWeight(.semibold)
                    .disabled(picked.isEmpty || working)
            }
        }
        .task { await load() }
    }

    private func toggle(_ id: UInt64) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }

    private func load() async {
        var st = MPMediaLibrary.authorizationStatus()
        if st == .notDetermined {
            st = await withCheckedContinuation { (k: CheckedContinuation<MPMediaLibraryAuthorizationStatus, Never>) in
                MPMediaLibrary.requestAuthorization { k.resume(returning: $0) }
            }
        }
        guard st == .authorized else { allowed = false; return }
        allowed = true
        let found = (MPMediaQuery.playlists().collections ?? []).compactMap { $0 as? MPMediaPlaylist }
        lists = found.filter { $0.count > 0 }
    }

    /// each playlist checked: its songs by their Apple Music numbers, looked up in the catalogue, kept in their order
    private func bring() {
        let chosen = lists.filter { picked.contains($0.persistentID) }
        guard !chosen.isEmpty else { return }
        working = true
        done = []
        Task {
            let cc = await SongPlayer.shared.storeCountry()
            var out: [String] = []
            for (n, p) in chosen.enumerated() {
                let name = p.name ?? trs("歌單")
                progress = tr("匯入「\(name)」…（\(n + 1)/\(chosen.count)）")
                let ids = p.items.map(\.playbackStoreID).filter { $0 != "0" && !$0.isEmpty }
                let total = p.items.count
                guard let songs = try? await SongSource.lookup(ids, country: cc) else {
                    out.append(tr("「\(name)」：無法連線，請稍後再試"))
                    continue
                }
                if songs.isEmpty {
                    out.append(tr("「\(name)」：沒有可匯入的歌"))
                    continue
                }
                MusicLibrary.shared.newPlaylist(name, songs: songs)
                out.append(songs.count == total
                    ? tr("「\(name)」：已匯入 \(songs.count) 首")
                    : tr("「\(name)」：已匯入 \(songs.count) 首（略過 \(total - songs.count) 首）"))
            }
            done = out
            picked = []
            working = false
        }
    }
}
#endif
