import SwiftUI

// MARK: - 複習 (spaced review) and 練習統計

/// the numbers of spaced review: a word learned in practice comes back after 1 day, then 3, then each time about
/// 2.5× longer ("ease"; a little less each time it's forgotten, never under 1.3). The way of SM-2:
/// Algorithm SM-2, (C) Copyright SuperMemo World, 1991. www.supermemo.com
enum SRS {
    static let ease = 2.5
    static let minEase = 1.3
    /// (at most about a year and a half between two reviews)
    static let longest = 540.0
    /// 記熟了: back in 3 weeks or more
    static let matureDays = 21.0
    static func days(_ d: Double) -> Double { d * 86_400 }

    /// "台語|2026-11-08" (the day where the device is)
    static func dayKey(_ lang: String, _ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%@|%04d-%02d-%02d", lang, c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// 不熟: how many words are due for review, and the button to the statistics
struct ReviewBar: View {
    /// the words due now (the same count as 練習統計's 要複習)
    let due: Int
    let stats: () -> Void
    /// 要複習 tapped: practise the words due (false: 一般練習, true: 手寫練習)
    var practise: (Bool) -> Void = { _ in }
    var body: some View {
        FitRow(spacing: 10) {
            if due > 0 {
                // 要複習: straight into practising them
                Menu {
                    Button { practise(false) } label: { Label(tr("一般練習"), systemImage: "graduationcap") }
                    Button { practise(true) } label: { Label(tr("手寫練習"), systemImage: "pencil.and.scribble") }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(T.btnInk)
                        Text(tr("要複習")).foregroundStyle(T.glyph)
                        Text("\(due)").ffFont(.subheadline, .bold, mono: true).foregroundStyle(T.btnInk)
                        Image(systemName: "play.fill").font(.caption2).foregroundStyle(T.btnInk)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(T.btn))
                    .overlay(Capsule().stroke(T.btnEdge, lineWidth: 1.5))
                    .contentShape(Capsule())
                }.tip("開始複習")
                .accessibilityLabel(tr("開始複習"))
            } else {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(T.btnInk)
                Text(tr("沒有待複習的詞")).foregroundStyle(T.muted)
            }
            Spacer(minLength: 4)
            Button(action: stats) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis").foregroundStyle(T.btnInk)
                    Text(tr("統計")).foregroundStyle(T.glyph)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }.tip("統計")
            .buttonStyle(.fangPlain)
        }
        .ffFont(.subheadline)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
    }
}

/// 練習統計: where the words of the language shown are, what's coming back when, and the answers of the last
/// 30 days
struct ReviewStatsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    private struct Counts { var unknown = 0, learning = 0, young = 0, mature = 0, due = 0, swiped = 0, familiar = 0 }

    private var counts: Counts {
        var c = Counts()
        let now = Date().timeIntervalSince1970
        let p = store.progress
        for (k, st) in p.status where Lang.kind(k) == store.lang {
            if st == 2 { if (p.streak[k] ?? 0) > 0 { c.learning += 1 } else { c.unknown += 1 } }
            else if st == WordMark.familiar { c.familiar += 1 }
            else if st == 1 {
                if let s = p.srs[k], s.count >= 2, s[1] >= 1 {
                    if s[1] >= SRS.matureDays { c.mature += 1 } else { c.young += 1 }
                    if s[0] <= now { c.due += 1 }
                } else { c.swiped += 1 }
            }
        }
        return c
    }

    /// the words coming back on each of the next 7 days (today: also the ones waiting)
    private var nextDays: [Int] {
        var out = Array(repeating: 0, count: 7)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let p = store.progress
        for (k, s) in p.srs where s.count >= 2 && s[1] >= 1 && p.status[k] == 1 && Lang.kind(k) == store.lang {
            let d = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: Date(timeIntervalSince1970: s[0]))).day ?? 0
            if d < 7 { out[max(0, d)] += 1 }
        }
        return out
    }

    /// right / wrong / learned on each of the last 30 days (oldest first)
    private var lastDays: [(right: Int, wrong: Int, learned: Int)] {
        let cal = Calendar.current
        let name = Lang.names[store.lang]
        return (0..<30).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            let l = store.progress.log[SRS.dayKey(name, d)] ?? []
            return (l.count > 0 ? l[0] : 0, l.count > 1 ? l[1] : 0, l.count > 2 ? l[2] : 0)
        }
    }

    var body: some View {
        let c = counts
        let next = nextDays
        let last = lastDays
        let today = last.last ?? (0, 0, 0)
        let total = last.reduce(0) { $0 + $1.right + $1.wrong }
        let right = last.reduce(0) { $0 + $1.right }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // where the words are
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    tile(tr("要複習"), c.due, T.btnInk)
                    tile(tr("不熟"), c.unknown, T.rustInk)
                    tile(tr("學習中"), c.learning, T.pinkInk)
                    tile(tr("熟悉"), c.familiar, T.familiarInk)
                    tile(tr("複習中"), c.young, T.blueInk)
                    tile(tr("記熟了"), c.mature, T.greenInk)
                    tile(tr("直接滑過去的"), c.swiped, T.muted)
                }
                HelpNote(tr("學習中：答對過，還沒學會。複習中：練習學會的詞，會照時間回來複習。記熟了：三個禮拜以上才回來一次。直接滑過去的：在「新詞」往右滑的詞，不會回來複習。"))
                    .ffFont(.caption).foregroundStyle(T.muted)

                section(tr("今天")) {
                    FitRow(spacing: 18) {
                        stat(tr("答對"), today.right, T.greenInk)
                        stat(tr("答錯"), today.wrong, T.rustInk)
                        stat(tr("學會"), today.learned, T.btnInk)
                    }
                }

                section(tr("未來 7 天複習")) {
                    bars(next.map { (Double($0), 0) }, labels: (0..<7).map { $0 == 0 ? trs("今天") : dayLabel($0) }, showNumbers: true)
                }

                section(tr("近 30 天答題")) {
                    bars(last.map { (Double($0.right), Double($0.wrong)) }, labels: (0..<30).map { $0 % 7 == 2 ? dayLabel($0 - 29) : "" }, showNumbers: false)
                    FitRow(spacing: 14) {
                        legend(T.greenInk, tr("答對")); legend(T.rustInk, tr("答錯"))
                        Spacer()
                        if total > 0 {
                            Text(tr("答對率 \(Int((Double(right) / Double(total) * 100).rounded()))%")).ffFont(.subheadline, .bold).foregroundStyle(T.glyph)
                        }
                    }
                }

                // listening: radio and videos, and the words picked up
                let lis = listenDays
                let todayL = lis.last ?? (0, 0, 0)
                section(tr("聽和看")) {
                    FitRow(spacing: 18) {
                        stat(tr("電台（分鐘）"), Int(todayL.radio.rounded()), T.blueInk)
                        stat(tr("影片（分鐘）"), Int(todayL.video.rounded()), T.oliveInk)
                        stat(tr("今日收藏"), todayL.words, T.greenInk)
                    }
                    bars(lis.map { ($0.radio, $0.video) }, labels: (0..<30).map { $0 % 7 == 2 ? dayLabel($0 - 29) : "" }, showNumbers: false,
                         colors: (T.blueInk, T.oliveInk))
                    FitRow(spacing: 14) {
                        legend(T.blueInk, tr("電台")); legend(T.oliveInk, tr("影片字幕"))
                        Spacer()
                        Text(tr("30 天共 \(Int(lis.reduce(0) { $0 + $1.radio + $1.video }.rounded())) 分鐘")).ffFont(.subheadline, .bold).foregroundStyle(T.glyph)
                    }
                    HelpNote(tr("影片的時間在 Safari 查詞按「傳到 App」的時候一起傳過來。")).ffFont(.caption).foregroundStyle(T.muted)
                }

                // every day you did something, the last 20 weeks (all languages)
                section(tr("學習日曆")) {
                    Heatmap(days: activity)
                    HelpNote(tr("顏色越亮，那天做得越多：練習答題、聽電台、看影片字幕、存詞都算。")).ffFont(.caption).foregroundStyle(T.muted)
                }

                HelpNote(tr("複習的間隔照 SM-2 的方法：學會以後 1 天、3 天，再來每次大約 2.5 倍；答錯就回到「不熟」重新學，以後的間隔也短一點。Algorithm SM-2, (C) Copyright SuperMemo World, 1991."))
                    .ffFont(.caption2).foregroundStyle(T.muted)
            }
            .padding()
        }
        .appBackground()
        .navigationTitle(tr("練習統計"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
    }

    private static func dayString(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// the last 30 days (oldest first): radio and video minutes, and the words added or saved
    private var listenDays: [(radio: Double, video: Double, words: Int)] {
        let cal = Calendar.current
        let p = store.progress
        var words: [String: Int] = [:]
        for t in p.added.values { words[Self.dayString(Date(timeIntervalSince1970: t)), default: 0] += 1 }
        for t in p.saved.values where t > 0 { words[Self.dayString(Date(timeIntervalSince1970: t)), default: 0] += 1 }
        return (0..<30).reversed().map { back in
            let d = Self.dayString(cal.date(byAdding: .day, value: -back, to: Date()) ?? Date())
            let l = p.listen[d] ?? []
            return (l.count > 0 ? l[0] : 0, l.count > 1 ? l[1] : 0, words[d] ?? 0)
        }
    }

    /// how much was done each day ("2026-11-14" → a number): answers + minutes listened + words
    private var activity: [String: Double] {
        let p = store.progress
        var a: [String: Double] = [:]
        for (k, v) in p.log {
            guard let day = k.split(separator: "|").last else { continue }
            a[String(day), default: 0] += Double((v.first ?? 0) + (v.count > 1 ? v[1] : 0))
        }
        for (d, v) in p.listen { a[d, default: 0] += v.reduce(0, +) }
        for t in p.added.values { a[Self.dayString(Date(timeIntervalSince1970: t)), default: 0] += 1 }
        for t in p.saved.values where t > 0 { a[Self.dayString(Date(timeIntervalSince1970: t)), default: 0] += 1 }
        return a
    }

    private func dayLabel(_ offset: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let c = Calendar.current.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }

    private func tile(_ title: String, _ n: Int, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).ffFont(.footnote).foregroundStyle(T.muted)
            Text("\(n)").ffFont(.title2, .bold, mono: true).foregroundStyle(ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
    }

    private func stat(_ title: String, _ n: Int, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").ffFont(.title3, .bold, mono: true).foregroundStyle(ink)
            Text(title).ffFont(.caption).foregroundStyle(T.muted)
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10); Text(t).ffFont(.caption).foregroundStyle(T.muted) }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).ffFont(.subheadline, .bold).foregroundStyle(T.glyph)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.fnEdge, lineWidth: 1))
    }

    /// a bar for each value (a: green / the language's colour, b: red on top of it)
    /// (colors: the bottom part and the part on top; nil: answers, green and red)
    private func bars(_ values: [(Double, Double)], labels: [String], showNumbers: Bool, colors: (Color, Color)? = nil) -> some View {
        // (every bar the same width; the dates under them don't widen theirs)
        // (30 days: a scale at the side, and a tap on a day for its numbers)
        EqualBars(values: values, labels: labels, numbers: showNumbers, scale: !showNumbers,
                  days: showNumbers ? [] : values.indices.map { dayLabel($0 - values.count + 1) },
                  colors: colors ?? (showNumbers ? T.btnInk : T.greenInk, T.rustInk), height: 110)
    }
}

/// 學習日曆: the last 20 weeks, a square a day (weeks across, Monday at the top), brighter for the days you did more
struct Heatmap: View {
    let days: [String: Double]
    private let weeks = 20

    var body: some View {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        // (Monday of this week)
        let wd = (cal.component(.weekday, from: today) + 5) % 7
        let start = cal.date(byAdding: .day, value: -wd - 7 * (weeks - 1), to: today) ?? today
        let top = max(1, days.values.max() ?? 1)
        GeometryReader { g in
            let size = min(18, (g.size.width - CGFloat(weeks - 1) * 3) / CGFloat(weeks))
            HStack(alignment: .top, spacing: 3) {
                ForEach(0..<weeks, id: \.self) { w in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { d in
                            let date = cal.date(byAdding: .day, value: w * 7 + d, to: start) ?? start
                            let v = days[Self.key(date)] ?? 0
                            RoundedRectangle(cornerRadius: 3)
                                .fill(date > today ? Color.clear : (v <= 0 ? T.fn : T.greenInk.opacity(0.25 + 0.75 * min(1, sqrt(v / top)))))
                                .frame(width: size, height: size)
                        }
                    }
                }
            }
        }
        .frame(height: 7 * 18 + 6 * 3)
    }
    private static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - 我的進度 (the profile page, from the button at the top left of the main pages)

/// the top-left button of the main pages: 我的進度
struct ProfileButton: View {
    /// (the user's colour: whose progress is shown)
    @ObservedObject private var profiles = Profiles.shared
    var body: some View {
        Button { Router.shared.profileOpen = true } label: {
            // (the iPhone / iPad app on a Mac: its toolbar drew the circle grey; a picture of it keeps the colour)
            if ProcessInfo.processInfo.isiOSAppOnMac, let img = MacToolbarImage.of(ProfileCircle(profile: profiles.current, size: 26)) { img }
            else { ProfileCircle(profile: profiles.current, size: 26) }
        }.tip("我的進度")
        .buttonStyle(.plain)
        .accessibilityLabel(tr("我的進度"))
    }
}

/// 我的進度: everything about what you know and how you've been learning, in tiles (a grid on an iPad, one column on
/// a narrow phone)
struct ProfileView: View {
    @EnvironmentObject var store: Store
    /// (影片懂多少's language: the tile drawn again when it's changed)
    @AppStorage(VideoLangMenu.key) private var videoLang = ""
    @Environment(\.dismiss) private var dismiss
    /// 選擇 (the levels' tile): levels being picked, to mark their words 認識 all at once
    @State private var picking = false
    @State private var picked: Set<Int> = []
    @State private var confirming = false
    @State private var langSet = false
    @State private var doneNote: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                // (使用者: who's using the app; tap another to switch, + for a new one)
                ProfileSwitcher()
                    .padding(.horizontal)
                    .frame(maxWidth: 1100, alignment: .leading)
                    .frame(maxWidth: .infinity)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                    // (成就: the medals of the language shown)
                    card { AchievementsCard() }
                    // (程度: A1–C2, 華語 only: it needs the word lists and the course)
                    if store.lang == 1 { card { ProficiencyCard() } }
                    // (studying first, then the videos, the levels last)
                    tile(tr("近 30 天練習"), "graduationcap") { practiceTile }
                    tile(tr("複習"), "clock.arrow.circlepath") { reviewTile }
                    tile(tr("認識的詞"), "checkmark.seal") { wordsTile }
                    // (its icon, a button: each day's videos and how much of them you understood)
                    card {
                        HStack(spacing: 10) {
                            NavigationLink { VideoDaysView().environmentObject(store) } label: {
                                Image(systemName: "play.rectangle").font(.system(size: 17, weight: .semibold)).frame(width: 30, height: 30)
                            }.tip("每天的影片")
                            .softButton().buttonBorderShape(.circle)
                            .accessibilityLabel(tr("每天的影片"))
                            Text(tr("影片理解度")).ffFont(.headline).foregroundStyle(T.glyph)
                        }
                        VideoLangMenu().environmentObject(store)
                        videoTile
                    }
                    tile(tr("聽的時間"), "headphones") {
                        VideoLangMenu().environmentObject(store)
                        listenTile
                    }
                    if store.isZh || !store.freqTopics.isEmpty { tile(levelTitle, FrequencyRing.icon) { levelTile } }
                }
                .padding()
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            // (the videos and the time: the language open in the app, until another is chosen)
            .onAppear { if !langSet { langSet = true; videoLang = SafariKnownSync.langCodes[store.lang] } }
            .navigationTitle(tr("我的進度"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
    }

    private func tile<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        card {
            Group {
                if icon == FrequencyRing.icon {
                    Label { Text(title) } icon: { FrequencyRingView(size: 17, line: 3, fill: 0.7) }
                } else {
                    Label(title, systemImage: icon)
                }
            }
            .ffFont(.headline).foregroundStyle(T.glyph)
            content()
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
    }

    private func big(_ n: String, _ label: String, _ c: Color = T.btnInk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(c).monospacedDigit()
            Text(label).ffFont(.caption).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ── 認識的詞, by language ──
    private var wordsTile: some View {
        // (the character cards (漢字卡) count as words too, but a character only once: not when it's one of your
        // one-character words already; the same count as 學習進度's 全部認識的詞)
        let (known, unknown, chars, familiar) = Store.wordCounts(store.progress.status)
        return VStack(alignment: .leading, spacing: 10) {
            FitRow {
                big("\(known.reduce(0, +) - familiar.reduce(0, +))", trs("認識"))
                big("\(familiar.reduce(0, +))", trs("熟悉"), T.familiarInk)
                big("\(unknown.reduce(0, +))", trs("不熟"), T.unknownInk)
                big("\(store.progress.saved.values.filter { $0 > 0 }.count)", trs("收藏"), T.blueInk)
            }
            ForEach(Lang.names.indices, id: \.self) { l in
                if known[l] + unknown[l] > 0 {
                    // (every potion as long: the name and the % each in a column of its own width; under the
                    // potion, the words themselves)
                    let all = known[l] + unknown[l]
                    HStack(alignment: .top, spacing: 10) {
                        Text(trs(Lang.names[l])).ffFont(.subheadline, .semibold).frame(width: UILang.english ? 82 : 60, alignment: .leading)
                            .padding(.top, 7)
                        VStack(alignment: .leading, spacing: 0) {
                            SplitPotionBar(known: Double(known[l]) / Double(all), familiar: Double(familiar[l]) / Double(all), unknown: Double(unknown[l]) / Double(all),
                                           label: Lang.names[l], tint: levelColor(l + 1))
                            Text(chars[l] > 0 ? tr("認識 \(known[l] - familiar[l])・熟悉 \(familiar[l])（含漢字 \(chars[l])）・不熟 \(unknown[l])")
                                              : tr("認識 \(known[l] - familiar[l])・熟悉 \(familiar[l])・不熟 \(unknown[l])"))
                                .ffFont(.caption2).monospacedDigit().foregroundStyle(T.muted)
                        }
                        // (認識 and 熟悉 of the words you've met)
                        Text("\(Int((Double(known[l]) / Double(all) * 100).rounded()))%").ffFont(.subheadline, .semibold).monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                            .padding(.top, 7)
                    }
                }
            }
        }
    }

    // ── HSK / TOCFL (華語) or 常用詞 (台語): each level, and the level you're at ──
    private var levelTitle: String {
        store.lang == 1 || store.isEn ? tr("\(Lang.listNames[min(max(store.zhList, 0), Lang.listNames.count - 1)]) 等級") : (store.isZh ? tr("常用詞") : tr("常用字詞"))
    }

    private var levelTile: some View {
        let topics = store.isZh ? store.topics : store.freqTopics
        let all = store.allTopicProgress()
        let words = topics.filter { store.isZh ? $0.id < Lang.charTopicBase : $0.id < Lang.freqCharBase }
        let chars = topics.filter { store.isZh ? $0.id > Lang.charTopicBase : $0.id >= Lang.freqCharBase }
        // (the level you're at: the highest one whose words — and every one before it — you know 80% of)
        func reached(_ ts: [Topic]) -> String? {
            var last: String?
            for t in ts {
                let p = all[t.id] ?? MarkCount()
                guard p.total > 0, p.k >= 0.8 else { break }
                last = t.name
            }
            return last
        }
        // (the words of the levels picked that aren't 認識 yet)
        let toMark = picked.isEmpty ? [] : store.cards.filter { c in !WordMark.knows(store.progress.status[c.k]) && picked.contains { store.inTopic(c, $0) } }
        return VStack(alignment: .leading, spacing: 8) {
            FitRow(alignment: .top) {
                big(reached(words) ?? "—", trs("詞的等級"))
                if !chars.isEmpty { big(reached(chars) ?? "—", trs("字的等級"), T.blueInk) }
                // 選擇: pick levels (several), then mark all their words 認識
                Button(picking ? tr("取消") : tr("選擇")) {
                    picking.toggle(); picked = []; confirming = false; doneNote = nil
                }.tip("取消")
                .softButton()
            }
            ForEach(words + chars) { t in
                let p = all[t.id] ?? MarkCount()
                HStack(spacing: 10) {
                    if picking {
                        Image(systemName: picked.contains(t.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(picked.contains(t.id) ? levelColor(t.id) : T.muted)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(t.name).ffFont(.caption, .semibold)
                            Spacer()
                            Text("\(Int((p.k * 100).rounded()))%").ffFont(.caption).monospacedDigit().foregroundStyle(levelColor(t.id))
                        }
                        SplitPotionBar(known: p.k, familiar: p.f, unknown: p.u, label: t.name, tint: levelColor(t.id))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard picking else { return }
                    if picked.contains(t.id) { picked.remove(t.id) } else { picked.insert(t.id) }
                    confirming = false
                }
                .accessibilityAddTraits(picking ? .isButton : [])
            }
            if picking {
                if confirming {
                    // (asked here, on the page: the words of the levels picked, how many)
                    Text(tr("將 \(toMark.count) 個詞標為認識？")).ffFont(.subheadline).foregroundStyle(T.glyph)
                    FitRow {
                        Button(tr("取消")) { confirming = false }.tip("取消").softButton()
                        Button(tr("標為認識")) {
                            let n = toMark.count
                            store.markAll(toMark, known: true)
                            doneNote = tr("已標記 \(n) 個詞")
                            picking = false; picked = []; confirming = false
                        }.tip("標為認識")
                        .prominentButton(T.greenEdge)
                    }
                } else {
                    Button { confirming = true } label: {
                        Text(picked.isEmpty ? tr("選擇等級") : tr("標為認識（\(picked.count) 級・\(toMark.count) 詞）"))
                            .frame(maxWidth: .infinity, minHeight: 30)
                    }.tip("選擇等級")
                    .prominentButton(T.greenEdge)
                    .disabled(toMark.isEmpty)
                }
            }
            if let doneNote { Text(doneNote).ffFont(.caption).foregroundStyle(T.greenInk) }
            HelpNote(tr("等級：那一級（和前面每一級）的詞你認識八成以上。按「選擇」可以選幾個等級，把它們的詞一次標成認識。")).ffFont(.caption2).foregroundStyle(T.muted)
        }
    }

    // ── practice, the last 30 days ──
    private var days: [Date] {
        let cal = Calendar.current
        return (0..<30).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }
    }

    /// "12/16", and under the bars every seventh day's
    private static func short(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }
    private var weekLabels: [String] { days.enumerated().map { $0.offset % 7 == 2 ? Self.short($0.element) : "" } }
    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10); Text(t).ffFont(.caption).foregroundStyle(T.muted) }
    }

    private var practiceTile: some View {
        let per = days.map { d -> (right: Int, wrong: Int, learned: Int) in
            var r = 0, w = 0, l = 0
            for n in Lang.names {
                let v = store.progress.log[SRS.dayKey(n, d)] ?? []
                r += v.count > 0 ? v[0] : 0; w += v.count > 1 ? v[1] : 0; l += v.count > 2 ? v[2] : 0
            }
            return (r, w, l)
        }
        let right = per.reduce(0) { $0 + $1.right }, wrong = per.reduce(0) { $0 + $1.wrong }
        // (days in a row with practice, up to today)
        // (today without practice yet doesn't break it)
        var streak = 0
        for (i, p) in per.reversed().enumerated() {
            if p.right + p.wrong > 0 { streak += 1 } else if i > 0 { break }
        }
        return VStack(alignment: .leading, spacing: 10) {
            FitRow {
                big("\(right + wrong)", trs("題"))
                big(right + wrong > 0 ? "\(Int((100 * Double(right) / Double(right + wrong)).rounded()))%" : "—", trs("答對"), T.oliveInk)
                big("\(per.reduce(0) { $0 + $1.learned })", trs("學會"), T.blueInk)
                big("\(streak)", trs("連續天數"), T.pinkInk)
            }
            EqualBars(values: per.map { (Double($0.right), Double($0.wrong)) }, labels: weekLabels, scale: true, days: days.map(Self.short),
                      colors: (T.greenInk, T.rustInk), height: 80)
            FitRow(spacing: 14) { legend(T.greenInk, tr("答對")); legend(T.rustInk, tr("答錯")) }
        }
    }

    // ── listening: the radio and videos (with the add-on's subtitle panel) ──
    /// day → minutes of the radio, videos and music in a language
    private func byLanguage(_ code: String) -> [String: [Double]] {
        guard !code.isEmpty else { return [:] }
        let name = SafariKnownSync.langCodes.firstIndex(of: code).map { Lang.names[$0] } ?? "其他"
        var out: [String: [Double]] = [:]
        for (k, v) in store.progress.heard where k.hasPrefix(name + "|") {
            let p = k.split(separator: "|")
            guard p.count >= 2 else { continue }
            var m = out[String(p[1])] ?? [0, 0, 0]
            for i in 0..<min(3, v.count) { m[i] += v[i] }
            out[String(p[1])] = m
        }
        return out
    }

    private var listenTile: some View {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        // (one language: its own minutes, kept since 2.27; 全部: every minute)
        let own = byLanguage(videoLang)
        let all = videoLang.isEmpty ? store.progress.listen : own
        let per = days.map { all[f.string(from: $0)] ?? [0, 0] }
        let radio = per.reduce(0) { $0 + ($1.first ?? 0) }, video = per.reduce(0) { $0 + ($1.count > 1 ? $1[1] : 0) }
        let allTime = all.values.reduce(0) { $0 + $1.reduce(0, +) }
        return VStack(alignment: .leading, spacing: 10) {
            FitRow {
                big("\(Int(radio.rounded()))", trs("分鐘電台"))
                big("\(Int(video.rounded()))", trs("分鐘影片"), T.blueInk)
                big("\(Int((allTime / 60).rounded()))", trs("小時（全部）"), T.oliveInk)
            }
            EqualBars(values: per.map { ($0.first ?? 0, $0.count > 1 ? $0[1] : 0) }, labels: weekLabels, scale: true, days: days.map(Self.short),
                      colors: (T.blueInk, T.oliveInk), height: 80)
            FitRow(spacing: 14) { legend(T.blueInk, tr("分鐘電台")); legend(T.oliveInk, tr("分鐘影片")) }
        }
    }

    // ── videos: how much of each one's words you knew when you watched it (Safari 查詞's 懂 %), and of the words
    // you picked from it (影片詞組), how many you know now; oldest first ──
    private var videoTile: some View {
        var words: [String: [String]] = [:]
        for (wk, t) in store.progress.groupWords where t > 0 {
            guard let r = wk.range(of: "\u{1}") else { continue }
            words[String(wk[..<r.lowerBound]), default: []].append(String(wk[r.upperBound...]))
        }
        let seen = store.progress.seen.filter { $0.value.count >= 2 }
        var ids = Set(seen.keys)
        for (id, t) in store.progress.groupTime where t > 0 && !(words[id] ?? []).isEmpty { ids.insert(id) }
        // (only the language chosen, if one is)
        if !videoLang.isEmpty { ids = ids.filter { store.seenLang($0) == videoLang } }
        let rows = ids.map { id -> (name: String, pct: Double?, k: Int, n: Int, date: Date) in
            let ws = words[id] ?? []
            let k = ws.filter { WordMark.knows(store.progress.status[$0]) }.count
            let t = seen[id]?[1] ?? abs(store.progress.groupTime[id] ?? 0)
            // (懂 0 %: the add-on read the subtitles before it had your words, or found none it knew: not counted)
            return (store.groupName(id), seen[id].flatMap { $0[0] > 0 ? $0[0] / 100 : nil }, k, ws.count, Date(timeIntervalSince1970: t))
        }.filter { $0.pct != nil || $0.n > 0 }.sorted { $0.date < $1.date }
        return VStack(alignment: .leading, spacing: 8) {
            if rows.isEmpty {
                Text(tr("還沒有影片紀錄")).ffFont(.footnote).foregroundStyle(T.muted)
            } else {
                // (each video a bar: how much of it you understood; one with only picked words: how many of those you know, paler)
                let last = Array(rows.suffix(40))
                VideoBars(values: last.map { r in (r.pct ?? Double(r.k) / Double(max(1, r.n)), r.pct == nil, r.name) })
            }
        }
    }

    // ── spaced review ──
    private var reviewTile: some View {
        let srs = store.progress.srs.values.filter { $0.count >= 2 }
        let mature = srs.filter { $0[1] >= SRS.matureDays }.count
        let due = store.allDueCards.count
        return FitRow {
            big("\(srs.count)", trs("複習中"))
            big("\(mature)", trs("記熟了"), T.oliveInk)
            big("\(due)", trs("要複習"), T.pinkInk)
        }
    }
}


/// 影片懂多少's bars: each video how much of it you understood, with lines at 25 / 50 / 75 / 100 % and a dashed one at
/// the average; the pointer over a bar (or a tap) shows its %
struct VideoBars: View {
    /// how much (0–1), whether only picked words count (paler), the video's name
    let values: [(Double, Bool, String)]
    @State private var on: Int?
    private let h: CGFloat = 110

    var body: some View {
        let avg = values.isEmpty ? 0 : values.map(\.0).reduce(0, +) / Double(values.count)
        HStack(alignment: .bottom, spacing: 6) {
            // (the scale)
            ZStack(alignment: .topTrailing) {
                ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { v in
                    Text("\(Int(v * 100))%").font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(T.muted)
                        .offset(y: h * (1 - v) - 6)
                }
            }
            .frame(width: 30, height: h, alignment: .topTrailing)
            ZStack(alignment: .bottomLeading) {
                // (lines at each quarter)
                ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { v in
                    Rectangle().fill(T.muted.opacity(0.22)).frame(height: 1).offset(y: -h * v)
                }
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(values.indices, id: \.self) { i in
                        let v = values[i].0
                        RoundedRectangle(cornerRadius: 2).fill(levelColor(Int(v * 7) + 1)).opacity(values[i].1 ? 0.45 : 1)
                            .brightness(on == i ? 0.15 : 0)
                            .frame(maxWidth: .infinity).frame(height: max(3, h * v))
                            .overlay(alignment: .top) {
                                if on == i {
                                    Text("\(Int((v * 100).rounded()))%")
                                        .font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(T.glyph)
                                        .padding(.horizontal, 5).padding(.vertical, 2)
                                        .background(Capsule().fill(T.fn))
                                        .overlay(Capsule().stroke(T.fnEdge, lineWidth: 1))
                                        .fixedSize()
                                        .offset(y: -22)
                                }
                            }
                            .contentShape(Rectangle().inset(by: -2))
                            .onHover { inside in if inside { on = i } else if on == i { on = nil } }
                            .onTapGesture { on = on == i ? nil : i }
                            .accessibilityLabel(values[i].2)
                            .accessibilityValue("\(Int((v * 100).rounded()))%")
                            .zIndex(on == i ? 1 : 0)
                    }
                }
                .frame(height: h, alignment: .bottom)
                // (the average: dashed, with its %)
                if !values.isEmpty {
                    ZStack(alignment: .trailing) {
                        Rectangle().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(T.btnInk.opacity(0.9)).frame(height: 1.5)
                        Text(trs("平均") + " \(Int((avg * 100).rounded()))%")
                            .font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(T.btnInk)
                            .padding(.horizontal, 4).background(Capsule().fill(T.fn.opacity(0.9)))
                            .offset(y: -10)
                    }
                    .offset(y: -h * avg)
                    .allowsHitTesting(false)
                }
            }
            .frame(height: h, alignment: .bottom)
        }
        .padding(.top, 18)
    }
}


/// 影片懂多少, by day: each day you watched videos with Safari 查詞's subtitle panel, how much of them you understood
/// (the average of their 懂 %); tapped, its videos: their names, 懂 %, and their addresses (when 顯示影片的連結 is on).
/// A video is on the day it was last watched.
struct VideoDaysView: View {
    @EnvironmentObject var store: Store
    @AppStorage("videoDaysLinks") private var links = false
    @AppStorage(VideoLangMenu.key) private var lang = ""
    @State private var open: Set<Date> = []
    @ObservedObject private var vw = VideoWords.shared
    @State private var askClear = false

    private struct Video: Identifiable { let id: String; let name: String; let url: URL?; let pct: Double; let date: Date }

    private var days: [(day: Date, videos: [Video], avg: Double)] {
        let cal = Calendar.current
        let vs = store.progress.seen.compactMap { id, v -> Video? in
            // (懂 0 %: read before the add-on had your words, or none it knew: not counted)
            guard v.count >= 2, v[0] > 0 || !(vw.lists[id] ?? []).isEmpty else { return nil }
            if !lang.isEmpty, store.seenLang(id) != lang { return nil }
            return Video(id: id, name: store.groupName(id), url: store.groupURL(id), pct: v[0] / 100,
                         date: Date(timeIntervalSince1970: v[1]))
        }
        return Dictionary(grouping: vs) { cal.startOfDay(for: $0.date) }
            .map { d, l in (d, l.sorted { $0.date > $1.date }, {
                // (subtitles in another language than the video's: its words are here, but no 懂 %)
                let ps = l.map(\.pct).filter { $0 > 0 }
                return ps.isEmpty ? 0 : ps.reduce(0, +) / Double(ps.count)
            }()) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        let ds = days
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VideoLangMenu().environmentObject(store)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.6)))
                Toggle(tr("顯示影片連結"), isOn: $links).tip("顯示影片連結")
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.6)))
                // (the videos' word lists: kept apart from your progress; cleared, the words stay as they are)
                let total = vw.total
                if total > 0 {
                    FitRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("影片詞清單：\(total) 個詞")).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                        }
                        Spacer()
                        Button(role: .destructive) { askClear = true } label: { Label(tr("清掉"), systemImage: "trash") }.tip("清掉")
                            .softButton()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.6)))
                }
                if ds.isEmpty {
                    Text(tr("還沒有影片紀錄"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                }
                ForEach(ds, id: \.day) { d in dayCard(d.day, d.videos, d.avg) }
                HelpNote(tr("懂 = 看的時候字幕裡的詞你認識多少。一個影片算在最後看它的那一天。"))
                    .ffFont(.caption2).foregroundStyle(T.muted)
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("每天的影片"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { vw.load() }
        .confirmationDialog(tr("清除所有影片詞清單？"), isPresented: $askClear, titleVisibility: .visible) {
            Button(tr("清掉"), role: .destructive) { withAnimation { vw.clearAll() } }
        } message: {
            Text(tr("不影響認識與不熟"))
        }
    }

    private func dayCard(_ day: Date, _ vs: [Video], _ avg: Double) -> some View {
        let isOpen = open.contains(day)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { if isOpen { open.remove(day) } else { open.insert(day) } }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(day.formatted(date: .complete, time: .omitted)).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                        Text(tr("\(vs.count) 個影片")).ffFont(.caption).foregroundStyle(T.muted)
                    }
                    Spacer()
                    if avg > 0 { Text("\(Int((avg * 100).rounded()))%").ffFont(.title3, .bold, mono: true).foregroundStyle(T.blueInk) }
                    Image(systemName: "chevron.down").ffFont(.caption).foregroundStyle(T.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .contentShape(Rectangle())
            }.tip("{0} 個影片")
            .buttonStyle(.fangPlain)
            bar(avg)
            if isOpen {
                ForEach(vs) { v in
                    FitRow(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(v.name).ffFont(.footnote).foregroundStyle(T.glyph).lineLimit(2)
                            if v.pct > 0 { bar(v.pct).frame(maxWidth: 220) }
                        }
                        Spacer(minLength: 6)
                        if v.pct > 0 { Text(trs("懂") + " \(Int((v.pct * 100).rounded()))%").ffFont(.caption, .semibold).monospacedDigit().foregroundStyle(T.blueInk) }
                        // (its language, put right here when it was taken for another)
                        Menu {
                            ForEach(Store.seenLangNames, id: \.0) { l in Button(trs(l.1)) { store.setSeenLang(v.id, l.0) } }
                        } label: {
                            Text(store.seenLang(v.id).flatMap { c in Store.seenLangNames.first { $0.0 == c }?.1 }.map { trs($0) } ?? tr("語言")).ffFont(.caption, .semibold)
                        }.tip("#影片的語言")
                        .softButton()
                        // (its words you didn't know, if they were sent)
                        // (always there: with none sent, the words picked from it, or how to get them)
                        let n = VideoWords.words(v.id, store).filter { !WordMark.knows(store.progress.status[$0[0]]) }.count
                        NavigationLink { VideoWordsView(id: v.id, name: v.name).environmentObject(store) } label: {
                            Label(n > 0 ? tr("生詞 \(n)") : tr("生詞"), systemImage: "list.bullet").ffFont(.caption, .semibold)
                        }.tip("詞 {0}")
                        .softButton()
                        if links, let u = v.url {
                            Link(destination: u) {
                                Image(systemName: "arrow.up.right.square").ffFont(.body)
                            }
                            .foregroundStyle(T.linkInk)
                            .accessibilityLabel(tr("打開影片"))
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.fnEdge, lineWidth: 1))
    }

    private func bar(_ f: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(T.muted.opacity(0.2))
                Capsule().fill(T.blueInk.opacity(0.8)).frame(width: g.size.width * min(1, max(0, f)))
            }
        }
        .frame(height: 5)
    }
}

/// 影片懂多少: which language's videos (全部, or one of those your videos are in); kept, the same in the tile and the days
struct VideoLangMenu: View {
    static let key = "videoLang"
    @EnvironmentObject var store: Store
    @AppStorage(VideoLangMenu.key) private var lang = ""

    var body: some View {
        let present = Set(store.progress.seen.keys.compactMap { store.seenLang($0) })
        let langs = Store.seenLangNames.filter { present.contains($0.0) || $0.0 == lang }
        HStack {
            Text(tr("語言")).ffFont(.subheadline).foregroundStyle(T.glyph)
            Spacer()
            Picker(tr("語言"), selection: $lang) {
                Text(tr("全部")).tag("")
                ForEach(langs, id: \.0) { l in Text(trs(l.1)).tag(l.0) }
            }.tip("語言")
            .pickerStyle(.menu)
            .tint(T.blueInk)
        }
    }
}
