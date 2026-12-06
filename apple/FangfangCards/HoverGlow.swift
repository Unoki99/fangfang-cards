import SwiftUI

// MARK: - 按得到的地方發亮 (設定 → 顏色與外觀, off at first)
//
// With a pointer (an iPad's trackpad or mouse, a Mac), everything that can be pressed swells a little and lights up
// while the pointer is over it. Liquid Glass leaves its own way (it already reacts), so glass sets noHoverGlow.

enum HoverGlow {
    static let key = "hoverGlow"
}

private struct NoHoverGlowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// inside Liquid Glass: no swelling of our own
    var noHoverGlow: Bool {
        get { self[NoHoverGlowKey.self] }
        set { self[NoHoverGlowKey.self] = newValue }
    }
}

/// swells a little and lights up under the pointer, when the setting is on
struct HoverGlowModifier: ViewModifier {
    @AppStorage(HoverGlow.key) private var on = false
    @Environment(\.noHoverGlow) private var off
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    func body(content: Content) -> some View {
        if on && !off && enabled {
            content
                .scaleEffect(hover ? 1.05 : 1)
                .brightness(hover ? 0.07 : 0)
                .shadow(color: T.btnEdge.opacity(hover ? 0.55 : 0), radius: hover ? 12 : 0)
                .animation(.spring(response: 0.28, dampingFraction: 0.72), value: hover)
                .onHover { hover = $0 }
        } else {
            content
        }
    }
}

extension View {
    func hoverGlow() -> some View { modifier(HoverGlowModifier()) }
}

/// the plain button look (only the label, a little faded while pressed), and the glow under the pointer
struct FangPlainStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
            .hoverGlow()
    }
}

extension ButtonStyle where Self == FangPlainStyle {
    /// .plain, with the glow under the pointer when it's on
    static var fangPlain: FangPlainStyle { FangPlainStyle() }
}
