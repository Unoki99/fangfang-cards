import SwiftUI
import UIKit

// MARK: - 開發者模式 (設定 → 開發者模式)
//
// A round button over every page (games, sheets and YouTube too): it opens a note about the page you're on. The note
// keeps by itself where you are (the pages' titles from the tab down, and where each page is in the code), the
// language, the device, the app's version, and a picture of the screen; a tap on the picture marks a spot. All of them
// are copied as text, or shared as one PDF with the pictures. Kept on this device only (not synced, not backed up).

/// the pages on the screen now, in the order they came: each page's appBackground() says which file and line it's at
@MainActor
enum PageTrail {
    private static var pages: [(id: UUID, place: String)] = []
    static func came(_ id: UUID, _ place: String) {
        pages.removeAll { $0.id == id }
        pages.append((id, place))
        CrashLog.shared.note("頁 " + place + CrashLog.memory)
    }
    static func left(_ id: UUID) {
        if let p = pages.first(where: { $0.id == id }) { CrashLog.shared.note("離開 " + p.place) }
        pages.removeAll { $0.id == id }
    }
    /// "ZhViews.swift:120 › Lyrics.swift:930": the last ones, the page on top at the end
    static var code: String { pages.suffix(5).map(\.place).joined(separator: " › ") }
}

/// (appBackground: this page is on the screen, or gone from it)
struct PageMark: ViewModifier {
    let place: String
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content
            .onAppear { PageTrail.came(id, place) }
            .onDisappear { PageTrail.left(id) }
    }
}

struct DevNote: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    /// 詞典 › 設定 › 聲音
    var page: String
    /// Lyrics.swift:930
    var code: String
    /// the language, the theme, the screen's size
    var info: String
    var text = ""
    /// the spot marked on the picture (0…1 across and down)
    var markX: Double?
    var markY: Double?
    /// moved to 完成 (when); nil: a new one
    var done: Date?
}

@MainActor
final class DevNotes: ObservableObject {
    static let shared = DevNotes()
    static let key = "devMode"

    @Published private(set) var notes: [DevNote] = []

    private static let folder: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DevNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private static var file: URL { folder.appendingPathComponent("notes.json") }
    private static func pictureFile(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".jpg") }

    private init() {
        if let d = try? Data(contentsOf: Self.file), let n = try? JSONDecoder().decode([DevNote].self, from: d) { notes = n }
    }

    func picture(_ n: DevNote) -> UIImage? { UIImage(contentsOfFile: Self.pictureFile(n.id).path) }

    /// a new note, or one changed
    func put(_ n: DevNote, picture: UIImage?) {
        if let i = notes.firstIndex(where: { $0.id == n.id }) {
            notes[i] = n
        } else {
            if let d = picture?.jpegData(compressionQuality: 0.75) { try? d.write(to: Self.pictureFile(n.id), options: .atomic) }
            notes.append(n)
        }
        save()
    }

    func remove(_ id: UUID) {
        notes.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.pictureFile(id))
        save()
    }

    func clear(_ list: [DevNote]) {
        for n in list { try? FileManager.default.removeItem(at: Self.pictureFile(n.id)) }
        let ids = Set(list.map(\.id))
        notes.removeAll { ids.contains($0.id) }
        save()
    }

    /// 新的 (the first written first), or 完成 (the last finished first)
    func list(done: Bool) -> [DevNote] {
        done ? notes.filter { $0.done != nil }.reversed().sorted { ($0.done ?? $0.date) > ($1.done ?? $1.date) }
             : notes.filter { $0.done == nil }
    }

    /// moved to 完成, or back to the new ones
    func finish(_ ids: Set<UUID>, _ yes: Bool) {
        let now = Date()
        for i in notes.indices where ids.contains(notes[i].id) { notes[i].done = yes ? now : nil }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(notes) { try? d.write(to: Self.file, options: .atomic) }
    }

    // MARK: where you are

    /// the app's windows, the lowest first (without 開發者模式's own)
    private static func windows() -> [UIWindow] {
        guard let scene = DevOverlay.scene else { return [] }
        return scene.windows
            .filter { !$0.isHidden && $0 !== DevOverlay.window && $0 !== HelpOverlay.window && $0.windowLevel.rawValue < UIWindow.Level.alert.rawValue }
            .sorted { $0.windowLevel.rawValue < $1.windowLevel.rawValue }
    }

    /// a new note about what's on the screen now
    static func here() -> (note: DevNote, picture: UIImage?) {
        let store = Store.shared
        let tabs = [0: trs("新詞"), 1: trs("不熟"), 2: trs("熟悉"), 3: trs("轉換"), 4: trs("詞典")]
        var path = [tabs[Router.shared.tab] ?? ""]
        for (i, w) in windows().enumerated() {
            guard let root = w.rootViewController else { continue }
            if i > 0 && YtPlayer.shared.open && YtPlayer.shared.expanded && w === windows().last { path.append("YouTube") }
            path += titles(root)
            var p = root.presentedViewController
            while let v = p { path += titles(v); p = v.presentedViewController }
        }
        var clean: [String] = []
        for t in path where !t.isEmpty && clean.last != t { clean.append(t) }
        let size = windows().first?.bounds.size ?? .zero
        let info = [trs(Lang.names[min(max(store.lang, 0), Lang.names.count - 1)]), AppTheme.current.name,
                    "\(Int(size.width))×\(Int(size.height))"].joined(separator: "・")
        return (DevNote(page: clean.joined(separator: " › "), code: PageTrail.code, info: info), shot())
    }

    /// the titles of the pages on the screen, from the first to the one on top
    private static func titles(_ v: UIViewController) -> [String] {
        if let nav = v as? UINavigationController {
            return nav.viewControllers.compactMap { $0.navigationItem.title ?? $0.title }
        }
        if let tab = v as? UITabBarController { return tab.selectedViewController.map { titles($0) } ?? [] }
        return v.children.filter { $0.viewIfLoaded?.window != nil }.flatMap { titles($0) }
    }

    /// a picture of the screen (every window, 開發者模式's own left out)
    static func shot() -> UIImage? {
        let ws = windows()
        guard let size = ws.first?.bounds.size, size.width > 0, size.height > 0 else { return nil }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        f.opaque = true
        // (each window on its own first: on an iPad one sometimes comes out all black, then it's drawn another way, and a
        // black one over the app isn't put on top of it)
        let pics = ws.enumerated().compactMap { i, w -> (UIImage, CGRect)? in picture(of: w, first: i == 0).map { ($0, w.frame) } }
        guard !pics.isEmpty else { return nil }
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            for (img, frame) in pics { img.draw(in: frame) }
        }
    }

    /// one window's picture: as it's on the screen; black or empty: drawn anew, then by its layers. Nothing at all: none
    private static func picture(of w: UIWindow, first: Bool) -> UIImage? {
        guard w.bounds.width > 0, w.bounds.height > 0 else { return nil }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        f.opaque = false
        let r = UIGraphicsImageRenderer(size: w.bounds.size, format: f)
        var ok = false
        for fresh in first ? [false, true] : [false] {
            let img = r.image { _ in ok = w.drawHierarchy(in: w.bounds, afterScreenUpdates: fresh) }
            if ok && !blank(img) { return img }
        }
        let img = r.image { c in w.layer.render(in: c.cgContext) }
        return blank(img) ? nil : img
    }

    /// nothing in the picture but black (or nothing)
    private static func blank(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage else { return true }
        let n = 48
        var px = [UInt8](repeating: 0, count: n * n * 4)
        return px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            for i in stride(from: 0, to: n * n * 4, by: 4) where Int(b[i]) + Int(b[i + 1]) + Int(b[i + 2]) > 12 { return false }
            return true
        }
    }

    // MARK: all of them, to copy or share

    private static var device: String {
        let i = Bundle.main.infoDictionary
        let v = i?["CFBundleShortVersionString"] as? String ?? "", b = i?["CFBundleVersion"] as? String ?? ""
        let d = UIDevice.current
        return "方方詞卡 \(v) (\(b))・\(d.model)・\(d.systemName) \(d.systemVersion)"
    }

    private static func lines(_ n: DevNote, _ i: Int) -> String {
        var s = "\(i + 1). \(n.page)\n"
        if !n.code.isEmpty { s += "[\(n.code)]\n" }
        s += ISO8601DateFormatter().string(from: n.date) + "・" + n.info
        if let x = n.markX, let y = n.markY { s += "・(\(Int((x * 100).rounded()))%, \(Int((y * 100).rounded()))%)" }
        return s + "\n\n" + n.text
    }

    func allText(_ list: [DevNote]) -> String {
        ([Self.device] + list.enumerated().map { Self.lines($1, $0) }).joined(separator: "\n\n")
    }

    /// one PDF, a page for each note: its words, then its picture with the spot marked
    func pdf(_ list: [DevNote]) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("方方筆記.pdf")
        let W: CGFloat = 595, pad: CGFloat = 32
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.black]
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: W, height: 842))
        do {
            try r.writePDF(to: url) { c in
                for (i, n) in list.enumerated() {
                    let s = NSAttributedString(string: (i == 0 ? Self.device + "\n\n" : "") + Self.lines(n, i), attributes: attrs)
                    let opts: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
                    let h = ceil(s.boundingRect(with: CGSize(width: W - 2 * pad, height: .greatestFiniteMagnitude), options: opts, context: nil).height) + 2
                    let img = picture(n)
                    var box = CGSize.zero
                    if let img, img.size.width > 0, img.size.height > 0 {
                        let k = min((W - 2 * pad) / img.size.width, 700 / img.size.height)
                        box = CGSize(width: img.size.width * k, height: img.size.height * k)
                    }
                    // (each page as tall as its note: nothing cut off)
                    c.beginPage(withBounds: CGRect(x: 0, y: 0, width: W, height: pad * 3 + h + box.height), pageInfo: [:])
                    s.draw(with: CGRect(x: pad, y: pad, width: W - 2 * pad, height: h), options: opts, context: nil)
                    guard let img, box.width > 0 else { continue }
                    let at = CGRect(origin: CGPoint(x: pad, y: pad * 2 + h), size: box)
                    img.draw(in: at)
                    if let mx = n.markX, let my = n.markY {
                        let x = CGFloat(mx), y = CGFloat(my)
                        let ring = UIBezierPath(ovalIn: CGRect(x: at.minX + x * at.width - 16, y: at.minY + y * at.height - 16, width: 32, height: 32))
                        ring.lineWidth = 4
                        UIColor.systemRed.setStroke()
                        ring.stroke()
                    }
                }
            }
            return url
        } catch { return nil }
    }
}

// MARK: - the button, in a window of its own over everything

@MainActor
enum DevOverlay {
    fileprivate(set) static var window: UIWindow?
    fileprivate static weak var before: UIWindow?
    /// where the button is in the window: the only place that takes touches
    fileprivate static var buttonFrame: CGRect = .zero
    fileprivate static func setButton(_ r: CGRect) -> Bool { buttonFrame = r; return true }

    static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return window?.windowScene ?? scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    /// shown or taken away, as 開發者模式 is set
    static func sync() {
        guard UserDefaults.standard.bool(forKey: DevNotes.key) else {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil else { return }
        guard let scene = Self.scene else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { sync() }
            return
        }
        let w = PassWindow(windowScene: scene)
        let host = UIHostingController(rootView: DevHost())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.windowLevel = .normal + 10
        w.backgroundColor = .clear
        w.isHidden = false
        window = w
    }

    /// the note is written in this window: the typing goes to it, and back to the app's after
    /// (never at once: the sheet says it's opening or closing in the middle of SwiftUI's own update of it, and another
    /// window taking the keyboard then made that update start again inside itself, which ends the app. Going back waits
    /// till the sheet is gone)
    fileprivate static func takeKeys(_ on: Bool) {
        asked += 1
        let mine = asked
        DispatchQueue.main.async { move(on, mine) }
    }
    private static var asked = 0
    private static func move(_ on: Bool, _ mine: Int, tries: Int = 0) {
        guard mine == asked else { return }        // (opened or closed again since)
        if on {
            if let k = scene?.windows.first(where: { $0.isKeyWindow && $0 !== window }) { before = k }
            window?.makeKey()
        } else if window?.rootViewController?.presentedViewController != nil, tries < 40 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { move(false, mine, tries: tries + 1) }
        } else {
            before?.makeKey()
        }
    }

    private final class PassWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // (a note open: this window takes everything until it's closed)
            if rootViewController?.presentedViewController != nil { return super.hitTest(point, with: event) }
            guard DevOverlay.buttonFrame.contains(point) else { return nil }
            return super.hitTest(point, with: event)
        }
    }
}

private struct DevDraft: Identifiable {
    let id = UUID()
    let note: DevNote
    let picture: UIImage?
}

/// the round button: a tap writes a note about the page under it, a drag moves it (its place is remembered)
private struct DevHost: View {
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    @AppStorage(AppTheme.scrollModeKey) private var scrollMode = 0
    @AppStorage(CustomColors.key) private var customColors = ""
    /// where it is, 0…1 across and down
    @AppStorage("devButtonX") private var bx = 1.0
    @AppStorage("devButtonY") private var by = 0.62
    @State private var drag: CGSize = .zero
    @State private var draft: DevDraft?
    private let side = 56.0

    var body: some View {
        let _ = (scrollMode, AppTheme.sync(theme))
        let _ = CustomColors.sync(customColors)
        GeometryReader { geo in
            let w = max(1, Double(geo.size.width) - side), h = max(1, Double(geo.size.height) - side)
            let x = min(w, max(0, bx * w + Double(drag.width)))
            let y = min(h, max(0, by * h + Double(drag.height)))
            let g = geo.frame(in: .global).origin
            let _ = DevOverlay.setButton(CGRect(x: Double(g.x) + x, y: Double(g.y) + y, width: side, height: side))
            Button {
                let now = DevNotes.here()
                draft = DevDraft(note: now.note, picture: now.picture)
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 17, weight: .semibold)).frame(width: 24, height: 24)
            }.tip("記一則筆記")
            .softButton()
            .buttonBorderShape(.circle)
            .accessibilityLabel(tr("記一則筆記"))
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
        .ignoresSafeArea(.keyboard)
        .sheet(item: $draft, onDismiss: { DevOverlay.takeKeys(false) }) { d in
            NavigationStack { DevNoteEditor(note: d.note, picture: d.picture) }
                .onAppear { DevOverlay.takeKeys(true) }
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
                .macSheetSize()
        }
        .fontDesign((AppTheme(rawValue: theme) ?? .night).fontDesign)
        .preferredColorScheme(AppTheme.scheme)
        .tint(AppTint.accent)
    }
}

/// a note: what you write, where it is, and the picture of the page (a tap marks a spot, a tap on the mark takes it off)
private struct DevNoteEditor: View {
    @State var note: DevNote
    let picture: UIImage?
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    private var empty: Bool { note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && note.markX == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField(tr("記一則筆記"), text: $note.text, axis: .vertical)
                    .lineLimit(3...12)
                    .focused($typing)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1.5))
                Text(note.page).ffFont(.footnote).foregroundStyle(T.muted)
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .overlay {
                            GeometryReader { g in
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { p in mark(p, g.size) }
                                if let x = note.markX, let y = note.markY {
                                    Circle().stroke(Color.red, lineWidth: 4).frame(width: 36, height: 36)
                                        .position(x: CGFloat(x) * g.size.width, y: CGFloat(y) * g.size.height)
                                        .allowsHitTesting(false)
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1.5))
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background { AppBackground() }
        .navigationTitle(tr("筆記"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() }.barTip("取消") }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("儲存")) { DevNotes.shared.put(note, picture: picture); dismiss() }.barTip("儲存").disabled(empty)
            }
        }
        // (something written isn't lost by a swipe down)
        .interactiveDismissDisabled(!empty)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { typing = true } }
    }

    private func mark(_ p: CGPoint, _ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        typing = false
        if let x = note.markX, let y = note.markY, hypot(x * Double(size.width) - Double(p.x), y * Double(size.height) - Double(p.y)) < 22 {
            note.markX = nil; note.markY = nil
        } else {
            note.markX = Double(p.x / size.width); note.markY = Double(p.y / size.height)
        }
    }
}

// MARK: - 設定 → 開發者模式

struct DevSettings: View {
    @AppStorage(DevNotes.key) private var on = false
    @ObservedObject private var dev = DevNotes.shared
    @State private var copied = false
    @State private var share: ShareItem?
    @State private var asking = false
    @State private var editing: DevDraft?
    /// 0 新的, 1 完成
    @State private var part = 0

    var body: some View {
        let list = dev.list(done: part == 1)
        SettingsPage(title: tr("開發者模式")) {
            Section { Toggle(tr("開發者模式"), isOn: $on).tip("開發者模式") }
            if !dev.notes.isEmpty {
                Section {
                    Picker("", selection: $part) {
                        Text(tr("新的")).tag(0)
                        Text(tr("完成")).tag(1)
                    }.tip("#筆記狀態")
                    .fitSegments()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            if !list.isEmpty {
                Section {
                    FitRow(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = dev.allText(list)
                            copied = true
                        } label: { Label(copied ? tr("已複製") : tr("複製全部"), systemImage: copied ? "checkmark" : "doc.on.doc") }.tip("已複製")
                        .softButton()
                        Button { if let u = dev.pdf(list) { share = ShareItem(url: u) } } label: {
                            Label(tr("分享"), systemImage: "square.and.arrow.up")
                        }.tip("分享")
                        .softButton()
                        Spacer(minLength: 0)
                        // (all of them to 完成, or all of 完成 back)
                        Button { withAnimation(.snappy) { dev.finish(Set(list.map(\.id)), part == 0) } } label: {
                            Image(systemName: part == 0 ? "checkmark" : "arrow.uturn.backward").foregroundStyle(T.greenInk)
                        }.tip("全部完成")
                        .softButton()
                        .accessibilityLabel(part == 0 ? tr("全部完成") : tr("全部移回"))
                        Button { asking = true } label: { Image(systemName: "trash").foregroundStyle(T.rustInk) }.tip("全部刪除")
                            .softButton()
                            .accessibilityLabel(tr("全部刪除"))
                            .confirmationDialog(tr("全部刪除"), isPresented: $asking, titleVisibility: .visible) {
                                Button(tr("刪除"), role: .destructive) { dev.clear(list) }
                            }
                    }
                    .lineLimit(1)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(list) { n in
                        Button { editing = DevDraft(note: n, picture: dev.picture(n)) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.text.isEmpty ? "—" : n.text).foregroundStyle(T.glyph).lineLimit(3)
                                Text(n.page).ffFont(.caption).foregroundStyle(T.muted).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }.tip("#筆記")
                        .buttonStyle(.fangPlain)
                        .swipeActions(edge: .leading) {
                            Button { withAnimation(.snappy) { dev.finish([n.id], part == 0) } } label: {
                                Label(part == 0 ? tr("完成") : tr("移回"), systemImage: part == 0 ? "checkmark" : "arrow.uturn.backward")
                            }
                            .tint(T.btnEdge)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { dev.remove(n.id) } label: { Label(tr("刪除"), systemImage: "trash") }
                        }
                    }
                }
            }
        }
        .onChange(of: on) { DevOverlay.sync() }
        .onChange(of: list.map(\.id)) { copied = false }
        .sheet(item: $share) { ShareSheet(url: $0.url) }
        .sheet(item: $editing) { d in
            NavigationStack { DevNoteEditor(note: d.note, picture: d.picture) }
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
                .macSheetSize()
        }
    }
}
