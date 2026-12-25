import SwiftUI

// MARK: - 不熟's top: how the practising is going (today, the week, where the words are), 本週學習, and the ways to
// practise, in the app's bright colours

/// the numbers 練習統計 and 不熟's card share
@MainActor
enum PracticeNumbers {
    struct Counts { var unknown = 0, learning = 0, young = 0, mature = 0, due = 0, swiped = 0 }

    static func counts(_ store: Store) -> Counts {
        var c = Counts()
        let now = Date().timeIntervalSince1970
        let p = store.progress
        for (k, st) in p.status where Lang.kind(k) == store.lang {
            if st == 2 { if (p.streak[k] ?? 0) > 0 { c.learning += 1 } else { c.unknown += 1 } }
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
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        return trs(names[(Calendar.current.component(.weekday, from: d) - 1) % 7])
    }
}

/// bars of the same width each, side by side; a: the bottom part, b: on top of it. The labels under them are drawn
/// over the row, so a long one ("12/27") doesn't make its bar wider
struct EqualBars: View {
    let values: [(Double, Double)]
    let labels: [String]
    var numbers = false
    var colors: (Color, Color) = (T.greenInk, T.rustInk)
    var height: CGFloat = 110

    var body: some View {
        let top = max(1, values.map { $0.0 + $0.1 }.max() ?? 1)
        let gap: CGFloat = values.count > 10 ? 3 : 8
        GeometryReader { g in
            let n = CGFloat(max(1, values.count))
            let w = max(2, (g.size.width - gap * (n - 1)) / n)
            let barTop: CGFloat = numbers ? 16 : 0
            ZStack(alignment: .topLeading) {
                ForEach(values.indices, id: \.self) { i in
                    let v = values[i]
                    let hb = height * v.1 / top
                    let ha = max(v.0 > 0 ? 3 : 0, height * v.0 / top)
                    let x = CGFloat(i) * (w + gap)
                    VStack(spacing: 0) {
                        if hb > 0 { bar(colors.1).frame(height: hb) }
                        if ha > 0 { bar(colors.0).frame(height: ha) }
                    }
                    .frame(width: w)
                    .clipShape(RoundedRectangle(cornerRadius: min(5, w / 2), style: .continuous))
                    .shadow(color: colors.0.opacity(v.0 > 0 ? 0.35 : 0), radius: 4)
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
        }
        .frame(height: height + (numbers ? 16 : 0) + 20)
    }

    private func bar(_ c: Color) -> some View {
        Rectangle().fill(LinearGradient(colors: [c.opacity(0.95), c.opacity(0.65)], startPoint: .top, endPoint: .bottom))
    }
}

/// a number that shines, with what it is under it
private struct GlowNumber: View {
    let value: String
    let title: String
    let icon: String
    let ink: Color
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 13, weight: .bold))
                Text(value).ffFont(.title2, .bold, mono: true)
            }
            .foregroundStyle(ink)
            .shadow(color: ink.opacity(0.55), radius: 8)
            Text(title).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ink.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.35), lineWidth: 1))
    }
}

/// a card of the page: soft, with a faintly shining rim
struct ShineCard<C: View>: View {
    var glow: Color = T.btnInk
    @ViewBuilder let content: () -> C
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(T.fn.opacity(0.62)))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(
                    LinearGradient(colors: [glow.opacity(0.7), glow.opacity(0.12), glow.opacity(0.45)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            )
            .shadow(color: glow.opacity(0.18), radius: 14, y: 4)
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
        ShineCard(glow: T.btnInk) {
            HStack {
                Text(tr("今天")).ffFont(.headline).foregroundStyle(T.glyph)
                Spacer()
                Button(action: openStats) {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 15, weight: .semibold)).frame(width: 28, height: 28)
                }
                .softButton().buttonBorderShape(.circle)
                .accessibilityLabel(tr("練習統計"))
            }
            HStack(spacing: 10) {
                GlowNumber(value: "\(answered)", title: trs("答題"), icon: "checkmark.circle.fill", ink: T.blueInk)
                GlowNumber(value: answered > 0 ? "\(Int((Double(today.right) / Double(answered) * 100).rounded()))%" : "–",
                           title: trs("答對率"), icon: "target", ink: T.greenInk)
                GlowNumber(value: "\(streak)", title: trs("連續天數"), icon: "flame.fill", ink: T.pinkInk)
            }
            // the last 7 days' answers
            EqualBars(values: week.map { (Double($0.right), Double($0.wrong)) },
                      labels: (0..<7).map { PracticeNumbers.weekday($0 - 6) }, height: 56)
            // where the words are
            WordSpread(counts: c)
            // 要複習
            if due > 0 {
                Menu {
                    Button { review(false) } label: { Label(tr("一般練習"), systemImage: "graduationcap") }
                    Button { review(true) } label: { Label(tr("手寫練習"), systemImage: "pencil.and.scribble") }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text(tr("要複習"))
                        Text("\(due)").ffFont(.headline, .bold, mono: true)
                    }
                    .ffFont(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .prominentButton()
                .buttonBorderShape(.capsule)
                .accessibilityLabel(tr("練習要複習的詞"))
            }
        }
    }
}

/// where the words are: one bar in the five colours, the counts under it
private struct WordSpread: View {
    let counts: PracticeNumbers.Counts
    var body: some View {
        let parts: [(String, Int, Color)] = [
            (trs("不熟"), counts.unknown, T.rustInk),
            (trs("學習中"), counts.learning, T.oliveInk),
            (trs("複習中"), counts.young, T.blueInk),
            (trs("記熟了"), counts.mature, T.greenInk),
            (trs("滑過去的熟悉"), counts.swiped, T.purpleInk),
        ]
        let total = max(1, parts.reduce(0) { $0 + $1.1 })
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(parts.indices.filter { parts[$0].1 > 0 }, id: \.self) { i in
                        Capsule()
                            .fill(LinearGradient(colors: [parts[i].2, parts[i].2.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                            .frame(width: max(6, (g.size.width - 8) * CGFloat(parts[i].1) / CGFloat(total)))
                            .shadow(color: parts[i].2.opacity(0.45), radius: 4)
                    }
                }
            }
            .frame(height: 12)
            FlowLayout(spacing: 12) {
                ForEach(parts.indices, id: \.self) { i in
                    HStack(spacing: 5) {
                        Circle().fill(parts[i].2).frame(width: 8, height: 8).shadow(color: parts[i].2.opacity(0.6), radius: 3)
                        Text(parts[i].0).ffFont(.caption).foregroundStyle(T.muted)
                        Text("\(parts[i].1)").ffFont(.caption, .bold, mono: true).foregroundStyle(parts[i].2)
                    }
                }
            }
        }
    }
}

/// a way to practise: its icon shining in its own colour over the name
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
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(enabled ? ink : T.muted)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill((enabled ? ink : T.muted).opacity(0.16)))
                    .overlay(Circle().stroke((enabled ? ink : T.muted).opacity(0.4), lineWidth: 1))
                    .shadow(color: enabled ? ink.opacity(0.5) : .clear, radius: 8)
                Text(title).ffFont(.subheadline, .semibold).foregroundStyle(enabled ? T.glyph : T.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .contentShape(Rectangle())
        }
        .softButton()
        .buttonBorderShape(.roundedRectangle(radius: 22))
        .disabled(!enabled)
    }
}

/// a small round button with its name under it (本週學習's)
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
                    .foregroundStyle(enabled ? ink : T.muted)
                    .frame(width: 34, height: 34)
            }
            .softButton()
            .buttonBorderShape(.circle)
            .disabled(!enabled)
            .accessibilityLabel(title)
            Text(title).ffFont(.caption2).foregroundStyle(enabled ? T.glyph : T.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}
