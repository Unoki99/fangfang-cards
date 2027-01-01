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

/// one thing (or one set of things) whose colours can be chosen
struct ColorFamily: Identifiable {
    enum Kind { case button, box, key, background, text }
    let id: String
    let name: String
    let uses: String
    let kind: Kind
    /// which of fill (f), edge (e), letters (i) it has
    let slots: [String]
    /// what it is unless chosen (fill, edge, letters)
    let defaults: () -> (UInt32, UInt32, UInt32)

    private static func now(_ f: Color, _ e: Color, _ i: Color) -> (UInt32, UInt32, UInt32) { (CustomColors.hex(f), CustomColors.hex(e), CustomColors.hex(i)) }
    private static let fei = ["f", "e", "i"]

    static let groups: [(title: String, footer: String, families: [ColorFamily])] = [
        ("按鈕（跟著語言）", "每個語言的按鈕：開著那個語言的時候，App 裡的按鈕、選到的東西、進度都是這個顏色。", [
            ColorFamily(id: "tw", name: "台語", uses: "台語的按鈕", kind: .button, slots: fei, defaults: { (0x1d4630, 0x3fae66, 0xb6f0c8) }),
            ColorFamily(id: "zh", name: "華語", uses: "華語的按鈕", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.blue, p.blueEdge, p.blueInk) }),
            ColorFamily(id: "yue", name: "粵語", uses: "粵語的按鈕", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.olive, p.oliveEdge, p.oliveInk) }),
            ColorFamily(id: "hak", name: "客語", uses: "客語的按鈕", kind: .button, slots: fei, defaults: { (0x5a1e2a, 0xd8434f, 0xffb3b8) }),
            ColorFamily(id: "ja", name: "日語", uses: "日語的按鈕", kind: .button, slots: fei, defaults: { (0x5a2346, 0xff8cc6, 0xffc9e4) }),
            ColorFamily(id: "sv", name: "瑞典語", uses: "瑞典語的按鈕", kind: .button, slots: fei, defaults: { (0x0f4a4a, 0x3fc9bd, 0x9cf0e6) }),
            ColorFamily(id: "en", name: "英語", uses: "英語的按鈕", kind: .button, slots: fei, defaults: { (0x5a3214, 0xf08a3c, 0xffd2a8) }),
        ]),
        ("卡片和練習", "", [
            ColorFamily(id: "known", name: "認識", uses: "認識的按鈕、往右滑的印章和光、認識的標籤", kind: .button, slots: fei, defaults: { now(T.green, T.greenEdge, T.greenInk) }),
            ColorFamily(id: "familiar", name: "熟悉", uses: "熟悉的按鈕、往下滑的印章和光、熟悉的標籤", kind: .button, slots: fei, defaults: { now(T.olive, T.oliveEdge, T.oliveInk) }),
            ColorFamily(id: "unknown", name: "不熟", uses: "不熟的按鈕、往左滑的印章和光、不熟的標籤", kind: .button, slots: fei, defaults: { now(T.rust, T.rustEdge, T.rustInk) }),
            ColorFamily(id: "correct", name: "答對", uses: "選對的答案、「答對了」", kind: .button, slots: fei, defaults: { now(T.green, T.greenEdge, T.greenInk) }),
            ColorFamily(id: "wrong", name: "答錯", uses: "選錯的答案、「答錯了」", kind: .button, slots: fei, defaults: { now(T.rust, T.rustEdge, T.rustInk) }),
            ColorFamily(id: "done", name: "學會了", uses: "練完一輪、學會的詞", kind: .text, slots: ["i"], defaults: { now(T.greenInk, T.greenInk, T.greenInk) }),
        ]),
        ("詞典", "", [
            ColorFamily(id: "save", name: "收藏", uses: "收藏了的按鈕", kind: .button, slots: fei, defaults: { now(T.olive, T.oliveEdge, T.oliveInk) }),
            ColorFamily(id: "trans", name: "譯", uses: "例句的翻譯按鈕和翻譯", kind: .button, slots: fei, defaults: { now(T.olive, T.oliveEdge, T.oliveInk) }),
            ColorFamily(id: "reading", name: "讀音", uses: "詞和句子下面的拼音、羅馬字", kind: .text, slots: ["i"], defaults: { now(T.greenInk, T.greenInk, T.greenInk) }),
            ColorFamily(id: "link", name: "可以點的詞", uses: "例句裡點了會打開的詞", kind: .text, slots: ["i"], defaults: { now(T.blueInk, T.blueInk, T.blueInk) }),
            ColorFamily(id: "own", name: "自訂的詞", uses: "你自己加的詞", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.own, p.ownEdge, p.ownInk) }),
            ColorFamily(id: "pink", name: "在地詞", uses: "腔口的在地詞", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.pink, p.pinkEdge, p.pinkInk) }),
        ]),
        ("一般的按鈕和方塊", "沒有語言顏色的按鈕、清單的方塊、卡片，和鍵盤的按鍵。", [
            ColorFamily(id: "fn", name: "一般", uses: "一般的按鈕、方塊、卡片", kind: .box, slots: ["f", "e"], defaults: { let p = ThemePalette.now; return (p.fn, p.fnEdge, p.glyph) }),
            ColorFamily(id: "key", name: "按鍵", uses: "鍵盤和輸入的按鍵", kind: .key, slots: ["f", "e"], defaults: { let p = ThemePalette.now; return (p.key, p.keyEdge, p.glyph) }),
        ]),
        ("其他地方", "上面沒有分開的地方，照顏色一起選。上面的東西沒選的話，也跟著這裡的顏色。", [
            ColorFamily(id: "green", name: "其他綠色的地方", uses: "成功、完成的提示", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.green, p.greenEdge, p.greenInk) }),
            ColorFamily(id: "rust", name: "其他紅色的地方", uses: "警告、刪掉", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.rust, p.rustEdge, p.rustInk) }),
            ColorFamily(id: "olive", name: "其他黃色的地方", uses: "標記、提示", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.olive, p.oliveEdge, p.oliveInk) }),
            ColorFamily(id: "blue", name: "其他藍色的地方", uses: "連結、選到的東西", kind: .button, slots: fei, defaults: { let p = ThemePalette.now; return (p.blue, p.blueEdge, p.blueInk) }),
        ]),
        ("文字和背景", "", [
            ColorFamily(id: "bg", name: "背景", uses: "整個 App 的底色", kind: .background, slots: ["f"], defaults: { let p = ThemePalette.now; return (p.bg, p.bg, p.glyph) }),
            ColorFamily(id: "glyph", name: "文字", uses: "一般的字", kind: .text, slots: ["f"], defaults: { let p = ThemePalette.now; return (p.glyph, p.glyph, p.glyph) }),
            ColorFamily(id: "muted", name: "淡的字", uses: "說明、次要的字", kind: .text, slots: ["f"], defaults: { let p = ThemePalette.now; return (p.muted, p.muted, p.muted) }),
        ]),
    ]
    static var glyphFamily: ColorFamily { groups[5].families[1] }
    static var bgFamily: ColorFamily { groups[5].families[0] }
}

/// the page: each thing with how it looks right there; tap one to pick its colour from the same balls as the tone colours
struct ButtonColorsPage: View {
    @AppStorage(CustomColors.key) private var saved = ""
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    /// what's chosen on this page (shown at once; put into the app a moment after the last change, so trying several
    /// balls in a row doesn't redraw the whole app every time)
    @State private var draft: [String: UInt32] = CustomColors.map
    @State private var commit: Task<Void, Never>?
    /// the one being picked, and which of its colours ("" = all three from one)
    @State private var editing: ColorFamily?
    @State private var part = ""

    var body: some View {
        let _ = theme
        Form {
            Section {
                HelpNote(tr("點一個，從聲調顏色一樣的球裡選顏色。選「整組」的話，底色、邊框和字會一起配好；也可以三個分開選。沒選的跟著主題。"))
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
                Button(tr("還原主題顏色"), role: .destructive) {
                    draft = [:]; save(now: true)
                }.tip("還原主題顏色")
                .disabled(draft.isEmpty)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("按鈕與標籤顏色"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { f in
            NavigationStack { pickSheet(f) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(AppTheme.scheme)
        }
        .onDisappear { if commit != nil { save(now: true) } }
    }

    // (a colour now: chosen on this page, or what it is otherwise)
    private func value(_ f: ColorFamily, _ s: String) -> UInt32 {
        if let v = draft[f.id + "." + s] { return v }
        let d = f.defaults()
        return s == "f" ? d.0 : (s == "e" ? d.1 : d.2)
    }
    private func color(_ f: ColorFamily, _ s: String) -> Color { Color(hex: value(f, s)) }
    private func changed(_ f: ColorFamily) -> Bool { f.slots.contains { draft[f.id + "." + $0] != nil } }
    /// the one colour that stands for it: the edge (one colour only: that one)
    private func mainSlot(_ f: ColorFamily) -> String { f.slots.contains("e") ? "e" : f.slots[0] }

    private func pick(_ f: ColorFamily, _ hex: UInt32) {
        if part.isEmpty && f.slots.count > 1 {
            let set = CustomColors.set(from: hex)
            draft[f.id + ".f"] = set.f; draft[f.id + ".e"] = set.e
            if f.slots.contains("i") { draft[f.id + ".i"] = set.i }
        } else {
            draft[f.id + "." + (part.isEmpty ? f.slots[0] : part)] = hex
        }
        save()
    }

    private func row(_ f: ColorFamily) -> some View {
        Button { part = ""; editing = f } label: {
            HStack(spacing: 12) {
                preview(f, big: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trs(f.name)).ffFont(.body, .semibold).foregroundStyle(T.glyph)
                    Text(trs(f.uses)).ffFont(.caption).foregroundStyle(T.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if changed(f) {
                    Image(systemName: "paintbrush.fill").font(.caption).foregroundStyle(T.muted)
                }
                Circle().fill(color(f, mainSlot(f))).frame(width: 24, height: 24)
                    .overlay(Circle().stroke(T.keyEdge, lineWidth: 1.5))
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }.tip("#改這個顏色")
        .buttonStyle(.fangPlain)
    }

    /// picking: how it looks, which of its colours, the balls
    private func pickSheet(_ f: ColorFamily) -> some View {
        let slot = part.isEmpty ? mainSlot(f) : part
        let now = value(f, slot)
        return Form {
            Section {
                HStack { Spacer(); preview(f, big: true); Spacer() }
                    .padding(.vertical, 10)
            }
            .listRowBackground(T.fn.opacity(0.7))
            if f.slots.count > 1 {
                Section {
                    Picker("", selection: $part) {
                        Text(tr("整組")).tag("")
                        ForEach(f.slots, id: \.self) { s in Text(trs(s == "f" ? "底色" : (s == "e" ? "邊框" : "字的顏色"))).tag(s) }
                    }.tip("#顏色部分")
                    .fitSegments()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                let cols = ToneColors.palette
                Grid(horizontalSpacing: 4, verticalSpacing: 8) {
                    ForEach(0..<5, id: \.self) { r in
                        GridRow {
                            ForEach(cols.indices, id: \.self) { c in
                                let hex = cols[c].shades[r]
                                let on = now == hex
                                Button { withAnimation(.snappy) { pick(f, hex) } } label: {
                                    Circle().fill(Color(hex: hex))
                                        .frame(width: 27, height: 27)
                                        .shadow(color: Color(hex: hex).opacity(0.55), radius: on ? 6 : 0)
                                        .overlay(Circle().stroke(on ? T.glyph : Color.clear, lineWidth: 2.5).padding(-3))
                                        .frame(width: 31, height: 31)
                                        .contentShape(Circle())
                                }.tip("#選顏色")
                                .buttonStyle(.fangPlain)
                                .accessibilityLabel(trs(cols[c].name))
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            } footer: {
                HelpNote(part.isEmpty && f.slots.count > 1
                     ? tr("中間那一排是原本的顏色，往上越淺，往下越深。整組：選的顏色當邊框，底色和字照它配。")
                     : tr("中間那一排是原本的顏色，往上越淺，往下越深。"))
            }
            .listRowBackground(T.fn.opacity(0.7))
            if changed(f) {
                Section {
                    Button(tr("還原")) {
                        for s in f.slots { draft[f.id + "." + s] = nil }
                        save()
                    }.tip("還原")
                    .foregroundStyle(T.rustInk)
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .navigationTitle(trs(f.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { editing = nil }.barTip("完成") } }
    }

    /// how it looks, right there
    @ViewBuilder private func preview(_ f: ColorFamily, big: Bool) -> some View {
        let k: CGFloat = big ? 1.5 : 1
        switch f.kind {
        case .button:
            HStack(spacing: 6 * k) {
                Text(tr("按鈕")).font(.system(size: 14 * k, weight: .semibold))
                    .foregroundStyle(color(f, "i"))
                    .padding(.horizontal, 12 * k).padding(.vertical, 6 * k)
                    .background(Capsule().fill(color(f, "f")))
                    .overlay(Capsule().stroke(color(f, "e"), lineWidth: 1.5))
                RoundedRectangle(cornerRadius: 6 * k).fill(color(f, "f"))
                    .overlay(RoundedRectangle(cornerRadius: 6 * k).stroke(color(f, "e"), lineWidth: 1.5))
                    .frame(width: 22 * k, height: 22 * k)
            }
        case .box:
            Text(tr("方塊")).font(.system(size: 14 * k))
                .foregroundStyle(color(ColorFamily.glyphFamily, "f"))
                .padding(.horizontal, 12 * k).padding(.vertical, 8 * k)
                .background(RoundedRectangle(cornerRadius: 10).fill(color(f, "f")))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(color(f, "e"), lineWidth: 1.5))
        case .key:
            Text("ㄅ").font(.system(size: 18 * k, weight: .medium))
                .foregroundStyle(color(ColorFamily.glyphFamily, "f"))
                .frame(width: 40 * k, height: 40 * k)
                .background(RoundedRectangle(cornerRadius: 8).fill(color(f, "f")))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(color(f, "e"), lineWidth: 1.5))
        case .background:
            Text("字").font(.system(size: 14 * k))
                .foregroundStyle(color(ColorFamily.glyphFamily, "f"))
                .frame(width: 52 * k, height: 36 * k)
                .background(RoundedRectangle(cornerRadius: 8).fill(color(f, "f")))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.fnEdge, lineWidth: 1))
        case .text:
            Text(f.id == "reading" ? "Hong-hong" : (f.id == "link" ? "詞卡" : trs(f.name)))
                .font(f.id == "reading" ? T.lat(14 * k) : .system(size: 14 * k, weight: .semibold))
                .foregroundStyle(color(f, f.slots[0]))
                .padding(.horizontal, 10 * k).padding(.vertical, 8 * k)
                .background(RoundedRectangle(cornerRadius: 8).fill(color(ColorFamily.bgFamily, "f")))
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
