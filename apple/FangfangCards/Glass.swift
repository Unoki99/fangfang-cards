import SwiftUI
import UIKit

// Liquid Glass (iOS 26) with a plain 方方-style fallback for older iOS or when switched off in 設定.

@available(iOS 26.0, *)
private func makeGlass(_ tint: Color?, _ interactive: Bool) -> Glass {
    var g = Glass.regular
    if let tint { g = g.tint(tint) }
    if interactive { g = g.interactive() }
    return g
}

struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    var fallback: Color = T.fn
    var edge: Color = T.fnEdge
    private let glassOn = false   // the Liquid Glass look was taken out

    func body(content: Content) -> some View {
        if glassOn {
            if #available(iOS 26.0, *) {
                content.glassEffect(makeGlass(tint, interactive), in: shape)
            } else {
                plain(content)
            }
        } else {
            plain(content)
        }
    }

    private func plain(_ content: Content) -> some View {
        content
            .background(shape.fill(fallback))
            // (the whole line inside the shape: half of it outside was cut off along a scrolling page's sides and top,
            // so the edge was thinner there than round the corners)
            .overlay(shape.stroke(edge, lineWidth: 2).padding(1))
    }
}

/// The swipe cards: frosted glass with a bright rim. (Real Liquid Glass stretches like liquid
/// when a big surface is dragged around, so the cards use this instead.)
struct CardSurface: ViewModifier {
    var frosted = true                    // only the top card needs the (costly) blur
    /// the rim's colour and width (詞典's card: the tiles' around it); nil = the cards' own
    var edge: Color? = nil
    var edgeWidth: CGFloat = 2
    private let glassOn = false   // the Liquid Glass look was taken out

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if glassOn {
            content
                .background(shape.fill(T.fn.opacity(frosted ? 0.35 : 0.92)))
                .background {
                    // shadow drawn from the shape only, not from the whole card content
                    if frosted {
                        shape.fill(.ultraThinMaterial).shadow(color: .black.opacity(0.35), radius: 16, y: 10)
                    } else {
                        shape.fill(T.fn).shadow(color: .black.opacity(0.3), radius: 10, y: 6)
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0.06), Color.white.opacity(0.22)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.5)
                )
        } else {
            content
                .background(shape.fill(T.fn))
                .overlay(shape.stroke(edge ?? T.keyEdge, lineWidth: edgeWidth))
        }
    }
}

/// the buttons: Liquid Glass (iOS 26), as the system's own; before iOS 26, frosted glass of the same shape. (The
/// cards and backgrounds stay without it: big glass surfaces made scrolling and swiping lag.)
struct ProminentButton: ViewModifier {
    var tint: Color = T.btnEdge

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content.buttonStyle(.borderedProminent).tint(tint)
        #else
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).tint(tint)
        } else {
            content.buttonStyle(.borderedProminent).tint(tint)
        }
        #endif
    }
}

/// Mac: a quiet frosted button. The system styles fill with the accent colour while the window is active,
/// which made them bright green there.
struct MacSoftStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? T.glyph : T.muted)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10).fill(configuration.isPressed ? T.key : T.fn.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.fnEdge, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct SoftButton: ViewModifier {
    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content.buttonStyle(MacSoftStyle())
        #else
        softBody(content)
        #endif
    }

    @ViewBuilder private func softBody(_ content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(FrostedButtonStyle())
        }
    }
}

/// before iOS 26: a frosted capsule with a bright rim, instead of the grey filled button
struct FrostedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? T.glyph : T.muted)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(.ultraThinMaterial))
            .background(Capsule().fill(T.fn.opacity(0.35)))
            .overlay(Capsule().strokeBorder(
                LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.08), Color.white.opacity(0.2)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

extension View {
    func glassSurface<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false,
                                fallback: Color = T.fn, edge: Color = T.fnEdge) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint, interactive: interactive, fallback: fallback, edge: edge))
    }
    func prominentButton(_ tint: Color = T.btnEdge) -> some View { modifier(ProminentButton(tint: tint)).hoverGlow() }
    func softButton() -> some View { modifier(SoftButton()).hoverGlow() }
    /// the moving colour background that the glass refracts
    /// (file, line: where the page is in the code, filled in by itself, for 開發者模式's notes: DevNotes.swift)
    func appBackground(file: String = #fileID, line: Int = #line) -> some View {
        background { AppBackground() }
            .modifier(PageMark(place: (file.split(separator: "/").last.map(String.init) ?? file) + ":\(line)"))
    }
}

/// Soft, slowly drifting colour light behind everything, in the 方方 key colours.
struct AppBackground: View {
    @State private var move = false
    private let glassOn = false   // the Liquid Glass look was taken out

    @AppStorage(BgPhoto.amountKey) private var photoAmount = 0.5
    @AppStorage(BgPhoto.versionKey) private var photoVersion = 0

    var body: some View {
        ZStack {
            themeBody
            // 背景照片: over the theme, as much of it as chosen
            if let img = BgPhoto.image(photoVersion) {
                GeometryReader { g in
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height).clipped()
                }
                .ignoresSafeArea()
                .opacity(photoAmount)
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var themeBody: some View {
        switch AppTheme.current {
        case .witch: WitchBackground()
        case .space: SpaceBackground()
        case .goblin: GoblinBackground()
        case .winter: WinterBackground()
        case .sakura: FallingThingsBackground(sakura: true)
        case .momiji: FallingThingsBackground(sakura: false)
        case .night: nightBody
        case .scroll: ScrollBackground()
        }
    }

    private var nightBody: some View {
        ZStack {
            T.bg
            if glassOn {
                ZStack {
                blob(T.blueEdge, 0.55, 440, a: CGSize(width: -130, height: -280), b: CGSize(width: 150, height: -150))
                blob(T.greenEdge, 0.50, 400, a: CGSize(width: 160, height: 240), b: CGSize(width: -120, height: 340))
                blob(Color(hex: 0x7b3c9b), 0.42, 320, a: CGSize(width: 70, height: 30), b: CGSize(width: -60, height: -40))
                blob(T.oliveEdge, 0.30, 260, a: CGSize(width: -150, height: 120), b: CGSize(width: 140, height: 60))
                }
                // animation scoped to the blobs only
                .animation(.easeInOut(duration: 14).repeatForever(autoreverses: true), value: move)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear { move = true }
    }

    // a soft radial gradient looks like a blurred circle but costs almost nothing to draw
    private func blob(_ c: Color, _ o: Double, _ size: CGFloat, a: CGSize, b: CGSize) -> some View {
        Circle()
            .fill(RadialGradient(colors: [c.opacity(o), c.opacity(o * 0.5), c.opacity(0)],
                                 center: .center, startRadius: 0, endRadius: size * 0.75))
            .frame(width: size * 1.5, height: size * 1.5)
            .offset(move ? b : a)
    }
}


/// 背景照片 (設定 → 顏色與外觀): a photo from the album behind the whole app, over the theme; how much of it shows.
/// Kept in the app's own folder, at most 2048 points on its long side
enum BgPhoto {
    static let amountKey = "bgPhotoAmount"
    static let versionKey = "bgPhotoVersion"
    private static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("background.jpg")
    }
    static var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
    nonisolated(unsafe) private static var cache: (Int, UIImage?)?
    /// the photo (read again when the version changes)
    static func image(_ version: Int) -> UIImage? {
        if let c = cache, c.0 == version { return c.1 }
        let img = exists ? UIImage(contentsOfFile: url.path) : nil
        cache = (version, img)
        return img
    }
    /// a photo picked: made smaller when it's big, and kept
    static func save(_ data: Data) -> Bool {
        guard let img = UIImage(data: data) else { return false }
        let side = max(img.size.width, img.size.height), most: CGFloat = 2048
        var out = img
        if side > most {
            let sz = CGSize(width: img.size.width * most / side, height: img.size.height * most / side)
            out = UIGraphicsImageRenderer(size: sz).image { _ in img.draw(in: CGRect(origin: .zero, size: sz)) }
        }
        guard let jpg = out.jpegData(compressionQuality: 0.85) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? jpg.write(to: url, options: .atomic)) != nil
    }
    static func remove() { try? FileManager.default.removeItem(at: url) }
}
