import SwiftUI
import UIKit

/// A stack of cards: drag right = 認識 (known), drag left = 不熟 (unknown), and down = 熟悉 where there's `onDown`. A
/// card swiped away falls apart into little squares: green ones floating up on the right (認識), red ones dropping down
/// on the left (不熟), yellow ones sinking (熟悉).
struct SwipeStack: View {
    let cards: [Card]                       // top card first
    let onSwipe: (Card, Bool) -> Void       // true = right (known)
    /// swiped down: 熟悉 (nil: only left and right)
    var onDown: ((Card) -> Void)? = nil
    /// the buttons (and ← → ↓): swipe the top card that way
    var fling: Fling? = nil
    enum Way { case left, right, down }
    struct Fling: Equatable { let way: Way; let id = UUID() }
    /// the cards' look (詞典's card: its own; nil = 新詞's)
    var face: ((Card) -> AnyView)? = nil
    @EnvironmentObject var store: Store
    @State private var offset: CGSize = .zero
    @State private var touch: CGPoint?
    @State private var bursts: [CardBurst] = []
    /// the top card's picture, made a moment after it comes up (see CardPicture)
    @State private var picture: (key: String, pic: CardPicture)?

    var body: some View {
        GeometryReader { g in
            ZStack {
                ForEach(Array(cards.prefix(3).enumerated()).reversed(), id: \.element.id) { i, card in
                    Group {
                        if let face { face(card) } else { WordCard(card: card, isTop: i == 0) }
                    }
                        .overlay {
                            if i == 0 { CardLight(swipe: max(-1, min(1, offset.width / 140)), down: goingDown ? min(1, offset.height / 140) : 0, touch: touch) }
                        }
                        .overlay(alignment: .top) { if i == 0 { stamp } }
                        .scaleEffect(i == 0 ? 1 : 1 - CGFloat(i) * 0.04)
                        .offset(y: CGFloat(i) * 14)
                        // (only the stack moves up; the rest of the screen changes without animating)
                        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: i)
                        .offset(i == 0 ? offset : .zero)
                        .rotationEffect(.degrees(i == 0 ? Double(offset.width / 18) : 0))
                        .allowsHitTesting(i == 0)
                        // (the cards under the top one: out of reach of VoiceOver, Voice Control and the Mac's
                        // accessibility too, which pressed the 詳細 of a card underneath: 天平's opened 玄機)
                        .accessibilityHidden(i != 0)
                        .gesture(drag(card, size: g.size))
                        .zIndex(Double(10 - i))
                        .transition(.identity)          // (it turns into the squares instead)
                }
                // (much bigger than the stack, so the squares can fly off over the whole screen)
                // (only while something is falling apart: it's a big picture to keep around)
                if !bursts.isEmpty {
                    CardDust(bursts: bursts, pad: CardDust.pad)
                        .padding(-CardDust.pad)
                        .allowsHitTesting(false).zIndex(20)
                }
            }
            .onChange(of: fling) { _, f in
                if let f, let top = cards.first { fly(top, f.way, size: g.size) }
            }
            // the top card's picture, once the last one has finished falling apart (so nothing stutters)
            .task(id: cards.first.map { "\($0.k)|\(Int(g.size.width))x\(Int(g.size.height))|\(ToneColors.system)" }) {
                guard let top = cards.first, g.size.width > 0 else { return }
                let key = "\(top.k)|\(Int(g.size.width))x\(Int(g.size.height))|\(ToneColors.system)"
                if picture?.key == key { return }
                try? await Task.sleep(nanoseconds: 700_000_000)
                while !bursts.isEmpty || touch != nil {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    if Task.isCancelled { return }
                }
                guard !Task.isCancelled else { return }
                picture = (key, face.map { CardPicture.make(top, g.size, store, $0(top).environmentObject(store)) }
                               ?? CardPicture.make(top, g.size, store))
            }
        }
    }

    private var stamp: some View {
        let right = offset.width > 0, low = goingDown
        let amount = min((low ? offset.height : abs(offset.width)) / 110, 1)
        return Text(low ? trs("熟悉") : right ? trs("認識") : trs("不熟"))
            .ffFont(.title, .heavy)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .foregroundStyle(low ? T.familiarInk : right ? T.knownInk : T.unknownInk)
            .background(RoundedRectangle(cornerRadius: 12).fill((low ? T.familiarFill : right ? T.knownFill : T.unknownFill).opacity(0.9)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(low ? T.familiarEdge : right ? T.knownEdge : T.unknownEdge, lineWidth: 3))
            .rotationEffect(.degrees(low ? 0 : right ? -10 : 10))
            .padding(.top, 24)
            .opacity(amount)
            .allowsHitTesting(false)
    }

    /// pulled down more than sideways
    private var goingDown: Bool { onDown != nil && offset.height > abs(offset.width) * 1.2 }

    private func drag(_ card: Card, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in offset = v.translation; touch = v.location }
            .onEnded { v in
                touch = nil
                let w = v.translation.width + v.predictedEndTranslation.width * 0.25
                let h = v.translation.height + v.predictedEndTranslation.height * 0.25
                if goingDown {
                    if h > 130 { fly(card, .down, size: size) }
                    else { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { offset = .zero } }
                } else if abs(w) > 120 { fly(card, w > 0 ? .right : .left, size: size) }
                else { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { offset = .zero } }
            }
    }

    /// the card falls apart where it is, and the next one comes up right away
    private func fly(_ card: Card, _ way: Way, size: CGSize) {
        let key = "\(card.k)|\(Int(size.width))x\(Int(size.height))|\(ToneColors.system)"
        let pic = picture?.key == key ? picture!.pic : CardPicture.plain(card, size, store)
        let b = CardBurst(pic, way, offset: offset, angle: Double(offset.width / 18) * .pi / 180)
        bursts.append(b)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { offset = .zero; touch = nil }
        if way == .down { onDown?(card) } else { onSwipe(card, way == .right) }
        let id = b.id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(CardBurst.life * 1_000_000_000) + 100_000_000)
            bursts.removeAll { $0.id == id }
        }
    }
}

/// a card's picture as a grid of little squares (one colour each), made ahead of time: drawing the card into a
/// picture takes a moment, so it's done while nothing moves, not when the card is swiped
struct CardPicture {
    let size: CGSize
    let cell: CGFloat
    let cols: Int, rows: Int
    let colors: [SIMD4<Float>]
    /// 聲調顏色: the word's tone colours; empty = green / yellow / red
    let tones: [SIMD3<Float>]

    private static func grid(_ size: CGSize) -> (CGFloat, Int, Int) {
        let cell: CGFloat = max(8, min(13, size.width / 42))
        return (cell, max(1, Int(size.width / cell)), max(1, Int(size.height / cell)))
    }
    private static var base: SIMD3<Float> {
        let c = UIColor(T.fn).cgColor.components ?? [0.17, 0.17, 0.18, 1]
        return SIMD3<Float>(Float(c[0]), Float(c.count > 2 ? c[1] : c[0]), Float(c.count > 2 ? c[2] : c[0]))
    }

    /// the card drawn into a picture, made as small as the grid (one pixel = one square)
    @MainActor static func make(_ card: Card, _ size: CGSize, _ store: Store) -> CardPicture {
        make(card, size, store, WordCard(card: card, isTop: true).environmentObject(store))
    }
    /// any card's look drawn into a picture (the side cards of the characters)
    @MainActor static func make<V: View>(_ card: Card, _ size: CGSize, _ store: Store, _ view: V) -> CardPicture {
        let (cell, cols, rows) = grid(size)
        var px = [UInt8](repeating: 0, count: cols * rows * 4)
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        r.scale = 0.5
        if let img = r.cgImage {
            px.withUnsafeMutableBytes { buf in
                if let ctx = CGContext(data: buf.baseAddress, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: cols * 4,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.interpolationQuality = .medium
                    ctx.draw(img, in: CGRect(x: 0, y: 0, width: cols, height: rows))
                }
            }
        }
        return build(size, cell, cols, rows, px, tones(card, store))
    }

    /// no picture yet (swiped very quickly): the card's own colour
    @MainActor static func plain(_ card: Card, _ size: CGSize, _ store: Store) -> CardPicture {
        let (cell, cols, rows) = grid(size)
        return build(size, cell, cols, rows, nil, tones(card, store))
    }

    private static func build(_ size: CGSize, _ cell: CGFloat, _ cols: Int, _ rows: Int, _ px: [UInt8]?, _ tones: [SIMD3<Float>]) -> CardPicture {
        let bb = base
        var cs: [SIMD4<Float>] = []
        cs.reserveCapacity(cols * rows)
        let rr = Float(28 / cell)
        for y in 0..<rows {
            for x in 0..<cols {
                // outside the rounded corners: nothing
                let fx = Float(x) + 0.5, fy = Float(y) + 0.5
                let rx = min(fx, Float(cols) - fx), ry = min(fy, Float(rows) - fy)
                var inside = true
                if rx < rr && ry < rr { let dx = rr - rx, dy = rr - ry; inside = dx * dx + dy * dy <= rr * rr }
                var c = bb
                if let px {
                    // (a bitmap's first row in memory is the picture's top row: read the other way round, the card
                    // turned upside down just as it fell apart)
                    let o = (y * cols + x) * 4
                    let a = Float(px[o + 3]) / 255
                    c = SIMD3<Float>(Float(px[o]), Float(px[o + 1]), Float(px[o + 2])) / 255 + bb * (1 - a)
                }
                cs.append(SIMD4<Float>(c.x, c.y, c.z, inside ? 1 : 0))
            }
        }
        return CardPicture(size: size, cell: cell, cols: cols, rows: rows, colors: cs, tones: tones)
    }

    /// the word's characters in their tone colours (only when 聲調顏色 is on)
    @MainActor private static func tones(_ card: Card, _ store: Store) -> [SIMD3<Float>] {
        guard ToneColors.system != 0 else { return [] }
        var ts: [SIMD3<Float>] = []
        let han = store.cardHan(card, UserDefaults.standard.object(forKey: "place") as? Int ?? -1, base: T.linkInk)
        for run in han.runs {
            guard let fg = run.swiftUI.foregroundColor else { continue }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(fg).getRed(&r, green: &g, blue: &b, alpha: &a)
            let n = han[run.range].characters.filter { !$0.isWhitespace }.count
            for _ in 0..<n { ts.append(SIMD3<Float>(Float(r), Float(g), Float(b))) }
        }
        return ts
    }
}

/// a card falling apart: its picture's squares, each with its own way to go
struct CardBurst: Identifiable {
    let id = UUID()
    let start = Date()
    let way: SwipeStack.Way
    let offset: CGSize
    let angle: Double
    let pic: CardPicture
    let rnd: [SIMD4<Float>]
    static let life: Double = 1.1
    var size: CGSize { pic.size }

    init(_ pic: CardPicture, _ way: SwipeStack.Way, offset: CGSize, angle: Double) {
        self.pic = pic; self.way = way; self.offset = offset; self.angle = angle
        rnd = (0..<(pic.cols * pic.rows)).map { _ in
            SIMD4<Float>(Float.random(in: 0...1), Float.random(in: 0...1), Float.random(in: 0...1), Float.random(in: 0...1))
        }
    }
}

/// draws the falling-apart cards
struct CardDust: View {
    let bursts: [CardBurst]
    /// how far past the stack it draws
    var pad: CGFloat = 0
    static let pad: CGFloat = 700
    // 認識: green; 熟悉: yellow; 不熟: red
    private static let green = SIMD3<Float>(0.36, 0.86, 0.52)
    private static let yellow = SIMD3<Float>(1.0, 0.83, 0.30)
    private static let red = SIMD3<Float>(1.0, 0.42, 0.40)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: bursts.isEmpty)) { tl in
            Canvas(rendersAsynchronously: true) { ctx, size in
                let now = tl.date
                for b in bursts { draw(b, now.timeIntervalSince(b.start), in: &ctx, size) }
            }
            // drawn on the graphics chip (Metal), not by the processor: the drawing covers the whole screen, and the
            // moving backgrounds underneath are busy too
            .drawingGroup()
        }
    }

    private func draw(_ b: CardBurst, _ t: Double, in ctx: inout GraphicsContext, _ size: CGSize) {
        guard t >= 0, t < CardBurst.life else { return }
        // (the card was moved, then turned about the middle of the stack)
        let cx = Double(size.width) / 2, cy = Double(size.height) / 2      // (the padding is the same all round)
        let ox = Double(b.offset.width), oy = Double(b.offset.height)
        let bw = Double(b.size.width), bh = Double(b.size.height)
        let ca = cos(b.angle), sa = sin(b.angle)
        let tint = b.way == .right ? Self.green : b.way == .down ? Self.yellow : Self.red
        let tones = b.pic.tones
        let c = Double(b.pic.cell)
        let cols = b.pic.cols, rows = b.pic.rows
        for y in 0..<rows {
            for x in 0..<cols {
                let i = y * cols + x
                let col = b.pic.colors[i]
                if col.w == 0 { continue }
                let r = b.rnd[i]
                let u = (Double(x) + 0.5) / Double(cols)          // 0 = left, 1 = right
                let v = (Double(y) + 0.5) / Double(rows)          // 0 = top, 1 = bottom
                // the side it's going to goes first, like a wind blowing it away
                let delay = (b.way == .down ? (1 - v) : b.way == .right ? (1 - u) : u) * 0.28 + Double(r.x) * 0.12
                let s = t - delay
                // the square's place on the card (turned and moved like the card)
                let lx = (Double(x) + 0.5) * c - bw / 2 + ox, ly = (Double(y) + 0.5) * c - bh / 2 + oy
                var px = cx + lx * ca - ly * sa, py = cy + lx * sa + ly * ca
                var alpha = 1.0, k: Float = 0, sc = 1.0
                if s > 0 {
                    k = Float(min(s / 0.22, 1))                         // the colour turns green / yellow / red
                    let left = CardBurst.life - delay
                    alpha = max(0, 1 - s / max(left, 0.3))
                    sc = 1 - 0.45 * s / max(left, 0.3)
                    if b.way == .down {
                        // down, spreading a little, like sand
                        px += (Double(r.y) - 0.5) * 120 * s + sin(s * 6 + Double(r.z) * 6) * 5
                        py += (70 + Double(r.w) * 130) * s + 360 * s * s
                    } else if b.way == .right {
                        // up and away to the right, faster and faster, swaying a little
                        px += (40 + Double(r.y) * 110) * s + sin(s * 7 + Double(r.z) * 6) * 6
                        py -= (60 + Double(r.w) * 120) * s + 260 * s * s
                    } else {
                        // out to the left, then falling
                        px -= (50 + Double(r.y) * 120) * s
                        py += (-40 + Double(r.w) * 60) * s + 620 * s * s
                    }
                }
                // 聲調顏色 on: the word's tone colours, mixed all over the card (each square takes one of them)
                let to = tones.isEmpty ? tint : tones[min(Int(r.z * Float(tones.count)), tones.count - 1)]
                let rgb = SIMD3<Float>(col.x, col.y, col.z) * (1 - k) + to * k
                let w = c * sc
                ctx.fill(Path(CGRect(x: px - w / 2, y: py - w / 2, width: w, height: w)),
                         with: .color(Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z)).opacity(alpha)))
            }
        }
    }
}

/// ✕ / ↺ / 熟悉 / ✓ buttons under a stack
struct SwipeButtons: View {
    var leftLabel = trs("不熟")
    var rightLabel = trs("認識")
    var canUndo = false
    var onLeft: () -> Void
    var onRight: () -> Void
    var onUndo: (() -> Void)? = nil
    /// 熟悉, between ↺ and ✓ (nil: none)
    var onDown: (() -> Void)? = nil
    /// 卷軸: the arrows of moving a word up (認識) or down (不熟)
    var scroll = false

    var body: some View {
        HStack(spacing: onDown == nil ? 22 : 16) {
            // (← → on a keyboard: ArrowKeys on the deck, which comes before iPadOS's own use of the arrows)
            round(scroll ? "arrow.down" : "xmark", leftLabel, T.unknownFill, T.unknownEdge, T.unknownInk, onLeft)
            if let onUndo {
                Button(action: onUndo) {
                    Image(systemName: "arrow.uturn.backward")
                        .scaledFont(18, weight: .bold)
                        .frame(width: 46, height: 46)
                        .foregroundStyle(canUndo ? T.oliveInk : T.fnEdge)
                        .glassSurface(Circle(), tint: T.fn.opacity(0.4), interactive: true)
                }.tip("復原")
                .disabled(!canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .accessibilityLabel(tr("復原"))
            }
            if let onDown {
                // (as small as ↺)
                Button(action: onDown) {
                    Image(systemName: "eye")
                        .scaledFont(18, weight: .bold)
                        .frame(width: 46, height: 46)
                        .foregroundStyle(T.familiarInk)
                        .glassSurface(Circle(), tint: T.familiarEdge.opacity(0.55), interactive: true, fallback: T.familiarFill, edge: T.familiarEdge)
                }.tip("熟悉")
                .accessibilityLabel(tr("熟悉"))
            }
            round(scroll ? "arrow.up" : "checkmark", rightLabel, T.knownFill, T.knownEdge, T.knownInk, onRight)
        }
        // one piece of Liquid Glass across the three
        .padding(.horizontal, 14).padding(.vertical, 8)
        .modifier(GlassBar())
    }

    private func round(_ icon: String, _ label: String, _ fill: Color, _ edge: Color, _ ink: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).scaledFont(22, weight: .heavy)
                Text(label).ffFont(.caption2, .bold).buttonName()
                    .frame(maxWidth: UILang.english ? 58 : nil)
            }
            .frame(width: 68, height: 68)
            .foregroundStyle(ink)
            .glassSurface(Circle(), tint: edge.opacity(0.55), interactive: true, fallback: fill, edge: edge)
        }.tip(label)
        .accessibilityLabel(label)
    }
}

/// 新詞: go through the dictionary, most common words first.
struct NewDeckView: View {
    @EnvironmentObject var store: Store
    @AppStorage("autoPlay") private var autoPlay = false
    @AppStorage("autoPlayTimes") private var autoPlayTimes = 1
    @AppStorage("topic") private var taigiTopic = -1
    /// 華語: an HSK level (-1 = all of them, level by level)
    @AppStorage("zhTopic") private var zhTopic = -1
    private var topicBinding: Binding<Int> { store.isZh ? $zhTopic : $taigiTopic }
    private var topic: Int { store.isZh ? zhTopic : taigiTopic }
    @State private var size: CGSize = .zero
    /// a phone on its side: the ✕ ↺ ✓ buttons shown (they're put away to start with)
    @AppStorage("sidewaysButtons") private var sideButtons = false
    /// room for the characters' cards on both sides of the big card: an iPad, or a phone on its side
    /// (卷軸: none; the scroll is wide itself)
    private var wideSides: Bool { AppTheme.current != .scroll && (size.width >= 1150 || (size.width > size.height && size.width >= 560)) }
    private var sideWidth: CGFloat { size.width >= 1150 ? 290 : max(150, (size.width - 80) * 0.27) }
    /// a phone on its side: smaller side cards
    private var smallSides: Bool { size.height < 520 }
    @Environment(\.horizontalSizeClass) private var hSize
    /// 寫整個詞: the card whose word is being written
    @State private var writing: Card?
    /// a phone on its side (short and wide)
    private var sideways: Bool { size.width > size.height && size.height < 520 && size.height > 0 }

    var body: some View {
        let queue = store.newQueue(4, topic: topic)
        VStack(spacing: sideways ? 0 : 18) {
            // (a phone on its side: no counts, no buttons, no tab bar; just the cards)
            if !sideways {
                // (華語 / 英語: the word list's name first: these are its words and character cards, not all the
                // words you know (我的進度 counts those, so its 認識 is bigger))
                let list = (store.lang == 1 || store.isEn) && store.zhList < Lang.listNames.count ? Lang.listNames[store.zhList] + "　" : ""
                Text(list + tr("已看 \(store.listSeen) / \(store.cards.count)　認識 \(store.listKnown - store.listFamiliar)　熟悉 \(store.listFamiliar)　不熟 \(store.listUnknown)"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
            }
            if queue.isEmpty {
                Spacer()
                Text(FreqLevels.level(ofTopic: topic) != nil ? trs("此級已看完！") : topic < 0 ? trs("全部看完！") : trs("此主題已看完！")).ffFont(.title3).foregroundStyle(T.muted)
                Spacer()
            } else {
                HStack(alignment: .top, spacing: smallSides ? 14 : 24) {
                    // iPad (wide enough), 華語: the word's characters beside the card
                    if wideSides, let top = queue.first {
                        VStack(spacing: 12) {
                            CharSideColumn(word: top, side: 0, small: smallSides)
                            // an iPad: write the whole word on the card
                            if hSize == .regular && Store.canWrite(top.h) {
                                Button { writing = top } label: {
                                    Label(tr("寫整個詞"), systemImage: "pencil.line").ffFont(.subheadline, .semibold)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }.tip("寫整個詞")
                                .softButton()
                            }
                        }
                        .frame(width: sideWidth)
                    }
                    DeckArea(cards: queue, onSwipe: { card, right in
                        store.mark(card, known: right)
                    }, undo: {
                        store.undo()
                    }, buttons: !sideways || sideButtons,
                    remark: { card, to in store.mark(card, to) },
                    onDown: { card in store.mark(card, WordMark.familiar) })
                    .frame(maxWidth: AppTheme.current == .scroll ? .infinity : 560)
                    .environment(\.compactCard, sideways)
                    // (the big card goes over the side cards when it's swiped)
                    .zIndex(1)
                    // a phone on its side: a small button to bring the ✕ ↺ ✓ buttons out, or put them away
                    .overlay(alignment: .bottomTrailing) {
                        if sideways {
                            Button { withAnimation(.snappy) { sideButtons.toggle() } } label: {
                                Image(systemName: sideButtons ? "chevron.down" : "chevron.up")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(T.muted)
                                    .frame(width: 32, height: 32)
                                    .background(Circle().fill(.ultraThinMaterial))
                                    .background(Circle().fill(T.fn.opacity(0.35)))
                                    .overlay(Circle().stroke(T.fnEdge.opacity(0.6), lineWidth: 1))
                            }.tip("收起按鈕")
                            .buttonStyle(SwellButtonStyle())
                            .offset(x: 18, y: 4)
                            .accessibilityLabel(sideButtons ? trs("收起按鈕") : trs("顯示按鈕"))
                        }
                    }
                    if wideSides, let top = queue.first { CharSideColumn(word: top, side: 1, small: smallSides).frame(width: sideWidth) }
                }
            }
        }
        .padding()
        .frame(maxWidth: AppTheme.current == .scroll ? .infinity : (wideSides ? 1260 : 560))
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .fullScreenCover(item: $writing) { WordWriteSheet(card: $0).environmentObject(store) }
        .toolbar(sideways ? .hidden : .automatic, for: .tabBar)
        .animation(.snappy, value: sideways)
        .appBackground()
        .rootPage(tr("新詞")) {
            Menu {
                if store.lang == 1 || store.isEn {
                    Picker(tr("詞表"), selection: $store.zhList) {
                        ForEach(0..<Lang.listNames.count, id: \.self) { Text(trs(Lang.listNames[$0])).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                // 台語: the most common words / characters, 500 at a time (at the top)
                if !store.isZh && !store.freqTopics.isEmpty {
                    Menu(tr("常用詞（每組 \(Lang.freqSize) 個）")) {
                        Picker(tr("常用詞"), selection: topicBinding) {
                            ForEach(store.freqTopics.filter { $0.id < Lang.freqCharBase }) { t in Text(t.name).tag(t.id) }
                        }
                        .pickerStyle(.inline)
                    }
                    Menu(tr("常用字（每組 \(Lang.freqSize) 個）")) {
                        Picker(tr("常用字"), selection: topicBinding) {
                            ForEach(store.freqTopics.filter { $0.id >= Lang.freqCharBase }) { t in Text(t.name).tag(t.id) }
                        }
                        .pickerStyle(.inline)
                    }
                }
                // 常用度: the whole dictionary's new words, in the five steps of the bars beside each word
                Menu(tr("常用度（整本詞典）")) {
                    Picker(tr("常用度"), selection: topicBinding) {
                        ForEach([5, 4, 3, 2, 1], id: \.self) { l in
                            Text("\(FreqLevels.name(l))（\(FreqLevels.range(l))）").tag(FreqLevels.topic(l))
                        }
                    }
                    .pickerStyle(.inline)
                }
                Picker(store.lang >= 2 ? trs("常用詞") : (store.isZh ? trs("等級") : trs("主題")), selection: topicBinding) {
                    Text(store.lang == 1 ? trs("全部（依等級）") : trs("全部（依常用度）")).tag(-1)
                    ForEach(store.topics.filter { !store.isZh || $0.id < Lang.charTopicBase }) { t in Text(tr("\(t.name)（\(t.count)）")).tag(t.id) }
                }
                // 華語: the character cards, one level at a time
                let charTopics = store.isZh ? store.topics.filter { $0.id > Lang.charTopicBase } : []
                if !charTopics.isEmpty {
                    Picker(tr("漢字"), selection: topicBinding) {
                        ForEach(charTopics) { t in Text(tr("\(t.name)（\(t.count)）")).tag(t.id) }
                    }
                    .pickerStyle(.inline)
                }
            } label: {
                Label(topicTitle, systemImage: "square.stack.3d.up").labelStyle(.titleAndIcon)
                    .ffFont(.subheadline, .semibold)
                    .lineLimit(1)
                    .frame(maxWidth: 130)        // (a long group name doesn't push the other buttons away)
            }.tip("#卡片來源")
        }
        .onChange(of: queue.first?.k) { _, _ in
            // (設定 → 聲音: as many times as chosen)
            Player.shared.cancelRepeat()
            if autoPlay, let a = queue.first?.audio { Player.shared.playTimes(a, autoPlayTimes) }
        }
    }
}

extension NewDeckView {
    /// (in the top bar; in English short enough to be read there: Words 1–500)
    var topicTitle: String {
        guard UILang.english else { return topicName }
        return topicName.replacingOccurrences(of: "Common words", with: "Words").replacingOccurrences(of: "Common characters", with: "Chars")
            .replacingOccurrences(of: "Characters · ", with: "Chars ").replacingOccurrences(of: "more common ones", with: "more")
    }
    var topicName: String {
        if let l = FreqLevels.level(ofTopic: topic) { return FreqLevels.name(l) }
        return (store.topics + store.freqTopics).first(where: { $0.id == topic })?.name ?? (store.lang == 1 || store.isEn ? Lang.listNames[min(max(store.zhList, 0), Lang.listNames.count - 1)] + "・" + trs("全部") : trs("全部"))
    }
}

/// a stack plus its buttons
struct DeckArea: View {
    let cards: [Card]
    var leftLabel = trs("不熟")
    var rightLabel = trs("認識")
    let onSwipe: (Card, Bool) -> Void
    var undo: (() -> Void)? = nil
    /// the ✕ ↺ ✓ buttons (not on a phone on its side: there's no room)
    var buttons = true
    /// 卷軸: a word marked before changed with a tap (nil: it can only be looked at)
    var remark: ((Card, Int) -> Void)? = nil
    /// swiped down, or the button between ↺ and ✓: 熟悉 (nil: there's none)
    var onDown: ((Card) -> Void)? = nil
    @EnvironmentObject var store: Store

    @State private var fling: SwipeStack.Fling?
    /// (復原 pressed: 卷軸 takes its last marked word back)
    @State private var undoTick = 0
    /// (⇧ on a keyboard: the top card's 詳細, ⇧ again closes it)
    @State private var detail: Card?

    var body: some View {
        VStack(spacing: 18) {
            if AppTheme.current == .scroll {
                // 卷軸: the words as a scroll's columns, marked by moving them up (認識) or down (不熟)
                ScrollDeck(cards: cards, onSwipe: onSwipe, fling: fling, onDown: onDown, remark: remark, undoTick: undoTick,
                           upLabel: rightLabel, downLabel: leftLabel)
                    .frame(maxHeight: 720).frame(maxHeight: .infinity)
            } else {
                SwipeStack(cards: cards, onSwipe: onSwipe, onDown: onDown, fling: fling).frame(maxHeight: 680).frame(maxHeight: .infinity)
            }
            if !cards.isEmpty && buttons {
                // the buttons swipe the card too (so it falls apart the same way)
                SwipeButtons(leftLabel: leftLabel, rightLabel: rightLabel, canUndo: store.canUndo,
                             onLeft: { fling = .init(way: .left) },
                             onRight: { fling = .init(way: .right) },
                             onUndo: undo.map { u in { u(); undoTick += 1 } },
                             onDown: onDown == nil ? nil : { fling = .init(way: .down) },
                             scroll: AppTheme.current == .scroll)
            }
        }
        // ← and → on a keyboard (iPad, Mac): the card swiped left / right, like the buttons; ⇧ the top card's 詳細
        // (open / closed); ⌫ undoes the last card
        .background {
            ArrowKeys(active: !cards.isEmpty, top: cards.first?.k ?? "",
                      onArrow: { right in fling = .init(way: right ? .right : .left) },
                      onDown: onDown == nil ? nil : { fling = .init(way: .down) },
                      onShift: {
                          if detail != nil { detail = nil }
                          else if !ArrowKeys.closeSheet() { detail = cards.first }
                      },
                      onBack: store.canUndo ? undo.map { u in { u(); undoTick += 1 } } : nil,
                      // (P: the top card's sound)
                      onPlay: { if let a = cards.first?.audio { Player.shared.play(a) } })
                .frame(width: 0, height: 0)
        }
        .sheet(item: $detail) { c in CardSheet(card: c).environmentObject(store) }
    }
}

/// ← and → on a hardware keyboard. iPadOS keeps the plain arrow keys for scrolling and moving the keyboard focus, so a
/// SwiftUI keyboard shortcut on them never comes; key commands with priority over the system's do. An invisible view
/// that takes the keyboard while the deck is showing (and gives it up to a text field you tap: it takes it back only
/// when no text is being typed)
struct ArrowKeys: UIViewRepresentable {
    var active: Bool
    var top: String                     // (the card on top: a new one, the keyboard taken back if it was lost)
    var onArrow: (Bool) -> Void
    /// ↓ (熟悉)
    var onDown: (() -> Void)? = nil
    /// ⇧ pressed and let go by itself (not with another key)
    var onShift: (() -> Void)? = nil
    /// ⌫
    var onBack: (() -> Void)? = nil
    /// P
    var onPlay: (() -> Void)? = nil

    func makeUIView(context: Context) -> KeyView { KeyView() }
    func updateUIView(_ v: KeyView, context: Context) {
        v.onArrow = onArrow
        v.onDown = onDown
        v.onShift = onShift
        v.onBack = onBack
        v.onPlay = onPlay
        v.active = active
        DispatchQueue.main.async { v.claim() }
    }

    /// a sheet open over the deck (a card's own 詳細 button's): closed; false when there was none
    @MainActor static func closeSheet() -> Bool {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController,
              let p = root.presentedViewController else { return false }
        p.dismiss(animated: true)
        return true
    }

    final class KeyView: UIView {
        var onArrow: (Bool) -> Void = { _ in }
        var onDown: (() -> Void)?
        var onShift: (() -> Void)?
        var onBack: (() -> Void)?
        var onPlay: (() -> Void)?
        var active = true
        private var shiftAlone = false
        override var canBecomeFirstResponder: Bool { active }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { DispatchQueue.main.async { self.claim() } }
        }
        /// takes the keyboard, unless someone is typing
        func claim() {
            guard active, window != nil, !isFirstResponder else { return }
            if let r = KeyView.current, r is UITextInput { return }
            becomeFirstResponder()
        }
        /// (nothing open over the deck: a word's page, a sheet. Arrows there aren't the deck's)
        private var onTop: Bool {
            guard var top = window?.rootViewController else { return false }
            while let p = top.presentedViewController { top = p }
            return isDescendant(of: top.view)
        }
        override var keyCommands: [UIKeyCommand]? {
            guard active, onTop else { return nil }
            return ([UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow] + (onDown == nil ? [] : [UIKeyCommand.inputDownArrow])).map { input in
                let c = UIKeyCommand(input: input, modifierFlags: [], action: #selector(arrow(_:)))
                c.wantsPriorityOverSystemBehavior = true
                return c
            }
        }
        // ⇧ by itself: down and up with no other key between (⇧ with a letter is someone typing)
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if let k = presses.first?.key, k.keyCode == .keyboardLeftShift || k.keyCode == .keyboardRightShift {
                shiftAlone = true
                return
            }
            shiftAlone = false
            if let k = presses.first?.key, k.keyCode == .keyboardDeleteOrBackspace, active, onTop, let b = onBack {
                b(); return
            }
            // (P by itself: the top card's sound)
            if let k = presses.first?.key, k.keyCode == .keyboardP, k.modifierFlags.intersection([.command, .control, .alternate]).isEmpty,
               active, onTop, let p = onPlay {
                p(); return
            }
            super.pressesBegan(presses, with: event)
        }
        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if let k = presses.first?.key, k.keyCode == .keyboardLeftShift || k.keyCode == .keyboardRightShift {
                if shiftAlone, active { onShift?() }
                shiftAlone = false
                return
            }
            super.pressesEnded(presses, with: event)
        }
        @objc private func arrow(_ c: UIKeyCommand) {
            guard active, onTop else { return }
            if c.input == UIKeyCommand.inputDownArrow { onDown?(); return }
            onArrow(c.input == UIKeyCommand.inputRightArrow)
        }

        // (the first responder now: found by sending an action nobody but it answers)
        private static weak var found: UIResponder?
        static var current: UIResponder? {
            found = nil
            UIApplication.shared.sendAction(#selector(UIResponder.ffFindFirstResponder), to: nil, from: nil, for: nil)
            return found
        }
        fileprivate static func setFound(_ r: UIResponder) { found = r }
    }
}

extension UIResponder {
    @objc fileprivate func ffFindFirstResponder() { ArrowKeys.KeyView.setFound(self) }
}

/// a capsule of Liquid Glass behind a row of buttons (iOS 26; frosted glass before)
struct GlassBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer { content.glassEffect(.regular, in: Capsule()) }.environment(\.noHoverGlow, true)
        } else {
            content
                .background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        }
    }
}

// MARK: - iPad, 新詞: the characters of the word beside the card

/// a character of the word on the card, as a small card of its own: the character, its reading and meanings.
/// Swipe it to mark the character card 認識 / 不熟; it falls apart like the big card and comes back (it's part of
/// the word on the big card, which stays until that one is swiped).
struct CharSideCard: View {
    let card: Card
    /// a phone on its side: smaller
    var small = false
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(ZhMeaning.pairKey) private var pair = 0

    private var ch: String { Lang.charOf(card.k) ?? card.h }
    private var hasSwedish: Bool { store.zhEntry(card).map { !$0.svList.isEmpty } ?? false }
    private var english: [String]? {
        // (the English of the reading on the card: 中 ㄓㄨㄥˋ "to hit (the mark)", not 中 ㄓㄨㄥ "China")
        guard card.isZh, zhEnglish || pair == 2, let d = store.zh,
              let e = card.zs?.first.flatMap({ d.entry(char: ch, zy: $0) }) ?? ZhCharSheet.entry(d, ch) else { return nil }
        return e.enList.isEmpty ? nil : e.foreign
    }

    var body: some View {
        HStack(alignment: .top, spacing: small ? 8 : 14) {
            VStack(spacing: 4) {
                Text(store.cardHan(card, place, base: T.linkInk)).toneGlow()
                    .scaledFont(small ? 38 : 56, weight: .medium)
                    // (瑞典語: a word, not a character)
                    .lineLimit(1).minimumScaleFactor(0.35)
                Text(store.cardRom(card, rom, place)).latFont(small ? 15 : 20).toneGlow().foregroundStyle(T.readingInk)
                    .lineLimit(1).minimumScaleFactor(0.5)
                // the character card's place now
                switch store.status(card) {
                case 1?: Chip(text: tr("認識"), fill: T.knownFill, edge: T.knownEdge, ink: T.knownInk)
                case WordMark.familiar?: Chip(text: tr("熟悉"), fill: T.familiarFill, edge: T.familiarEdge, ink: T.familiarInk)
                case 2?: Chip(text: tr("不熟"), fill: T.unknownFill, edge: T.unknownEdge, ink: T.unknownInk)
                default: EmptyView()
                }
            }
            .frame(minWidth: small ? 48 : 70)
            VStack(alignment: .leading, spacing: small ? 3 : 6) {
                if let en = english {
                    ForEach(Array(en.prefix(small ? 3 : 4).enumerated()), id: \.offset) { i, t in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if ZhMeaning.swedish && hasSwedish { Chip(text: "\(i + 1)", fill: T.svFill, edge: T.svEdge, ink: T.svInk).monospacedDigit() } else { EnNum(n: i + 1) }
                            Text(t).ffFont(small ? .footnote : .subheadline).foregroundStyle(T.glyph).lineLimit(2)
                        }
                    }
                } else {
                    ForEach(Array(card.d.prefix(small ? 3 : 4).enumerated()), id: \.offset) { i, d in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            NumBadge(n: i + 1)
                            Text(shownDef(card.k, i, d.t)).ffFont(small ? .footnote : .subheadline).foregroundStyle(T.glyph).lineLimit(2)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(small ? 10 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(CardSurface(frosted: true))
        .contentShape(RoundedRectangle(cornerRadius: 28))
    }
}

/// a side card you can swipe: right = 認識, down = 熟悉, left = 不熟 (the character card); then it comes back
struct CharSideSwipe: View {
    let card: Card
    var small = false
    @EnvironmentObject var store: Store
    @State private var offset: CGSize = .zero
    @State private var bursts: [CardBurst] = []
    @State private var gone = false
    @State private var picture: (key: String, pic: CardPicture)?
    @State private var writing = false

    var body: some View {
        GeometryReader { g in
            ZStack {
                if !gone {
                    CharSideCard(card: card, small: small)
                        .overlay { CardLight(swipe: max(-1, min(1, offset.width / 110)), down: goingDown ? min(1, offset.height / 90) : 0, touch: nil) }
                        // write this character (手寫練習), then back to the cards
                        .overlay(alignment: .bottomTrailing) {
                            Button { writing = true } label: {
                                Image(systemName: "pencil.and.scribble")
                                    .font(.system(size: small ? 14 : 17, weight: .semibold))
                                    .foregroundStyle(T.muted)
                                    .frame(width: small ? 32 : 38, height: small ? 32 : 38)
                                    // (quiet: see-through, in the theme's own colours)
                                    .background(Circle().fill(.ultraThinMaterial))
                                    .background(Circle().fill(T.fn.opacity(0.35)))
                                    .overlay(Circle().stroke(T.fnEdge.opacity(0.6), lineWidth: 1))
                            }.tip("寫這個字")
                            .buttonStyle(SwellButtonStyle())
                            .padding(small ? 8 : 12)
                            .accessibilityLabel(tr("寫這個字"))
                        }
                        .offset(offset)
                        .rotationEffect(.degrees(Double(offset.width / 22)))
                        .gesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { offset = $0.translation }
                                .onEnded { v in
                                    let w = v.translation.width + v.predictedEndTranslation.width * 0.25
                                    let h = v.translation.height + v.predictedEndTranslation.height * 0.25
                                    if goingDown && h > 90 { fly(.down, size: g.size) }
                                    else if !goingDown && abs(w) > 90 { fly(w > 0 ? .right : .left, size: g.size) }
                                    else { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { offset = .zero } }
                                })
                        .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .identity))
                }
                if !bursts.isEmpty {
                    CardDust(bursts: bursts, pad: CardDust.pad).padding(-CardDust.pad).allowsHitTesting(false)
                }
            }
            .fullScreenCover(isPresented: $writing) {
                HandwritingView(only: [Lang.charOf(card.k) ?? card.h],
                                given: card.isZh ? [:] : [card.h: card]).environmentObject(store)
            }
            // its picture, made ahead of time (see CardPicture)
            .task(id: "\(card.k)|\(Int(g.size.width))x\(Int(g.size.height))|\(ToneColors.system)|\(store.status(card) ?? 0)") {
                let key = "\(card.k)|\(Int(g.size.width))x\(Int(g.size.height))|\(ToneColors.system)|\(store.status(card) ?? 0)"
                guard g.size.width > 0, picture?.key != key else { return }
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                picture = (key, CardPicture.make(card, g.size, store, CharSideCard(card: card, small: small).environmentObject(store)))
            }
        }
    }

    /// pulled down more than sideways: 熟悉
    private var goingDown: Bool { offset.height > abs(offset.width) * 1.2 }

    private func fly(_ way: SwipeStack.Way, size: CGSize) {
        let to = way == .down ? WordMark.familiar : way == .right ? WordMark.known : WordMark.unknown
        let pic = picture?.pic.size == size ? picture!.pic : CardPicture.plain(card, size, store)
        let b = CardBurst(pic, way, offset: offset, angle: Double(offset.width / 22) * .pi / 180)
        bursts.append(b)
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { gone = true; offset = .zero }
        // 華語: the character card; 台語: the character's own dictionary word (read as in the big card's word)
        if Lang.charOf(card.k) != nil { store.setCharMark(Lang.charOf(card.k) ?? card.h, to) }
        else { store.mark(card, to, undoable: false) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let id = b.id
        Task { @MainActor in
            // back again once the squares are mostly gone
            try? await Task.sleep(nanoseconds: 750_000_000)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { gone = false }
            try? await Task.sleep(nanoseconds: UInt64(CardBurst.life * 1_000_000_000) - 650_000_000)
            bursts.removeAll { $0.id == id }
        }
    }
}

/// the side cards of a word's characters: the 1st, 3rd, 5th… on the left (side 0), the 2nd, 4th, 6th… on the right
struct CharSideColumn: View {
    let word: Card
    let side: Int
    var small = false
    @EnvironmentObject var store: Store
    var body: some View {
        let cards = store.sideCards(word)
        VStack(spacing: small ? 10 : 16) {
            ForEach(Array(cards.enumerated()).filter { $0.offset % 2 == side }, id: \.offset) { _, c in
                CharSideSwipe(card: c, small: small).frame(height: small ? 140 : 210).id(word.k + "|" + c.k)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 台語: each character's most common reading (its first word in the word list, which is in order of use)
nonisolated(unsafe) private var twCharCache: (count: Int, map: [String: Card]) = (0, [:])

extension Store {
    /// 台語: a character as its own dictionary word, read the most common way
    func twCharCard(_ ch: String) -> Card? {
        guard !isZh else { return nil }
        if twCharCache.count != cards.count {
            var m: [String: Card] = [:]
            for c in cards where c.h.count == 1 && m[c.h] == nil { m[c.h] = c }
            twCharCache = (cards.count, m)
        }
        return twCharCache.map[ch]
    }

    /// 台語 手寫練習: the characters of your 不熟 and 認識 words (that have a word of their own), in the order learned
    func twCharSets() -> (unknown: [String], known: [String]) {
        var unknown: [String] = [], known: [String] = []
        var su = Set<String>(), sk = Set<String>()
        let keys = progress.status.filter { !Lang.isZhKey($0.key) && Lang.charOf($0.key) == nil }
            .sorted { (progress.added[$0.key] ?? 0) > (progress.added[$1.key] ?? 0) }
        for (k, v) in keys {
            for ch in Dict.hanOf(k).map(String.init) where Zhuyin.isHan(ch.unicodeScalars.first!) && twCharCard(ch) != nil {
                if v == 2, su.insert(ch).inserted { unknown.append(ch) }
                if WordMark.knows(v), sk.insert(ch).inserted { known.append(ch) }
            }
        }
        return (unknown.filter { !sk.contains($0) }, known.filter { !su.contains($0) })
    }

    /// the side cards of a word (2 characters or more): 華語, each character's card; 台語, each character's own
    /// word in the dictionary with the reading it has in this word (a character is often read several ways)
    func sideCards(_ word: Card) -> [Card] {
        // 瑞典語: each root's own word (be|tal|a: tala; sjuk|hus: sjuk, hus), when it isn't the word itself
        if word.isZh, let d = zh, d.isSv {
            // (英語: no morphemes, no side cards)
            if d.isEn { return [] }
            var seen = Set<String>()
            return SvMorpheme.parse(word.zs ?? []).filter { $0.kind == .root }.compactMap { m -> Card? in
                let w = m.word
                guard let e = d.svEntries(w).first(where: { $0.h.lowercased() == w && $0.k != word.k }) ?? d.svEntries(w).first(where: { $0.k != word.k }),
                      seen.insert(e.k).inserted else { return nil }
                return card(for: e.k)
            }
        }
        if word.isZh {
            // (from the key: the 正體 characters, also when 簡體 is shown)
            let han = word.k.split(separator: "\t").first.map(String.init) ?? word.h
            let chars = han.unicodeScalars.filter { Zhuyin.isHan($0) }.map(String.init)
            guard chars.count > 1 else { return [] }
            // each character read as in this word (中 in 中獎: ㄓㄨㄥˋ and its meanings, not ㄓㄨㄥ's)
            let tw = word.zs ?? [], lu = word.zl ?? []
            return chars.enumerated().compactMap { item -> Card? in
                let n = item.offset, ch = item.element
                guard let base = card(for: Lang.charKey(ch)) else { return nil }
                guard let d = zh, let i = d.charIndex[ch] else { return base }
                let mine = [n < tw.count ? tw[n] : "", n < lu.count ? lu[n] : ""]
                guard let r = d.readingIndex(i, mine), r > 0 else { return base }
                return d.charCard(i, list: zhList, reading: r)
            }
        }
        let han = Dict.hanOf(word.k).map(String.init)
        let codes = Dict.codesOf(word.k).split(separator: " ").map(String.init)
        guard han.count > 1, han.count == codes.count else { return [] }
        return zip(han, codes).compactMap { h, c in
            let k = h + "\t" + c
            if let x = card(for: k) { return x }
            // the same character and reading under another written form
            if let p = dict?.altParent[k], Dict.hanOf(p).count == 1 { return card(for: p) }
            return nil
        }
    }
}

/// a phone on its side: the big card is drawn smaller (there's little height)
private struct CompactCardKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var compactCard: Bool {
        get { self[CompactCardKey.self] }
        set { self[CompactCardKey.self] = newValue }
    }
}
