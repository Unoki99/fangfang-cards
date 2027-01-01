import SwiftUI

// MARK: - 成就 (in 我的進度): medals for what you've done, each language its own
//
// Every achievement has eight steps: 銅, 銀, 金, 白金, 粉晶, 祖母綠, 紅寶石 and 鑽石. How far it is comes from your progress
// (nothing of its own is counted), so what you did before there were achievements counts too, and every device shows
// the same. The furthest each one has been is kept (achieveBest), so a word moved back to 不熟 takes no medal away.

enum MedalTier: Int, CaseIterable {
    case none = 0, bronze, silver, gold, platinum, roseQuartz, emerald, ruby, diamond

    static let real = allCases.filter { $0 != .none }
    var name: String {
        switch self {
        case .none: return trs("未取得")
        case .bronze: return trs("銅牌")
        case .silver: return trs("銀牌")
        case .gold: return trs("金牌")
        case .platinum: return trs("白金")
        case .roseQuartz: return trs("粉晶")
        case .emerald: return trs("祖母綠")
        case .ruby: return trs("紅寶石")
        case .diamond: return trs("鑽石")
        }
    }
    /// dark, middle, light
    var shades: (Color, Color, Color) {
        func c(_ a: UInt32, _ b: UInt32, _ d: UInt32) -> (Color, Color, Color) { (Color(hex: a), Color(hex: b), Color(hex: d)) }
        switch self {
        case .none: return c(0x3c3c40, 0x55555a, 0x707076)
        case .bronze: return c(0x7a4420, 0xc27a3f, 0xffc794)
        case .silver: return c(0x747b87, 0xb9c0cc, 0xffffff)
        case .gold: return c(0xa86a08, 0xf2b61e, 0xfff0a0)
        case .platinum: return c(0x5f8291, 0xa9cbd6, 0xf2feff)
        case .roseQuartz: return c(0xd06a92, 0xf7a8c4, 0xffe6ef)
        case .emerald: return c(0x05694a, 0x1fb980, 0xa9ffd8)
        case .ruby: return c(0x86061f, 0xe0203f, 0xff9aa6)
        case .diamond: return c(0x7fb6e8, 0xc9e8ff, 0xffffff)
        }
    }
    var ink: Color { self == .none ? T.muted : AppTheme.paper ? shades.0 : (self == .bronze ? shades.2 : shades.1) }
    var next: MedalTier? { MedalTier(rawValue: rawValue + 1) }
}

/// one achievement of the language shown, with how far it is
struct Achievement: Identifiable {
    enum Group: Int, CaseIterable {
        case words, practice, finding, media, making
        var title: String { [trs("詞彙"), trs("練習"), trs("找新詞"), trs("影音"), trs("筆記與語法")][rawValue] }
    }
    let id: String
    let group: Group
    let name: String
    /// what is counted
    let what: String
    let icon: String
    /// what each step takes
    let steps: [Int]
    var value: Int

    var tier: MedalTier { MedalTier(rawValue: steps.filter { value >= $0 }.count) ?? .diamond }
    /// the step being worked on (nil: 鑽石 already)
    var goal: Int? { steps.first { value < $0 } }
    /// how far from the last step to the next, 0–1
    var part: Double {
        guard let goal else { return 1 }
        let from = tier == .none ? 0 : steps[tier.rawValue - 1]
        return max(0, min(1, Double(value - from) / Double(max(1, goal - from))))
    }
}

@MainActor
enum Achievements {
    private static let bestKey = "achieveBest"
    private static let seenKey = "achieveSeen"

    /// the language's achievements, from your progress
    static func all(_ store: Store) -> [Achievement] {
        let p = store.progress, lang = store.lang
        // the words
        let counts = Store.wordCounts(p.status)
        var mature = 0, back = 0, rare = 0, common = 0
        for (k, st) in p.status where WordMark.knows(st) && Lang.kind(k) == lang {
            if let s = p.srs[k], s.count >= 5 {
                if s[1] >= SRS.matureDays { mature += 1 }
                if s[4] >= 1 { back += 1 }
            }
            let r = store.rankOf(k)
            if r < commonest { common += 1 } else if r != Int.max && r >= 5000 { rare += 1 }
        }
        // (how many of the most common words there are cards of)
        let commonAll = store.cards.reduce(0) { $0 + (store.rankOf($1.k) < commonest ? 1 : 0) }
        // the days (an answer or more on each)
        let prefix = Lang.names[lang] + "|"
        var answers = 0, learned = 0, most = 0, sharp = 0
        var days: [Date] = []
        let cal = Calendar.current
        for (k, v) in p.log where k.hasPrefix(prefix) {
            let right = v.first ?? 0, wrong = v.count > 1 ? v[1] : 0
            guard right + wrong > 0 else { continue }
            answers += right + wrong
            learned += v.count > 2 ? v[2] : 0
            most = max(most, right)
            if right + wrong >= 20 && Double(right) >= 0.9 * Double(right + wrong) { sharp += 1 }
            let n = k.dropFirst(prefix.count).split(separator: "-").compactMap { Int($0) }
            if n.count == 3, let d = cal.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: 12)) { days.append(d) }
        }
        days.sort()
        var run = 0, longest = 0
        for (i, d) in days.enumerated() {
            run = i > 0 && cal.dateComponents([.day], from: days[i - 1], to: d).day == 1 ? run + 1 : 1
            longest = max(longest, run)
        }
        // reading and videos
        var picked = Set(p.found.keys.filter { Lang.kind($0) == lang })
        for (wk, t) in p.groupWords where t > 0 {
            guard let r = wk.range(of: "\u{1}") else { continue }
            let k = String(wk[r.upperBound...])
            if Lang.kind(k) == lang { picked.insert(k) }
        }
        let code = SafariKnownSync.langCodes[lang]
        let videos = p.seen.filter { $0.value.count >= 2 && $0.value[0] > 0 && store.seenLang($0.key) == code }
        let understood = videos.filter { $0.value[0] >= 90 }.count
        let saved = p.saved.filter { $0.value > 0 && Lang.kind($0.key) == lang }.count
        let own = p.own.filter { $0.value > 0 && Lang.kind($0.key) == lang }.count
        let grammar = GrammarPoints.shared.of(lang)

        func a(_ id: String, _ g: Achievement.Group, _ name: String, _ what: String, _ icon: String, _ steps: [Int], _ v: Int) -> Achievement {
            Achievement(id: id, group: g, name: name, what: what, icon: icon, steps: steps, value: v)
        }
        var out = [
            a("known", .words, trs("詞彙王"), trs("認識的詞"), "checkmark.seal.fill", [50, 200, 500, 1000, 2500, 5000, 10_000, 20_000], counts.known[lang]),
        ]
        if commonAll >= 100 {
            let steps = [5, 15, 30, 45, 60, 75, 90, 100].map { max(1, commonAll * $0 / 100) }
            out.append(a("common", .words, trs("打好基礎"), tr("認識最常用的 \(commonAll) 個詞"), "square.stack.3d.up.fill", steps, common))
        }
        if rare > 0 || store.cards.count > 5000 {
            out.append(a("rare", .words, trs("冷門詞收藏家"), trs("認識的冷門詞（常用度 5000 名以後）"), "sparkle.magnifyingglass", [10, 50, 150, 400, 1000, 2000, 4000, 8000], rare))
        }
        // (漢字: the same count as 學習進度's 認識的漢字: the characters of the words you know, and the character cards)
        if lang <= 4 {
            let known = store.zhCharSets().known.count
            if known > 0 {
                out.append(a("chars", .words, trs("識字"), trs("認識的漢字"), "character.book.closed.fill", [50, 200, 500, 1000, 1500, 2000, 3000, 4000], known))
            }
        }
        out += [
            a("learned", .practice, trs("學以致用"), trs("練習學會的詞"), "graduationcap.fill", [10, 50, 150, 400, 1000, 2000, 4000, 8000], learned),
            a("mature", .practice, trs("過目不忘"), trs("記熟的詞（三週以上才複習一次）"), "brain.head.profile", [10, 50, 150, 400, 1000, 2000, 3500, 6000], mature),
            a("back", .practice, trs("東山再起"), trs("忘記後又學回來的詞"), "arrow.uturn.up", [1, 10, 30, 80, 200, 500, 1000, 2000], back),
            a("answers", .practice, trs("千錘百鍊"), trs("答過的題"), "hammer.fill", [100, 500, 1500, 4000, 10_000, 25_000, 50_000, 100_000], answers),
            a("streak", .practice, trs("持之以恆"), trs("最長連續練習天數"), "flame.fill", [3, 7, 14, 30, 60, 100, 200, 365], longest),
            a("days", .practice, trs("老朋友"), trs("練習過的天數"), "calendar", [5, 20, 50, 100, 200, 365, 600, 1000], days.count),
            a("most", .practice, trs("火力全開"), trs("一天內答對的題數"), "bolt.fill", [20, 50, 80, 120, 180, 250, 350, 500], most),
            a("sharp", .practice, trs("神準"), trs("答對九成以上的天數（至少 20 題）"), "target", [1, 5, 15, 30, 60, 100, 200, 365], sharp),
            a("picked", .finding, trs("新詞獵人"), trs("從網頁、影片和歌詞找到的詞"), "binoculars.fill", [10, 50, 150, 400, 1000, 2000, 4000, 8000], picked.count),
            a("saved", .finding, trs("愛不釋手"), trs("收藏的詞"), "bookmark.fill", [10, 30, 100, 250, 600, 1200, 2500, 5000], saved),
        ]
        // 影音
        if lang != 4 {
            // (日語 has no subtitles in Safari 查詞)
            out += [
                a("videos", .media, trs("追劇達人"), trs("看過的影片"), "play.rectangle.fill", [1, 5, 15, 40, 100, 200, 400, 800], videos.count),
                a("understood", .media, trs("不用字幕"), trs("看懂九成以上的影片"), "captions.bubble.fill", [1, 3, 10, 25, 60, 120, 250, 500], understood),
            ]
        }
        var heard = [0.0, 0.0, 0.0], perDay: [String: Double] = [:]
        for (k, v) in p.heard where k.hasPrefix(prefix) {
            for i in 0..<min(3, v.count) { heard[i] += v[i] }
            perDay[String(k.dropFirst(prefix.count).prefix(10)), default: 0] += v.reduce(0, +)
        }
        let minutes = [10, 60, 300, 900, 1800, 3600, 7200, 15_000]
        out += [
            a("watch", .media, trs("沙發馬鈴薯"), trs("看影片的分鐘數"), "popcorn.fill", minutes, Int(heard[1])),
            a("radio", .media, trs("空中知音"), trs("聽電台的分鐘數"), "radio.fill", minutes, Int(heard[0])),
            a("music", .media, trs("耳蟲"), trs("聽歌的分鐘數"), "headphones", minutes, Int(heard[2])),
            a("songs", .media, trs("點歌王"), trs("聽過的歌"), "music.note.list", [1, 5, 15, 40, 100, 200, 400, 800], p.heardSongs.keys.filter { $0.hasPrefix(prefix) }.count),
            a("mysongs", .media, trs("私房歌單"), trs("「我的歌」裡的歌"), "heart.fill", [1, 5, 10, 25, 50, 100, 200, 400], SongList.shared.songs.filter { $0.lang == lang }.count),
            a("ears", .media, trs("每天聽一點"), trs("聽或看了 10 分鐘以上的天數"), "ear.fill", [1, 7, 20, 50, 100, 200, 365, 600], perDay.values.filter { $0 >= 10 }.count),
        ]
        out += [
            a("own", .making, trs("造詞者"), trs("自己加的詞"), "plus.square.fill", [1, 5, 15, 40, 100, 200, 400, 800], own),
            // (a language with a course: its own steps, up to every point of it, counted anew)
            GrammarCourse.has(lang)
                ? a("course", .making, trs("語法通"), trs("語法課程裡認識的語法點"), "text.book.closed.fill",
                    courseSteps(GrammarCourse.points(lang).count), store.courseKnown.count)
                : a("grammar", .making, trs("語法通"), trs("練到第 3 級的語法點"), "text.book.closed.fill", [1, 3, 8, 15, 30, 50, 80, 120], grammar.filter { $0.level >= 3 }.count),
        ]
        // the furthest each has been
        var best = UserDefaults.standard.dictionary(forKey: bestKey) as? [String: Int] ?? [:]
        var changed = false
        for i in out.indices {
            let k = "\(lang)|\(out[i].id)"
            if out[i].value > best[k] ?? 0 { best[k] = out[i].value; changed = true } else { out[i].value = best[k] ?? out[i].value }
        }
        if changed { UserDefaults.standard.set(best, forKey: bestKey) }
        return out
    }
    /// 語法通's eight steps for a course of so many points: the last is all of them
    private static func courseSteps(_ all: Int) -> [Int] {
        [0.02, 0.08, 0.18, 0.32, 0.5, 0.7, 0.88, 1].map { max(1, Int((Double(all) * $0).rounded())) }
    }
    /// the most common words, for 打好基礎
    private static let commonest = 3000

    /// the ones with a medal not looked at yet
    static func fresh(_ list: [Achievement], _ lang: Int) -> Set<String> {
        let seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: Int] ?? [:]
        return Set(list.filter { $0.tier.rawValue > seen["\(lang)|\($0.id)"] ?? 0 }.map(\.id))
    }
    static func markSeen(_ list: [Achievement], _ lang: Int) {
        var seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: Int] ?? [:]
        for a in list { seen["\(lang)|\(a.id)"] = a.tier.rawValue }
        UserDefaults.standard.set(seen, forKey: seenKey)
    }
}

/// 成就's clock for songs and videos played in the app: how long, in which language, and which songs
@MainActor
enum MediaClock {
    private static var last: (kind: Int, id: String, at: Date)?
    private static var waiting: [String: (kind: Int, lang: Int, seconds: Double)] = [:]
    private static var song = (id: "", seconds: 0.0, done: false)

    /// called over and over by the player, playing or not
    static func tick(_ playing: Bool, kind: Int, id: String) {
        guard playing, !id.isEmpty else {
            if last?.kind == kind || last == nil { last = nil; flush() }
            return
        }
        let now = Date()
        defer { last = (kind, id, now) }
        guard let l = last, l.kind == kind, l.id == id else { return }
        let dt = min(3, max(0, now.timeIntervalSince(l.at)))
        // (its language: the song's own, else the one its lyrics are in; no lyrics: not known, so not counted)
        let b = LyricsBridge.shared
        guard let h = b.song, !b.lineTexts.isEmpty else { return }
        let lang = SongLanguage.shared.lang(h, Store.shared)
        waiting["\(kind)|\(lang)", default: (kind, lang, 0)].seconds += dt
        if song.id != id { song = (id, 0, false) }
        song.seconds += dt
        if kind == 2, !song.done, song.seconds >= 45 {
            song.done = true
            Store.shared.addHeardSong(SongLanguage.songKey(h.trackName, h.artistName), lang: lang)
        }
        if waiting.values.reduce(0, { $0 + $1.seconds }) >= 120 { flush() }
    }

    /// (into the progress every two minutes, and when it stops)
    private static func flush() {
        guard !waiting.isEmpty else { return }
        let w = waiting
        waiting = [:]
        for v in w.values where v.seconds >= 1 {
            Store.shared.addListening(v.seconds / 60, kind: v.kind)
            Store.shared.addHeard(v.seconds / 60, kind: v.kind, lang: v.lang)
        }
    }
}

// MARK: - the medal

/// a medal with its ring: how far the next one is, in that one's colour (a 鑽石's ring is whole, in every colour)
struct MedalView: View {
    let tier: MedalTier
    let icon: String
    var part: Double? = nil
    var size: CGFloat = 72
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let line = max(3, size * 0.065)
        ZStack {
            if let part {
                Circle().stroke(T.fnEdge.opacity(0.6), lineWidth: line)
                if tier == .diamond {
                    Circle().stroke(AngularGradient(colors: Self.rainbow, center: .center), lineWidth: line)
                        .shadow(color: .white.opacity(0.5), radius: 3)
                } else if part > 0 {
                    let c = (tier.next ?? .diamond).shades.1
                    Circle().trim(from: 0, to: max(0.015, part))
                        .stroke(c, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: c.opacity(0.5), radius: 2)
                }
            }
            medal.frame(width: size * (part == nil ? 1 : 0.76), height: size * (part == nil ? 1 : 0.76))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(tier.name)
    }

    static let rainbow: [Color] = (0...8).map { Color(hue: Double($0 % 8) / 8, saturation: 0.55, brightness: 1) }

    @ViewBuilder private var medal: some View {
        if tier == .diamond {
            // (its facets change colour all the time, as light does in one)
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: still)) { t in
                stone(t.date.timeIntervalSinceReferenceDate)
            }
        } else if tier.rawValue >= MedalTier.roseQuartz.rawValue {
            stone(0)
        } else { coin }
    }

    /// 銅, 銀, 金, 白金 (and none yet): a struck coin (drawn in one picture, as the stones: as circles laid on each other its
    /// face came out beside its edge)
    private var coin: some View {
        let (dark, mid, light) = tier.shades
        let none = tier == .none
        return ZStack {
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
                func disc(_ k: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: r * k * 2, height: r * k * 2)) }
                let line = max(0.5, r * 0.04)
                ctx.fill(disc(1), with: .conicGradient(Gradient(colors: [mid, light, mid, dark, mid, light, mid, dark, mid]), center: c, angle: .degrees(-60)))
                ctx.stroke(disc(0.98), with: .color(dark.opacity(0.7)), lineWidth: line)
                ctx.fill(disc(0.8), with: .linearGradient(Gradient(colors: [light, mid, dark]), startPoint: CGPoint(x: c.x - r * 0.57, y: c.y - r * 0.57),
                                                          endPoint: CGPoint(x: c.x + r * 0.57, y: c.y + r * 0.57)))
                ctx.stroke(disc(0.8), with: .color(dark.opacity(0.55)), lineWidth: line)
                ctx.fill(disc(0.73), with: .color(mid.opacity(0.75)))
            }
            GeometryReader { g in
                let s = min(g.size.width, g.size.height)
                Image(systemName: icon).font(.system(size: s * 0.34, weight: .bold))
                    .foregroundStyle(none ? light.opacity(0.7) : dark)
                    .shadow(color: light.opacity(none ? 0 : 0.8), radius: 0, x: 0, y: s * 0.012)
                    .frame(width: g.size.width, height: g.size.height)
            }
        }
        .shadow(color: none ? .clear : mid.opacity(0.45), radius: size * 0.06)
        .opacity(none ? 0.75 : 1)
    }

    /// 粉晶, 祖母綠, 紅寶石, 鑽石: a cut stone, each facet with its own light
    private func stone(_ time: Double) -> some View {
        let (dark, mid, light) = tier.shades
        let tier = self.tier
        return ZStack {
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
                let sides = tier == .emerald ? 8 : tier == .ruby ? 6 : tier == .roseQuartz ? 10 : 12
                func at(_ i: Double, _ k: CGFloat) -> CGPoint {
                    let a = (i / Double(sides)) * 2 * .pi - .pi / 2
                    return CGPoint(x: c.x + CGFloat(cos(a)) * r * k, y: c.y + CGFloat(sin(a)) * r * k)
                }
                func facet(_ pts: [CGPoint], _ n: Int, _ inner: Bool) {
                    var path = Path()
                    path.addLines(pts)
                    path.closeSubpath()
                    let mx = pts.map(\.x).reduce(0, +) / CGFloat(pts.count) - c.x, my = pts.map(\.y).reduce(0, +) / CGFloat(pts.count) - c.y
                    // (lit from the upper left, and every other facet a little darker)
                    let lit = max(0, min(1, 0.5 - Double(mx + my) / Double(r) * 0.42 + (n % 2 == 0 ? 0.12 : -0.12)))
                    if tier == .diamond {
                        let hue = (Double(n) / Double(sides * 2) + time * 0.09 + (inner ? 0.35 : 0)).truncatingRemainder(dividingBy: 1)
                        let flash = 0.5 + 0.5 * sin(time * 2.1 + Double(n) * 2.4)
                        ctx.fill(path, with: .color(Color(hue: hue, saturation: 0.22 + 0.45 * (1 - flash), brightness: 0.8 + 0.2 * max(lit, flash))))
                        if flash > 0.93 { ctx.fill(path, with: .color(.white.opacity((flash - 0.93) * 10))) }
                    } else {
                        ctx.fill(path, with: .color(dark))
                        ctx.fill(path, with: .color(lit > 0.5 ? light.opacity((lit - 0.5) * 1.7) : mid.opacity(lit * 1.6)))
                        if lit > 0.5 { ctx.fill(path, with: .color(mid.opacity(0.45))) }
                    }
                    ctx.stroke(path, with: .color(light.opacity(0.35)), lineWidth: max(0.5, r * 0.018))
                }
                for i in 0..<sides {
                    let a = Double(i)
                    facet([at(a, 1), at(a + 1, 1), at(a + 0.5, 0.74)], i * 2, false)
                    facet([at(a + 0.5, 0.74), at(a + 1, 1), at(a + 1.5, 0.74)], i * 2 + 1, false)
                }
                // (the flat top)
                var top = Path()
                top.addLines((0..<sides).map { at(Double($0) + 0.5, 0.74) })
                top.closeSubpath()
                let shine = tier == .diamond
                    ? Gradient(colors: (0..<4).map { Color(hue: (Double($0) / 5 + time * 0.07).truncatingRemainder(dividingBy: 1), saturation: 0.28, brightness: 1) })
                    : Gradient(colors: [light, mid, dark])
                ctx.fill(top, with: .linearGradient(shine, startPoint: at(Double(sides) * 0.875, 0.8), endPoint: at(Double(sides) * 0.375, 0.8)))
                ctx.stroke(top, with: .color(.white.opacity(0.5)), lineWidth: max(0.5, r * 0.02))
            }
            GeometryReader { g in
                Image(systemName: icon).font(.system(size: min(g.size.width, g.size.height) * 0.32, weight: .bold))
                    .foregroundStyle(tier == .diamond || tier == .roseQuartz ? Color(hex: tier == .diamond ? 0x33507a : 0x8a2f55) : .white)
                    .shadow(color: tier == .diamond || tier == .roseQuartz ? .white.opacity(0.7) : .black.opacity(0.4), radius: 1)
                    .frame(width: g.size.width, height: g.size.height)
            }
        }
        .shadow(color: tier == .diamond ? Color(hue: (time * 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: 1).opacity(0.75) : mid.opacity(0.6),
                radius: size * 0.08)
    }
}

// MARK: - 我的進度's card

struct AchievementsCard: View {
    @EnvironmentObject var store: Store
    @State private var list: [Achievement] = []
    @State private var fresh: Set<String> = []

    /// the ones just got first, then the ones nearest their next medal
    private var shown: [Achievement] {
        let new = list.filter { fresh.contains($0.id) }.sorted { $0.tier.rawValue > $1.tier.rawValue }
        let rest = list.filter { !fresh.contains($0.id) && $0.goal != nil }.sorted { $0.part > $1.part }
        return Array((new + rest).prefix(4))
    }

    var body: some View {
        NavigationLink { AchievementsView().environmentObject(store) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(tr("成就"), systemImage: "medal.fill").ffFont(.headline).foregroundStyle(T.glyph)
                    Text(trs(Lang.names[store.lang])).ffFont(.subheadline).foregroundStyle(T.muted)
                    Spacer()
                    Text("\(list.reduce(0) { $0 + $1.tier.rawValue })／\(list.count * MedalTier.real.count)")
                        .ffFont(.subheadline, .bold, mono: true).foregroundStyle(T.btnInk)
                    Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(shown) { a in
                        VStack(spacing: 6) {
                            MedalView(tier: a.tier, icon: a.icon, part: a.part, size: 60)
                                .overlay(alignment: .topTrailing) { if fresh.contains(a.id) { NewDot() } }
                            Text(a.name).ffFont(.caption).foregroundStyle(T.glyph).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(minHeight: 84, alignment: .top)
            }
            .contentShape(Rectangle())
        }.tip("成就")
        .buttonStyle(.fangPlain)
        // (again when the language changes, and when you come back from the page)
        .onAppear { if !list.isEmpty { fresh = Achievements.fresh(list, store.lang) } }
        .task(id: store.lang) {
            // (the page shown first: with many words this takes a moment)
            await Task.yield()
            list = Achievements.all(store)
            fresh = Achievements.fresh(list, store.lang)
        }
    }
}

private struct NewDot: View {
    var body: some View {
        Text(tr("新")).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(Color(hex: 0xe0203f)))
            .offset(x: 5, y: -3)
    }
}

// MARK: - the page

struct AchievementsView: View {
    @EnvironmentObject var store: Store
    @State private var list: [Achievement] = []
    @State private var fresh: Set<String> = []
    @State private var open: Achievement?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                shelf
                ForEach(Achievement.Group.allCases, id: \.self) { g in
                    let l = list.filter { $0.group == g }
                    if !l.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(g.title).ffFont(.headline).foregroundStyle(T.glyph)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10, alignment: .top)], spacing: 16) {
                                ForEach(l) { a in cell(a) }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
                    }
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(trs("成就") + "・" + trs(Lang.names[store.lang]))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard list.isEmpty else { return }
            list = Achievements.all(store)
            fresh = Achievements.fresh(list, store.lang)
            Achievements.markSeen(list, store.lang)
        }
        .sheet(item: $open) { AchievementSheet(a: $0) }
    }

    /// how many medals of each kind you have
    private var shelf: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 12) {
            ForEach(MedalTier.real, id: \.self) { t in
                let n = list.filter { $0.tier.rawValue >= t.rawValue }.count
                VStack(spacing: 4) {
                    MedalView(tier: n > 0 ? t : .none, icon: "star.fill", size: 38)
                    Text("\(n)").ffFont(.subheadline, .bold, mono: true).foregroundStyle(n > 0 ? T.glyph : T.muted)
                    Text(t.name).ffFont(.caption2).foregroundStyle(n > 0 ? t.ink : T.muted).lineLimit(1).minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
    }

    private func cell(_ a: Achievement) -> some View {
        Button { open = a } label: {
            VStack(spacing: 6) {
                MedalView(tier: a.tier, icon: a.icon, part: a.part, size: 78)
                    .overlay(alignment: .topTrailing) { if fresh.contains(a.id) { NewDot() } }
                Text(a.name).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph).lineLimit(2).multilineTextAlignment(.center)
                Text(a.goal.map { "\(a.value.formatted())／\($0.formatted())" } ?? a.value.formatted())
                    .ffFont(.caption).monospacedDigit().foregroundStyle(T.muted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }.tip("#獎章")
        .buttonStyle(.fangPlain)
    }
}

/// one achievement: the medal big (drag it to turn it), how far it is, and every step
private struct AchievementSheet: View {
    let a: Achievement
    @Environment(\.dismiss) private var dismiss
    @State private var turn: CGSize = .zero

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    MedalView(tier: a.tier, icon: a.icon, part: a.part, size: 170)
                        .rotation3DEffect(.degrees(Double(turn.width) / 2.5), axis: (0, 1, 0), perspective: 0.5)
                        .rotation3DEffect(.degrees(Double(-turn.height) / 2.5), axis: (1, 0, 0), perspective: 0.5)
                        .gesture(DragGesture()
                            .onChanged { g in turn = CGSize(width: max(-130, min(130, g.translation.width)), height: max(-130, min(130, g.translation.height))) }
                            .onEnded { _ in withAnimation(.spring(response: 0.6, dampingFraction: 0.45)) { turn = .zero } })
                        .padding(.top, 12)
                    VStack(spacing: 4) {
                        Text(a.tier.name).ffFont(.title3, .bold).foregroundStyle(a.tier.ink)
                        Text(a.what).ffFont(.subheadline).foregroundStyle(T.muted).multilineTextAlignment(.center)
                        if let goal = a.goal, let next = a.tier.next {
                            Text(tr("再 \(goal - a.value) 就得到\(next.name)")).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(MedalTier.real, id: \.self) { t in
                            let need = a.steps[t.rawValue - 1], got = a.value >= need
                            HStack(spacing: 12) {
                                MedalView(tier: got ? t : .none, icon: a.icon, size: 34)
                                Text(t.name).ffFont(.body, got ? .semibold : .regular).foregroundStyle(got ? T.glyph : T.muted)
                                Spacer()
                                Text(need.formatted()).ffFont(.body, .semibold, mono: true).foregroundStyle(got ? T.glyph : T.muted)
                                Image(systemName: got ? "checkmark.circle.fill" : "circle").foregroundStyle(got ? T.greenInk : T.muted.opacity(0.6))
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.6)))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(T.fnEdge, lineWidth: 1))
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(a.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
    }
}
