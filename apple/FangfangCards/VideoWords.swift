import SwiftUI

// 每天的影片 → a video → its words: the words of a video's subtitles you didn't know when you watched it (不熟, or
// never marked), as Safari 查詞 / the add-on sends them with 傳到 App, each with the subtitle line it was in. Kept in a
// file of their own (videoWords.json), not in your progress, and read only when a video's words are looked at or synced.
// 備份與同步 takes the newest videos' lists along: a video watched on the iPad has its words on the iPhone too (they only
// were on the device the add-on sent them to). 清掉 empties the lists only: what's 認識 and 不熟 stays as it is; it's
// remembered when a list was cleared, so another device doesn't bring it back.

@MainActor
final class VideoWords: ObservableObject {
    static let shared = VideoWords()
    /// video id → its words, [key, the subtitle line], in the order they came in the video
    @Published private(set) var lists: [String: [[String]]] = [:]
    private var read = false

    /// (nonisolated: written to in the background)
    nonisolated private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("videoWords.json")
    }

    /// (read the first time they're needed)
    func load() {
        guard !read else { return }
        read = true
        if let d = try? Data(contentsOf: Self.file), let o = try? JSONDecoder().decode([String: [[String]]].self, from: d) { lists = o }
    }

    /// another user: theirs read when next needed
    func reload() {
        lists = [:]
        read = false
    }

    private func save() {
        let l = lists
        Task.detached(priority: .utility) {
            if let d = try? JSONEncoder().encode(l) { try? d.write(to: VideoWords.file, options: .atomic) }
        }
    }

    /// (load() first: the page showing them calls it when it appears)
    func count(_ id: String) -> Int { lists[id]?.count ?? 0 }
    var total: Int { lists.values.reduce(0) { $0 + $1.count } }

    /// a video's words as sent: the ones it has already kept, the new ones after them
    func add(_ incoming: [String: [[String]]]) {
        load()
        for (id, ws) in incoming {
            var have = lists[id] ?? []
            var seen = Set(have.compactMap(\.first))
            for w in ws where !w.isEmpty && !w[0].isEmpty && seen.insert(w[0]).inserted {
                have.append([w[0], w.count > 1 ? String(w[1].prefix(120)) : ""])
            }
            lists[id] = have
        }
        save()
    }

    /// from the add-on, which sends its newest videos' lists every time: not the ones cleared here since the video was watched
    func addSent(_ incoming: [String: [[String]]], seen: [String: [Double]]) {
        let g = gone
        add(incoming.filter { id, _ in (g[id] ?? 0) <= (seen[id].flatMap { $0.count > 1 ? $0[1] : nil } ?? 0) })
        // (to the other devices)
        Store.shared.syncSoon()
    }

    /// one video's list taken away (its words stay 認識 / 不熟 as they are)
    func clear(_ id: String) { load(); lists[id] = nil; cleared([id]); save() }
    /// every list taken away (the words' 認識 / 不熟 untouched)
    func clearAll() { load(); cleared(Array(lists.keys)); lists = [:]; save() }

    // MARK: 備份與同步

    private static let clearedKey = "videoWordsCleared"
    private var gone: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: Self.clearedKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.clearedKey) }
    }
    private func cleared(_ ids: [String]) {
        var g = gone
        for id in ids { g[id] = Date().timeIntervalSince1970 }
        gone = g
    }

    /// the newest 40 videos' lists (seen: each video's [懂 %, when]), and when lists were cleared
    func syncObject(_ seen: [String: [Double]]) -> [String: Any] {
        load()
        func when(_ id: String) -> Double { seen[id].flatMap { $0.count > 1 ? $0[1] : nil } ?? 0 }
        let ids = lists.keys.sorted { when($0) > when($1) }.prefix(40)
        return ["lists": Dictionary(uniqueKeysWithValues: ids.map { ($0, lists[$0] ?? []) }), "cleared": gone]
    }

    /// another device's (or the add-on's file's): the lists cleared since the video was last watched stay away
    func merge(_ o: Any?, seen theirs: [String: [Double]], mine: [String: [Double]]) {
        guard let o = o as? [String: Any] else { return }
        load()
        func when(_ id: String) -> Double {
            max(theirs[id].flatMap { $0.count > 1 ? $0[1] : nil } ?? 0, mine[id].flatMap { $0.count > 1 ? $0[1] : nil } ?? 0)
        }
        var g = gone
        for (id, t) in o["cleared"] as? [String: Double] ?? [:] where t > g[id] ?? 0 { g[id] = t }
        if g != gone { gone = g }
        let drop = lists.keys.filter { (g[$0] ?? 0) > when($0) }
        for id in drop { lists[id] = nil }
        let come = (o["lists"] as? [String: [[String]]] ?? [:]).filter { id, _ in (g[id] ?? 0) <= when(id) }
        // (only what isn't here yet: the same lists come with every sync)
        let new = come.filter { id, ws in
            let have = Set((lists[id] ?? []).compactMap(\.first))
            return ws.contains { !have.contains($0.first ?? "") }
        }
        if !new.isEmpty { add(new) } else if !drop.isEmpty { save() }
    }

    /// a video's words: the ones sent, then the ones you picked from it (影片詞組) that aren't among them
    static func words(_ id: String, _ store: Store) -> [[String]] {
        let sent = shared.lists[id] ?? []
        let have = Set(sent.compactMap(\.first))
        let p = id + "\u{1}"
        let picked = store.progress.groupWords.filter { $0.value > 0 && $0.key.hasPrefix(p) }.sorted { $0.value < $1.value }
            .map { String($0.key.dropFirst(p.count)) }.filter { !have.contains($0) }
        return sent + picked.map { [$0, store.progress.found[$0]?.last ?? ""] }
    }
}

/// a video's words: tap one to mark it 認識 (tapped again: 不熟), or swipe; 完成 puts the ones not marked into 不熟
struct VideoWordsView: View {
    let id: String
    let name: String
    @EnvironmentObject var store: Store
    @ObservedObject private var vw = VideoWords.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    /// which words: 0 not 認識 yet (沒標 and 不熟), 1 沒標, 2 不熟, 3 認識, 4 all
    @AppStorage("videoWordsShow") private var show = 0
    /// marked here while their language isn't the one open (they go in when it is): shown as marked meanwhile
    @State private var local: [String: Int] = [:]
    @State private var entry: VideoWordEntry?
    @State private var askClear = false
    @State private var askRest = false

    struct VideoWordEntry: Identifiable { let id: String }

    private var words: [[String]] { VideoWords.words(id, store) }
    private func status(_ k: String) -> Int { local[k] ?? store.progress.status[k] ?? 0 }

    var body: some View {
        let all = words
        let shown = all.filter { w in
            let s = status(w[0])
            switch show {
            case 0: return !WordMark.knows(s)
            case 1: return s == 0
            case 2: return s == 2
            case 3: return s == 1
            case 5: return s == WordMark.familiar
            default: return true
            }
        }
        let unmarked = all.filter { status($0[0]) == 0 }.count
        List {
            Section {
                HStack(spacing: 14) {
                    count(all.filter { status($0[0]) == 0 }.count, tr("沒標"), T.muted)
                    count(all.filter { status($0[0]) == 2 }.count, tr("不熟"), T.unknownInk)
                    count(all.filter { status($0[0]) == WordMark.familiar }.count, tr("熟悉"), T.familiarInk)
                    count(all.filter { status($0[0]) == 1 }.count, tr("認識"), T.greenInk)
                }
                .frame(maxWidth: .infinity)
                Picker(tr("顯示"), selection: $show.animation(.snappy)) {
                    Text(tr("未認識")).tag(0)
                    Text(tr("沒標")).tag(1)
                    Text(tr("不熟")).tag(2)
                    Text(tr("熟悉")).tag(5)
                    Text(tr("認識")).tag(3)
                    Text(tr("全部")).tag(4)
                }.tip("顯示")
                .fitSegments()
            } footer: {
                HelpNote(tr("點一個詞：認識（再點一下：不熟）。往右滑：認識或熟悉，往左滑：不熟。看完了按「其餘加入不熟」。"))
            }
            Section {
                ForEach(shown, id: \.self) { w in row(w[0], w.count > 1 ? w[1] : "") }
                if shown.isEmpty {
                    Text(all.isEmpty ? tr("用查詞再看一次這部影片，然後按「傳到 App」") : tr("這裡沒有詞。")).foregroundStyle(T.muted).listRowBackground(Color.clear)
                }
            }
            if unmarked > 0 {
                Section {
                    Button { askRest = true } label: {
                        Label(tr("其餘加入不熟（\(unmarked)）"), systemImage: "star")
                            .ffFont(.body, .semibold).foregroundStyle(T.unknownInk)
                    }.tip("其餘加入不熟（{0}）")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(role: .destructive) { askClear = true } label: { Label(tr("清除詞清單"), systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }.barTip("#詞清單選單")
            }
        }
        .confirmationDialog(tr("將其餘 \(unmarked) 個詞加入不熟？"), isPresented: $askRest, titleVisibility: .visible) {
            Button(tr("加入不熟")) {
                let ks = words.map { $0[0] }.filter { status($0) == 0 }
                mark(ks, 2)
            }
        }
        .confirmationDialog(tr("清除此影片的詞清單？"), isPresented: $askClear, titleVisibility: .visible) {
            Button(tr("清掉"), role: .destructive) { vw.clear(id); dismiss() }
        } message: {
            Text(tr("不影響認識與不熟"))
        }
        .sheet(item: $entry) { e in
            if store.isZh, let z = store.zh { ZhEntrySheet(dict: z, key: e.id).environmentObject(store) }
            else if let d = store.dict { WordEntrySheet(dict: d, key: e.id).environmentObject(store) }
        }
    }

    private func count(_ n: Int, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").ffFont(.title3, .bold, mono: true).foregroundStyle(c).contentTransition(.numericText())
            Text(label).ffFont(.caption).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ k: String, _ line: String) -> some View {
        let s = status(k)
        let here = Lang.kind(k) == store.lang
        return Button {
            mark([k], s == 1 ? 2 : 1)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(head(k)).scaledFont(22, weight: .semibold).foregroundStyle(T.glyph)
                        Text(reading(k)).latFont(15).foregroundStyle(T.readingInk)
                    }
                    if !line.isEmpty {
                        Text(line).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                badge(s)
            }
            .contentShape(Rectangle())
        }.tip("#標記詞")
        .buttonStyle(.fangPlain)
        .swipeActions(edge: .leading) {
            Button { mark([k], 1) } label: { Label(tr("認識"), systemImage: "checkmark") }.tint(T.greenInk)
            Button { mark([k], WordMark.familiar) } label: { Label(tr("熟悉"), systemImage: "eye") }.tint(T.familiarInk)
        }
        .swipeActions(edge: .trailing) {
            Button { mark([k], 2) } label: { Label(tr("不熟"), systemImage: "star") }.tint(T.unknownInk)
        }
        .contextMenu {
            if here {
                Button { entry = VideoWordEntry(id: k) } label: { Label(tr("看詞典"), systemImage: "book") }
            }
            Button { mark([k], 1) } label: { Label(tr("認識"), systemImage: "checkmark") }
            Button { mark([k], WordMark.familiar) } label: { Label(tr("熟悉"), systemImage: "eye") }
            Button { mark([k], 2) } label: { Label(tr("不熟"), systemImage: "star") }
        }
    }

    @ViewBuilder private func badge(_ s: Int) -> some View {
        Group {
            switch s {
            case 1: Label(tr("認識"), systemImage: "checkmark.circle.fill").foregroundStyle(T.greenInk)
            case WordMark.familiar: Label(tr("熟悉"), systemImage: "eye.fill").foregroundStyle(T.familiarInk)
            case 2: Label(tr("不熟"), systemImage: "star.fill").foregroundStyle(T.unknownInk)
            default: Label(tr("沒標"), systemImage: "circle.dashed").foregroundStyle(T.muted)
            }
        }
        .ffFont(.caption, .semibold)
        .labelStyle(.titleAndIcon)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
        .id(s)
    }

    /// marked: put in at once if it's of the language open, else when that language is opened (as 傳到 App's words)
    private func mark(_ ks: [String], _ st: Int) {
        guard !ks.isEmpty else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
            for k in ks { local[k] = st }
        }
        SafariImport.queue(ks.map { [$0, st == 1 ? "k" : st == WordMark.familiar ? "f" : "u"] }, store)
        // (put in now: shown from the words' own status again)
        for k in ks where store.progress.status[k] == st { local[k] = nil }
    }

    private func head(_ k: String) -> String { Lang.charOf(k) ?? String(k.split(separator: "\t").first ?? "") }

    private func reading(_ k: String) -> AttributedString {
        if Lang.kind(k) == store.lang {
            if store.isZh, let z = store.zh, let e = z.entry(k) { return z.reading(e.syl(store.zhPlace), store.zhRom) }
            if !store.isZh, let d = store.dict, d.baseKeys.contains(k) || d.isUser(k) { return d.wordText(k, rom, place) }
        }
        let parts = k.split(separator: "\t")
        return AttributedString(parts.count > 1 ? String(parts[1]) : "")
    }
}
