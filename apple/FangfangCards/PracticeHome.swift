import SwiftUI

// MARK: - 不熟's top: how the practising is going (today, the week, where the words are), 今天要學的詞, and the ways to
// practise, in the app's bright colours

/// the numbers 練習統計 and 不熟's card share
@MainActor
enum PracticeNumbers {
    struct Counts { var unknown = 0, learning = 0, young = 0, mature = 0, due = 0, swiped = 0, familiar = 0 }

    static func counts(_ store: Store) -> Counts {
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

    /// right / wrong / learned on each of the last `n` days (oldest first)
    static func lastDays(_ store: Store, _ n: Int) -> [(right: Int, wrong: Int, learned: Int)] {
        let cal = Calendar.current
        let name = Lang.names[store.lang]
        return (0..<n).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            let l = store.progress.log[SRS.dayKey(name, d)] ?? []
            return (l.count > 0 ? l[0] : 0, l.count > 1 ? l[1] : 0, l.count > 2 ? l[2] : 0)
        }
    }

    static func dayString(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// how much was done each day ("2026-11-14" → a number): answers + minutes listened + words (all languages)
    static func activity(_ store: Store) -> [String: Double] {
        let p = store.progress
        var a: [String: Double] = [:]
        for (k, v) in p.log {
            guard let day = k.split(separator: "|").last else { continue }
            a[String(day), default: 0] += Double((v.first ?? 0) + (v.count > 1 ? v[1] : 0))
        }
        for (d, v) in p.listen { a[d, default: 0] += v.reduce(0, +) }
        for t in p.added.values { a[dayString(Date(timeIntervalSince1970: t)), default: 0] += 1 }
        for t in p.saved.values where t > 0 { a[dayString(Date(timeIntervalSince1970: t)), default: 0] += 1 }
        return a
    }

    /// the days in a row something was done, up to today (today not yet: from yesterday)
    static func streak(_ store: Store) -> Int {
        let a = activity(store)
        let cal = Calendar.current
        var d = Date()
        if (a[dayString(d)] ?? 0) <= 0 { d = cal.date(byAdding: .day, value: -1, to: d) ?? d }
        var n = 0
        while (a[dayString(d)] ?? 0) > 0 && n < 3650 {
            n += 1
            d = cal.date(byAdding: .day, value: -1, to: d) ?? d
        }
        return n
    }

    /// "一", "二"… the weekday's short name, `offset` days from today
    static func weekday(_ offset: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        // (not through the table of English texts: a single 日 there is "Japanese")
        let names = UILang.english ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"] : ["日", "一", "二", "三", "四", "五", "六"]
        return names[(Calendar.current.component(.weekday, from: d) - 1) % 7]
    }
}

/// bars of the same width each, side by side; a: the bottom part, b: on top of it. The labels under them are drawn
/// over the row, so a long one ("12/27") doesn't make its bar wider
/// (scale: numbers at the left with a line across at each; days: each bar's own day, then a tap on a bar (or the pointer
/// over it) tells the day and its numbers over the bars)
struct EqualBars: View {
    let values: [(Double, Double)]
    let labels: [String]
    var numbers = false
    var scale = false
    var days: [String] = []
    @State var on: Int? = nil
    var colors: (Color, Color) = (T.greenInk, T.rustInk)
    var height: CGFloat = 110

    var body: some View {
        let most = max(1, values.map { $0.0 + $0.1 }.max() ?? 1)
        // (a round number at the top, and a line at each step to it)
        let step = Self.step(most)
        let top = scale ? (most / step).rounded(.up) * step : most
        let gap: CGFloat = values.count > 10 ? 3 : 8
        let head: CGFloat = numbers ? 16 : scale ? 24 : 0
        let left: CGFloat = scale ? CGFloat(Self.short(top).count) * 7 + 8 : 0
        GeometryReader { g in
            let n = CGFloat(max(1, values.count))
            let w = max(2, (g.size.width - left - gap * (n - 1)) / n)
            let barTop: CGFloat = head
            ZStack(alignment: .topLeading) {
                if scale {
                    ForEach(0...Int((top / step).rounded()), id: \.self) { i in
                        let y: CGFloat = barTop + height * CGFloat(1 - Double(i) * step / top)
                        Rectangle().fill(T.muted.opacity(i == 0 ? 0.45 : 0.2)).frame(width: max(0, g.size.width - left), height: 1)
                            .offset(x: left, y: y - 0.5)
                        Text(Self.short(Double(i) * step)).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(T.muted)
                            .frame(width: left - 6, alignment: .trailing)
                            .offset(y: y - 6)
                    }
                    if let i = on, values.indices.contains(i) { told(i, g.size.width, left + CGFloat(i) * (w + gap) + w / 2) }
                }
                ForEach(values.indices, id: \.self) { i in
                    let v = values[i]
                    let hb = height * v.1 / top
                    let ha = max(v.0 > 0 ? 3 : 0, height * v.0 / top)
                    let x = left + CGFloat(i) * (w + gap)
                    VStack(spacing: 0) {
                        if hb > 0 { bar(colors.1).frame(height: hb) }
                        if ha > 0 { bar(colors.0).frame(height: ha) }
                    }
                    .frame(width: w)
                    .clipShape(RoundedRectangle(cornerRadius: min(5, w / 2), style: .continuous))
                    .opacity(on == nil || on == i ? 1 : 0.45)
                    .frame(width: w, height: height, alignment: .bottom)
                    .offset(x: x, y: barTop)
                    if numbers && v.0 + v.1 > 0 {
                        Text("\(Int(v.0 + v.1))").ffFont(.caption2, .semibold, mono: true).foregroundStyle(T.muted)
                            .fixedSize()
                            .position(x: x + w / 2, y: barTop + height - ha - hb - 8)
                    }
                    if i < labels.count, !labels[i].isEmpty {
                        Text(labels[i]).ffFont(.caption2).foregroundStyle(T.muted)
                            .fixedSize()
                            .position(x: x + w / 2, y: barTop + height + 10)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { t in
                let i = Int((t.location.x - left + gap / 2) / (w + gap))
                on = t.location.x < left || !values.indices.contains(i) || on == i ? nil : i
            }, including: days.isEmpty ? .none : .all)
            .onContinuousHover { h in
                guard !days.isEmpty else { return }
                if case .active(let at) = h {
                    let i = Int((at.x - left + gap / 2) / (w + gap))
                    on = at.x >= left && values.indices.contains(i) ? i : nil
                } else { on = nil }
            }
        }
        .frame(height: height + head + 20)
    }

    /// the bar chosen: its day and numbers, over it (kept inside the chart)
    private func told(_ i: Int, _ width: CGFloat, _ x: CGFloat) -> some View {
        HStack(spacing: 6) {
            if i < days.count { Text(days[i]).foregroundStyle(T.glyph) }
            Text(Self.short(values[i].0)).foregroundStyle(colors.0)
            Text(Self.short(values[i].1)).foregroundStyle(colors.1)
        }
        .font(.system(size: 12, weight: .bold)).monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(Capsule().fill(T.fn))
        .overlay(Capsule().stroke(T.fnEdge, lineWidth: 1))
        .fixedSize()
        .position(x: min(max(x, 60), max(60, width - 60)), y: 8)
        .allowsHitTesting(false)
    }

    /// 1, 2 or 5 (times ten…), so there are two to five lines
    static func step(_ most: Double) -> Double {
        var s = 1.0
        while true {
            for k in [1.0, 2, 5] where most / (s * k) <= 4 { return s * k }
            s *= 10
        }
    }
    static func short(_ v: Double) -> String { Int(v.rounded()).formatted() }

    private func bar(_ c: Color) -> some View {
        Rectangle().fill(c)
    }
}

/// a number with what it is under it, in the app's own small panel (the theme's fill and edge)
private struct GlowNumber: View {
    let value: String
    let title: String
    let icon: String
    let ink: Color
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(T.btnInk)
                Text(value).ffFont(.title2, .bold, mono: true).foregroundStyle(T.glyph)
            }
            Text(title).ffFont(.caption).foregroundStyle(T.muted).buttonName()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.8)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1.5))
    }
}

/// a card of the page, as the app's other panels: the theme's fill and edge (the edge given: one that's asked for)
struct ShineCard<C: View>: View {
    var edge: Color = T.fnEdge
    @ViewBuilder let content: () -> C
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(edge, lineWidth: 1.5))
    }
}

/// 不熟's first card: today, the days in a row, the last 7 days, where the words are; 要複習 and the whole 練習統計
struct PracticeStatsCard: View {
    @EnvironmentObject var store: Store
    let due: Int
    let openStats: () -> Void
    /// 要複習: practise the words due (false: 一般練習, true: 手寫練習)
    let review: (Bool) -> Void

    var body: some View {
        let c = PracticeNumbers.counts(store)
        let week = PracticeNumbers.lastDays(store, 7)
        let today = week.last ?? (0, 0, 0)
        let answered = today.right + today.wrong
        let streak = PracticeNumbers.streak(store)
        ShineCard {
            HStack {
                Text(tr("今天")).ffFont(.headline).foregroundStyle(T.glyph)
                Spacer()
                Button(action: openStats) {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 15, weight: .semibold)).frame(width: 28, height: 28)
                }.tip("練習統計")
                .softButton().buttonBorderShape(.circle)
                .accessibilityLabel(tr("練習統計"))
            }
            FitRow(spacing: 10) {
                GlowNumber(value: "\(answered)", title: trs("答題"), icon: "checkmark.circle.fill", ink: T.blueInk)
                GlowNumber(value: answered > 0 ? "\(Int((Double(today.right) / Double(answered) * 100).rounded()))%" : "–",
                           title: trs("答對率"), icon: "target", ink: T.greenInk)
                GlowNumber(value: "\(streak)", title: trs("連續天數"), icon: "flame.fill", ink: T.pinkInk)
            }
            // the last 7 days' answers
            EqualBars(values: week.map { (Double($0.right), Double($0.wrong)) },
                      labels: (0..<7).map { PracticeNumbers.weekday($0 - 6) }, numbers: true, height: 56)
            // where the words are
            WordSpread(counts: c)
            // 要複習
            if due > 0 {
                Menu {
                    Button { review(false) } label: { Label(tr("一般練習"), systemImage: "graduationcap") }
                    Button { review(true) } label: { Label(store.lang == 5 ? tr("拼寫") : tr("手寫練習"), systemImage: store.lang == 5 ? "keyboard" : "pencil.and.scribble") }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text(tr("要複習"))
                        Text("\(due)").ffFont(.headline, .bold, mono: true)
                    }
                    .ffFont(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
                }.tip("開始複習")
                .prominentButton()
                .buttonBorderShape(.capsule)
                .accessibilityLabel(tr("開始複習"))
            }
        }
    }
}

/// where the words are: one bar in their colours, the counts under it
private struct WordSpread: View {
    let counts: PracticeNumbers.Counts

    /// each part's width: a small one at least 6, the others sharing what's left, so together they're never wider
    /// than the bar
    static func widths(_ n: [Int], in width: CGFloat) -> [CGFloat] {
        var small: Set<Int> = []
        while true {
            let left = max(0, width - 6 * CGFloat(small.count))
            let total = CGFloat(max(1, n.indices.filter { !small.contains($0) }.reduce(0) { $0 + n[$1] }))
            let more = n.indices.filter { !small.contains($0) && left * CGFloat(n[$0]) / total < 6 }
            if more.isEmpty { return n.indices.map { small.contains($0) ? 6 : left * CGFloat(n[$0]) / total } }
            small.formUnion(more)
        }
    }

    var body: some View {
        let parts: [(String, Int, Color)] = [
            (trs("不熟"), counts.unknown, T.rustInk),
            (trs("學習中"), counts.learning, T.pinkInk),
            (trs("熟悉"), counts.familiar, T.familiarInk),
            (trs("複習中"), counts.young, T.blueInk),
            (trs("記熟了"), counts.mature, T.greenInk),
            (trs("直接滑過去的"), counts.swiped, T.purpleInk),
        ]
        let shown = parts.filter { $0.1 > 0 }
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                let widths = Self.widths(shown.map { $0.1 }, in: g.size.width - 2 * CGFloat(max(0, shown.count - 1)))
                HStack(spacing: 2) {
                    ForEach(shown.indices, id: \.self) { i in
                        Capsule().fill(shown[i].2).frame(width: widths[i])
                    }
                }
            }
            .frame(height: 12)
            FlowLayout(spacing: 12) {
                ForEach(parts.indices, id: \.self) { i in
                    HStack(spacing: 5) {
                        Circle().fill(parts[i].2).frame(width: 8, height: 8)
                        Text(parts[i].0).ffFont(.caption).foregroundStyle(T.muted)
                        Text("\(parts[i].1)").ffFont(.caption, .bold, mono: true).foregroundStyle(parts[i].2)
                    }
                }
            }
        }
    }
}

/// a way to practise: its icon in the app's button colour over the name (ink: not used, the tiles all one colour as
/// the app's other buttons)
struct ShineTile: View {
    let title: String
    let icon: String
    let ink: Color
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(enabled ? T.btnInk : T.muted)
                    .frame(width: 44, height: 36)
                Text(title).ffFont(.subheadline, .semibold).foregroundStyle(enabled ? T.glyph : T.muted)
                    .buttonName(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .contentShape(Rectangle())
        }.tip(title)
        .softButton()
        .buttonBorderShape(.roundedRectangle(radius: 22))
        .disabled(!enabled)
    }
}

/// a small round button with its name under it (今天要學的詞's)
struct RoundAction: View {
    let title: String
    let icon: String
    let ink: Color
    var enabled = true
    let action: () -> Void
    var body: some View {
        VStack(spacing: 5) {
            Button(action: action) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(enabled ? T.btnInk : T.muted)
                    .frame(width: 34, height: 34)
            }.tip(title)
            .softButton()
            .buttonBorderShape(.circle)
            .disabled(!enabled)
            .accessibilityLabel(title)
            Text(title).ffFont(.caption2).foregroundStyle(enabled ? T.glyph : T.muted).buttonName(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}
