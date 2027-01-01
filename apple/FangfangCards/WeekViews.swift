import SwiftUI

// MARK: - 今天要學的詞: picked by the app out of 練習範圍, so many a day or without end

/// the panel at the top of 不熟
struct TodayPanel: View {
    @EnvironmentObject var store: Store
    @AppStorage(Store.dailyKey) private var daily = 10
    @AppStorage(Gemini.onKey) private var geminiOn = false
    @Environment(\.scenePhase) private var phase
    /// what's opened from here. (The page shows it, not this panel: the panel is a row of the page's list, and the list
    /// makes its rows again as it likes; the practice was made again with it, and a word open over it closed)
    @Binding var open: TodayOpen?

    var body: some View {
        let words = daily > 0 ? store.todayCards : []
        let known = words.filter { store.status($0) == 1 }.count
        let round = store.todayRound()
        ShineCard {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(tr("今天要學的詞"), systemImage: "calendar").ffFont(.headline).foregroundStyle(T.glyph)
                    Group {
                        if daily > 0 {
                            Text(!words.isEmpty && known == words.count ? tr("今日完成！") : tr("學會 \(known)／\(words.count) 個"))
                        } else {
                            Text(tr("今日學會 \(PracticeNumbers.lastDays(store, 1).last?.learned ?? 0) 個"))
                        }
                    }
                    .ffFont(.caption).foregroundStyle(T.muted)
                }
                Spacer(minLength: 4)
                // how many new words a day
                Menu {
                    Picker(tr("每日新詞數"), selection: $daily) {
                        ForEach(Store.dailyChoices, id: \.self) { n in Text(tr("每天 \(n) 個")).tag(n) }
                        Text(tr("不限")).tag(0)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(daily > 0 ? tr("每天 \(daily) 個") : tr("不限"))
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                    }
                    .ffFont(.subheadline, .semibold)
                }.tip("每日新詞數")
                .softButton()
                .accessibilityLabel(tr("每日新詞數"))
            }
            if daily > 0 && !words.isEmpty {
                PotionBar(value: Double(known) / Double(words.count), height: 14, showMarks: false, label: trs("已學會"), palette: .blue)
            }
            HStack(spacing: 4) {
                RoundAction(title: trs("看詞"), icon: "list.bullet", ink: T.blueInk, enabled: !(words.isEmpty && round.isEmpty)) { open = .list }
                RoundAction(title: trs("練習"), icon: "graduationcap.fill", ink: T.greenInk, enabled: !round.isEmpty) { open = .practise }
                RoundAction(title: store.lang == 5 ? trs("拼寫") : trs("寫字"), icon: store.lang == 5 ? "keyboard" : "pencil.line", ink: T.oliveInk,
                            enabled: store.lang == 5 ? !round.isEmpty : round.contains { Store.canWrite($0.h) }) { open = .write }
                // (造句, corrected by the AI: only with it turned on)
                if geminiOn {
                    RoundAction(title: trs("造句"), icon: "text.bubble", ink: T.pinkInk, enabled: !round.isEmpty) { open = .usage }
                }
            }
        }
        .onAppear { store.refreshToday() }
        .onChange(of: daily) { _, _ in store.refreshToday() }
        // (another 練習範圍 or language; a new day)
        .onChange(of: "\(store.lang)|\(store.practiceTopic)|\(store.practiceGroup ?? "")|\(store.loaded)") { _, _ in
            if daily == 0 { PracticeSave.clear("today", zh: store.isZh); PracticeSave.clear("todayWrite", zh: store.isZh) }
            store.refreshToday()
        }
        .onChange(of: phase) { _, p in if p == .active { store.refreshToday() } }
    }
}

enum TodayOpen: String, Identifiable {
    case list, practise, write, usage
    var id: String { rawValue }
}

extension View {
    /// what TodayPanel opens, over the page it's on
    func todayPages(_ store: Store, _ open: Binding<TodayOpen?>) -> some View {
        func only(_ kinds: [TodayOpen]) -> Binding<TodayOpen?> {
            Binding(get: { open.wrappedValue.flatMap { kinds.contains($0) ? $0 : nil } },
                    set: { v in if v != nil || open.wrappedValue.map(kinds.contains) == true { open.wrappedValue = v } })
        }
        return sheet(item: only([.list, .usage])) { o in
            Group {
                if o == .list { TodayList() } else { UsagePracticeView(words: store.todayRound()) }
            }
            .environmentObject(store)
        }
        .fullScreenCover(item: only([.practise, .write])) { o in
            PracticeRun(words: store.todayRound(), writeOnly: o == .write, saveAs: o == .write ? "todayWrite" : "today",
                        more: { store.todayRound() }).environmentObject(store)
        }
    }
}

/// 看詞: today's words (不限: the next round's); right: 熟悉, left: another one instead
struct TodayList: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("goal") private var goal = 3
    @AppStorage(Store.dailyKey) private var daily = 10
    @State private var detail: Card?

    var body: some View {
        let words = daily > 0 ? store.todayCards : store.todayRound()
        NavigationStack {
            List {
                ForEach(words) { c in
                    let known = store.status(c) == 1
                    Button { detail = c } label: {
                        HStack(spacing: 10) {
                            Image(systemName: known ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(known ? T.greenInk : T.muted).ffFont(.title3)
                            WordRow(card: c, streak: known ? nil : store.streak(c), goal: goal)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }.tip("#詞條")
                    .buttonStyle(.fangPlain)
                    .swipeActions(edge: .leading) {
                        if !known {
                            Button { store.mark(c, known: true, undoable: false) } label: { Label(tr("熟悉"), systemImage: "checkmark") }.tint(T.btnEdge)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        if daily > 0 && !known {
                            Button { withAnimation(.snappy) { store.swapToday(c.k) } } label: { Label(tr("換一個"), systemImage: "arrow.triangle.2.circlepath") }.tint(T.oliveEdge)
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("今天要學的詞"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
            .sheet(item: $detail) { CardSheet(card: $0).environmentObject(store) }
        }
    }
}

// MARK: - a level of HSK / TOCFL: every word, and checking them off

struct LevelWordsView: View {
    let level: Int
    let name: String
    @EnvironmentObject var store: Store
    @State private var detail: Card?
    @State private var confirm: Int?          // 1 = all to 熟悉, 2 = the unseen ones to 熟悉, 3 = all back to 新詞
    @State private var filter = 0             // 0 all, 1 not seen, 2 熟悉, 3 不熟

    var body: some View {
        let all = store.levelCards(level)
        let shown = all.filter { c in
            switch filter {
            case 1: return (store.status(c) ?? 0) == 0
            case 2: return store.status(c) == 1
            case 3: return store.status(c) == 2
            default: return true
            }
        }
        List {
            Section {
                let p = store.hskProgress(level)
                SplitPotionBar(known: p.total > 0 ? Double(p.known) / Double(p.total) : 0,
                               unknown: p.total > 0 ? Double(p.unknown) / Double(p.total) : 0, label: name, tint: levelColor(level))
                Picker("", selection: $filter) {
                    Text(tr("全部")).tag(0)
                    Text(tr("沒看過")).tag(1)
                    Text(tr("熟悉")).tag(2)
                    Text(tr("不熟")).tag(3)
                }.tip("#篩選")
                .fitSegments()
            }
            .listRowBackground(Color.clear)
            // a level of characters: the characters in a grid, as 認識的漢字 shows them all
            if isCharLevel {
                Section {
                    CharLevelGrid(cards: shown) { detail = $0 }
                } footer: {
                    HelpNote(tr("按住一個字可以在熟悉和不熟之間換。藍色 = 熟悉，橘色 = 不熟，沒有顏色 = 還沒看過。點一個字看它的意思。")).ffFont(.caption)
                }
                .listRowBackground(Color.clear)
            } else {
            Section(tr("\(shown.count) 個詞")) {
                LongRows(shown) { c in
                    Button { detail = c } label: {
                        HStack {
                            statusIcon(c)
                            WordRow(card: c)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }.tip("#詞條")
                    .buttonStyle(.fangPlain)
                    .swipeActions(edge: .leading) {
                        Button { store.mark(c, known: true, undoable: false) } label: { Label(tr("熟悉"), systemImage: "checkmark") }.tint(T.btnEdge)
                    }
                    .swipeActions(edge: .trailing) {
                        Button { store.mark(c, known: false, undoable: false) } label: { Label(tr("不熟"), systemImage: "xmark") }.tint(T.rustEdge)
                    }
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { confirm = 1 } label: { Label(tr("全部標為熟悉"), systemImage: "checkmark.circle") }
                    Button { confirm = 2 } label: { Label(tr("未看的標為熟悉"), systemImage: "checkmark.circle.badge.questionmark") }
                    Button(role: .destructive) { confirm = 3 } label: { Label(tr("全部移回新詞"), systemImage: "arrow.uturn.backward") }
                } label: { Image(systemName: "checklist.checked") }.barTip("整個等級")
                .accessibilityLabel(tr("整個等級"))
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button(confirm == 3 ? trs("移回新詞") : trs("標為熟悉"), role: confirm == 3 ? .destructive : nil) {
                switch confirm {
                case 1: store.markAll(all, known: true)
                case 2: store.markAll(all.filter { (store.status($0) ?? 0) == 0 }, known: true)
                case 3: store.markAll(all, known: false)
                default: break
                }
                confirm = nil
            }
            Button(tr("取消"), role: .cancel) { confirm = nil }
        }
        .sheet(item: $detail) { CardSheet(card: $0).environmentObject(store) }
    }

    /// (華語's 漢字 levels, 台語's 常用字 groups)
    private var isCharLevel: Bool { (level > Lang.charTopicBase && level < Lang.freqWordBase) || level >= Lang.freqCharBase }

    private var confirmTitle: String {
        switch confirm {
        case 1: return tr("將 \(name) 全部標為熟悉？")
        case 2: return tr("將 \(name) 未看的詞標為熟悉？")
        case 3: return tr("將 \(name) 全部移回新詞？")
        default: return ""
        }
    }

    @ViewBuilder private func statusIcon(_ c: Card) -> some View {
        switch store.status(c) {
        case 1?: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x6eaaff))
        case 2?: Image(systemName: "questionmark.circle.fill").foregroundStyle(Color(hex: 0xffa94d))
        default: Image(systemName: "circle").foregroundStyle(T.muted)
        }
    }
}


/// a level's characters as a grid (the same look as 認識的漢字): blue 熟悉, orange 不熟, plain not seen; tap opens,
/// hold switches 熟悉 ⇄ 不熟
struct CharLevelGrid: View {
    let cards: [Card]
    let open: (Card) -> Void
    @EnvironmentObject var store: Store
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 6)], spacing: 6) {
            ForEach(cards) { c in
                let st = store.status(c)
                let k = st == 1, u = st == 2
                Text(c.h).scaledFont(24)
                    .foregroundStyle(k ? Color(hex: 0xcfe2ff) : (u ? Color(hex: 0xffe1c2) : T.glyph))
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 10).fill(k ? Color(hex: 0x4f7dff).opacity(0.35)
                                                                       : (u ? Color(hex: 0xffa94d).opacity(0.3) : T.fn.opacity(0.7))))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(k ? Color(hex: 0x6eaaff) : (u ? Color(hex: 0xffa94d) : T.fnEdge), lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                    .onLongPressGesture(minimumDuration: 0.4) {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.snappy) { store.mark(c, known: !k, undoable: false) }
                    }
                    .onTapGesture { open(c) }
                    .accessibilityElement()
                    .accessibilityLabel(c.h + (k ? trs("，熟悉") : (u ? trs("，不熟") : "")))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { open(c) }
            }
        }
        .padding(.vertical, 4)
    }
}
