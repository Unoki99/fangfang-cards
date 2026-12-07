import SwiftUI
import UIKit

// MARK: - 按鈕與標示的顏色 (設定 → 顏色與外觀)
//
// Every button colour and every colour-coded box of the app can be chosen: one colour picks the whole set (its fill,
// edge and letters worked out from it), or each of the three on its own. What isn't chosen stays the theme's own.

/// the colours you chose, over the theme's own
enum CustomColors {
    static let key = "customColors"
    /// what was chosen: "green.e" → 0x3fae66 (a family's fill .f, edge .e, letters .i)
    nonisolated(unsafe) static var map: [String: UInt32] = parse(UserDefaults.standard.string(forKey: key) ?? "")
    nonisolated(unsafe) private static var raw = UserDefaults.standard.string(forKey: key) ?? ""

    /// read once per change (set from the app's root view, as the theme), not on every colour lookup
    static func sync(_ r: String) {
        guard r != raw else { return }
        raw = r; map = parse(r)
    }
    static func parse(_ r: String) -> [String: UInt32] {
        guard let d = r.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        var m: [String: UInt32] = [:]
        for (k, v) in o { if let h = UInt32(v, radix: 16) { m[k] = h } }
        return m
    }
    static func encode(_ m: [String: UInt32]) -> String {
        let o = m.mapValues { String(format: "%06x", $0) }
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
    /// a colour: the one chosen, or the theme's
    static func c(_ slot: String, _ def: UInt32) -> Color { Color(hex: map[slot] ?? def) }

    // (colours as numbers, to work the set out from one)
    static func hex(_ c: Color) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        func n(_ x: CGFloat) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
        return (n(r) << 16) | (n(g) << 8) | n(b)
    }
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xff) }
        func m(_ s: UInt32) -> UInt32 { UInt32((ch(a, s) * (1 - t) + ch(b, s) * t).rounded()) }
        return (m(16) << 16) | (m(8) << 8) | m(0)
    }
    /// one colour → the set: a dark fill of it, it as the edge, light letters of it
    static func set(from edge: UInt32) -> (f: UInt32, e: UInt32, i: UInt32) {
        (mix(edge, 0x000000, 0.62), edge, mix(edge, 0xffffff, 0.66))
    }
}

/// one set of colours that can be chosen
struct ColorFamily: Identifiable {
    enum Kind { case button, box, key, background, text }
    let id: String
    let name: String
    let uses: String
    let kind: Kind
    /// which of fill (f), edge (e), letters (i) it has
    let slots: [String]
    /// the theme's own (fill, edge, letters)
    let defaults: () -> (UInt32, UInt32, UInt32)

    static let groups: [(title: String, footer: String, families: [ColorFamily])] = [
        ("按鈕（跟著語言）", "每個語言的按鈕：開著那個語言的時候，App 裡的按鈕、選到的東西、進度都是這個顏色。", [
            ColorFamily(id: "tw", name: "台語", uses: "台語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { (0x1d4630, 0x3fae66, 0xb6f0c8) }),
            ColorFamily(id: "zh", name: "華語", uses: "華語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.blue, p.blueEdge, p.blueInk) }),
            ColorFamily(id: "yue", name: "粵語", uses: "粵語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.olive, p.oliveEdge, p.oliveInk) }),
            ColorFamily(id: "hak", name: "客語", uses: "客語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { (0x5a1e2a, 0xd8434f, 0xffb3b8) }),
            ColorFamily(id: "ja", name: "日語", uses: "日語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { (0x5a2346, 0xff8cc6, 0xffc9e4) }),
            ColorFamily(id: "sv", name: "瑞典語", uses: "瑞典語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { (0x0f4a4a, 0x3fc9bd, 0x9cf0e6) }),
            ColorFamily(id: "en", name: "英語", uses: "英語的按鈕", kind: .button, slots: ["f", "e", "i"], defaults: { (0x5a3214, 0xf08a3c, 0xffd2a8) }),
        ]),
        ("一般的按鈕和方塊", "沒有語言顏色的按鈕、清單的方塊、卡片，和鍵盤的按鍵。", [
            ColorFamily(id: "fn", name: "一般", uses: "一般的按鈕、方塊、卡片", kind: .box, slots: ["f", "e"], defaults: { let p = ThemePalette.now; return (p.fn, p.fnEdge, p.glyph) }),
            ColorFamily(id: "key", name: "按鍵", uses: "鍵盤和輸入的按鍵", kind: .key, slots: ["f", "e"], defaults: { let p = ThemePalette.now; return (p.key, p.keyEdge, p.glyph) }),
        ]),
        ("顏色標示", "用顏色表示意思的按鈕和方塊。", [
            ColorFamily(id: "green", name: "綠", uses: "熟悉、答對、成功", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.green, p.greenEdge, p.greenInk) }),
            ColorFamily(id: "rust", name: "紅", uses: "不熟、答錯、刪掉", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.rust, p.rustEdge, p.rustInk) }),
            ColorFamily(id: "olive", name: "黃", uses: "收藏、不熟的詞、譯", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.olive, p.oliveEdge, p.oliveInk) }),
            ColorFamily(id: "blue", name: "藍", uses: "可以點的詞、連結", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.blue, p.blueEdge, p.blueInk) }),
            ColorFamily(id: "pink", name: "粉紅", uses: "在地詞、腔口", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.pink, p.pinkEdge, p.pinkInk) }),
            ColorFamily(id: "own", name: "紫", uses: "自訂的詞", kind: .button, slots: ["f", "e", "i"], defaults: { let p = ThemePalette.now; return (p.own, p.ownEdge, p.ownInk) }),
        ]),
        ("文字和背景", "", [
            ColorFamily(id: "bg", name: "背景", uses: "整個 App 的底色", kind: .background, slots: ["f"], defaults: { let p = ThemePalette.now; return (p.bg, p.bg, p.glyph) }),
            ColorFamily(id: "glyph", name: "文字", uses: "一般的字", kind: .text, slots: ["f"], defaults: { let p = ThemePalette.now; return (p.glyph, p.glyph, p.glyph) }),
            ColorFamily(id: "muted", name: "淡的字", uses: "說明、次要的字", kind: .text, slots: ["f"], defaults: { let p = ThemePalette.now; return (p.muted, p.muted, p.muted) }),
        ]),
    ]
}

/// the page: each set with how it looks right there, its colour, and its three colours one by one
struct ButtonColorsPage: View {
    @AppStorage(CustomColors.key) private var saved = ""
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    /// what's chosen on this page (shown at once; put into the app a moment after the last change, so dragging in
    /// the colour wheel doesn't redraw the whole app on every step)
    @State private var draft: [String: UInt32] = CustomColors.map
    @State private var commit: Task<Void, Never>?
    @State private var open: Set<String> = []

    var body: some View {
        let _ = theme
        Form {
            Section {
                Text(tr("選一個顏色，按鈕的底色、邊框和字會一起配好；「細調」可以三個分開選。沒選的跟著主題。"))
                    .ffFont(.footnote).foregroundStyle(T.muted)
            }
            ForEach(Array(ColorFamily.groups.enumerated()), id: \.offset) { _, g in
                Section {
                    ForEach(g.families) { f in row(f) }
                } header: {
                    Text(trs(g.title))
                } footer: {
                    if !g.footer.isEmpty { Text(trs(g.footer)) }
                }
            }
            Section {
                Button(tr("全部還原成主題的顏色"), role: .destructive) {
                    draft = [:]; save(now: true)
                }
                .disabled(draft.isEmpty)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("按鈕與標示的顏色"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { if commit != nil { save(now: true) } }
    }

    // (a colour now: chosen on this page, or the theme's)
    private func value(_ f: ColorFamily, _ s: String) -> UInt32 {
        if let v = draft[f.id + "." + s] { return v }
        let d = f.defaults()
        return s == "f" ? d.0 : (s == "e" ? d.1 : d.2)
    }
    private func color(_ f: ColorFamily, _ s: String) -> Color {
        Color(hex: s == "i" && !f.slots.contains("i") ? value(glyphFamily, "f") : value(f, s))
    }
    private var glyphFamily: ColorFamily { ColorFamily.groups[3].families[1] }
    private func changed(_ f: ColorFamily) -> Bool { f.slots.contains { draft[f.id + "." + $0] != nil } }

    /// the one colour that picks the set: the edge (a single colour: itself)
    private func main(_ f: ColorFamily) -> Binding<Color> {
        Binding(get: { Color(hex: value(f, f.slots.contains("e") ? "e" : "f")) }, set: { c in
            let h = CustomColors.hex(c)
            if f.slots.count == 1 { draft[f.id + ".f"] = h }
            else {
                let set = CustomColors.set(from: h)
                draft[f.id + ".f"] = set.f; draft[f.id + ".e"] = set.e
                if f.slots.contains("i") { draft[f.id + ".i"] = set.i }
            }
            save()
        })
    }
    private func one(_ f: ColorFamily, _ s: String) -> Binding<Color> {
        Binding(get: { Color(hex: value(f, s)) }, set: { c in draft[f.id + "." + s] = CustomColors.hex(c); save() })
    }

    private func row(_ f: ColorFamily) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                preview(f)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trs(f.name)).ffFont(.body, .semibold).foregroundStyle(T.glyph)
                    Text(trs(f.uses)).ffFont(.caption).foregroundStyle(T.muted)
                }
                Spacer(minLength: 4)
                if changed(f) {
                    Button {
                        for s in f.slots { draft[f.id + "." + s] = nil }
                        save()
                    } label: { Image(systemName: "arrow.uturn.backward").foregroundStyle(T.muted) }
                    .buttonStyle(.fangPlain)
                    .accessibilityLabel(tr("還原"))
                }
                ColorPicker("", selection: main(f), supportsOpacity: false).labelsHidden()
            }
            if f.slots.count > 1 {
                Button {
                    withAnimation(.snappy) { if open.contains(f.id) { open.remove(f.id) } else { open.insert(f.id) } }
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("細調")).ffFont(.caption, .semibold)
                        Image(systemName: open.contains(f.id) ? "chevron.up" : "chevron.down").font(.caption2)
                    }
                    .foregroundStyle(T.muted)
                }
                .buttonStyle(.fangPlain)
                if open.contains(f.id) {
                    ForEach(f.slots, id: \.self) { s in
                        ColorPicker(trs(s == "f" ? "底色" : (s == "e" ? "邊框" : "字的顏色")), selection: one(f, s), supportsOpacity: false)
                            .ffFont(.subheadline)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// how it looks, right there
    @ViewBuilder private func preview(_ f: ColorFamily) -> some View {
        switch f.kind {
        case .button:
            HStack(spacing: 6) {
                Text(tr("按鈕")).ffFont(.subheadline, .semibold)
                    .foregroundStyle(color(f, "i"))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(color(f, "f")))
                    .overlay(Capsule().stroke(color(f, "e"), lineWidth: 1.5))
                RoundedRectangle(cornerRadius: 6).fill(color(f, "f"))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(color(f, "e"), lineWidth: 1.5))
                    .frame(width: 22, height: 22)
            }
        case .box:
            Text(tr("方塊")).ffFont(.subheadline)
                .foregroundStyle(color(f, "i"))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(color(f, "f")))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(color(f, "e"), lineWidth: 1.5))
        case .key:
            Text("ㄅ").font(.system(size: 18, weight: .medium))
                .foregroundStyle(color(f, "i"))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 8).fill(color(f, "f")))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(color(f, "e"), lineWidth: 1.5))
        case .background:
            Text("字").ffFont(.subheadline)
                .foregroundStyle(Color(hex: value(glyphFamily, "f")))
                .frame(width: 52, height: 36)
                .background(RoundedRectangle(cornerRadius: 8).fill(color(f, "f")))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.fnEdge, lineWidth: 1))
        case .text:
            Text(tr("方方詞卡")).ffFont(.subheadline, .semibold)
                .foregroundStyle(color(f, "f"))
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: value(ColorFamily.groups[3].families[0], "f"))))
        }
    }

    /// into the app (a moment after the last change; at once when asked)
    private func save(now: Bool = false) {
        commit?.cancel()
        let d = draft
        if now {
            commit = nil
            CustomColors.map = d
            saved = CustomColors.encode(d)
            return
        }
        commit = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            CustomColors.map = d
            saved = CustomColors.encode(d)
            commit = nil
        }
    }
}
