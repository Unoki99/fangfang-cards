import SwiftUI

/// A glowing potion in a glass tube, as a progress bar (練習) or a score.
/// The liquid fills up to the score (with a little splash), its colour runs from purple and pink (odd)
/// through yellow to green and teal (normal), bubbles rise in it and its edge ripples.
struct PotionBar: View {
    let value: Double                  // 0–1
    var height: CGFloat = 30
    var showMarks = true               // two small notches at 4 % and 15 % (where a score turns 🤔 / ✅)
    var label = trs("通順程度")
    var palette: PotionPalette = .rainbow
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 設定 → 主題動畫 off: the potions stand still too
    @AppStorage(ThemeMotion.key) private var motion = true

    var body: some View {
        PotionLiquid(level: shown, moving: !reduceMotion && motion, showMarks: showMarks, palette: palette)
            .frame(height: height)
            .padding(.vertical, 6)
            .onAppear {
                shown = 0
                withAnimation(.spring(response: 1.2, dampingFraction: 0.62).delay(0.1)) { shown = value }
            }
            .onChange(of: value) {
                withAnimation(.spring(response: 0.9, dampingFraction: 0.62)) { shown = value }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int((value * 100).rounded()))%")
    }
}

/// the tube itself; `level` animates (the spring above), the ripples and bubbles run on the clock
private struct PotionLiquid: View, Animatable {
    var level: Double
    let moving: Bool
    var showMarks = true
    var palette: PotionPalette = .rainbow
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    /// purple → pink → orange → yellow (🤔 starts at 4 %) → green (✅ from 15 %) → teal
    /// 排句子: deep blue → sky → ice
    static let blueGradient = Gradient(stops: [
        .init(color: Color(hex: 0x3a3fd8), location: 0),
        .init(color: Color(hex: 0x4f7dff), location: 0.35),
        .init(color: Color(hex: 0x6eaaff), location: 0.65),
        .init(color: Color(hex: 0x9ad8ff), location: 0.9),
        .init(color: Color(hex: 0xc9f2ff), location: 1.0),
    ])

    static let gradient = Gradient(stops: [
        .init(color: Color(hex: 0xa66bff), location: 0),
        .init(color: Color(hex: 0xff5c9a), location: 0.04),
        .init(color: Color(hex: 0xff9a4a), location: 0.10),
        .init(color: Color(hex: 0xffe066), location: 0.17),
        .init(color: Color(hex: 0x7ee081), location: 0.40),
        .init(color: Color(hex: 0x4fd8d0), location: 1.0),
    ])

    var body: some View {
        TimelineView(.animation(minimumInterval: ThemeMotion.interval, paused: !moving)) { tl in
            let t = moving ? tl.date.timeIntervalSinceReferenceDate : 0
            ZStack {
                // glow: the liquid again, blurred, outside the glass
                liquid(t, bubbles: false)
                    .blur(radius: 9)
                    .opacity(0.8)
                    .allowsHitTesting(false)
                // inside the glass
                ZStack {
                    Capsule().fill(Color.black.opacity(0.35))
                    liquid(t, bubbles: true)
                    if showMarks { marks }
                }
                .clipShape(Capsule())
                // the glass: rim and a shine along the top
                Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: 7)
                    .padding(.horizontal, 12)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 3)
                    .allowsHitTesting(false)
            }
        }
    }

    /// where 🤔 and ✅ begin
    private var marks: some View {
        GeometryReader { g in
            ForEach([0.04, 0.15], id: \.self) { x in
                Rectangle().fill(Color.white.opacity(0.22))
                    .frame(width: 1, height: g.size.height * 0.45)
                    .position(x: g.size.width * x, y: g.size.height * 0.78)
            }
        }
        .allowsHitTesting(false)
    }

    private func liquid(_ t: Double, bubbles: Bool) -> some View {
        let lvl = min(max(level, 0), 1.08)          // the spring can splash a little past the score
        return Canvas { ctx, size in
            let w = size.width, h = size.height
            let edge = max(w * min(lvl, 1), lvl > 0.001 ? 10 : 0)   // always a drop, so 0 % still shows
            guard edge > 0 else { return }

            // the liquid, its right edge rippling
            var p = Path()
            p.move(to: .zero)
            let amp = edge >= w - 1 ? 0 : 3.0
            var y = 0.0
            while y <= h {
                let x = edge + sin(y / h * .pi * 2 + t * 3.2) * amp + sin(y / h * .pi * 5 - t * 4.7) * amp * 0.35
                p.addLine(to: CGPoint(x: x, y: y))
                y += 2
            }
            p.addLine(to: CGPoint(x: 0, y: h))
            p.closeSubpath()
            ctx.fill(p, with: .linearGradient(palette == .blue ? PotionLiquid.blueGradient : PotionLiquid.gradient,
                                              startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))

            guard bubbles else { return }
            ctx.clip(to: p)
            // a lighter band at the top of the liquid, and a darker one at the bottom
            ctx.fill(Path(CGRect(x: 0, y: 0, width: edge + 6, height: h * 0.32)), with: .color(.white.opacity(0.16)))
            ctx.fill(Path(CGRect(x: 0, y: h * 0.72, width: edge + 6, height: h * 0.28)), with: .color(.black.opacity(0.14)))

            // bubbles rising (the same bubbles every time: positions come from their number)
            func frac(_ v: Double) -> Double { v - floor(v) }
            for i in 0..<18 {
                let s = Double(i)
                let fx = frac(sin(s * 12.9898) * 43758.5453)
                let fs = frac(sin(s * 78.233) * 12345.678)
                let speed = 0.18 + fs * 0.35
                let phase = frac(t * speed + fx * 3.1)
                let bx = 6 + fx * max(edge - 12, 1) + sin(t * 2 + s) * 1.5
                let by = h * (1.05 - phase * 1.1)
                let r = 1.0 + fs * 1.8
                let a = 0.6 * sin(phase * .pi)
                ctx.stroke(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)),
                           with: .color(.white.opacity(a)), lineWidth: 0.8)
            }

            // a twinkle where the liquid ends
            if edge < w - 4 {
                let tw = 0.5 + 0.5 * sin(t * 5)
                let r = 2.0 + tw * 1.5
                ctx.fill(Path(ellipseIn: CGRect(x: edge - r - 2, y: h * 0.28 - r, width: r * 2, height: r * 2)),
                         with: .color(.white.opacity(0.45 + 0.4 * tw)))
            }
        }
    }
}

enum PotionPalette { case rainbow, blue }

// MARK: - two potions in one tube (HSK progress)

/// One glass tube with the potions: 認識 from the left (blue) and 熟悉 after it (yellow), 不熟 from the right (orange); the
/// glass between them is what hasn't been seen yet.
struct SplitPotionBar: View {
    let known: Double                  // 0–1 (the 熟悉 ones too)
    var familiar: Double = 0           // 0–1, of the known ones
    let unknown: Double                // 0–1
    var height: CGFloat = 24
    var label = trs("進度")
    /// one colour for the bar (a level's colour): 認識 in it, 不熟 in a pale version of it, 熟悉 halfway between them;
    /// nil = blue, yellow and orange
    var tint: Color? = nil
    @State private var shownK = 0.0
    @State private var shownU = 0.0
    @State private var shownF = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 設定 → 主題動畫 off: the potions stand still too
    @AppStorage(ThemeMotion.key) private var motion = true

    var body: some View {
        SplitPotionLiquid(known: shownK, familiar: shownF, unknown: shownU, moving: !reduceMotion && motion, tint: tint)
            .frame(height: height)
            .padding(.vertical, 5)
            .onAppear {
                shownK = 0; shownU = 0; shownF = 0
                withAnimation(.spring(response: 1.2, dampingFraction: 0.62).delay(0.1)) { shownK = known; shownU = unknown; shownF = familiar }
            }
            .onChange(of: known) { withAnimation(.spring(response: 0.9, dampingFraction: 0.62)) { shownK = known } }
            .onChange(of: familiar) { withAnimation(.spring(response: 0.9, dampingFraction: 0.62)) { shownF = familiar } }
            .onChange(of: unknown) { withAnimation(.spring(response: 0.9, dampingFraction: 0.62)) { shownU = unknown } }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(tr("認識 \(Int(((known - familiar) * 100).rounded()))%，熟悉 \(Int((familiar * 100).rounded()))%，不熟 \(Int((unknown * 100).rounded()))%"))
    }
}

private struct SplitPotionLiquid: View, Animatable {
    var known: Double
    var familiar: Double
    var unknown: Double
    let moving: Bool
    var tint: Color? = nil
    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(known, AnimatablePair(familiar, unknown)) }
        set { known = newValue.first; familiar = newValue.second.first; unknown = newValue.second.second }
    }

    static let blue = Gradient(stops: [
        .init(color: Color(hex: 0x3a3fd8), location: 0),
        .init(color: Color(hex: 0x4f7dff), location: 0.45),
        .init(color: Color(hex: 0x6eaaff), location: 0.8),
        .init(color: Color(hex: 0x9ad8ff), location: 1.0),
    ])
    static let yellow = Gradient(stops: [
        .init(color: Color(hex: 0xffd84a), location: 0),
        .init(color: Color(hex: 0xffe066), location: 0.5),
        .init(color: Color(hex: 0xfff0a3), location: 1.0),
    ])
    static let orange = Gradient(stops: [
        .init(color: Color(hex: 0xffd27a), location: 0),
        .init(color: Color(hex: 0xffa94d), location: 0.25),
        .init(color: Color(hex: 0xff7a2e), location: 0.65),
        .init(color: Color(hex: 0xe8551c), location: 1.0),
    ])

    var body: some View {
        TimelineView(.animation(minimumInterval: ThemeMotion.interval, paused: !moving)) { tl in
            let t = moving ? tl.date.timeIntervalSinceReferenceDate : 0
            ZStack {
                liquids(t, bubbles: false).blur(radius: 8).opacity(0.75).allowsHitTesting(false)
                ZStack {
                    Capsule().fill(Color.black.opacity(0.35))
                    liquids(t, bubbles: true)
                }
                .clipShape(Capsule())
                Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(height: 6)
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 3)
                    .allowsHitTesting(false)
            }
        }
    }

    private func liquids(_ t: Double, bubbles: Bool) -> some View {
        let k = min(max(known - familiar, 0), 1.05), both = min(max(known, 0), 1.05), u = min(max(unknown, 0), 1.05)
        return Canvas { ctx, size in
            let w = size.width, h = size.height
            // 認識 from the left (熟悉 behind it, so it shows after it), 不熟 from the right
            let kEdge = k > 0.001 ? max(w * min(k, 1), 8) : 0
            let fEdge = familiar > 0.001 ? max(w * min(both, 1), kEdge + 6) : 0
            let uEdge = u > 0.001 ? max(w * min(u, 1), 8) : 0
            func side(_ g: GraphicsContext, _ edge: CGFloat, fromLeft: Bool, gradient: Gradient, seed: Double) {
                guard edge > 0 else { return }
                var p = Path()
                let amp = edge >= w - 1 ? 0 : 2.5
                let x0: CGFloat = fromLeft ? 0 : w
                p.move(to: CGPoint(x: x0, y: 0))
                var y = 0.0
                while y <= h {
                    let wob = sin(y / h * .pi * 2 + t * 3.2 + seed) * amp + sin(y / h * .pi * 5 - t * 4.7 + seed) * amp * 0.35
                    p.addLine(to: CGPoint(x: fromLeft ? edge + wob : w - edge - wob, y: y))
                    y += 2
                }
                p.addLine(to: CGPoint(x: x0, y: h))
                p.closeSubpath()
                g.fill(p, with: .linearGradient(gradient, startPoint: CGPoint(x: fromLeft ? 0 : w, y: 0),
                                                  endPoint: CGPoint(x: fromLeft ? w : 0, y: 0)))
                guard bubbles else { return }
                var c = g
                c.clip(to: p)
                c.fill(Path(CGRect(x: 0, y: 0, width: w, height: h * 0.32)), with: .color(.white.opacity(0.16)))
                c.fill(Path(CGRect(x: 0, y: h * 0.72, width: w, height: h * 0.28)), with: .color(.black.opacity(0.14)))
                func frac(_ v: Double) -> Double { v - floor(v) }
                for i in 0..<12 {
                    let s = Double(i) + seed * 10
                    let fx = frac(sin(s * 12.9898) * 43758.5453)
                    let fs = frac(sin(s * 78.233) * 12345.678)
                    let phase = frac(t * (0.18 + fs * 0.35) + fx * 3.1)
                    let off = 5 + fx * max(edge - 10, 1)
                    let bx = (fromLeft ? off : w - off) + sin(t * 2 + s) * 1.5
                    let by = h * (1.05 - phase * 1.1)
                    let r = 0.9 + fs * 1.6
                    c.stroke(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.6 * sin(phase * .pi))), lineWidth: 0.8)
                }
            }
            if let tint {
                side(ctx, fEdge, fromLeft: true, gradient: Gradient(colors: [tint.opacity(0.6), tint.opacity(0.52)]), seed: 0.8)
                // (熟悉 isn't seen through the colour over it)
                if fEdge > 0 { side(ctx, kEdge, fromLeft: true, gradient: Gradient(colors: [Color.black.opacity(0.45), Color.black.opacity(0.2)]), seed: 0) }
                side(ctx, kEdge, fromLeft: true, gradient: Gradient(colors: [tint.opacity(0.7), tint]), seed: 0)
                side(ctx, uEdge, fromLeft: false, gradient: Gradient(colors: [tint.opacity(0.35), tint.opacity(0.22)]), seed: 1.7)
            } else {
                side(ctx, fEdge, fromLeft: true, gradient: SplitPotionLiquid.yellow, seed: 0.8)
                side(ctx, kEdge, fromLeft: true, gradient: SplitPotionLiquid.blue, seed: 0)
                side(ctx, uEdge, fromLeft: false, gradient: SplitPotionLiquid.orange, seed: 1.7)
            }
        }
    }
}

/// 認識 → 學習進度: for each level of the word list, how much of it you know, and how well
/// a level's word list, or 認識的漢字, opened from 學習進度: links that only carry this, with the page they open
/// attached outside the lazy list (a link that holds its page itself is dropped when the list is made again, as
/// it is when a word's status changes, and you were sent back to the list)
enum LevelRoute: Hashable {
    case level(Int, String)
    case chars
    /// 詞彙分析: the words you know, what they're made of
    case insight
}

struct HSKProgressView: View {
    @EnvironmentObject var store: Store
    /// 選擇: several levels picked, then all their words marked 認識 at once
    @State private var picking = false
    @State private var picked: Set<Int> = []
    @State private var confirming = false
    @State private var doneNote: String?
    var body: some View {
        // (the words of the levels picked that aren't 認識 yet)
        let toMark = picked.isEmpty ? [] : picked.sorted().flatMap { store.levelCards($0) }.filter { !WordMark.knows(store.status($0)) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 選擇: tap levels to pick them (instead of opening them), then mark them all 認識
                FitRow {
                    if picking {
                        Text(picked.isEmpty ? tr("選擇等級") : tr("已選 \(picked.count) 級（\(toMark.count) 詞）"))
                            .ffFont(.subheadline).foregroundStyle(T.glyph)
                    }
                    Spacer()
                    Button(picking ? tr("取消") : tr("選擇")) {
                        picking.toggle(); picked = []; confirming = false; doneNote = nil
                    }.tip("取消")
                    .softButton()
                }
                if picking {
                    if confirming {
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
                // every word you know (the whole dictionary's, not only the list's); tap: 詞彙分析
                if !picking {
                    NavigationLink(value: LevelRoute.insight) { KnownTotalCard() }.tip("#認識總數")
                        .buttonStyle(.fangPlain)
                }
                // 華語: the word list switched right here too (HSK 3.0 ⇄ TOCFL), not only in 新詞
                if store.lang == 1 || store.isEn {
                    Picker(tr("詞表"), selection: $store.zhList) {
                        ForEach(Lang.listNames.indices, id: \.self) { Text(trs(Lang.listNames[$0])).tag($0) }
                    }.tip("詞表")
                    .fitSegments()
                    .disabled(store.switching)
                }
                if store.isZh {
                    NavigationLink(value: LevelRoute.chars) { charMeter }.tip("#認識的字")
                        .buttonStyle(.fangPlain)
                }
                // 台語: 常用詞 and 常用字, 500 a group
                // (台語: the characters first, then the words)
                let list = store.isZh ? store.topics
                    : store.freqTopics.filter { $0.id >= Lang.freqCharBase } + store.freqTopics.filter { $0.id < Lang.freqCharBase }
                let all = store.allTopicProgress()
                ForEach(list) { t in
                    if store.isZh && t.id == store.topics.first(where: { $0.id > Lang.charTopicBase })?.id {
                        Text(tr("漢字卡")).ffFont(.headline).foregroundStyle(T.muted).padding(.top, 6)
                    }
                    if !store.isZh && (t.id == Lang.freqWordBase || t.id == Lang.freqCharBase) {
                        Text(t.id == Lang.freqWordBase ? trs("常用詞") : trs("常用字")).ffFont(.headline).foregroundStyle(T.muted).padding(.top, 6)
                    }
                    let p = all[t.id] ?? MarkCount()
                    let row = Group {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            if picking {
                                Image(systemName: picked.contains(t.id) ? "checkmark.circle.fill" : "circle")
                                    .ffFont(.headline).foregroundStyle(picked.contains(t.id) ? levelColor(t.id) : T.muted)
                            } else {
                                Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                            }
                            Text(t.name).ffFont(.headline).foregroundStyle(T.glyph)
                            Text("\(p.total) \((t.id > Lang.charTopicBase && t.id < Lang.freqWordBase) || t.id >= Lang.freqCharBase ? "字" : "詞")").ffFont(.caption).foregroundStyle(T.muted)
                            Spacer()
                            Text(tr("懂 \(Int((p.k * 100).rounded()))%")).ffFont(.subheadline, .semibold).foregroundStyle(levelColor(t.id))
                            Text(tr("不熟 \(pct(p.u))")).ffFont(.subheadline, .semibold).foregroundStyle(levelColor(t.id).opacity(0.6))
                        }
                        SplitPotionBar(known: p.k, familiar: p.f, unknown: p.u, label: t.name, tint: levelColor(t.id))
                        MarkLegend(count: p, tint: levelColor(t.id))
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.55)))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(picking && picked.contains(t.id) ? levelColor(t.id) : .clear, lineWidth: 2))
                    .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                    if picking {
                        Button {
                            if picked.contains(t.id) { picked.remove(t.id) } else { picked.insert(t.id) }
                            confirming = false
                        } label: { row }.tip("#等級")
                        .buttonStyle(.fangPlain)
                    } else {
                        NavigationLink(value: LevelRoute.level(t.id, t.name)) { row }.tip("#等級")
                            .buttonStyle(.fangPlain)
                    }
                }
                if !store.isZh {
                    HelpNote(tr("台語的詞照常用的程度分組，每組 \(Lang.freqSize) 個：最常用的在「常用詞 1–\(Lang.freqSize)」。單一個字的另外分在「常用字」。在「新詞」右上角可以選一組來滑。點一組可以看全部的詞，或一次把整組標成認識。"))
                        .ffFont(.caption).foregroundStyle(T.muted)
                } else {
                HelpNote(tr("每個等級一個顏色：從左邊來的濃色 = 認識（往右滑或練習學會的詞），接著淡一點的 = 熟悉（往下滑：看得懂、還用不出來），從右邊來的淡色 = 不熟，中間空的 = 還沒看過。點一個等級可以看全部的詞，或一次把整個等級標成認識；點「認識的漢字」可以看每個字。漢字卡在「新詞」右上角的「漢字」選。在「新詞」右上角可以換詞表（HSK／TOCFL）和選等級。詞表：\(store.zhList == 1 ? trs("TOCFL 華語八千詞（2023）") : "HSK 3.0（2021）")。"))
                    .ffFont(.caption).foregroundStyle(T.muted)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .navigationDestination(for: LevelRoute.self) { r in
            switch r {
            case .level(let id, let name): LevelWordsView(level: id, name: name)
            case .chars: ZhCharListView()
            case .insight: VocabInsightView()
            }
        }
    }
    private func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    /// how many single 漢字 you know (from the words you've swiped): a character in any 認識 word is known
    private var charMeter: some View {
        let p = store.zhCharProgress()
        return VStack(alignment: .leading, spacing: 2) {
            FitRow(alignment: .firstTextBaseline) {
                Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                Text(tr("認識的漢字")).ffFont(.headline).foregroundStyle(T.glyph)
                Text(tr("\(p.total) 字")).ffFont(.caption).foregroundStyle(T.muted)
                Spacer()
                Text("\(p.known)").ffFont(.subheadline, .semibold).foregroundStyle(T.progressBlue)
            }
            SplitPotionBar(known: p.k, familiar: p.f, unknown: p.u, label: trs("認識的漢字"))
            MarkLegend(count: p)
            HelpNote(tr("認識的詞裡的字都算認識（就算它也在不熟的詞裡）；只在不熟的詞裡出現的字算不熟。還沒看 \(p.total - p.known - p.unknown) 字（所有詞卡和漢字卡裡的字，每個字只算一次）。"))
                .ffFont(.caption).foregroundStyle(T.muted)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.55)))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// a character's square in a grid of them: blue 認識, yellow 熟悉, orange 不熟, plain not seen
struct CharMarkTile: ViewModifier {
    let mark: Int?
    func body(content: Content) -> some View {
        let edge = T.progressInk(mark)
        content
            .foregroundStyle(edge ?? T.glyph)
            .frame(width: 46, height: 46)
            .background(RoundedRectangle(cornerRadius: 10).fill(edge?.opacity(0.28) ?? T.fn.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(edge ?? T.fnEdge, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// a word's mark at the end of its row
struct MarkIcon: View {
    let mark: Int?
    /// the circle of a word not seen yet too
    var empty = false
    var body: some View {
        switch mark {
        case WordMark.known?: Image(systemName: "checkmark.circle.fill").foregroundStyle(T.knownEdge).accessibilityLabel(tr("認識"))
        case WordMark.familiar?: Image(systemName: "eye.circle.fill").foregroundStyle(T.familiarEdge).accessibilityLabel(tr("熟悉"))
        case WordMark.unknown?: Image(systemName: "star.circle.fill").foregroundStyle(T.unknownEdge).accessibilityLabel(tr("不熟"))
        default: if empty { Image(systemName: "circle").foregroundStyle(T.muted) }
        }
    }
}

/// under a bar: how many 認識, 熟悉, 不熟 and not seen, each with its colour in the bar (`tint`: a level's own colour)
struct MarkLegend: View {
    let count: MarkCount
    var tint: Color? = nil
    /// the ones not seen too (nil: the whole isn't a list)
    var new = true
    var body: some View {
        FlowLayout(spacing: 12, lineSpacing: 2) {
            dot(tint ?? T.progressBlue, tr("認識 \(count.active)"))
            dot(tint.map { $0.opacity(0.56) } ?? T.progressYellow, tr("熟悉 \(count.familiar)"))
            dot(tint.map { $0.opacity(0.28) } ?? T.progressOrange, tr("不熟 \(count.unknown)"))
            if new { dot(nil, tr("未看 \(count.new)")) }
        }
    }
    private func dot(_ c: Color?, _ t: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c ?? .clear).overlay(Circle().stroke(c == nil ? T.muted.opacity(0.6) : .clear, lineWidth: 1)).frame(width: 7, height: 7)
            Text(t).ffFont(.caption).monospacedDigit().foregroundStyle(T.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// the colour of a word list level: red, orange, yellow, green, green-blue, blue, purple, pink
func levelColor(_ level0: Int) -> Color {
    // character cards (100 + level, 108 = more characters): the colour of the same level;
    // 台語 常用 groups: the colours in turn
    let level = Lang.isFreqTopic(level0) ? (level0 % Lang.freqWordBase) % 8 + 1
        : (level0 > Lang.charTopicBase ? level0 - Lang.charTopicBase : level0)
    let colors: [UInt32] = [0xff5c5c, 0xff9a3c, 0xffd84a, 0x6fdc7f, 0x3fd6c6, 0x4f8dff, 0xa66bff, 0xff7ac6]
    return Color(hex: colors[max(0, level - 1) % colors.count])
}
