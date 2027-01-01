import SwiftUI
import UIKit

// MARK: - 問號 (設定's title → the switch on its right)
//
// A round ? over every page, like 開發者模式's button. A tap turns the help on: what can be explained gets a bright
// outline, and the pages' own notes (HelpNote) come out where they belong. A tap on a button then shows a card with its
// picture, its name and what it does, and the button itself isn't pressed; a drag still scrolls the page. The ? is a ✕
// meanwhile: a tap ends it.
//
// What the cards say is in help.json: the button's name in 中文 (a "#…" name when it has none of its own, or
// "File|name" when the same name means something else on that page) → t: 中文, e: English, n/m: another name to show.

/// the help is on or off (every button listens to this one: it changes only then)
@MainActor
final class HelpMode: ObservableObject {
    static let shared = HelpMode()
    /// the ? is shown at all
    static let key = "helpButton"
    static var wanted: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    @Published fileprivate(set) var on = false
}

// MARK: what the cards say

struct HelpText: Decodable {
    var t: String
    var e: String
    var n: String?
    var m: String?

    private static let all: [String: HelpText] = {
        guard let u = Bundle.main.url(forResource: "help", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [:] }
        return (try? JSONDecoder().decode([String: HelpText].self, from: d)) ?? [:]
    }()
    /// the English names → the 中文 ones (a name passed along was translated already)
    private static let fromEnglish: [String: String] = {
        var out: [String: String] = [:]
        for k in all.keys.sorted() where !k.contains("|") && !k.hasPrefix("#") {
            if let e = UILang.english(for: k), out[e] == nil { out[e] = k }
        }
        return out
    }()
    /// (the same for 簡體)
    private static let fromHans: [String: String] = {
        var out: [String: String] = [:]
        for k in all.keys.sorted() where !k.contains("|") && !k.hasPrefix("#") {
            let s = UILang.toHans(k)
            if s != k, out[s] == nil { out[s] = k }
        }
        return out
    }()

    static func find(_ key: String, _ file: String) -> (title: String, text: String)? {
        var k = key
        var h = all[file + "|" + k] ?? all[k]
        if h == nil, UILang.english, let zh = fromEnglish[key] { k = zh; h = all[file + "|" + k] ?? all[k] }
        if h == nil, UILang.hans, let zh = fromHans[key] { k = zh; h = all[file + "|" + k] ?? all[k] }
        guard let h else { return nil }
        let name = UILang.english ? (h.m ?? (k.hasPrefix("#") ? "" : trs(k))) : (h.n ?? (k.hasPrefix("#") ? String(k.dropFirst()) : k))
        return (clean(UILang.zh(name)), UILang.english ? h.e : UILang.zh(h.t))
    }

    /// 加入 {0} 個 → 加入; 分享（{0} 頁） → 分享
    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[（(][^（）()]*\\{\\d\\}[^（）()]*[）)]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[「“]\\{\\d\\}[」”]", with: "…", options: .regularExpression)
        t = t.replacingOccurrences(of: "[：:]?\\s*\\{\\d\\}\\s*%?", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " 　…：:（(・"))
    }
}

// MARK: the marks on the buttons

extension View {
    /// what 問號 says about this button (help.json's key)
    func tip(_ key: String, file: String = #fileID) -> some View { modifier(TipMark(key: key, file: file)) }
    /// the same for a button in a page's top bar: nothing at all is added to it while the help is off
    func barTip(_ key: String, file: String = #fileID) -> some View { modifier(BarTipMark(key: key, file: file)) }
}

private struct TipMark: ViewModifier {
    let key: String
    let file: String
    @ObservedObject private var mode = HelpMode.shared
    func body(content: Content) -> some View {
        content.overlay {
            if mode.on { HelpSpot(key: key, file: file).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
}

private struct BarTipMark: ViewModifier {
    let key: String
    let file: String
    @ObservedObject private var mode = HelpMode.shared
    func body(content: Content) -> some View {
        if mode.on {
            content.overlay { HelpSpot(key: key, file: file).allowsHitTesting(false).accessibilityHidden(true) }
        } else {
            content
        }
    }
}

private struct HelpSpot: UIViewRepresentable {
    let key: String
    let file: String
    func makeUIView(context: Context) -> HelpSpotView { HelpSpotView() }
    func updateUIView(_ v: HelpSpotView, context: Context) {
        v.key = key
        v.file = file.split(separator: "/").last.map { String($0).replacingOccurrences(of: ".swift", with: "") } ?? file
    }
}

/// the outline of a button that can be explained; it knows where it is on the screen
final class HelpSpotView: UIView {
    var key = ""
    var file = ""
    static let all = NSHashTable<HelpSpotView>.weakObjects()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.borderWidth = 1.5
        layer.cornerCurve = .continuous
        layer.borderColor = UIColor(AppTint.accent).withAlphaComponent(0.75).cgColor
        Self.all.add(self)
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(16, min(bounds.width, bounds.height) / 2)
    }

    /// the part of it on the screen (nil: none, or under a page that's open over it)
    var seen: CGRect? {
        guard let w = window, !w.isHidden, bounds.width > 1, bounds.height > 1 else { return nil }
        var r = convert(bounds, to: w)
        var v: UIView? = self
        while let x = v {
            if x.isHidden || x.alpha < 0.02 { return nil }
            if x is UIScrollView { r = r.intersection(x.convert(x.bounds, to: w)) }
            v = x.superview
        }
        r = r.intersection(w.bounds)
        guard !r.isNull, r.width > 1, r.height > 1 else { return nil }
        if let top = Self.top(of: w), !isDescendant(of: top) { return nil }
        return r
    }

    /// the page on top in a window, when one was opened over the first
    private static func top(of w: UIWindow) -> UIView? {
        var c = w.rootViewController, over = false
        while let p = c?.presentedViewController, !p.isBeingDismissed { c = p; over = true }
        return over ? c?.view : nil
    }
}

/// a page's own explanation: there only while the help is on
struct HelpNote: View {
    let text: String
    @ObservedObject private var mode = HelpMode.shared
    init(_ text: String) { self.text = text }
    var body: some View {
        if mode.on { Text(text) }
    }
}

// MARK: - the button and the card, in a window of their own over everything

@MainActor
enum HelpOverlay {
    fileprivate(set) static var window: UIWindow?
    fileprivate static var buttonFrame: CGRect = .zero
    fileprivate static func setButton(_ r: CGRect) -> Bool { buttonFrame = r; return true }

    /// shown or taken away, as the switch in 設定 is set
    static func sync() {
        guard HelpMode.wanted else {
            HelpMode.shared.on = false
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { sync() }
            return
        }
        let w = PassWindow(windowScene: scene)
        let host = UIHostingController(rootView: HelpHost())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.windowLevel = .normal + 11
        w.backgroundColor = .clear
        w.isHidden = false
        window = w
    }

    private final class PassWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // (the help on: every touch is for it; otherwise only the ? takes any)
            guard HelpMode.shared.on || HelpOverlay.buttonFrame.contains(point) else { return nil }
            return super.hitTest(point, with: event)
        }
    }

    /// the app's windows, the one on top first
    private static var windows: [UIWindow] {
        (window?.windowScene?.windows ?? [])
            .filter { !$0.isHidden && $0 !== window && $0.windowLevel.rawValue < UIWindow.Level.alert.rawValue }
            .sorted { $0.windowLevel.rawValue > $1.windowLevel.rawValue }
    }

    // MARK: what's under the finger

    struct Card: Identifiable {
        let id = UUID()
        let title: String
        let text: String
        let picture: UIImage?
        let place: CGRect
    }

    static func card(at p: CGPoint) -> Card? {
        // the buttons that say what they are: the one on top, the smallest when one is inside another
        let spots = HelpSpotView.all.allObjects.compactMap { v -> (v: HelpSpotView, r: CGRect)? in
            guard let r = v.seen, r.insetBy(dx: -6, dy: -6).contains(p) else { return nil }
            return (v, r)
        }.sorted { a, b in
            let la = a.v.window?.windowLevel.rawValue ?? 0, lb = b.v.window?.windowLevel.rawValue ?? 0
            return la != lb ? la > lb : a.r.width * a.r.height < b.r.width * b.r.height
        }
        for s in spots {
            if let h = HelpText.find(s.v.key, s.v.file) { return make(h, s.r, p) }
        }
        // the system's own (the tabs at the bottom): by the name on them
        for w in windows {
            guard let hit = w.hitTest(p, with: nil) else { continue }
            var up: UIView? = hit
            while let b = up, !(b is UITabBar) { up = b.superview }
            guard let bar = up else { return nil }
            let near = labels(in: bar).map { ($0, $0.convert($0.bounds, to: w)) }
                .min { abs($0.1.midX - p.x) < abs($1.1.midX - p.x) }
            guard let (l, r) = near, abs(r.midX - p.x) < 60, let name = l.text, let h = HelpText.find(name, "") else { return nil }
            return make(h, CGRect(x: r.midX - 34, y: r.minY - 34, width: 68, height: r.height + 38), p)
        }
        return nil
    }

    private static func labels(in v: UIView) -> [UILabel] {
        v.subviews.flatMap { s -> [UILabel] in
            if let l = s as? UILabel, !(l.text ?? "").isEmpty { return [l] }
            return labels(in: s)
        }
    }

    /// the card, with the button cut out of a picture of the screen (a tall one: the part around the finger)
    private static func make(_ h: (title: String, text: String), _ r: CGRect, _ p: CGPoint) -> Card {
        var cut = r.insetBy(dx: -8, dy: -8)
        if cut.height > 190 { cut = CGRect(x: cut.minX, y: min(max(cut.minY, p.y - 95), cut.maxY - 190), width: cut.width, height: 190) }
        var pic: UIImage?
        if let all = DevNotes.shot(), let cg = all.cgImage {
            let k = all.scale
            let c = cut.intersection(CGRect(origin: .zero, size: all.size))
            if !c.isNull, let part = cg.cropping(to: CGRect(x: c.minX * k, y: c.minY * k, width: c.width * k, height: c.height * k)) {
                pic = UIImage(cgImage: part, scale: k, orientation: .up)
            }
        }
        return Card(title: h.title, text: h.text, picture: pic, place: r)
    }

    // MARK: scrolling the page under the help

    static func scroller(at p: CGPoint, across: Bool) -> UIScrollView? {
        for w in windows {
            guard let hit = w.hitTest(p, with: nil) else { continue }
            var v: UIView? = hit
            while let x = v {
                if let s = x as? UIScrollView, s.isScrollEnabled {
                    let i = s.adjustedContentInset
                    if across ? s.contentSize.width + i.left + i.right > s.bounds.width + 1
                              : s.contentSize.height + i.top + i.bottom > s.bounds.height + 1 { return s }
                }
                v = x.superview
            }
            return nil
        }
        return nil
    }

    static func offset(_ s: UIScrollView, _ from: CGPoint, _ by: CGSize, across: Bool) -> CGPoint {
        let i = s.adjustedContentInset
        if across {
            let most = max(-i.left, s.contentSize.width + i.right - s.bounds.width)
            return CGPoint(x: min(most, max(-i.left, from.x - by.width)), y: from.y)
        }
        let most = max(-i.top, s.contentSize.height + i.bottom - s.bounds.height)
        return CGPoint(x: from.x, y: min(most, max(-i.top, from.y - by.height)))
    }
}

/// the ? (a drag moves it, its place is remembered) and, while the help is on, the card
private struct HelpHost: View {
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    @AppStorage(AppTheme.scrollModeKey) private var scrollMode = 0
    @AppStorage(CustomColors.key) private var customColors = ""
    @AppStorage(UILang.key) private var uiLang = 0
    @AppStorage("helpButtonX") private var bx = 1.0
    @AppStorage("helpButtonY") private var by = 0.52
    @ObservedObject private var mode = HelpMode.shared
    @State private var drag: CGSize = .zero
    @State private var card: HelpOverlay.Card?
    /// the page being scrolled: where it was when the finger came down
    @State private var moving: (view: UIScrollView, from: CGPoint, across: Bool)?
    @State private var looked = false
    private let side = 56.0

    var body: some View {
        let _ = (scrollMode, uiLang, AppTheme.sync(theme))
        let _ = CustomColors.sync(customColors)
        GeometryReader { geo in
            let g = geo.frame(in: .global)
            let w = max(1, Double(geo.size.width) - side), h = max(1, Double(geo.size.height) - side)
            let x = min(w, max(0, bx * w + Double(drag.width)))
            let y = min(h, max(0, by * h + Double(drag.height)))
            let _ = HelpOverlay.setButton(CGRect(x: Double(g.minX) + x, y: Double(g.minY) + y, width: side, height: side))
            ZStack(alignment: .topLeading) {
                if mode.on {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .gesture(scroll)
                        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { v in
                            let c = HelpOverlay.card(at: v.location)
                            withAnimation(.snappy) { card = c }
                        })
                    if let c = card {
                        cardView(c)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .frame(maxWidth: 520)
                            // (away from the button it's about)
                            .frame(width: geo.size.width, height: geo.size.height,
                                   alignment: c.place.midY - g.minY > geo.size.height / 2 ? .top : .bottom)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                Button { turn(!mode.on) } label: {
                    Image(systemName: mode.on ? "xmark" : "questionmark").font(.system(size: 17, weight: .semibold)).frame(width: 24, height: 24)
                }
                .softButton()
                .buttonBorderShape(.circle)
                .accessibilityLabel(mode.on ? tr("關閉說明") : tr("說明"))
                .frame(width: side, height: side)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 8, coordinateSpace: .global)
                        .onChanged { drag = $0.translation }
                        .onEnded { v in
                            bx = min(1, max(0, bx + Double(v.translation.width) / w))
                            by = min(1, max(0, by + Double(v.translation.height) / h))
                            drag = .zero
                        }
                )
                .position(x: x + side / 2, y: y + side / 2)
            }
        }
        .ignoresSafeArea(.keyboard)
        .fontDesign((AppTheme(rawValue: theme) ?? .night).fontDesign)
        .preferredColorScheme(AppTheme.scheme)
        .tint(AppTint.accent)
    }

    private func turn(_ on: Bool) {
        if on { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        withAnimation(.snappy) { card = nil; mode.on = on }
    }

    private var scroll: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { v in
                if !looked {
                    looked = true
                    let across = abs(v.translation.width) > abs(v.translation.height)
                    if let s = HelpOverlay.scroller(at: v.startLocation, across: across) { moving = (s, s.contentOffset, across) }
                    if card != nil { withAnimation(.snappy) { card = nil } }
                }
                if let m = moving { m.view.contentOffset = HelpOverlay.offset(m.view, m.from, v.translation, across: m.across) }
            }
            .onEnded { v in
                // (a flick goes on a little)
                if let m = moving { m.view.setContentOffset(HelpOverlay.offset(m.view, m.from, v.predictedEndTranslation, across: m.across), animated: true) }
                moving = nil
                looked = false
            }
    }

    private func cardView(_ c: HelpOverlay.Card) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let p = c.picture {
                Image(uiImage: p).resizable().scaledToFit()
                    .frame(maxWidth: min(p.size.width * 1.3, 420), maxHeight: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if !c.title.isEmpty { Text(c.title).ffFont(.headline).foregroundStyle(T.btnInk) }
            Text(c.text).ffFont(.subheadline).foregroundStyle(T.glyph)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(T.bg))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(T.btnEdge, lineWidth: 1.5))
        .shadow(color: T.btnInk.opacity(0.35), radius: 14)
    }
}

/// 設定's title with the ?'s switch on its right
struct SettingsTitle: View {
    @AppStorage(HelpMode.key) private var help = true
    var body: some View {
        HStack(spacing: 10) {
            Text(tr("設定")).font(.largeTitle.bold()).foregroundStyle(T.glyph)
            Spacer(minLength: 0)
            Image(systemName: "questionmark.circle").font(.system(size: 20, weight: .semibold))
                .foregroundStyle(help ? T.btnInk : T.muted)
                .accessibilityHidden(true)
            Toggle(tr("說明"), isOn: $help).labelsHidden().tip("#問號")
        }
        .onChange(of: help) { HelpOverlay.sync() }
    }
}
