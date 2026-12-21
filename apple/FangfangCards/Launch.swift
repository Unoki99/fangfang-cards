import SwiftUI

// MARK: - 打開的時候: the app's icon, its tone marks lighting up one after another as the app gets ready
//
// Over everything while the app opens (nothing else shows until it's ready): the theme's background, and the icon's
// 方 with the eight tone marks around it, grey at first. Each lights up in its colour as the app gets further (what
// you know read, the dictionary opening); when the dictionary can be used the last ones light, 方 glows once, and it
// all fades away into the app.

struct LaunchView: View {
    /// it's ready: the rest light up, then it goes
    let ready: Bool
    /// (how far it is, 0…1: what you know read, then the dictionary)
    let progress: Double
    /// it starts going: the app comes in under it at the same time (no dark moment between)
    let onLeave: () -> Void
    let onDone: () -> Void

    /// (what `ready` and `progress` are now: the waiting below reads these, as the values the view was first made
    /// with stay the same in it — it waited for ever)
    @State private var isReady = false
    @State private var got = 0.0
    @State private var lit = 0
    @State private var glow = false
    @State private var leaving = false
    @State private var started = Date()

    /// the icon's eight marks, clockwise from the top: where (in a 1024 icon), what shape, which colour
    private struct Mark {
        let x: CGFloat, y: CGFloat
        let len: CGFloat
        let angle: Double
        let color: UInt32
    }
    private let marks: [Mark] = [
        Mark(x: 512, y: 166, len: 125, angle: 0, color: 0xfd6969),
        Mark(x: 755, y: 268, len: 130, angle: -31, color: 0xc29afe),
        Mark(x: 856, y: 512, len: 0, angle: 0, color: 0x6da8fc),
        Mark(x: 755, y: 755, len: 0, angle: 0, color: 0xfba74c),
        Mark(x: 511, y: 856, len: 130, angle: 31, color: 0x6fdb7e),
        Mark(x: 267, y: 755, len: 130, angle: 90, color: 0x4ed7c3),
        Mark(x: 166, y: 512, len: 126, angle: 90, color: 0xfedf65),
        Mark(x: 268, y: 268, len: 125, angle: 0, color: 0xfe8bc5),
    ]

    var body: some View {
        GeometryReader { g in
            let side = min(260, min(g.size.width, g.size.height) * 0.55)
            let k = side / 1024
            ZStack {
                // the theme's own background (stars, leaves, snow…), nothing of the app over it
                Color.clear.appBackground()
                ZStack {
                    RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                        .fill(T.fn.opacity(0.92))
                        .overlay(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                            .stroke(T.fnEdge.opacity(0.7), lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                    ForEach(marks.indices, id: \.self) { i in mark(marks[i], on: i < lit, k: k) }
                    Text("方")
                        .font(.system(size: 330 * k, weight: .medium))
                        .foregroundStyle(T.glyph)
                        .shadow(color: T.glyph.opacity(glow ? 0.75 : 0.25), radius: glow ? 22 * k * 3 : 10 * k * 3)
                        .scaleEffect(glow ? 1.06 : 1)
                }
                .frame(width: side, height: side)
                .scaleEffect(leaving ? 1.12 : 1)
                .opacity(leaving ? 0 : 1)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(tr("方方詞卡，打開中"))
        .onAppear { isReady = ready; got = progress }
        .onChange(of: ready) { _, v in isReady = v }
        .onChange(of: progress) { _, v in got = v }
        .task { await run() }
    }

    private func mark(_ m: Mark, on: Bool, k: CGFloat) -> some View {
        let c = Color(hex: m.color)
        return Group {
            if m.len == 0 {
                Circle().frame(width: 46 * k, height: 46 * k)
            } else {
                Capsule().frame(width: 35 * k, height: m.len * k).rotationEffect(.degrees(m.angle))
            }
        }
        .foregroundStyle(on ? c : T.glyph.opacity(0.13))
        .shadow(color: on ? c.opacity(0.85) : .clear, radius: on ? 9 : 0)
        .scaleEffect(on ? 1 : 0.86)
        .position(x: m.x * k, y: m.y * k)
        .animation(.spring(response: 0.45, dampingFraction: 0.55), value: on)
    }

    /// the marks light up as it gets further (and a little with the time, so it never looks stuck); ready: the rest
    /// one after another, 方 glows, and it goes
    private func run() async {
        while !Task.isCancelled {
            let elapsed = Date().timeIntervalSince(started)
            // (what it's got to, and the time: one more every half second, never the last one before it's ready)
            let byProgress = Int((got * 7).rounded(.down)) + 1
            let byTime = min(6, Int(elapsed / 0.5) + 1)
            let want = isReady ? marks.count : min(7, max(byProgress, byTime))
            if lit < want {
                withAnimation { lit += 1 }
                try? await Task.sleep(nanoseconds: isReady ? 70_000_000 : 140_000_000)
                continue
            }
            if isReady && lit >= marks.count && elapsed > 0.6 { break }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        withAnimation(.easeInOut(duration: 0.35)) { glow = true }
        try? await Task.sleep(nanoseconds: 380_000_000)
        onLeave()
        withAnimation(.easeInOut(duration: 0.55)) { leaving = true }
        try? await Task.sleep(nanoseconds: 600_000_000)
        onDone()
    }
}

/// over the whole app while it opens (once, when it starts)
struct LaunchCover: ViewModifier {
    @EnvironmentObject var store: Store
    @AppStorage("pickedLanguage") private var pickedLanguage = false
    @State private var showing = true
    /// the app coming in (under the loading screen fading out)
    @State private var revealed = false
    @State private var timedOut = false

    /// the app can be used: what you know read, and the language's dictionary open with its cards (or not there /
    /// failed) — the cards too, so putting them in place (which holds the app still a moment) happens behind this,
    /// not while it fades into the app; the first time, before a language is picked: as soon as what's kept is read
    private var ready: Bool {
        guard store.loaded else { return timedOut }
        if !pickedLanguage && store.seenCount == 0 { return true }
        let dictReady = store.isZh ? (store.zh != nil || store.zhError != nil)
                                   : (store.dict != nil || store.dictError != nil)
        return dictReady || timedOut
    }
    private var progress: Double {
        var p = 0.0
        if store.loaded { p += 0.4 }
        if store.zhEarly != nil || store.zh != nil { p += 0.35 }
        if ready { p = 1 }
        return p
    }

    func body(content: Content) -> some View {
        ZStack {
            content
                // (nothing of the app shows, or takes a tap, until it's ready; then it fades in as the cover fades out)
                .opacity(revealed ? 1 : 0)
                .allowsHitTesting(!showing)
            if showing {
                LaunchView(ready: ready, progress: progress) {
                    withAnimation(.easeInOut(duration: 0.55)) { revealed = true }
                } onDone: {
                    showing = false
                    // (the sync held back at the start: now, the app shown and still)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        store.releaseStartSync()
                    }
                }
                .opacity(revealed ? 0 : 1)
                .zIndex(10)
            }
        }
        .task {
            // (a dictionary that takes far too long: the app shown anyway, with its own waiting look)
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            timedOut = true
            // (and whatever happens, never kept behind it: gone 5 seconds after that)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if showing { withAnimation(.easeOut(duration: 0.3)) { revealed = true; showing = false } }
        }
    }
}
