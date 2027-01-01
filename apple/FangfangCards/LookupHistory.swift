import SwiftUI

// MARK: - 詞典: the words looked up
//
// Every word opened (in 詞典, or tapped in a sentence) is kept, the last one first, each word once, 300 a language. On
// this device, each user's own (Profiles).

@MainActor
final class LookupHistory: ObservableObject {
    static let shared = LookupHistory()
    private static let key = "lookupHistory"
    private static let most = 300

    struct Item: Codable, Hashable, Identifiable {
        let k: String
        var at: Double
        var id: String { k }
        var day: Date { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: at)) }
    }

    /// by language (Lang.kind of the word's key)
    @Published private(set) var items: [Int: [Item]] = [:]

    private init() { reload() }

    /// (another user: theirs)
    func reload() {
        guard let d = UserDefaults.standard.data(forKey: Self.key),
              let x = try? JSONDecoder().decode([Int: [Item]].self, from: d) else { items = [:]; return }
        items = x
    }

    func add(_ k: String) {
        let lang = Lang.kind(k)
        var l = items[lang] ?? []
        l.removeAll { $0.k == k }
        l.insert(Item(k: k, at: Date().timeIntervalSince1970), at: 0)
        items[lang] = Array(l.prefix(Self.most))
        save()
    }

    func remove(_ k: String) {
        items[Lang.kind(k)]?.removeAll { $0.k == k }
        save()
    }

    func clear(_ lang: Int) {
        items[lang] = nil
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

/// a word's page: kept in the history, once each time it's opened (not again when a page over it is closed)
private struct LookedUp: ViewModifier {
    let key: String
    @State private var kept = false
    func body(content: Content) -> some View {
        content.onAppear {
            CrashLog.shared.note("詞 " + key.replacingOccurrences(of: "\t", with: " "))
            guard !kept else { return }
            kept = true
            LookupHistory.shared.add(key)
        }
    }
}

extension View {
    func lookedUp(_ key: String) -> some View { modifier(LookedUp(key: key)) }
}

/// the clock at the end of the search box
struct HistoryClock: View {
    var body: some View {
        Image(systemName: "clock.arrow.circlepath").font(.system(size: 15, weight: .semibold)).frame(width: 26, height: 26)
    }
}

struct LookupHistoryButton<Row: View, Pages: ViewModifier>: View {
    let lang: Int
    /// a word's row, when the dictionary has it
    let has: (String) -> Bool
    let pages: Pages
    @ViewBuilder let row: (String) -> Row
    @State private var open = false

    var body: some View {
        Button { open = true } label: { HistoryClock() }.tip("查過的詞")
            .softButton()
            .buttonBorderShape(.circle)
            .accessibilityLabel(tr("查過的詞"))
            .sheet(isPresented: $open) {
                NavigationStack {
                    LookupHistoryPage(lang: lang, has: has, row: row).modifier(pages)
                }
                .environmentObject(Store.shared)
                // (opened in this window, not on the right side of the page under it)
                .environment(\.entryPicker, nil)
                .macSheetSize()
            }
    }
}

private struct LookupHistoryPage<Row: View>: View {
    let lang: Int
    let has: (String) -> Bool
    let row: (String) -> Row
    @ObservedObject private var history = LookupHistory.shared
    @State private var asking = false
    @Environment(\.dismiss) private var dismiss

    /// the days, the last one first, each with its words
    private var days: [(day: Date, items: [LookupHistory.Item])] {
        var out: [(day: Date, items: [LookupHistory.Item])] = []
        for x in history.items[lang] ?? [] where has(x.k) {
            if let l = out.last, l.day == x.day { out[out.count - 1].items.append(x) } else { out.append((day: x.day, items: [x])) }
        }
        return out
    }

    private func name(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return trs("今天") }
        if Calendar.current.isDateInYesterday(d) { return trs("昨天") }
        let f = DateFormatter()
        f.locale = Locale(identifier: UILang.english ? "en" : UILang.hans ? "zh-Hans" : "zh-Hant-TW")
        f.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return f.string(from: d)
    }

    var body: some View {
        let days = self.days
        List {
            ForEach(days, id: \.day) { d in
                Section(name(d.day)) {
                    ForEach(d.items) { x in
                        row(x.k)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { history.remove(x.k) } label: { Label(tr("刪除"), systemImage: "trash") }
                            }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if days.isEmpty { Image(systemName: "clock.arrow.circlepath").font(.system(size: 40)).foregroundStyle(T.muted.opacity(0.6)) }
        }
        .appBackground()
        .navigationTitle(tr("查過的詞"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") }
            if !days.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { asking = true } label: { Image(systemName: "trash") }.barTip("全部刪除")
                        .accessibilityLabel(tr("全部刪除"))
                        .confirmationDialog(tr("全部刪除"), isPresented: $asking, titleVisibility: .visible) {
                            Button(tr("刪除"), role: .destructive) { history.clear(lang) }
                        }
                }
            }
        }
    }
}

/// (the pages a word's page opens, for each kind of dictionary)
struct ZhHistoryPages: ViewModifier {
    let dict: ZhDict
    func body(content: Content) -> some View { content.zhEntryPages(dict) }
}
struct TwHistoryPages: ViewModifier {
    let dict: Dict
    func body(content: Content) -> some View { content.dictDestinations(dict) }
}
