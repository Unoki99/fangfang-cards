import SwiftUI

private func matches(_ c: Card, _ q: String) -> Bool {
    if q.isEmpty { return true }
    let l = q.lowercased()
    return c.h.contains(q) || c.r.contains { $0.lowercased().contains(l) } || c.d.contains { $0.t.contains(q) }
}

/// the search at the top of a list's page (不熟, 認識, 練習中): a row of the list, in the theme's own fill
private struct SearchSection: View {
    @Binding var query: String
    var body: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                TextField(tr("搜尋"), text: $query)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .clearButton($query)
            }
        }
        .listRowBackground(T.fn.opacity(0.7))
    }
}

/// 不熟: the words you swiped left. Study them here.
struct UnknownView: View {
    @EnvironmentObject var store: Store
    @AppStorage("goal") private var goal = 3
    @State private var studying = false
    /// 今天要學的詞's list, practice, writing or 造句
    @State private var today: TodayOpen?
    @State private var toning = false
    @State private var toneGame = false
    @State private var particles = false
    @State private var measures = false
    @State private var scrambling = false
    @State private var readingOrder = false
    @State private var blanks = false
    /// 瑞典語: one kind of question only (拼寫, 變化, 拼複合詞); en / ett
    @State private var svMode: SvMode?
    @State private var svGender = false
    @State private var memory = false
    @State private var swiping = false
    @State private var writing = false
    @State private var freeWriting = false
    @State private var idiomWriting = false
    @State private var numbers = false
    @State private var dragon = false
    @State private var coop = false
    @State private var gaming = false
    @State private var helping = false
    /// 遊戲: the grid of games open, and the one picked (opened once the grid has closed)
    @State private var gamesOpen = false
    @State private var pickedGame: PracticeGame?
    @State private var statsOpen = false
    /// 要複習 → practise just the words due. (One value that carries the words: the cover opens with them. Two
    /// separate states, the words and an "open" flag, opened the cover with the words of before, none: an empty
    /// practice even with words to review.)
    @State private var review: ReviewRun?
    @State private var detail: Card?
    /// 語法課程, and one of its points opened from the list
    @State private var course = false
    @State private var coursePoint: CoursePoint?
    @State private var query = ""

    var body: some View {
        // the words of the 練習範圍 (all of 不熟 when none is chosen)
        let list = store.practiceCards.filter { matches($0, query) }
        let due = store.dueCards
        List {
            SearchSection(query: $query)
            Section {
            } header: {
                // the ways to practise, two to a row, all in the same soft green.
                // In the header, not a row: a row's rounded corners would cut the tiles' corners off
                let pool = store.practiceCards
                VStack(spacing: 14) {
                    // how it's going: today, the last 7 days, where the words are; 要複習
                    PracticeStatsCard(due: store.allDueCards.count, openStats: { statsOpen = true }) { hand in
                        review = ReviewRun(words: store.allDueCards, hand: hand)
                    }
                    TodayPanel(open: $today)
                    PracticeScopeMenu()
                    // the ways to practise, each its own colour; 怎麼練習 the small ? beside them
                    HStack {
                        Text(tr("練習")).ffFont(.headline).foregroundStyle(T.glyph)
                        Spacer()
                        Button { helping = true } label: {
                            Image(systemName: "questionmark").font(.system(size: 14, weight: .bold)).frame(width: 26, height: 26)
                        }.tip("怎麼練習")
                        .softButton().buttonBorderShape(.circle)
                        .accessibilityLabel(tr("怎麼練習"))
                    }
                    .padding(.horizontal, 4)
                    // (two to a row; one left alone at the end takes the whole row)
                    TileGrid(tiles: practiceTiles(pool: pool, due: due), spacing: 12)
                }
                .padding(.vertical, 6)
                .textCase(nil)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            if query.isEmpty { CourseLearningSection(shown: $coursePoint) }
            Section(store.practiceName == trs("全部不熟的詞") ? tr("不熟的詞（\(store.learnCount)）")
                    : store.practiceGroup == Store.familiarScope ? tr("熟悉的詞（\(list.count)）")
                    : tr("\(store.practiceName)・不熟的詞（\(list.count)／\(store.learnCount)）")) {
                if list.isEmpty {
                    Text(query.isEmpty ? (store.practiceGroup == Store.familiarScope ? trs("還沒有熟悉的詞") : trs("還沒有不熟的詞")) : trs("找不到。"))
                        .foregroundStyle(T.muted)
                }
                LongRows(list) { c in
                    Button { detail = c } label: {
                        HStack(spacing: 8) {
                            if store.isInToday(c.k) { Image(systemName: "calendar").ffFont(.caption).foregroundStyle(T.blueInk) }
                            WordRow(card: c, streak: store.streak(c), goal: goal)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())          // the whole row, not only the word
                    }.tip("#詞條")
                        .buttonStyle(.fangPlain)
                        .swipeActions(edge: .leading) {
                            Button { store.mark(c, known: true, undoable: false) } label: { Label(tr("認識"), systemImage: "checkmark") }
                                .tint(T.knownEdge)
                            if store.status(c) != WordMark.familiar {
                                Button { store.mark(c, WordMark.familiar, undoable: false) } label: { Label(tr("熟悉"), systemImage: "eye") }.tint(T.familiarEdge)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button { store.forget(c) } label: { Label(tr("移回新詞"), systemImage: "arrow.uturn.backward") }
                                .tint(T.oliveEdge)
                        }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .scrollDismissesKeyboard(.interactively)

        .sheet(item: $detail) { CardSheet(card: $0).environmentObject(store) }
        .todayPages(store, $today)
        .fullScreenCover(isPresented: $studying) { PracticeRun().environmentObject(store) }
        .fullScreenCover(item: $review) { r in
            if r.hand { PracticeRun(words: r.words, writeOnly: true, saveAs: "reviewWrite").environmentObject(store) }
            else { PracticeRun(words: r.words, saveAs: "review").environmentObject(store) }
        }
        .fullScreenCover(isPresented: $blanks) { PracticeRun(blanksOnly: true).environmentObject(store) }
        .fullScreenCover(item: $svMode) { SvStudyView(mode: $0).environmentObject(store) }
        .coursePages(store, course: $course, point: $coursePoint)
        .fullScreenCover(isPresented: $svGender) { SvGenderGame().environmentObject(store) }
        .fullScreenCover(isPresented: $toning) { ToneView().environmentObject(store) }
        .fullScreenCover(isPresented: $toneGame) { ToneGameView().environmentObject(store) }
        .fullScreenCover(isPresented: $particles) { JaParticleQuiz().environmentObject(store) }
        .fullScreenCover(isPresented: $measures) { MeasureQuiz().environmentObject(store) }
        .fullScreenCover(isPresented: $scrambling) { ScrambleView().environmentObject(store) }
        .fullScreenCover(isPresented: $memory) { MemoryView().environmentObject(store) }
        .fullScreenCover(isPresented: $swiping) { PracticeSwipeView().environmentObject(store) }
        .fullScreenCover(isPresented: $writing) { HandwritingView().environmentObject(store) }
        .fullScreenCover(isPresented: $freeWriting) { FreeWritingView().environmentObject(store) }
        .fullScreenCover(isPresented: $idiomWriting) { IdiomWriteView().environmentObject(store) }
        .fullScreenCover(isPresented: $numbers) { NumbersView().environmentObject(store) }
        .fullScreenCover(isPresented: $dragon) { WordDragonView().environmentObject(store) }
        .fullScreenCover(isPresented: $coop) { CoopView().environmentObject(store) }
        .fullScreenCover(isPresented: $gaming) { FallingGameView().environmentObject(store) }
        .sheet(isPresented: $helping) { PracticeHelp(goal: goal).environmentObject(store) }
        .sheet(isPresented: $gamesOpen, onDismiss: openPickedGame) {
            GamePicker(games: games) { pickedGame = $0; gamesOpen = false }.environmentObject(store)
        }
        .sheet(isPresented: $statsOpen) { NavigationStack { ReviewStatsView() }.environmentObject(store).macTextSize() }
        .fullScreenCover(isPresented: $readingOrder) { ScrambleView(readingMode: true).environmentObject(store) }
    }

    private func practiceTiles(pool: [Card], due: [Card]) -> [AnyView] {
        // 瑞典語: nothing to handwrite; spelling, the forms, and en or ett instead (開始練習 is 今天要學的詞's 練習)
        if store.lang == 5 {
            let any = !pool.isEmpty || !due.isEmpty
            return [
                AnyView(ShineTile(title: tr("拼寫"), icon: "keyboard", ink: T.blueInk, enabled: any) { svMode = .spell }),
                AnyView(ShineTile(title: tr("變化"), icon: "arrow.triangle.branch", ink: T.oliveInk) { svMode = .forms }),
                AnyView(ShineTile(title: tr("en 或 ett"), icon: "arrow.left.arrow.right", ink: T.pinkInk, enabled: !pool.isEmpty) { svMode = .gender }),
                AnyView(ShineTile(title: tr("語法課程"), icon: "map.fill", ink: T.greenInk) { course = true }),
                AnyView(ShineTile(title: tr("遊戲"), icon: "gamecontroller.fill", ink: T.purpleInk) { gamesOpen = true }),
            ]
        }
        var t: [AnyView] = [
            AnyView(ShineTile(title: tr("開始練習"), icon: "graduationcap.fill", ink: T.greenInk, enabled: !pool.isEmpty || !due.isEmpty) { studying = true }),
            AnyView(ShineTile(title: tr("手寫練習"), icon: "pencil.and.scribble", ink: T.blueInk, enabled: !store.isSv) { writing = true }),
            AnyView(ShineTile(title: tr("自由寫字"), icon: "square.grid.3x3", ink: T.oliveInk, enabled: !store.isSv) { freeWriting = true }),
        ]
        // (華語: 四字格 from their meaning; 台語: the numbers, 白 and 文)
        if store.lang == 1 {
            t.append(AnyView(ShineTile(title: tr("四字格手寫"), icon: "square.grid.2x2.fill", ink: T.pinkInk, enabled: store.zh != nil) { idiomWriting = true }))
        }
        if GrammarCourse.has(store.lang) {
            t.append(AnyView(ShineTile(title: tr("語法課程"), icon: "map.fill", ink: T.greenInk) { course = true }))
        }
        if store.lang == 0 {
            t.append(AnyView(ShineTile(title: tr("數字練習"), icon: "number", ink: T.pinkInk) { numbers = true }))
        }
        t.append(AnyView(ShineTile(title: tr("遊戲"), icon: "gamecontroller.fill", ink: T.purpleInk) { gamesOpen = true }))
        return t
    }
}

/// 認識: known words (a list, or reviewed as cards: swiping left sends a word back to 不熟); 練習中: the words learned in
/// practice that their reviews haven't made sure of yet; 學習進度.
struct KnownView: View {
    @EnvironmentObject var store: Store
    /// 0 認識, 1 練習中, 2 學習進度, 3 語法 (華語, 日語, 瑞典語: the course's points)
    @State private var mode = 0
    /// 認識: 0 列表, 1 卡片複習
    @State private var knownSub = 0
    @State private var reviewKeys: [String] = []
    @State private var pos = 0
    @State private var detail: Card?
    @State private var query = ""
    /// 列表: 0 全部, 1 認識, 3 熟悉
    @State private var which = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text(tr("認識")).tag(0)
                Text(tr("練習中")).tag(1)
                if store.isZh ? !store.topics.isEmpty : !store.freqTopics.isEmpty { Text(tr("學習進度")).tag(2) }
                if GrammarCourse.has(store.lang) { Text(tr("語法")).tag(3) }
            }.tip("#認識分頁")
            .fitSegments()
            .padding(.horizontal).padding(.top, 8)
            if mode == 0 {
                Picker("", selection: $knownSub) {
                    Text(tr("列表")).tag(0)
                    Text(tr("卡片複習")).tag(1)
                }.tip("#列表或複習")
                .fitSegments()
                .padding(.horizontal).padding(.top, 6)
                .frame(maxWidth: 420)
            }

            if mode == 3 && GrammarCourse.has(store.lang) { CourseKnownList() } else if mode == 2 { HSKProgressView() } else if mode == 1 { learningList } else if knownSub == 1 { review } else { list }
        }
        .appBackground()

        .sheet(item: $detail) { CardSheet(card: $0).environmentObject(store) }
        .onAppear { if reviewKeys.isEmpty { shuffle() } }
        .onChange(of: store.lang) { _, l in if !GrammarCourse.has(l) && mode == 3 { mode = 0 } }
    }

    private var reviewCards: [Card] {
        guard pos < reviewKeys.count else { return [] }
        var out: [Card] = []
        for k in reviewKeys[pos...] {
            if let c = store.byKey[k], WordMark.knows(store.status(c)), !store.isLearning(c.k) { out.append(c) }
            if out.count == 4 { break }
        }
        return out
    }

    private var review: some View {
        let cards = reviewCards
        return VStack(spacing: 14) {
            Text(store.knownCount == 0 ? "" : "\(min(pos, reviewKeys.count)) / \(reviewKeys.count)")
                .ffFont(.footnote).foregroundStyle(T.muted)
            if cards.isEmpty {
                Spacer()
                Text(store.knownCount == 0 ? trs("還沒有認識的詞") : trs("複習完成！"))
                    .foregroundStyle(T.muted)
                if store.knownCount > 0 {
                    Button(tr("再複習一次")) { shuffle() }.tip("再複習一次").prominentButton(T.btnEdge)
                }
                Spacer()
            } else {
                DeckArea(cards: cards, leftLabel: trs("不熟"), rightLabel: trs("記得")) { card, right in
                    if !right { store.mark(card, known: false, undoable: false) }
                    advance(past: card)
                }
            }
        }
        .padding()
        .frame(maxWidth: AppTheme.current == .scroll ? .infinity : 560)
        .frame(maxWidth: .infinity)
    }

    /// 認識's words: not the ones still 練習中
    private var knownOnly: [Card] { store.knownCards.filter { !store.isLearning($0.k) } }

    private var list: some View {
        let all = knownOnly
        let n3 = all.filter { store.status($0) == WordMark.familiar }.count
        let cards = all.filter { (which == 0 || store.status($0) == which) && matches($0, query) }
        return List {
            // the search under 卡片複習 / 列表 (not above them, where .searchable puts it)
            SearchSection(query: $query)
            if n3 > 0 {
                Section {
                    Picker("", selection: $which.animation(.snappy)) {
                        Text(tr("全部 \(all.count)", en: "All \(all.count)")).tag(0)
                        Text(tr("認識 \(all.count - n3)")).tag(WordMark.known)
                        Text(tr("熟悉 \(n3)")).tag(WordMark.familiar)
                    }.tip("#篩選")
                    .fitSegments()
                }
                .listRowBackground(Color.clear)
            }
            Section(tr("認識的詞（\(cards.count)）")) {
                LongRows(cards) { c in
                    Button { detail = c } label: {
                        WordRow(card: c).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.tip("#詞條")
                        .buttonStyle(.fangPlain)
                        .swipeActions(edge: .leading) {
                            if store.status(c) == WordMark.familiar {
                                Button { store.mark(c, known: true, undoable: false) } label: { Label(tr("認識"), systemImage: "checkmark") }.tint(T.knownEdge)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button { store.mark(c, known: false, undoable: false) } label: { Label(tr("不熟"), systemImage: "xmark") }
                                .tint(T.rustEdge)
                            if store.status(c) != WordMark.familiar {
                                Button { store.mark(c, WordMark.familiar, undoable: false) } label: { Label(tr("熟悉"), systemImage: "eye") }.tint(T.familiarEdge)
                            }
                        }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func shuffle() {
        reviewKeys = knownOnly.map(\.k).shuffled()
        pos = 0
    }

    /// 練習中: learned in practice, still coming back for reviews; the soonest first
    private var learningList: some View {
        let all = store.knownCards.filter { store.isLearning($0.k) }
            .sorted { (store.progress.srs[$0.k]?.first ?? 0) < (store.progress.srs[$1.k]?.first ?? 0) }
        let cards = all.filter { matches($0, query) }
        let now = Date().timeIntervalSince1970
        return List {
            SearchSection(query: $query)
            Section {
                if all.isEmpty {
                    Text(tr("還沒有複習中的詞")).foregroundStyle(T.muted)
                }
                LongRows(cards) { c in
                    Button { detail = c } label: {
                        HStack {
                            WordRow(card: c).frame(maxWidth: .infinity, alignment: .leading)
                            // (when it comes back for a review)
                            let at = store.progress.srs[c.k]?.first ?? 0
                            let days = Int(((at - now) / 86_400).rounded(.up))
                            Text(days <= 0 ? tr("今天複習") : tr("\(days) 天後複習"))
                                .ffFont(.caption).foregroundStyle(days <= 0 ? T.rustInk : T.muted)
                        }
                        .contentShape(Rectangle())
                    }.tip("今天複習")
                    .buttonStyle(.fangPlain)
                    .swipeActions(edge: .trailing) {
                        Button { store.mark(c, known: false, undoable: false) } label: { Label(tr("不熟"), systemImage: "xmark") }
                            .tint(T.rustEdge)
                    }
                }
            } header: {
                Text(tr("練習中的詞（\(all.count)）"))
            } footer: {
                Text(tr("學會後會定期複習"))
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func advance(past card: Card) {
        if let i = reviewKeys[pos...].firstIndex(of: card.k) { pos = i + 1 } else { pos += 1 }
    }
}


/// 遊戲: every game, chosen from a grid with what each does
enum PracticeGame: String, Identifiable { case gender, build, swipe, blanks, scramble, readingOrder, tones, toneBalls, particles, measures, memory, falling, dragon, coop
    var id: String { rawValue } }

extension UnknownView {
    /// the games there are for this language and these words
    var games: [(game: PracticeGame, icon: String, title: String, text: String, enabled: Bool)] {
        let pool = store.practiceCards, due = store.dueCards
        if store.lang == 5 {
            let any = !pool.isEmpty || !due.isEmpty
            let l: [(PracticeGame, String, String, String, Bool)] = [
                (.gender, "arrow.left.arrow.right", "en / ett", trs("落地前選 en 或 ett"), true),
                (.build, "puzzlepiece", trs("拼複合詞"), trs("拼出複合詞"), true),
                (.blanks, "text.badge.checkmark", trs("例句填空"), trs("選出空格的詞"), true),
                (.scramble, "rectangle.3.group", trs("排句子"), trs("依意思排列"), !pool.isEmpty),
                (.memory, "square.grid.2x2", trs("翻牌配對"), trs("配對詞與意思"), pool.count > 1),
                (.falling, "arrow.down.circle", trs("掉下來的詞"), trs("落地前點對的答案"), pool.count > 3),
                (.swipe, "hand.draw", trs("滑卡練習"), trs("右滑會・左滑不會"), any),
                (.dragon, "link", trs("詞龍"), trs("用最後一個字母接龍"), true),
                (.coop, "person.2.fill", trs("一起玩"), trs("多人輪流答題"), any),
            ]
            return l.map { (game: $0.0, icon: $0.1, title: $0.2, text: $0.3, enabled: $0.4) }
        }
        var a: [(PracticeGame, String, String, String, Bool)] = [
            (.swipe, "hand.draw", trs("滑卡練習"), trs("右滑會・左滑不會"), !pool.isEmpty || !due.isEmpty),
            (.blanks, "text.badge.checkmark", trs("例句填空"), trs("選出空格的詞"), (pool + due).contains { !store.blanks($0).isEmpty }),
            (.scramble, "rectangle.3.group", trs("排句子"), trs("依意思排列例句"), !pool.isEmpty),
            (.readingOrder, "character.book.closed", trs("看字排讀音"), trs("依漢字排列讀音"), !pool.isEmpty && !store.isSv),
        ]
        // (華語: which measure word fits the sentence)
        if store.lang == 1 { a.append((.measures, "shippingbox", trs("量詞練習"), trs("選出缺少的量詞"), store.zh != nil)) }
        if store.isJa {
            a.append((.particles, "puzzlepiece", trs("助詞練習"), trs("選出缺少的助詞"), true))
        } else {
            a.append((.tones, "waveform", trs("聲調練習"), trs("聽音選聲調"), !store.isHak && !store.isSv))
            a.append((.toneBalls, "circle.hexagongrid.fill", trs("聲調色球"), trs("聽音點聲調球"), !store.isSv))
        }
        a.append((.memory, "square.grid.2x2", trs("翻牌配對"), trs("配對漢字與讀音"), pool.count > 1))
        a.append((.falling, "arrow.down.circle", trs("掉下來的字"), trs("落地前點對的答案"), pool.count > 3))
        a.append((.dragon, "link", trs("詞龍"), store.isSv ? trs("用最後一個字母接龍") : trs("用最後一個字接龍"), true))
        a.append((.coop, "person.2.fill", trs("一起玩"), trs("多人輪流答題"), !pool.isEmpty || !due.isEmpty))
        return a.map { (game: $0.0, icon: $0.1, title: $0.2, text: $0.3, enabled: $0.4) }
    }

    func openPickedGame() {
        guard let g = pickedGame else { return }
        pickedGame = nil
        switch g {
        case .gender: svGender = true
        case .build: svMode = .build
        case .swipe: swiping = true
        case .blanks: blanks = true
        case .scramble: scrambling = true
        case .readingOrder: readingOrder = true
        case .tones: toning = true
        case .toneBalls: toneGame = true
        case .particles: particles = true
        case .measures: measures = true
        case .memory: memory = true
        case .falling: gaming = true
        case .dragon: dragon = true
        case .coop: coop = true
        }
    }
}

struct GamePicker: View {
    let games: [(game: PracticeGame, icon: String, title: String, text: String, enabled: Bool)]
    let pick: (PracticeGame) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(games, id: \.game) { g in
                        Button { pick(g.game) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: g.icon).font(.system(size: 26, weight: .semibold))
                                    .foregroundStyle(g.enabled ? T.btnInk : T.muted)
                                Text(g.title).ffFont(.headline).foregroundStyle(g.enabled ? T.glyph : T.muted)
                                Text(g.text).ffFont(.caption).foregroundStyle(T.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                            .background(RoundedRectangle(cornerRadius: 16).fill(g.enabled ? T.btn : T.fn.opacity(0.6)))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(g.enabled ? T.btnEdge : T.fnEdge, lineWidth: 1.5))
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                        }.tip(g.title)
                        .buttonStyle(.fangPlain)
                        .disabled(!g.enabled)
                    }
                }
                .padding()
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(tr("遊戲"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// one practice button in 不熟 (half the width, the soft green)
struct PracticeTile: View {
    let title: String
    let icon: String
    var enabled = true
    /// not a way of practising (怎麼練習): the plain colour
    var quiet = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .ffFont(.subheadline, .semibold)
                .buttonName(0.6)
                .padding(.horizontal, 8)
                .foregroundStyle(quiet ? T.glyph : (enabled ? T.btnInk : T.muted))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(quiet ? T.fn.opacity(0.8) : (enabled ? T.btn : T.fn.opacity(0.6))))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(quiet ? T.fnEdge : (enabled ? T.btnEdge : T.fnEdge), lineWidth: 1.5))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }.tip(title)
        .buttonStyle(.fangPlain)
        .disabled(!enabled)
    }
}

/// 不熟 → 練習範圍: all of 不熟, or one level / group (華語: HSK / TOCFL words or characters; 台語: 常用詞 / 常用字)
struct PracticeScopeMenu: View {
    @EnvironmentObject var store: Store
    @State private var groupsOpen = false
    /// 創作範圍 / 編輯: the sheet (nil name: a new 範圍)
    @State private var scopeSheet: ScopeSheet?
    struct ScopeSheet: Identifiable { let name: String?; var id: String { name ?? "\u{1}new" } }
    @State private var csvFile: ShareItem?

    /// the 練習範圍's words as a CSV file (the same columns as 設定's 匯出「不熟」), named after it
    private func exportCSV() {
        let name = store.practiceName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("方方-" + name + ".csv")
        do {
            try Data(store.csv(store.practiceCards).utf8).write(to: url)
            csvFile = ShareItem(url: url)
        } catch {}
    }
    var body: some View {
        let ts = store.practiceTopics
        let all = store.allTopicProgress()
        let words = ts.filter { store.isZh ? $0.id < Lang.charTopicBase : $0.id < Lang.freqCharBase }
        let chars = ts.filter { store.isZh ? $0.id > Lang.charTopicBase : $0.id >= Lang.freqCharBase }
        let groups = store.groupIds
        let unknown = Set(store.unknownCards.map(\.k))
        if !ts.isEmpty || !groups.isEmpty || !store.savedKeys.isEmpty {
            Menu {
                Button {
                    store.practiceGroup = nil; store.practiceTopic = -1
                } label: {
                    if store.practiceGroup == nil && store.practiceTopic < 0 {
                        Label(tr("全部不熟的詞（\(store.learnCount)）"), systemImage: "checkmark")
                    } else {
                        Text(tr("全部不熟的詞（\(store.learnCount)）"))
                    }
                }
                // 熟悉: only the words marked so
                Button { store.practiceGroup = Store.familiarScope } label: {
                    Label(tr("熟悉的詞（\(store.familiarCount)）"), systemImage: store.practiceGroup == Store.familiarScope ? "checkmark" : "eye")
                }
                // 收藏: the words you saved
                let nSaved = store.savedKeys.count
                if nSaved > 0 {
                    Button { store.practiceGroup = Store.savedScope } label: {
                        Label(tr("收藏的詞（\(nSaved)）"), systemImage: store.practiceGroup == Store.savedScope ? "checkmark" : "bookmark")
                    }
                }
                // 自己的範圍: made with 創作範圍 (some 影片詞組 together)
                let scopes = store.groupFolders
                if !scopes.isEmpty {
                    Section(trs("自己的範圍")) {
                        ForEach(scopes, id: \.self) { f in
                            Button {
                                store.practiceGroup = "folder:" + f
                            } label: {
                                let n = Set(store.folderGroups(f).flatMap { store.groupKeys($0) }).filter { unknown.contains($0) }.count
                                Label(tr("\(f)（不熟 \(n)）"), systemImage: store.practiceGroup == "folder:" + f ? "checkmark" : "square.stack")
                            }
                        }
                    }
                }
                // (影片詞組: the words chosen from one video in Safari 查詞)
                if !groups.isEmpty {
                    Menu(trs("影片詞組")) {
                        ForEach(groups, id: \.self) { g in groupButton(g, unknown) }
                        Divider()
                        Button { groupsOpen = true } label: { Label(tr("所有影片詞組"), systemImage: "list.bullet.rectangle") }
                    }
                }
                if !words.isEmpty {
                    Menu(store.isZh ? trs("詞（等級）") : trs("常用詞")) {
                        Picker(tr("詞"), selection: $store.practiceTopic) {
                            ForEach(words) { t in Text(tr("\(t.name)（不熟 \(all[t.id]?.unknown ?? 0)）")).tag(t.id) }
                        }
                        .pickerStyle(.inline)
                    }
                }
                if !chars.isEmpty {
                    Menu(store.isZh ? trs("漢字（等級）") : trs("常用字")) {
                        Picker(tr("字"), selection: $store.practiceTopic) {
                            ForEach(chars) { t in Text(tr("\(t.name)（不熟 \(all[t.id]?.unknown ?? 0)）")).tag(t.id) }
                        }
                        .pickerStyle(.inline)
                    }
                }
                // the range's words as a file (for Anki and the like)
                Divider()
                Button { exportCSV() } label: { Label(tr("匯出 CSV"), systemImage: "square.and.arrow.up") }
                if !groups.isEmpty {
                    Divider()
                    Button { scopeSheet = ScopeSheet(name: nil) } label: { Label(tr("創作範圍"), systemImage: "plus") }
                    if let g = store.practiceGroup, g.hasPrefix("folder:"), store.isFolderRef(g) {
                        Button { scopeSheet = ScopeSheet(name: String(g.dropFirst(7))) } label: {
                            Label(tr("編輯「\(String(g.dropFirst(7)))」"), systemImage: "pencil")
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: store.practiceGroup.map { $0 == Store.savedScope ? "bookmark" : $0 == Store.familiarScope ? "eye" : ($0.hasPrefix("folder:") ? "square.stack" : "film") } ?? "scope").foregroundStyle(T.btnInk)
                    Text(tr("練習範圍")).foregroundStyle(T.muted)
                    Text(store.practiceName).foregroundStyle(T.glyph).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(store.practiceCards.count)").ffFont(.footnote, mono: true).foregroundStyle(T.muted)
                    Image(systemName: "chevron.up.chevron.down").ffFont(.caption).foregroundStyle(T.muted)
                }
                .ffFont(.subheadline)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 12))
            }.tip("練習範圍")
            .buttonStyle(.fangPlain)
            .sheet(isPresented: $groupsOpen) { VideoGroupsView().environmentObject(store) }
            .sheet(item: $csvFile) { f in ShareSheet(url: f.url) }
            .sheet(item: $scopeSheet) { sh in
                ScopeEditor(editing: sh.name) { n in store.practiceGroup = "folder:" + n }.environmentObject(store)
            }
        }
    }

    private func groupButton(_ g: String, _ unknown: Set<String>) -> some View {
        Button {
            store.practiceGroup = g
        } label: {
            let n = store.groupKeys(g).filter { unknown.contains($0) }.count
            Label(tr("\(store.groupName(g))（不熟 \(n)）"), systemImage: store.practiceGroup == g ? "checkmark" : "film")
        }
    }
}

/// 不熟 → 怎麼練習: what each way of practising does, one box each
struct PracticeHelp: View {
    let goal: Int
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    private var items: [(icon: String, title: String, text: String)] {
        if store.lang == 5 {
            return [
                ("calendar", trs("今天要學的詞"), trs("App 每天從練習範圍選詞給你學：昨天沒學會的和學到一半的先，再來是常用的。右上角選每天幾個新詞，或不限。看詞的列表往左滑可以換一個。")),
                ("graduationcap.fill", trs("練習"), tr("新的詞先認意思、聽發音、看它在句子裡的樣子；答對以後要自己選、自己拼出來。中間會問 en 或 ett 和詞的變化（這些不算在會不會裡）。連續答對 \(goal) 次，詞就會移到「認識」。")),
                ("keyboard", trs("拼寫"), trs("聽發音或看意思，把詞打出來。差一個字母可以再試一次。")),
                ("arrow.triangle.branch", trs("變化"), trs("動詞的現在式、過去式和完成式，名詞的定形和複數，形容詞的 ett 形、複數形和比較級。先選，再自己打。")),
                ("arrow.left.arrow.right", trs("en 或 ett"), trs("給不熟的名詞選 en 或 ett。")),
                ("scope", trs("練習範圍"), trs("只練一個等級（或一組）的不熟的詞或字，或熟悉、收藏的詞；也可以把範圍匯出成 CSV。")),
            ]
        }
        var a: [(String, String, String)] = [
            ("calendar", trs("今天要學的詞"), trs("App 每天從練習範圍選詞給你學：昨天沒學會的和學到一半的先，再來是常用的。右上角選每天幾個新詞，或不限。看詞的列表往左滑可以換一個。")),
            ("graduationcap.fill", trs("開始練習"), tr("各種題目混在一起練。連續答對 \(goal) 次，詞就會移到「認識」；在列表往右滑可以直接移過去。")),
            ("hand.draw", trs("滑卡練習"), tr("像「新詞」一樣滑卡片：往右是會、往左是不會。不會直接放到「認識」，而是和其他練習一樣算答對／答錯；連續答對 \(goal) 次才到「認識」，過幾天再出來複習。")),
            ("text.badge.checkmark", trs("例句填空"), trs("只做例句填空題。")),
            ("pencil.line", trs("寫字題"), trs("開始練習和今天要學的詞裡也有寫字題：看意思和讀音，一個字一個字把整個詞寫出來，按「對答案」以後自己說寫對了沒有。可以在「設定 → 卡片與練習」關掉。")),
            ("rectangle.3.group", trs("排句子"), trs("例句被打亂了，照華語的意思把詞排回去。")),
            ("character.book.closed", trs("看字排讀音"), trs("只看漢字，把讀音照順序排。")),
            ("waveform", trs("聲調練習"), trs("聽發音，選出聲調正確的拼法（先用不熟的詞，再用常用詞）。")),
            ("circle.hexagongrid.fill", trs("聲調色球"), trs("聽一個詞，照每個字的聲調點顏色球（顏色是設定裡選的聲調顏色）。每個字都算，全對有連對加分。")),
            ("square.grid.2x2", trs("翻牌配對"), trs("不熟的詞做成牌，一半是漢字，一半是讀音；一次翻兩張，把漢字和它的讀音配起來。")),
        ]
        do {
            a.append(("pencil.and.scribble", trs("手寫練習"), store.isZh ? trs("選要寫的字（不熟的漢字、HSK／TOCFL 的漢字等級、認識的漢字或自己打的字），看字、讀音和意思，用手指或 Apple Pencil 在格子裡寫。「描字」會在格子裡放一個淡淡的字，藥水條顯示描得多像；點上面的字看有這個字的詞，打勾表示這個字會了。") : trs("選要寫的字（不熟的詞的字、認識的詞的字或自己打的字），看字、讀音和意思，用手指或 Apple Pencil 在格子裡寫。「描字」會在格子裡放一個淡淡的字，藥水條顯示描得多像；點上面的字看有這個字的詞，打勾表示這個字會了。")))
        }
        if store.lang == 1 {
            a.append(("shippingbox", trs("量詞練習"), trs("句子裡少了量詞（一＿褲子），選出對的。答錯的過幾題再問一次。")))
            a.append(("square.grid.2x2.fill", trs("四字格手寫"), trs("看一個四字格（成語）的意思和讀音，把四個字寫出來，寫完對答案、自己說寫對了沒有。寫錯的在這一輪最後再出現一次，寫錯的可以加到不熟。可以選常見的成語、所有成語，或練習範圍裡四個字的詞。")))
        }
        if store.lang == 0 {
            a.append(("number", trs("數字練習"), trs("台語的數字有白、文兩套讀音。算數：用拼音寫出算式的答案（聲調符號可有可無）。白還是文：一個數字在一個場合（量詞、電話、年紀、算數），選它在那裡怎麼講。")))
        }
        a.append(("scope", trs("練習範圍"), trs("只練一個等級（或一組）的不熟的詞或字，或熟悉、收藏的詞；也可以把範圍匯出成 CSV。")))
        return a
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(items, id: \.title) { it in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: it.icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(T.btnInk)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(it.title).ffFont(.headline).foregroundStyle(T.glyph)
                                Text(it.text).ffFont(.subheadline).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.fnEdge, lineWidth: 1))
                    }
                }
                .padding()
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(tr("怎麼練習"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}


/// 要複習 tapped: the words due then, and how to practise them (手寫 or not)
struct ReviewRun: Identifiable {
    let id = UUID()
    let words: [Card]
    let hand: Bool
}
