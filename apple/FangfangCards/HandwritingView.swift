import SwiftUI
import PencilKit
import UIKit.UIGestureRecognizerSubclass
import CoreText

// 不熟 → 手寫練習 (華語): pick the characters (不熟的漢字, an HSK / TOCFL character level, the ones you know, or
// your own), then write each one with a finger or Apple Pencil while you see it, its reading and meaning.
// 描字 puts the character under the grid in 楷體, and a potion shows how closely the writing follows it.
// A round left half way carries on the next time.

// MARK: - 楷體

/// Apple's 楷體 (Kaiti TC, with Kaiti SC for the simplified characters TC doesn't have). iPhone and iPad don't
/// come with it but can download it from Apple (once, needs the internet); until then the system font is used.
enum Kaiti {
    static let tc = "STKaitiTC-Regular"
    static let sc = "STKaitiSC-Regular"
    static let huninn = "jf-openhuninn-2.1"
    /// 手寫練習's font (設定 or the menu at the top of 手寫練習): 楷體, 文楷 or 芫荽
    static let styleKey = "handwritingFont"
    /// the fonts: the name shown, the font's name, the file in the app (nil = Apple's 楷體, downloaded the first time)
    static let styles: [(name: String, ps: String, file: String?)] = [
        ("楷體", tc, nil),
        ("文楷", "LXGWWenKaiTC-Regular", "wenkai"),       // 霞鶩文楷 TC (OFL)
        ("芫荽", "Iansui-Regular", "iansui"),             // 芫荽 Iansui, for learning Taiwan's characters (OFL)
        ("粉圓", huninn, "huninn"),                       // jf open 粉圓, justfont's round one (OFL)
    ]
    static var style: Int { min(max(UserDefaults.standard.integer(forKey: styleKey), 0), styles.count - 1) }

    /// the fonts in the app, made usable (once): done in code, not in Info.plist
    private static let registerOnce: Void = {
        for s in styles {
            guard let f = s.file, UIFont(name: s.ps, size: 12) == nil,
                  let u = Bundle.main.url(forResource: f, withExtension: "ttf")
                    ?? Bundle.main.url(forResource: f, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil)
        }
    }()
    static func register() { _ = registerOnce }

    private static var appleReady: Bool { UIFont(name: tc, size: 12) != nil || UIFont(name: sc, size: 12) != nil }
    /// the chosen font can be used now
    static var ready: Bool {
        register()
        let s = styles[style]
        return s.file == nil ? appleReady : UIFont(name: s.ps, size: 12) != nil
    }

    /// Apple's 楷體 (the first choice, and what the others fall back on): downloads it if it isn't there yet;
    /// done(true) when the chosen font can be used
    static func prepare(_ done: @escaping (Bool) -> Void) {
        register()
        if UIFont(name: tc, size: 12) != nil && UIFont(name: sc, size: 12) != nil { done(ready); return }
        // a font in the app: no need to wait for the download
        if styles[style].file != nil && ready { done(true) }
        let descs = [tc, sc].map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0) } as CFArray
        var finished = false
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descs, nil) { state, _ in
            if (state == .didFinish || state == .didFailWithError) && !finished {
                finished = true
                DispatchQueue.main.async { done(ready) }
            }
            return true
        }
    }

    /// the chosen font for SwiftUI's Text (by its name: SwiftUI doesn't keep a UIFont's fallbacks, and with them it
    /// could end up drawing in another font than the canvas does)
    static func swiftUI(_ size: CGFloat) -> Font {
        register()
        let chosen = styles[style].ps
        let names = [chosen] + ["LXGWWenKaiTC-Regular", tc, sc].filter { $0 != chosen }
        guard let n = names.first(where: { UIFont(name: $0, size: size) != nil }) else { return .system(size: size) }
        return .custom(n, fixedSize: size)
    }

    /// the chosen font at a size; what it doesn't have comes from 文楷, then 楷體 (TC, then SC), then the system font
    static func font(_ size: CGFloat) -> UIFont { font(size, style: style) }

    /// a font of `styles` for SwiftUI's Text, made from the UIFont itself (by its name SwiftUI doesn't always find a
    /// font the app registered or downloaded, which is why 手寫練習 draws its characters itself)
    static func text(_ size: CGFloat, style s: Int) -> Font { Font(font(size, style: s) as CTFont) }

    /// the font `s` of `styles` at a size, with the same fallbacks
    static func font(_ size: CGFloat, style s: Int) -> UIFont {
        register()
        let chosen = styles[min(max(s, 0), styles.count - 1)].ps
        var names = [chosen]
        for n in ["LXGWWenKaiTC-Regular", tc, sc] where n != chosen { names.append(n) }
        let have = names.filter { UIFont(name: $0, size: size) != nil }
        guard let first = have.first, let main = UIFont(name: first, size: size) else { return .systemFont(ofSize: size) }
        let cascade = have.dropFirst().map { UIFontDescriptor(name: $0, size: size) }
        return UIFont(descriptor: main.fontDescriptor.addingAttributes([.cascadeList: Array(cascade)]), size: size)
    }

    /// a character drawn in 楷體, filling a square (centred on the character's own shape)
    static func image(_ ch: String, side: CGFloat, scale: CGFloat, color: UIColor) -> UIImage {
        let key = "\(ch)|\(Int(side * 4))|\(scale)|\(color.description)|\(style)|\(ready)" as NSString
        if let hit = imageCache.object(forKey: key) { return hit }
        let made = draw(ch, side: side, scale: scale, color: color)
        imageCache.setObject(made, forKey: key)
        return made
    }
    /// (drawn characters, kept: a page that's drawn again often, like the falling words, doesn't draw them again)
    private static let imageCache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 600; return c }()

    private static func draw(_ ch: String, side: CGFloat, scale: CGFloat, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { r in
            let ctx = r.cgContext
            let attr = NSAttributedString(string: ch, attributes: [.font: font(side * 0.8), .foregroundColor: color])
            let line = CTLineCreateWithAttributedString(attr)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: side)
            ctx.scaleBy(x: 1, y: -1)
            let b = CTLineGetImageBounds(line, ctx)
            ctx.textPosition = CGPoint(x: (side - b.width) / 2 - b.minX, y: (side - b.height) / 2 - b.minY)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }
}

/// text in the handwriting font chosen, drawn by the app itself (the same way as 手寫練習's character: SwiftUI's Text
/// doesn't always get a font the app registered)
struct KaitiText: View {
    let text: String
    let size: CGFloat
    var color: Color = T.glyph
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                Image(uiImage: Kaiti.image(String(ch), side: size * 1.1, scale: 3, color: UIColor(color)))
                    .resizable()
                    .frame(width: size * 1.1, height: size * 1.1)
            }
        }
        .id("\(text)\(fontStyle)\(Kaiti.ready)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

// MARK: - how closely the writing follows the character

enum TraceScore {
    static let n = 64

    /// which cells of an n × n grid have something drawn in them
    static func cells(_ img: UIImage) -> [Bool] {
        guard let cg = img.cgImage else { return [] }
        var buf = [UInt8](repeating: 0, count: n * n * 4)
        let ok: Bool = buf.withUnsafeMutableBytes { p in
            guard let ctx = CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return [] }
        return (0..<(n * n)).map { buf[$0 * 4 + 3] > 50 }
    }

    /// the cells near a drawn cell too (a little room either way)
    static func widen(_ g: [Bool], by r: Int) -> [Bool] {
        var out = g
        for y in 0..<n { for x in 0..<n where g[y * n + x] {
            for dy in -r...r { for dx in -r...r {
                let yy = y + dy, xx = x + dx
                if yy >= 0, yy < n, xx >= 0, xx < n { out[yy * n + xx] = true }
            } }
        } }
        return out
    }

    /// 0–1: how much of the character is covered, and how much of the writing is on the character
    static func score(target: [Bool], drawing: PKDrawing, side: CGFloat) -> Double {
        guard target.count == n * n, side > 0, !drawing.strokes.isEmpty else { return 0 }
        let ink = cells(drawing.image(from: CGRect(x: 0, y: 0, width: side, height: side), scale: CGFloat(n) / side))
        guard ink.count == n * n else { return 0 }
        let wideInk = widen(ink, by: 2), wideTarget = widen(target, by: 2)
        var t = 0, covered = 0, i = 0, on = 0
        for k in 0..<(n * n) {
            if target[k] { t += 1; if wideInk[k] { covered += 1 } }
            if ink[k] { i += 1; if wideTarget[k] { on += 1 } }
        }
        guard t > 0, i > 0 else { return 0 }
        let recall = Double(covered) / Double(t), precision = Double(on) / Double(i)
        return recall + precision > 0 ? 2 * recall * precision / (recall + precision) : 0
    }
}

// MARK: - the practice

struct HandwritingView: View {
    /// from a side card (新詞): just these characters (not saved, no 選字), then back to the cards
    var only: [String]? = nil
    /// 台語, from a side card: the character's word, read as in the big card's word
    var given: [String: Card] = [:]
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    /// the characters of this round (nil = choosing them)
    @State private var list: [String]?
    @State private var idx = 0
    @State private var resumed = false

    private struct Saved: Codable { let chars: [String]; let idx: Int }

    var body: some View {
        NavigationStack {
            Group {
                if let list {
                    HandwritingPad(chars: list, idx: $idx, given: given) { dismiss() }
                } else {
                    HandwritingSetup { chars in
                        idx = 0
                        list = chars
                        save()
                    }
                }
            }
            .overlay(alignment: .top) { ResumedNote(shown: $resumed).padding(.top, 4) }
            .appBackground()
            .navigationTitle(tr("手寫練習"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                }
                if list != nil && only == nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { PracticeSave.clear("handwriting", zh: store.isZh); list = nil } label: {
                            Label(tr("選字"), systemImage: "square.grid.3x3")
                        }.barTip("選字")
                    }
                }
            }
        }
        .onAppear {
            if let only, list == nil { list = only; idx = 0; return }
            guard list == nil, let s = PracticeSave.load(Saved.self, "handwriting", zh: store.isZh, scope: 0),
                  !s.chars.isEmpty, s.idx < s.chars.count else { return }
            list = s.chars; idx = s.idx; resumed = true
        }
        .onChange(of: idx) { save() }
    }

    private func save() {
        guard only == nil else { return }
        guard let list, idx < list.count else { PracticeSave.clear("handwriting", zh: store.isZh); return }
        PracticeSave.save(Saved(chars: list, idx: idx), "handwriting", zh: store.isZh, scope: 0)
    }
}

/// choosing what to write: a list, then the characters of it (all of them to start with)
private struct HandwritingSetup: View {
    @EnvironmentObject var store: Store
    let start: ([String]) -> Void
    @AppStorage("handwritingList") private var listID = "scope"
    @AppStorage("handwritingShuffle") private var shuffle = false
    @AppStorage("handwritingOwn") private var own = ""
    @State private var off: Set<String> = []

    struct Source: Identifiable { let id: String; let name: String; let chars: [String] }

    /// 練習範圍 (不熟 → 練習範圍): the characters of its words, the same words the other games use
    private var scopeSource: Source {
        var seen = Set<String>()
        let chars = store.practiceCards.flatMap { c in c.h.unicodeScalars.filter { Zhuyin.isHan($0) }.map { String($0) } }
            .filter { seen.insert($0).inserted }
        return Source(id: "scope", name: tr("練習範圍：\(store.practiceName)"), chars: chars)
    }

    private var sources: [Source] { [scopeSource] + listSources }

    private var listSources: [Source] {
        // 台語: the characters of your 不熟 / 認識 words
        if !store.isZh {
            let sets = store.twCharSets()
            var out = [Source(id: "unknown", name: trs("不熟的詞的字"), chars: sets.unknown),
                       Source(id: "known", name: trs("認識的詞的字"), chars: sets.known)]
            var seen = Set<String>()
            let mine = own.unicodeScalars.filter { Zhuyin.isHan($0) }.map { String($0) }.filter { seen.insert($0).inserted }
            out.append(Source(id: "own", name: trs("自選漢字"), chars: mine))
            return out
        }
        let sets = store.zhCharSets()
        var out = [Source(id: "unknown", name: trs("不熟的漢字"), chars: sets.all.filter { sets.unknown.contains($0) })]
        for t in store.topics where t.id > Lang.charTopicBase {
            out.append(Source(id: "level\(t.id)", name: t.name, chars: store.levelCards(t.id).compactMap { Lang.charOf($0.k) }))
        }
        out.append(Source(id: "known", name: trs("認識的漢字"), chars: sets.all.filter { sets.known.contains($0) }))
        var seen = Set<String>()
        let mine = own.unicodeScalars.filter { Zhuyin.isHan($0) }.map { String($0) }.filter { seen.insert($0).inserted }
        out.append(Source(id: "own", name: trs("自選漢字"), chars: mine))
        return out
    }

    var body: some View {
        let all = sources
        let src = all.first { $0.id == listID } ?? all[0]
        let picked = src.chars.filter { !off.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // start first, at the top (the list of characters can be long)
                Button {
                    start(shuffle ? picked.shuffled() : picked)
                } label: {
                    Label(tr("開始寫（\(picked.count) 個字）"), systemImage: "pencil.and.scribble").frame(maxWidth: .infinity, minHeight: 44)
                }.tip("開始寫（{0} 個字）")
                .prominentButton(T.btnEdge)
                .disabled(picked.isEmpty)
                Toggle(tr("打亂順序"), isOn: $shuffle).tip("打亂順序")
                Picker(tr("要寫的字"), selection: $listID) {
                    ForEach(all) { s in Text(s.id == "own" ? s.name : "\(s.name)（\(s.chars.count)）").tag(s.id) }
                }.tip("要寫的字")
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
                .onChange(of: listID) { off = [] }
                if src.id == "own" {
                    TextField(tr("輸入要寫的字"), text: $own)
                        .scaledFont(20)
                        .autocorrectionDisabled()
                        .clearButton($own)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
                }
                if src.chars.isEmpty {
                    Text(src.id == "unknown" ? trs("沒有不熟的漢字") : (src.id == "own" ? trs("請輸入文字") : trs("沒有漢字")))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                } else {
                    FitRow(spacing: 10) {
                        Text(tr("已選 \(picked.count)／\(src.chars.count)")).ffFont(.footnote).foregroundStyle(T.muted)
                        Spacer()
                        Button(tr("全選")) { off = [] }.tip("全選").ffFont(.footnote, .semibold)
                        Button(tr("全不選")) { off = Set(src.chars) }.tip("全不選").ffFont(.footnote, .semibold)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 6)], spacing: 6) {
                        ForEach(src.chars, id: \.self) { ch in
                            let on = !off.contains(ch)
                            Button { if on { off.insert(ch) } else { off.remove(ch) } } label: {
                                Text(ch).scaledFont(24)
                                    .foregroundStyle(on ? T.blueInk : T.muted.opacity(0.5))
                                    .frame(width: 46, height: 46)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(on ? T.blue.opacity(0.6) : T.fn.opacity(0.4)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? T.blueEdge : T.fnEdge, lineWidth: 1))
                            }.tip("#選字寫")
                            .buttonStyle(.fangPlain)
                            .accessibilityLabel(ch)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }
}

/// writing the characters one by one
private struct HandwritingPad: View {
    let chars: [String]
    @Binding var idx: Int
    var given: [String: Card] = [:]
    let finished: () -> Void
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1

    /// the character's card: 華語, its character card; 台語, its own word in the dictionary (the one given, or the
    /// most common reading)
    private func charCard(_ ch: String) -> Card? {
        store.isZh ? store.card(for: Lang.charKey(ch)) : (given[ch] ?? store.twCharCard(ch))
    }
    @EnvironmentObject var store: Store
    /// changes when the pad is cleared (next character, or 清掉)
    @State private var clearCount = 0
    /// a faint character under the grid to trace
    @AppStorage("handwritingTrace") private var trace = false
    @State private var kaiti = Kaiti.ready
    @State private var downloading = false
    @State private var side: CGFloat = 0
    @State private var target: [Bool] = []
    @State private var score = 0.0
    @State private var drawn = false
    @State private var lastDrawing = PKDrawing()
    /// how big the writing square is (points); 格子大小 changes it, the shadow follows
    @AppStorage("handwritingPadSize") private var padSize = 380.0
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    /// 華語's meanings in English (設定 → 主要解釋)
    @AppStorage(ZhMeaning.key) private var english = false
    @State private var penOpen = false
    @State private var colorOpen = false
    /// the biggest the square can be on this screen (set from the space there is)
    @State private var maxPad: CGFloat = 520
    /// the character whose words are shown (tapping it at the top)
    @State private var wordsFor: WordsRef?
    @Environment(\.horizontalSizeClass) private var hSize
    static let sideWidth: CGFloat = 330
    /// room for the words beside the square (iPad, not in a narrow split view)
    private func isWide(_ size: CGSize) -> Bool { hSize == .regular && size.width >= 800 && !isShort(size) }
    struct WordsRef: Identifiable { let ch: String; var id: String { ch } }

    var body: some View {
        let ch = chars[min(idx, chars.count - 1)]
        GeometryReader { g in
            let w = isWide(g.size)
            HStack(alignment: .top, spacing: 0) {
                // iPad: the words with the character beside the square, to learn it in context
                if w { sideWords(ch).frame(width: Self.sideWidth).padding([.leading, .vertical]) }
                pad(ch, wide: w, short: isShort(g.size))
            }
            .onAppear { maxPad = fit(g.size) }
            .onChange(of: g.size) { maxPad = fit(g.size) }
            .onChange(of: hSize) { maxPad = fit(g.size) }
        }
        .sheet(item: $wordsFor) { w in
            CharWordsSheet(ch: w.ch).environmentObject(store)
        }
    }

    /// the biggest square that leaves room for everything else (wide and tall enough)
    private func fit(_ size: CGSize) -> CGFloat {
        if isShort(size) { return max(180, min(size.height - 24, size.width - 400 - 60)) }
        let side = isWide(size) ? Self.sideWidth + 16 : 0
        return max(200, min(size.width - 32 - side, size.height - (trace ? 360 : 320)))
    }
    /// a phone on its side
    private func isShort(_ size: CGSize) -> Bool { size.width > size.height && size.height < 520 }

    private func sideWords(_ ch: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(tr("有「\(ch)」的詞")).ffFont(.headline).foregroundStyle(T.glyph)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, 4)
                Spacer(minLength: 8)
                // 中 / 英 (華語's meanings), standing next to the two rows of buttons
                HStack(alignment: .top, spacing: 6) {
                    if store.isZh { MeaningSwitch(vertical: true).frame(maxHeight: .infinity) }
                    RomButton(stacked: true)
                }
                .fixedSize(horizontal: false, vertical: true)     // (the switch as tall as the two rows)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 2)
            CharWordsList(ch: ch)
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var padSide: CGFloat { min(max(180, CGFloat(padSize)), maxPad) }

    private func progressRow() -> some View {
        HStack(spacing: 10) {
            PotionBar(value: Double(idx + 1) / Double(chars.count), height: 20, showMarks: false, label: trs("手寫進度"))
            Text(tr("\(idx + 1)／\(chars.count)")).latFont(14).monospacedDigit().foregroundStyle(T.muted)
        }
    }
    @ViewBuilder private func scoreAndNotes() -> some View {
        if trace {
            HStack(spacing: 10) {
                Text(tr("描得像")).ffFont(.footnote, .semibold).foregroundStyle(T.muted)
                PotionBar(value: score, height: 22, showMarks: false, label: trs("描得像"))
                Text(drawn ? "\(Int((score * 100).rounded()))%" : "—").latFont(15).monospacedDigit().foregroundStyle(T.glyph)
                    .frame(minWidth: 44, alignment: .trailing)
            }
        }
        if downloading && Kaiti.styles[Kaiti.style].file == nil {
            Text(tr("楷體下載中…")).ffFont(.caption).foregroundStyle(T.muted)
        } else if !kaiti && trace && Kaiti.styles[Kaiti.style].file == nil {
            Text(tr("無法下載楷體，改用系統字體")).ffFont(.caption).foregroundStyle(T.muted)
        }
    }
    /// 格子大小: the writing square, bigger or smaller (the shadow follows)
    private func sizeRow() -> some View {
        HStack(spacing: 10) {
            Image(systemName: "square.resize.down").foregroundStyle(T.muted)
            Slider(value: Binding(get: { Double(padSide) }, set: { padSize = $0 }), in: 180...Double(max(181, maxPad)))
                .tint(T.btnEdge)
                .accessibilityLabel(tr("格子大小"))
            Image(systemName: "square.resize.up").foregroundStyle(T.muted)
        }
    }

    private func pad(_ ch: String, wide: Bool, short: Bool = false) -> some View {
        Group {
            if short {
                // a phone on its side: everything else on the left, the square on the right
                HStack(alignment: .top, spacing: 20) {
                    ScrollView {
                        VStack(spacing: 10) {
                            progressRow()
                            header(ch, wide: wide)
                            scoreAndNotes()
                            controls
                            sizeRow()
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(maxWidth: 400)
                    canvas(ch)
                }
                .padding(.horizontal).padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 14) {
                    progressRow()
                    header(ch, wide: wide)
                    canvas(ch)
                    scoreAndNotes()
                    controls
                    sizeRow()
                    Spacer(minLength: 0)
                }
                .padding()
                .frame(maxWidth: max(640, padSide + 32))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack {
                    PenTools()
                    // 描字: on = the icon glows (no filled background), off = plain
                    Button { withAnimation(.easeInOut(duration: 0.25)) { trace.toggle() } } label: {
                        Label(tr("描字"), systemImage: "character.cursor.ibeam")
                            .foregroundStyle(trace ? T.btnInk : T.muted)
                            .shadow(color: trace ? T.btnEdge.opacity(0.95) : .clear, radius: 3)
                            .shadow(color: trace ? T.btnEdge.opacity(0.7) : .clear, radius: 9)
                    }.barTip("描字")
                    .accessibilityLabel(tr("描字"))
                    .accessibilityValue(trace ? trs("開") : trs("關"))
                    .accessibilityAddTraits(trace ? .isSelected : [])
                }
            }
        }
        .onAppear {
            if !Kaiti.ready {
                downloading = true
                Kaiti.prepare { ok in kaiti = ok; downloading = false; makeTarget(ch) }
            }
        }
        // another font: the character, the one to trace and the measuring follow it
        .onChange(of: fontStyle) {
            kaiti = Kaiti.ready
            if !kaiti { downloading = true; Kaiti.prepare { ok in kaiti = ok; downloading = false; makeTarget(ch) } }
            makeTarget(ch)
        }
        .onChange(of: idx) { score = 0; drawn = false; makeTarget(chars[min(idx, chars.count - 1)]) }
        // the square really got another size (not just laid out again): start the character over
        .onChange(of: side) { old, new in
            makeTarget(ch)
            if old > 0 && abs(old - new) > 2 { clearCount += 1; score = 0; drawn = false }
        }
        // 描字 turned on after writing: measure what's there
        .onChange(of: trace) { if trace { score = TraceScore.score(target: target, drawing: lastDrawing, side: side) } }
    }

    /// what the character is like: reading, meaning, recording
    private func info(_ ch: String) -> (reading: AttributedString, defs: [(p: String, t: String)], audio: String?) {
        // English: the dictionary's English for the character (when it has one)
        if ZhMeaning.english(1), store.isZh, let d = store.zh, let e = d.entry(char: ch, zy: ""), e.en != nil {
            let reading = store.card(for: Lang.charKey(ch)).map { store.cardRom($0, 0, -1) } ?? d.reading(e.syl(Lang.zhPlace), Lang.zhRom)
            return (reading, e.foreign.prefix(2).map { ("", $0) }, store.card(for: Lang.charKey(ch))?.audio ?? "tts:" + ch)
        }
        if !store.isZh, let c = charCard(ch) {
            return (store.cardRom(c, rom, place), c.d.prefix(2).map { ($0.p, $0.t) }, c.audio)
        }
        if let c = store.card(for: Lang.charKey(ch)) {
            return (store.cardRom(c, 0, -1), c.d.prefix(2).map { ($0.p, $0.t) }, c.audio)
        }
        if let d = store.zh, let e = d.entry(char: ch, zy: "") {
            return (d.reading(e.syl(Lang.zhPlace), Lang.zhRom), e.senses.prefix(2).map { ("", $0.text) }, "tts:" + ch)
        }
        return (AttributedString(""), [], "tts:" + ch)
    }

    private func header(_ ch: String, wide: Bool) -> some View {
        let i = info(ch)
        return HStack(alignment: .center, spacing: 16) {
            // tap: the words with this character (to learn it in context); on an iPad they're beside the square
            if wide {
                KaitiText(text: ch, size: 64, color: T.blueInk).id("\(kaiti)\(fontStyle)")
            } else {
                Button { wordsFor = WordsRef(ch: ch) } label: {
                    VStack(spacing: 0) {
                        KaitiText(text: ch, size: 64, color: T.blueInk).id("\(kaiti)\(fontStyle)")
                        Label(tr("看詞"), systemImage: "text.magnifyingglass").ffFont(.caption2, .semibold).foregroundStyle(T.muted)
                    }
                    .contentShape(Rectangle())
                }.tip("看有「{0}」的詞")
                .buttonStyle(SwellButtonStyle())
                .accessibilityLabel(tr("看有「\(ch)」的詞"))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(i.reading).latFont(24).toneGlow().foregroundStyle(T.readingInk)
                ForEach(Array(i.defs.enumerated()), id: \.offset) { n, d in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if i.defs.count > 1 { NumBadge(n: n + 1) }
                        if !d.p.isEmpty { Chip(text: d.p) }
                        Text(d.t).ffFont(.subheadline).foregroundStyle(T.glyph).lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                if let a = i.audio { PlayButton(path: a, size: 40) }
                // 華語: the meanings in 華語 or English (the same switch as 設定 → 主要解釋, so the words follow it too)
                // 我會了: the character is known (its card 認識); tap again: 不熟
                if let c = charCard(ch) { KnowCharButton(card: c) }
            }
        }
    }


    private func canvas(_ ch: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.75))
            // 米字格: the guide lines
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                    p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: h))
                    p.move(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: 0, y: h))
                }
                .stroke(T.fnEdge, style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
                .onAppear { side = w }
                .onChange(of: w) { side = w }
            }
            if trace && side > 0 {
                // the same picture the writing is measured against
                Image(uiImage: Kaiti.image(ch, side: side, scale: 2, color: UIColor(T.glyph)))
                    .resizable()
                    .opacity(0.16)
                    .allowsHitTesting(false)
                    .id("\(ch)\(kaiti)\(side)\(fontStyle)")
            }
            WritingPad(clearCount: clearCount) { d in
                lastDrawing = d
                drawn = !d.strokes.isEmpty
                if trace { score = TraceScore.score(target: target, drawing: d, side: side) }
            }
            StrokeNumbers(drawing: lastDrawing)
        }
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1.5))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .frame(width: padSide, height: padSide)
        .accessibilityLabel(tr("書寫區"))
    }

    private func makeTarget(_ ch: String) {
        guard side > 0 else { return }
        target = TraceScore.cells(Kaiti.image(ch, side: CGFloat(TraceScore.n), scale: 1, color: .white))
        if trace && drawn { score = TraceScore.score(target: target, drawing: lastDrawing, side: side) }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { go(-1) } label: { Label(tr("上一個"), systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: 40) }.tip("上一個")
                .softButton()
                .disabled(idx == 0)
            Button { clearCount += 1; score = 0; drawn = false } label: {
                Label(tr("清掉"), systemImage: "eraser").frame(maxWidth: .infinity, minHeight: 40)
            }.tip("清掉")
            .softButton()
            Button { go(1) } label: {
                Label(idx + 1 >= chars.count ? trs("完成") : trs("下一個"), systemImage: "chevron.right").frame(maxWidth: .infinity, minHeight: 40)
            }.tip("完成")
            .prominentButton(T.btnEdge)
        }
    }

    private func go(_ d: Int) {
        if d > 0 && idx + 1 >= chars.count {
            PracticeSave.clear("handwriting", zh: store.isZh)
            finished()
            return
        }
        idx = min(max(idx + d, 0), chars.count - 1)
        clearCount += 1
    }
}

/// the ink of 手寫練習: always the dark ink of the original theme, or (彩色) a new rainbow colour for every stroke
/// (so the stroke order is easy to follow); and how much the Apple Pencil's pressure changes the thickness
enum HandInk {
    /// the pen (kept under its old name: 0–2 were 筆壓's 粗細不變 / 一般 / 很敏感)
    static let pressureKey = "handwritingPressureLevel"
    /// how thick, 0–1 (from each pen's thinnest to its thickest)
    static let sizeKey = "handwritingPenSize"
    static let sizeDefault = 0.4
    static let rainbowKey = "handwritingRainbow"
    /// the ink's own colour (a colour of the tone colours' grid, as 0xRRGGBB); 0 = the dark ink
    static let colorKey = "handwritingInkColor"
    /// 延遲: how many seconds after the pen the writing shows up (0 = right away)
    static let delayKey = "handwritingInkDelay"
    /// 筆畫編號: a small circled number at the start of each stroke
    static let numbersKey = "handwritingStrokeNumbers"
    /// the dark ink (the same on every theme)
    static let dark = UIColor(red: 0x1a / 255, green: 0x1a / 255, blue: 0x1c / 255, alpha: 1)
    /// PencilKit's pens: the name, what it's like, the thinnest and thickest it's drawn here
    static let pens: [(name: String, about: String, type: PKInk.InkType, min: CGFloat, max: CGFloat)] = [
        ("簽字筆", "怎麼按都一樣粗", .monoline, 2, 14),
        ("原子筆", "按得越用力越粗", .pen, 2, 16),
        ("鋼筆", "粗細跟著筆壓和方向變最多", .fountainPen, 2, 16),
        ("鉛筆", "像鉛筆一樣有紋路，斜著寫會變寬", .pencil, 2, 14),
        ("麥克筆", "半透明的寬筆", .marker, 6, 30),
        ("蠟筆", "粗粗的蠟筆紋路", .crayon, 4, 26),
        ("水彩", "會暈開的水彩", .watercolor, 4, 26),
    ]
    static func pen(_ i: Int) -> Int { min(max(i, 0), pens.count - 1) }
    /// the width of a pen at a size (0–1)
    static func width(pen i: Int, size: Double) -> CGFloat {
        let p = pens[pen(i)]
        let w = p.min + (p.max - p.min) * CGFloat(min(max(size, 0), 1))
        let r = p.type.validWidthRange
        return min(max(w, r.lowerBound), r.upperBound)
    }
    /// the rainbow, in order: red, orange, yellow, green, teal, blue, purple, pink (the standard tone colours)
    static let rainbow: [UIColor] = [1, 2, 3, 4, 5, 6, 7, 0].map { col in
        let v = ToneColors.palette[col].shades[2]
        return UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
    /// the pen for stroke number n (0 = the first)
    /// the ink when it isn't the rainbow: the colour picked, or the dark ink
    static var solid: UIColor {
        let v = UserDefaults.standard.integer(forKey: colorKey)
        guard v > 0 else { return dark }
        return UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
    static func tool(stroke n: Int, rainbow on: Bool, pen i: Int, size: Double) -> PKInkingTool {
        let color = on ? rainbow[n % rainbow.count] : solid
        return PKInkingTool(pens[pen(i)].type, color: color, width: width(pen: i, size: size))
    }
}

/// 筆 and 粗細: in 設定 and behind the pen button at the top of 手寫練習
struct PenSettings: View {
    @AppStorage(HandInk.pressureKey) private var pen = 1
    @AppStorage(HandInk.sizeKey) private var size = HandInk.sizeDefault
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(HandInk.delayKey) private var delay = 0.0
    @AppStorage(HandInk.colorKey) private var inkColor = 0
    @AppStorage(HandInk.numbersKey) private var numbers = false
    /// in the pop-over (no Form around it)
    var compact = false

    var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("筆")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                GlassGroup {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(HandInk.pens.indices, id: \.self) { i in
                            let on = HandInk.pen(pen) == i
                            Button { withAnimation(.snappy) { pen = i } } label: {
                                Text(trs(HandInk.pens[i].name)).ffFont(.subheadline, on ? Font.Weight.bold : Font.Weight.regular)
                                    .foregroundStyle(T.glyph)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .contentShape(Capsule())
                            }.tip("#筆")
                            .buttonStyle(.fangPlain)
                            .glassChip(selected: on)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                Text(trs(HandInk.pens[HandInk.pen(pen)].about)).ffFont(.caption).foregroundStyle(T.muted)
                sizeRow
                preview
                delayRow
                Toggle(tr("筆畫編號"), isOn: $numbers).tip("筆畫編號").ffFont(.subheadline)
            }
            .padding(18)
            .frame(width: 330)
        } else {
            Picker(tr("筆"), selection: $pen) {
                ForEach(HandInk.pens.indices, id: \.self) { Text(trs(HandInk.pens[$0].name)).tag($0) }
            }.tip("筆")
            sizeRow
            preview
            delayRow
            Toggle(tr("筆畫編號"), isOn: $numbers).tip("筆畫編號")
        }
    }

    /// 延遲: the writing shows up a moment after the pen
    private var delayRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(tr("筆跡延遲")).ffFont(.subheadline).foregroundStyle(T.glyph)
                Spacer()
                Text(delay < 0.025 ? trs("立即顯示") : String(format: trs("%.1f 秒"), delay)).latFont(14).monospacedDigit().foregroundStyle(T.muted)
            }
            Slider(value: $delay, in: 0...1.5, step: 0.05).tint(T.btnEdge).accessibilityLabel(tr("筆跡延遲"))
        }
    }

    private var sizeRow: some View {
        HStack(spacing: 10) {
            Text(tr("粗細")).ffFont(.subheadline).foregroundStyle(T.glyph)
            Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(T.muted)
            Slider(value: $size, in: 0...1).tint(T.btnEdge).accessibilityLabel(tr("粗細"))
            Image(systemName: "circle.fill").font(.system(size: 14)).foregroundStyle(T.muted)
        }
    }

    /// how a stroke of this pen looks, at this thickness
    private var preview: some View {
        let w = HandInk.width(pen: pen, size: size)
        let _ = inkColor
        let type = HandInk.pens[HandInk.pen(pen)].type
        return Canvas { ctx, sz in
            var p = Path()
            let n = 60
            for k in 0...n {
                let t = CGFloat(k) / CGFloat(n)
                let pt = CGPoint(x: 12 + t * (sz.width - 24), y: sz.height / 2 + sin(t * .pi * 2) * sz.height * 0.22)
                if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            let ink = Color(rainbow ? HandInk.rainbow[0] : HandInk.solid)
            ctx.opacity = type == .marker ? 0.6 : (type == .watercolor ? 0.75 : 1)
            ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.96)))
        .accessibilityHidden(true)
    }
}

/// a PencilKit canvas: finger or Apple Pencil. The pen changes colour after each stroke in 彩色.
/// 延遲: the writing shows up a moment after the pen has been there (the canvas's own ink is then invisible, and
/// the ink is drawn a little later on top of it: first as a line following the pen, then PencilKit's own ink).
private struct WritingPad: UIViewRepresentable {
    let clearCount: Int
    /// what's on the pad when it's cleared (寫字題: going back to a character already written)
    var initial: PKDrawing? = nil
    let changed: (PKDrawing) -> Void
    @AppStorage(HandInk.pressureKey) private var level = 1
    @AppStorage(HandInk.sizeKey) private var size = HandInk.sizeDefault
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(HandInk.delayKey) private var delay = 0.0
    @AppStorage(HandInk.colorKey) private var inkColor = 0

    func makeUIView(context: Context) -> PadHost {
        let host = PadHost()
        let v = host.canvas
        v.drawingPolicy = .anyInput
        v.backgroundColor = .clear
        v.isOpaque = false
        // (light, so PencilKit draws the colours as they are instead of turning them around for dark mode)
        v.overrideUserInterfaceStyle = .light
        v.isScrollEnabled = false
        let c = context.coordinator
        v.delegate = c
        c.host = host
        c.start(initial?.strokes.count ?? 0)
        c.cleared = clearCount
        c.level = level; c.size = size; c.rainbow = rainbow; c.delay = delay; c.ink = inkColor
        host.later.delay = delay
        if let d = initial, !d.strokes.isEmpty { v.drawing = delay > 0 ? c.hidden(d) : d }
        v.tool = c.tool(stroke: v.drawing.strokes.count)
        // follows the pen (for 延遲), without getting in PencilKit's way
        let follow = PenFollower(target: nil, action: nil)
        follow.cancelsTouchesInView = false
        follow.delaysTouchesBegan = false
        follow.delaysTouchesEnded = false
        follow.delegate = c
        follow.began = { [weak c] p in c?.began(p.at, p.time); c?.host?.later.add(p) }
        follow.moved = { [weak c] p in c?.host?.later.add(p) }
        follow.ended = { [weak c] t in c?.host?.later.end(t); c?.lifted() }
        v.addGestureRecognizer(follow)
        return host
    }

    func updateUIView(_ host: PadHost, context: Context) {
        let c = context.coordinator
        c.changed = changed
        let v = host.canvas
        if c.cleared != clearCount {
            c.cleared = clearCount
            let d = initial ?? PKDrawing()
            c.start(d.strokes.count)
            v.drawing = c.delay > 0 ? c.hidden(d) : d
            host.later.reset()
            if c.delay > 0 && !d.strokes.isEmpty { host.later.show(c.shown(d), upTo: d.strokes.count) }
            v.tool = c.tool(stroke: d.strokes.count)
        }
        if c.level != level || c.rainbow != rainbow || c.size != size || c.delay != delay || c.ink != inkColor {
            let delayChanged = (c.delay > 0) != (delay > 0)
            c.level = level; c.rainbow = rainbow; c.size = size; c.delay = delay; c.ink = inkColor
            host.later.delay = delay
            v.tool = c.tool(stroke: v.drawing.strokes.count)
            // 延遲 on or off: the strokes already there in the right ink
            if delayChanged {
                v.drawing = delay > 0 ? c.hidden(v.drawing) : c.shown(v.drawing)
                host.later.reset()
                host.later.show(c.shown(v.drawing), upTo: v.drawing.strokes.count)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(changed) }

    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
        weak var host: PadHost?
        var cleared = 0
        var changed: (PKDrawing) -> Void
        var level = 1
        var size = HandInk.sizeDefault
        var rainbow = false
        var delay = 0.0
        var ink = 0
        init(_ c: @escaping (PKDrawing) -> Void) { changed = c }

        func tool(stroke n: Int) -> PKInkingTool {
            let t = HandInk.tool(stroke: n, rainbow: rainbow, pen: level, size: size)
            // 延遲: the canvas's own ink can't be seen (the ink is drawn later, on top)
            return delay > 0 ? PKInkingTool(t.inkType, color: t.color.withAlphaComponent(0.02), width: t.width) : t
        }
        /// every stroke in its real colour
        func shown(_ d: PKDrawing) -> PKDrawing {
            PKDrawing(strokes: d.strokes.enumerated().map { i, s in
                var s = s
                s.ink = PKInk(s.ink.inkType, color: HandInk.tool(stroke: i, rainbow: rainbow, pen: level, size: size).color)
                return s
            })
        }
        func hidden(_ d: PKDrawing) -> PKDrawing {
            PKDrawing(strokes: d.strokes.map { s in
                var s = s
                s.ink = PKInk(s.ink.inkType, color: s.ink.color.withAlphaComponent(0.02))
                return s
            })
        }

        /// 彩色: the strokes written (more than the canvas has yet, when writing fast), how many it had last, and how many
        /// there were when their colours were last put right (once for each number of them)
        private var begun = 0, taken = 0, put = -1
        private var down = false
        private var work: DispatchWorkItem?

        /// the pad emptied or filled from outside
        func start(_ n: Int) { begun = n; taken = n; put = -1 }

        /// the pen up: the next stroke's colour now, not when PencilKit has made a stroke of this one
        func lifted() {
            down = false
            guard rainbow, delay == 0 else { return }
            begun = max(begun, (host?.canvas.drawing.strokes.count ?? 0)) + 1
            let n = begun
            DispatchQueue.main.async { [weak self] in
                guard let self, let v = self.host?.canvas, self.begun == n, !self.down else { return }
                v.tool = self.tool(stroke: n)
            }
            // (a touch PencilKit didn't make a stroke of isn't counted)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self, let v = self.host?.canvas, self.begun == n, !self.down else { return }
                let have = v.drawing.strokes.count
                if have != self.begun { self.begun = have; v.tool = self.tool(stroke: have) }
            }
            tidy()
        }

        /// strokes on the pad in another's colour put right, a moment after the last one (never under a moving pen)
        private func tidy() {
            work?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self, !self.down, self.rainbow, self.delay == 0, let v = self.host?.canvas else { return }
                let d = v.drawing
                let wrong = d.strokes.enumerated().contains { i, s in
                    !Self.same(s.ink.color, HandInk.rainbow[i % HandInk.rainbow.count])
                }
                if wrong && self.put != d.strokes.count { self.put = d.strokes.count; v.drawing = self.shown(d) }
            }
            work = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
        }
        /// (PencilKit gives a colour back a little different)
        private static func same(_ a: UIColor, _ b: UIColor) -> Bool {
            var x: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), y = x
            a.getRed(&x.0, green: &x.1, blue: &x.2, alpha: &x.3); b.getRed(&y.0, green: &y.1, blue: &y.2, alpha: &y.3)
            return abs(x.0 - y.0) < 0.06 && abs(x.1 - y.1) < 0.06 && abs(x.2 - y.2) < 0.06
        }

        func began(_ p: CGPoint, _ t: TimeInterval) {
            down = true
            guard delay > 0, let host else { return }
            let n = host.canvas.drawing.strokes.count + host.later.unfinished
            let tl = HandInk.tool(stroke: n, rainbow: rainbow, pen: level, size: size)
            host.later.begin(p, t, ink: PKInk(tl.inkType, color: tl.color), width: tl.width)
        }

        func canvasViewDrawingDidChange(_ v: PKCanvasView) {
            let d = v.drawing
            // the next stroke's pen (彩色: the next colour; after 清掉 or undo: back to that stroke's colour)
            let want = tool(stroke: d.strokes.count < taken ? d.strokes.count : max(d.strokes.count, begun))
            if let now = v.tool as? PKInkingTool, now.color != want.color || now.inkType != want.inkType || now.width != want.width { v.tool = want }
            // (written faster than PencilKit takes the strokes in: one is in the last one's colour. What's kept is right
            // at once, and what's on the pad as soon as the pen is up)
            if d.strokes.count >= begun || d.strokes.count < taken { begun = d.strokes.count }
            if d.strokes.count < taken { put = -1 }
            taken = d.strokes.count
            let seen = delay > 0 || rainbow ? shown(d) : d
            if delay == 0 && rainbow { tidy() }
            if delay > 0 { host?.later.strokes(seen) }
            DispatchQueue.main.async { self.changed(seen) }       // (not while SwiftUI is updating the view)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// the canvas with the late ink on top
final class PadHost: UIView {
    let canvas = PKCanvasView()
    let later = LateInk()
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        addSubview(canvas)
        later.isUserInteractionEnabled = false
        later.backgroundColor = .clear
        later.isOpaque = false
        addSubview(later)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        later.frame = bounds
    }
}

/// one place of the pen: where, when, and how (pressure 0–1, nil for a finger; the pen's angles)
struct PenPoint {
    let at: CGPoint
    let time: TimeInterval
    let force: CGFloat?
    let azimuth: CGFloat
    let altitude: CGFloat
    init(_ t: UITouch, in v: UIView) {
        at = t.location(in: v)
        time = t.timestamp
        force = t.maximumPossibleForce > 0 && t.type == .pencil ? min(1, t.force / t.maximumPossibleForce) : nil
        azimuth = t.type == .pencil ? t.azimuthAngle(in: v) : 0
        altitude = t.type == .pencil ? t.altitudeAngle : .pi / 2
    }
}

/// watches the touches on the canvas (never takes them): where the pen is and when
final class PenFollower: UIGestureRecognizer {
    var began: ((PenPoint) -> Void)?
    var moved: ((PenPoint) -> Void)?
    var ended: ((TimeInterval) -> Void)?
    private weak var touch: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touch == nil, let t = touches.first, let v = view else { return }
        touch = t
        began?(PenPoint(t, in: v))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touch, touches.contains(t), let v = view else { return }
        for c in event.coalescedTouches(for: t) ?? [t] { moved?(PenPoint(c, in: v)) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touch, touches.contains(t) else { return }
        ended?(t.timestamp); touch = nil
        state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touch, touches.contains(t) else { return }
        ended?(t.timestamp); touch = nil
        state = .failed
    }
    override func reset() { touch = nil }
}

/// 延遲: draws the writing a moment late, with the pen chosen (never a stand-in line that changes afterwards). A
/// stroke being written is drawn `delay` seconds behind the pen as a PencilKit stroke of its own, in the same ink,
/// made from where the pen was, how hard it pressed and how it was held; once PencilKit has the real stroke (the
/// pen lifted), the real one is drawn as far as it's due, and when it's all there it's put with the finished ink.
final class LateInk: UIView {
    var delay = 0.0
    private struct Trail { var pts: [PenPoint]; var ink: PKInk; var width: CGFloat; var start: TimeInterval; var end: TimeInterval? }
    private var trails: [Trail] = []
    /// how many of the strokes are already drawn as ink (the image), and the strokes in their colours
    private var inked = 0
    private var all = PKDrawing()
    private var image: UIImage?
    private var link: CADisplayLink?

    var unfinished: Int { trails.count }

    func begin(_ p: CGPoint, _ t: TimeInterval, ink: PKInk, width: CGFloat) {
        trails.append(Trail(pts: [], ink: ink, width: width, start: t, end: nil))
        run()
    }
    func add(_ p: PenPoint) {
        guard !trails.isEmpty, trails[trails.count - 1].end == nil else { return }
        trails[trails.count - 1].pts.append(p)
    }
    func end(_ t: TimeInterval) {
        guard let i = trails.lastIndex(where: { $0.end == nil }) else { return }
        trails[i].end = t
    }
    /// the canvas's strokes changed (in their real colours)
    func strokes(_ d: PKDrawing) {
        // 清掉 or undo: start over from what's there
        if d.strokes.count < inked { inked = 0; trails.removeAll(); image = nil; all = d; show(d, upTo: d.strokes.count); return }
        all = d
        run()
    }
    func show(_ d: PKDrawing, upTo n: Int) {
        all = d
        inked = min(n, d.strokes.count)
        render()
        setNeedsDisplay()
    }
    func reset() {
        trails.removeAll(); inked = 0; all = PKDrawing(); image = nil
        setNeedsDisplay()
    }

    // (taken off the screen, as the iPhone's big square is when another is chosen: the timer stops)
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil }
    }

    private func run() {
        guard link == nil, window != nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }
    @objc private func tick() {
        let now = CACurrentMediaTime()
        // a stroke all there (and PencilKit has it): put with the finished ink
        while let f = trails.first, let e = f.end, e + delay <= now {
            if inked < all.strokes.count {
                trails.removeFirst()
                inked += 1
                render()
            } else if e + delay + 0.6 <= now {
                trails.removeFirst()        // a touch PencilKit didn't make a stroke of
            } else { break }
        }
        setNeedsDisplay()
        if trails.isEmpty && inked >= all.strokes.count { link?.invalidate(); link = nil }
    }
    private func render() {
        guard inked > 0, bounds.width > 0 else { image = nil; return }
        image = picture(PKDrawing(strokes: Array(all.strokes.prefix(inked))))
    }
    private func picture(_ d: PKDrawing) -> UIImage? {
        var img: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            img = d.image(from: bounds, scale: window?.screen.scale ?? 2)
        }
        return img
    }

    /// the part of trail i that's due by `until`, as a PencilKit stroke in its own ink
    private func stroke(_ i: Int, _ t: Trail, until: TimeInterval) -> PKStroke? {
        // PencilKit has the real stroke (the pen lifted): as much of it as is due
        let n = inked + i
        if t.end != nil, n < all.strokes.count {
            let real = all.strokes[n]
            let due = until - t.start
            let pts = real.path.filter { $0.timeOffset <= due }
            guard !pts.isEmpty else { return nil }
            return PKStroke(ink: real.ink, path: PKStrokePath(controlPoints: pts, creationDate: real.path.creationDate), transform: real.transform, mask: real.mask)
        }
        // still being written: made from the pen's own points (how hard it pressed: the width, as the pen does)
        let ps = t.pts.filter { $0.time <= until }
        guard !ps.isEmpty else { return nil }
        let type = t.ink.inkType
        let pressured = type == .pen || type == .fountainPen || type == .pencil || type == .crayon || type == .watercolor
        let pts = ps.map { p -> PKStrokePoint in
            let f = p.force ?? (1.0 / 3.0)
            let k = pressured ? 0.5 + 1.5 * f : 1
            let w = max(0.5, t.width * k)
            return PKStrokePoint(location: p.at, timeOffset: p.time - t.start, size: CGSize(width: w, height: w),
                                 opacity: 1, force: p.force ?? 1, azimuth: p.azimuth, altitude: p.altitude)
        }
        return PKStroke(ink: t.ink, path: PKStrokePath(controlPoints: pts, creationDate: Date()), transform: .identity, mask: nil)
    }

    override func draw(_ rect: CGRect) {
        image?.draw(in: bounds)
        let shownUntil = CACurrentMediaTime() - delay
        let ss = trails.enumerated().compactMap { stroke($0.offset, $0.element, until: shownUntil) }
        guard !ss.isEmpty else { return }
        picture(PKDrawing(strokes: ss))?.draw(in: bounds)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        render(); setNeedsDisplay()
    }
}

/// 手寫練習: the words with a character, so it can be learned in context, each with 1–2 meanings
/// (in 華語 or English, as 設定 → 主要解釋 says).
/// 華語: the dictionary's words, the ones on the word lists (HSK / TOCFL) first, the easier levels first.
/// 台語: the cards' words, in the word list's order. Tap one to open it.
struct CharWordsList: View {
    let ch: String
    @EnvironmentObject var store: Store
    @State private var zhList: [Int]?
    @State private var openCard: Card?
    @State private var openZh: ZhKey?
    @State private var openChar: WordsRefID?
    struct WordsRefID: Identifiable { let id: String }

    private var dict: ZhDict? { store.isZh ? store.zh : nil }

    var body: some View {
        List {
            if let dict {
                if dict.charIndex[ch] != nil {
                    Section {
                        Button { openChar = WordsRefID(id: ch) } label: {
                            Label(tr("「\(ch)」這個字"), systemImage: "character.book.closed").foregroundStyle(T.glyph)
                        }.tip("「{0}」這個字")
                    }
                    .listRowBackground(T.fn.opacity(0.7))
                }
                if let zhList {
                    Section(zhList.isEmpty ? trs("沒有相關的詞") : tr("有「\(ch)」的詞（\(zhList.count)）")) {
                        ForEach(zhList, id: \.self) { i in
                            let k = dict.entries[i].k
                            Button { openZh = ZhKey(k: k) } label: {
                                ZhWordRow(dict: dict, entry: dict.entries[i], meanings: 2).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.tip("#詞條")
                            .buttonStyle(.fangPlain)
                            .overlay(alignment: .leading) { statusBar(k) }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) { knowButton(k) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) { unknownButton(k) }
                        }
                    }
                    .listRowBackground(T.fn.opacity(0.7))
                } else {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                }
            } else {
                let ws = store.cards.filter { Lang.charOf($0.k) == nil && $0.h.count > 1 && $0.h.contains(ch) }
                Section(ws.isEmpty ? trs("沒有相關的詞") : tr("有「\(ch)」的詞（\(ws.count)）")) {
                    ForEach(ws, id: \.k) { c in
                        Button { openCard = c } label: { CharWordCardRow(card: c).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.tip("#詞條")
                            .buttonStyle(.fangPlain)
                            .overlay(alignment: .leading) { statusBar(c.k) }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) { knowButton(c.k) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) { unknownButton(c.k) }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            Text(tr("右滑認識・左滑不熟"))
                .ffFont(.caption).foregroundStyle(T.muted)
                .frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .sheet(item: $openCard) { CardSheet(card: $0).environmentObject(store) }
        .sheet(item: $openZh) { k in if let dict { ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) } }
        .sheet(item: $openChar) { c in if let dict { ZhCharSheet(dict: dict, ch: c.id).environmentObject(store) } }
        .task(id: ch) {
            zhList = nil
            guard let d = dict else { return }
            let c = ch
            zhList = await Task.detached(priority: .userInitiated) { () -> [Int] in
                var listed: [(Int, Int)] = [], other: [Int] = []
                var seen = Set<String>()
                for (i, e) in d.entries.enumerated() where e.h.count > 1 && e.h.contains(c) {
                    guard seen.insert(e.h).inserted else { continue }
                    let lv = [e.hsk, e.tocfl].filter { $0 > 0 }.min() ?? 0
                    if lv > 0 { listed.append((lv, i)) } else if other.count < 150 { other.append(i) }
                }
                return listed.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }.map(\.1) + other
            }.value
        }
    }
}

extension CharWordsList {
    /// the word's status as a thin bar at the row's edge: blue 認識, yellow 熟悉, orange 不熟, none not yet seen
    @ViewBuilder func statusBar(_ k: String) -> some View {
        let s = store.wordStatus(k)
        if let c = T.progressInk(s) {
            RoundedRectangle(cornerRadius: 2)
                .fill(c)
                .frame(width: 4)
                .padding(.vertical, 2)
                .offset(x: -14)
                .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .leading)))
        }
    }
    /// swipe right: 認識
    func knowButton(_ k: String) -> some View {
        Button { set(k, known: true) } label: { Label(tr("認識"), systemImage: "checkmark") }
            .tint(Color(hex: 0x4f8fe8))
    }
    /// swipe left: 不熟
    func unknownButton(_ k: String) -> some View {
        Button { set(k, known: false) } label: { Label(tr("不熟"), systemImage: "questionmark") }
            .tint(Color(hex: 0xe8913a))
    }
    private func set(_ k: String, known: Bool) {
        guard let c = store.card(for: k) else { return }
        withAnimation(.snappy) { store.mark(c, known: known) }
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

/// a 台語 word card with its reading and 1–2 meanings
struct CharWordCardRow: View {
    let card: Card
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.h).scaledFont(20, weight: .semibold).foregroundStyle(T.blueInk)
                Text(store.cardRom(card, rom, place)).latFont(16).toneGlow().foregroundStyle(T.readingInk).lineLimit(1)
                Spacer(minLength: 0)
            }
            let ds = Array(card.d.prefix(2))
            ForEach(Array(ds.enumerated()), id: \.offset) { i, d in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if ds.count > 1 { Text("\(i + 1).").ffFont(.caption, .bold).foregroundStyle(T.muted) }
                    Text(d.t).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
                }
            }
        }
    }
}

/// the words with a character, in a sheet (on a phone: tap the character at the top of 手寫練習)
struct CharWordsSheet: View {
    let ch: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            CharWordsList(ch: ch)
                .appBackground()
                .navigationTitle(tr("有「\(ch)」的詞"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") }
                    ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 6) {
                        if store.isZh { MeaningSwitch(vertical: false) }
                        RomButton()
                    }
                }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// 中 | 英: 華語's meanings in 華語 or English (the same switch as 設定 → 主要解釋); standing up (中 over 英) next
/// to the stacked spelling / 腔口 buttons
struct MeaningSwitch: View {
    var vertical = false
    @AppStorage(ZhMeaning.key) private var english = false
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    var body: some View {
        let name = ZhMeaning.names(pair)
        Button { withAnimation(.snappy) { english.toggle() } } label: {
            let parts = ForEach([false, true], id: \.self) { en in
                let on = english == en
                Text(short(en ? name.1 : name.0)).ffFont(.caption, on ? Font.Weight.bold : Font.Weight.regular)
                    .foregroundStyle(on ? T.btnInk : T.muted)
                    .frame(width: 24)
                    .frame(minHeight: 22, maxHeight: vertical ? .infinity : 22)
                    .background(Capsule().fill(on ? T.btn : Color.clear))
            }
            Group {
                if vertical { VStack(spacing: 0) { parts } } else { HStack(spacing: 0) { parts } }
            }
            .padding(2)
            .background(Capsule().fill(T.fn))
            .overlay(Capsule().stroke(T.fnEdge, lineWidth: 1.5))
            .contentShape(Capsule())
        }.tip("解釋：英文")
        .buttonStyle(.fangPlain)
        .accessibilityLabel(tr("解釋") + "：" + (english ? name.1 : name.0))
    }

    private func short(_ n: String) -> String { n == trs("中文") ? trs("中") : n == trs("英文") ? trs("英") : trs("瑞") }
}

/// 手寫練習: 我會了. Tap: the character is known (its card 認識), yellow with little rainbow rays around it;
/// tap again: 不熟.
struct KnowCharButton: View {
    /// 華語: the character card; 台語: the character's own word
    let card: Card
    @EnvironmentObject var store: Store
    @State private var pop = false
    private static let yellow = Color(hex: 0xF6C945)

    var body: some View {
        let known = store.status(card) == 1
        Button {
            let now = !known
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                if let ch = Lang.charOf(card.k) { _ = store.setCharKnown(ch, now) } else { store.mark(card, known: now, undoable: false) }
                pop = now
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if now { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.easeOut(duration: 0.2)) { pop = false } } }
        } label: {
            ZStack {
                // the rays: the rainbow, all the way round
                if known {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule()
                            .fill(Color(HandInk.rainbow[i % HandInk.rainbow.count]))
                            .frame(width: 2.5, height: 6)
                            .offset(y: -(20 + 5 + (pop ? 3 : 0)))
                            .rotationEffect(.degrees(Double(i) * 30))
                    }
                    .transition(.scale.combined(with: .opacity))
                }
                Circle()
                    .fill(known ? Self.yellow : T.fn)
                    .overlay(Circle().stroke(known ? Self.yellow.opacity(0.6) : T.fnEdge, lineWidth: 1.5))
                    .frame(width: 40, height: 40)
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(known ? Color(hex: 0x3a2a00) : T.muted)
            }
            .frame(width: 58, height: 58)
            .scaleEffect(pop ? 1.12 : 1)
            .contentShape(Circle())
        }.tip("標為認識")
        .buttonStyle(.fangPlain)
        .accessibilityLabel(known ? trs("標為認識") : trs("標為認識"))
        .accessibilityAddTraits(known ? .isSelected : [])
    }
}

// MARK: - the ink's colour

/// the ink's colour as a little ball: the colour, or the rainbow
struct InkSwatch: View {
    var size: CGFloat = 20
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(HandInk.colorKey) private var inkColor = 0
    var body: some View {
        let _ = inkColor
        Group {
            if rainbow {
                Circle().fill(AngularGradient(colors: (HandInk.rainbow + [HandInk.rainbow[0]]).map { Color($0) }, center: .center))
            } else {
                Circle().fill(Color(HandInk.solid))
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 1))
    }
}

/// 筆的顏色: the dark ink, 彩虹 (a new colour for every stroke) or one colour from the grid of balls (the same
/// colours as 選聲調顏色: one column per colour in rainbow order, light at the top and dark at the bottom)
struct InkColorPicker: View {
    /// in the pop-over (no Form around it)
    var compact = false
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(HandInk.colorKey) private var inkColor = 0

    var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("筆的顏色")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                modes
                grid
                Text(tr("中間那一排是原本的顏色，往上越淺，往下越深。")).ffFont(.caption).foregroundStyle(T.muted)
            }
            .padding(18)
            .frame(width: 330)
        } else {
            Form {
                Section { modes }.listRowBackground(T.fn.opacity(0.7))
                Section {
                    grid.frame(maxWidth: .infinity).padding(.vertical, 6)
                } header: {
                    Text(tr("自選顏色"))
                } footer: {
                    Text(tr("中間那一排是原本的顏色，往上越淺，往下越深。"))
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("筆的顏色"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// 墨色 or 彩虹
    private var modes: some View {
        GlassGroup {
            HStack(spacing: 8) {
                mode(trs("墨色"), on: !rainbow && inkColor == 0) { rainbow = false; inkColor = 0 } swatch: {
                    Circle().fill(Color(HandInk.dark)).overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 1))
                }
                mode(trs("彩虹"), on: rainbow) { rainbow = true } swatch: {
                    Circle().fill(AngularGradient(colors: (HandInk.rainbow + [HandInk.rainbow[0]]).map { Color($0) }, center: .center))
                }
            }
        }
    }

    private func mode<S: View>(_ name: String, on: Bool, _ act: @escaping () -> Void, @ViewBuilder swatch: () -> S) -> some View {
        Button { withAnimation(.snappy) { act() } } label: {
            HStack(spacing: 8) {
                swatch().frame(width: 18, height: 18)
                Text(name).ffFont(.subheadline, on ? Font.Weight.bold : Font.Weight.regular).foregroundStyle(T.glyph)
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Capsule())
        }.tip("筆的顏色")
        .buttonStyle(.fangPlain)
        .glassChip(selected: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var grid: some View {
        let cols = ToneColors.palette
        return Grid(horizontalSpacing: 4, verticalSpacing: 8) {
            ForEach(0..<5, id: \.self) { row in
                GridRow {
                    ForEach(cols.indices, id: \.self) { c in ball(cols[c].shades[row], label: cols[c].name) }
                }
            }
        }
    }

    private func ball(_ hex: UInt32, label: String) -> some View {
        let picked = !rainbow && inkColor == Int(hex)
        return Button {
            withAnimation(.snappy) { inkColor = Int(hex); rainbow = false }
        } label: {
            Circle().fill(Color(hex: hex))
                .frame(width: 27, height: 27)
                .shadow(color: Color(hex: hex).opacity(0.55), radius: picked ? 6 : 0)
                .overlay(Circle().stroke(picked ? T.glyph : Color.clear, lineWidth: 2.5).padding(-3))
                .frame(width: 31, height: 31)
                .contentShape(Circle())
        }.tip("筆的顏色")
        .buttonStyle(.fangPlain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

// MARK: - Liquid Glass chips (the pen and colour pop-overs)

/// Liquid Glass's container (iOS 26), so the chips melt together; nothing before iOS 26
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: 8) { content }.environment(\.noHoverGlow, true) } else { content }
    }
}

extension View {
    /// a capsule of Liquid Glass (iOS 26: the real one; before: frosted); the one picked is brighter and rimmed
    @ViewBuilder func glassChip(selected: Bool) -> some View {
        if #available(iOS 26.0, *) {
            self.padding(.horizontal, 10)
                .glassEffect(selected ? .regular.tint(.white.opacity(0.22)).interactive() : .regular.interactive(), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.7 : 0), lineWidth: 1.5))
        } else {
            self.padding(.horizontal, 10)
                .background(Capsule().fill(.ultraThinMaterial))
                .background(Capsule().fill(.white.opacity(selected ? 0.18 : 0)))
                .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.7 : 0.15), lineWidth: selected ? 1.5 : 1))
        }
    }
}

// MARK: - 寫字題: writing a whole word in practice (開始練習, 今天要學的詞)

enum WordWrite {
    /// 設定 → 卡片與練習 → 寫字題
    static let key = "practiceWrite"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// the word's characters in squares to write in: on an iPad all of them side by side; on a phone one at a time in a
/// big square, each written one kept in a small square above (tap one to write it again). 對答案 shows the right
/// characters faintly over the writing, and you say whether you got it
struct WordWriteArea: View {
    let chars: [String]
    /// the question has been graded (only the small squares stay, with the answer in them)
    let answered: Bool
    let grade: (Bool) -> Void
    /// just practising (a card's 寫整個詞): after 對答案, 再寫一次 (grade(false)) or 完成 (grade(true))
    var practiceOnly = false
    /// 不會寫: shows the answer, and the word is written again a little later (only then)
    var dontKnow: (() -> Void)? = nil
    /// an iPad, once it's answered: what goes beside the squares (the sentences). The squares move to the left then, one under
    /// the other, and the buttons stay at the bottom
    var beside: AnyView? = nil
    /// how high the place for the squares is then
    @State private var room: CGFloat = 0
    @State private var drawings: [PKDrawing]
    /// 格子大小: the squares stay this size (only the slider changes it; smaller only when they don't fit)
    @AppStorage("handwritingTestPadSize") private var fixedSize = 300.0
    @State private var avail: CGFloat = 0
    /// changes when a square is cleared (清掉)
    @State private var clears: [Int]
    @State private var cur = 0
    @State private var checked = false
    @State private var side: CGFloat = 0
    @State private var kaiti = Kaiti.ready
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    @Environment(\.horizontalSizeClass) private var hSize

    init(chars: [String], answered: Bool, practiceOnly: Bool = false, dontKnow: (() -> Void)? = nil, beside: AnyView? = nil, grade: @escaping (Bool) -> Void) {
        self.chars = chars; self.answered = answered; self.practiceOnly = practiceOnly; self.dontKnow = dontKnow; self.beside = beside; self.grade = grade
        _drawings = State(initialValue: Array(repeating: PKDrawing(), count: chars.count))
        _clears = State(initialValue: Array(repeating: 0, count: chars.count))
    }

    private var showAnswer: Bool { checked || answered }
    /// a square's side: the size chosen, smaller only when n of them don't fit side by side
    private func side(_ n: Int) -> CGFloat {
        let want = CGFloat(min(max(fixedSize, 140), 640))
        guard avail > 0 else { return want }
        let gap: CGFloat = 16
        return max(110, min(want, (avail - gap * CGFloat(max(n, 1) - 1)) / CGFloat(max(n, 1))))
    }
    /// an iPad (not a narrow split view): every character gets a big square at once
    private var wide: Bool { hSize == .regular }

    var body: some View {
        VStack(spacing: 12) {
            // after 對答案: what you wrote next to the character, to compare
            // (on a tablet the big squares already show the answer: the small ones would be the same thing twice)
            if showAnswer && !wide { slots }
            if wide {
                allPads
                sizeSlider
                FitRow(spacing: 12) {
                    Button { for i in chars.indices { clear(i) } } label: {
                        Label(chars.count > 1 ? trs("全部清除") : trs("清掉"), systemImage: "eraser").frame(maxWidth: .infinity, minHeight: 40)
                    }.tip("全部清除")
                    .softButton()
                    if !showAnswer, let dontKnow { dontKnowButton(dontKnow) }
                    if !showAnswer { checkButton }
                }
                .frame(maxWidth: 560)
            } else if answered {
                // (done: no square to write in any more; what you wrote, character by character, side by side and as big
                // as they fit, so the rest of the page has room) (the slots above)
                EmptyView()
            } else {
                if !showAnswer { slots }
                pad(cur).id(cur)
                    .frame(width: side(1), height: side(1))
                    .frame(maxWidth: .infinity)
                FitRow(spacing: 12) {
                    Button { clear(cur) } label: {
                        Label(tr("清掉"), systemImage: "eraser").frame(maxWidth: .infinity, minHeight: 40)
                    }.tip("清掉")
                    .softButton()
                    if !showAnswer, cur + 1 >= chars.count || chars.count == 1, let dontKnow { dontKnowButton(dontKnow) }
                    if cur + 1 < chars.count {
                        Button { cur += 1 } label: {
                            Label(tr("下一個字"), systemImage: "chevron.right").frame(maxWidth: .infinity, minHeight: 40)
                        }.tip("下一個字")
                        .prominentButton(T.btnEdge)
                    } else if !showAnswer {
                        checkButton
                    } else if chars.count > 1 {
                        Button { cur = 0 } label: {
                            Label(tr("第一個字"), systemImage: "arrow.uturn.left").frame(maxWidth: .infinity, minHeight: 40)
                        }.tip("第一個字")
                        .softButton()
                    }
                }
                sizeSlider
            }
            if showAnswer && !answered {
                // (the squares stay: write the character a few more times, over the faint one, before going on)
                Text(tr("對照淡字的寫法")).ffFont(.footnote).foregroundStyle(T.muted)
                    .frame(maxWidth: .infinity, alignment: wide ? .center : .leading)
                FitRow(spacing: 12) {
                    Button { grade(false) } label: {
                        Label(practiceOnly ? trs("再寫一次") : trs("寫錯了"), systemImage: practiceOnly ? "arrow.counterclockwise" : "xmark")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.tip("再寫一次")
                    .softButton()
                    Button { grade(true) } label: {
                        Label(practiceOnly ? trs("完成") : trs("寫對了"), systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 44)
                    }.tip("完成")
                    .prominentButton(T.btnEdge)
                }
                .frame(maxWidth: wide ? 560 : .infinity)
            }
        }
        .animation(.smooth(duration: 0.55), value: beside == nil)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { avail = g.size.width }
                .onChange(of: g.size.width) { avail = g.size.width }
        })
        .onAppear {
            if !Kaiti.ready { Kaiti.prepare { ok in kaiti = ok } }
        }
    }

    /// 格子大小 (the squares change size only with this)
    private var sizeSlider: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.resize.down").foregroundStyle(T.muted)
            Slider(value: $fixedSize, in: 140...640).tint(T.btnEdge).accessibilityLabel(tr("格子大小"))
            Image(systemName: "square.resize.up").foregroundStyle(T.muted)
            // (an iPad too: at the top, a page's buttons didn't always come when the question to write did)
            PenButton()
        }
        .frame(maxWidth: 420)
    }

    /// 不會寫: the answer shows, and (in practice and tests) the word comes back to be written again
    private func dontKnowButton(_ action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { checked = true }; action() } label: {
            Label(tr("不會寫"), systemImage: "questionmark").frame(maxWidth: .infinity, minHeight: 40)
        }.tip("不會寫")
        .softButton()
    }

    /// the character, faint (the same picture as 手寫練習's: the font chosen, drawn by the app itself)
    private func ghost(_ ch: String, _ s: CGFloat, _ opacity: Double) -> some View {
        Image(uiImage: Kaiti.image(ch, side: max(s, 1), scale: 2, color: UIColor(T.btnInk)))
            .resizable()
            .frame(width: s, height: s)
            .opacity(opacity)
            .allowsHitTesting(false)
            .id("\(ch)\(kaiti)\(fontStyle)\(Int(s))")
    }

    private var checkButton: some View {
        Button { withAnimation(.snappy) { checked = true } } label: {
            Label(tr("確認答案"), systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 40)
        }.tip("確認答案")
        .prominentButton(T.btnEdge)
    }

    /// iPad: a big square for each character, side by side (as big as the space lets them be); with something beside them,
    /// one under the other on the left, smaller when they wouldn't fit. The squares are the same ones all the time (only
    /// moved and scaled), so they glide there with what's written in them
    private var allPads: some View {
        let s = side(chars.count), gap: CGFloat = 16, column = beside != nil
        let n = CGFloat(max(chars.count, 1)), under: CGFloat = 24
        let high = ((room > 0 ? room : 480) - 10 * (n - 1)) / n - under
        let k = column ? min(1, max(60, high) / s, max(110, avail * 0.42) / s) : 1
        let row = column ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: gap))
        return HStack(alignment: .top, spacing: column ? 24 : 0) {
            row {
                ForEach(chars.indices, id: \.self) { i in
                    VStack(spacing: 6) {
                        pad(i).frame(width: s, height: s)
                            .scaleEffect(k)
                            .frame(width: s * k, height: s * k)
                        HStack(spacing: 8) {
                            Text(tr("第 \(i + 1) 個字")).ffFont(.caption).foregroundStyle(T.muted)
                            if !drawings[i].strokes.isEmpty {
                                Button { clear(i) } label: { Image(systemName: "eraser").ffFont(.caption) }.tip("清掉")
                                    .buttonStyle(.fangPlain).foregroundStyle(T.btnInk)
                                    .accessibilityLabel(tr("清掉"))
                            }
                        }
                        .frame(height: 18)
                    }
                }
            }
            .frame(maxWidth: column ? nil : .infinity)
            if let beside {
                beside
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        // (beside something: all the height there is, so the buttons are at the bottom)
        .frame(minHeight: column ? 0 : nil, maxHeight: column ? .infinity : nil, alignment: .top)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { if column { room = g.size.height } }
                .onChange(of: column ? g.size.height : 0) { _, h in
                    if h > 0, abs(h - room) > 1 { withAnimation(.smooth(duration: 0.45)) { room = h } }
                }
        })
    }

    /// the small squares: what's been written of each character (and, after 對答案, the character)
    private var slots: some View {
        // (answered on a phone: the characters share the width, as big as they fit)
        let shared = max(86, min(side(1), (avail - 10 * CGFloat(max(chars.count, 1) - 1)) / CGFloat(max(chars.count, 1))))
        let s: CGFloat = showAnswer ? (wide ? 130 : (answered ? shared : 86)) : 58
        return HStack(spacing: 10) {
            ForEach(chars.indices, id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.75))
                    if showAnswer { ghost(chars[i], s, 0.4) }
                    if side > 0 && !drawings[i].strokes.isEmpty {
                        Image(uiImage: picture(drawings[i])).resizable().scaledToFit()
                    }
                }
                .frame(width: s, height: s)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(!showAnswer && i == cur ? T.btnEdge : T.fnEdge, lineWidth: !showAnswer && i == cur ? 2.5 : 1))
                .contentShape(RoundedRectangle(cornerRadius: 12))
                .onTapGesture { if i != cur { cur = i } }
                .accessibilityLabel(tr("第 \(i + 1) 個字"))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: showAnswer)
    }

    /// a square (米字格) to write character i in
    private func pad(_ i: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.75))
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                    p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: h))
                    p.move(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: 0, y: h))
                }
                .stroke(T.fnEdge, style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
                .onAppear { side = w }
                .onChange(of: w) { side = w }
                // after 對答案: the character, faint, to write over
                if showAnswer { ghost(chars[i], w, 0.22) }
            }
            WritingPad(clearCount: clears[i], initial: drawings[i]) { d in
                if i < drawings.count { drawings[i] = d }
            }
            StrokeNumbers(drawing: drawings[i])
        }
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1.5))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .noStarBursts()
        .accessibilityLabel(tr("書寫區"))
    }

    private func clear(_ i: Int) {
        drawings[i] = PKDrawing()
        clears[i] += 1
    }

    /// the writing as a picture (in the colours as written, like the pad shows them)
    private func picture(_ d: PKDrawing) -> UIImage {
        var img = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            img = d.image(from: CGRect(x: 0, y: 0, width: side, height: side), scale: 2)
        }
        return img
    }
}

/// 新詞 on an iPad: write the whole word on the card (the word, its reading and meaning above the squares)
struct WordWriteSheet: View {
    let card: Card
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    /// the word hidden: write it from the reading and meaning
    @State private var hidden = false
    @State private var round = 0
    @State private var kaiti = Kaiti.ready

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Panel {
                    HStack(alignment: .center, spacing: 16) {
                        KaitiText(text: hidden ? String(repeating: "？", count: card.h.count) : card.h, size: 56, color: T.blueInk)
                            .id("\(kaiti)\(fontStyle)")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(store.cardRom(card, rom, place)).latFont(22).toneGlow().foregroundStyle(T.readingInk)
                            let m = store.practiceMeaning(card)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if !m.p.isEmpty { Chip(text: m.p) }
                                Text(m.t).ffFont(.subheadline).foregroundStyle(T.glyph).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                        if let a = card.audio { PlayButton(path: a, size: 40) }
                    }
                }
                WordWriteArea(chars: card.h.map(String.init), answered: false, practiceOnly: true) { done in
                    if done { dismiss() } else { round += 1 }
                }
                .id(round)
            }
            .padding()
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .appBackground()
            .navigationTitle(tr("寫整個詞"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // 藏字: write it from memory
                    Button { withAnimation(.snappy) { hidden.toggle() } } label: {
                        Label(hidden ? trs("顯示字") : trs("藏字"), systemImage: hidden ? "eye" : "eye.slash").labelStyle(.titleAndIcon)
                    }.barTip("顯示字")
                }
            }
            .onAppear { if !Kaiti.ready { Kaiti.prepare { ok in kaiti = ok } } }
        }
    }
}


/// the writing tools of the top bar: 字體 (楷體, 文楷 or 芫荽), 筆 (which pen, how thick, 筆畫編號) and 顏色 (the dark
/// ink, the rainbow or a colour of its own); the same in every place that's written in. On a phone one button for all
/// three: the three didn't fit at the top, and iOS put them away in its ⋯ menu, where they couldn't open anything
struct PenTools: View {
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    @State private var penOpen = false
    @State private var colorOpen = false
    @State private var allOpen = false
    @Environment(\.horizontalSizeClass) private var hSize
    var body: some View {
        if hSize == .compact {
            Button { allOpen = true } label: { Label(tr("筆"), systemImage: "pencil.tip") }.tip("筆")
                .sheet(isPresented: $allOpen) { PenSheet() }
        } else {
            row
        }
    }

    private var row: some View {
        HStack {
            Menu {
                Picker(tr("字體"), selection: $fontStyle) {
                    ForEach(Kaiti.styles.indices, id: \.self) { Text(trs(Kaiti.styles[$0].name)).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(tr("字體"), systemImage: "textformat")
            }.tip("字體：")
            .accessibilityLabel(tr("字體：") + trs(Kaiti.styles[Kaiti.style].name))
            Button { penOpen = true } label: { Label(tr("筆"), systemImage: "pencil.tip") }.tip("筆")
                .popover(isPresented: $penOpen) {
                    PenSettings(compact: true).presentationCompactAdaptation(.popover)
                }
            Button { colorOpen = true } label: {
                Label { Text(tr("顏色")) } icon: { InkSwatch(size: 20) }
            }.tip("筆的顏色")
            .popover(isPresented: $colorOpen) {
                InkColorPicker(compact: true).presentationCompactAdaptation(.popover)
            }
            .accessibilityLabel(tr("筆的顏色"))
        }
    }
}

/// the pen's button beside 格子大小, under the square
struct PenButton: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            Image(systemName: "pencil.tip").font(.system(size: 16, weight: .semibold)).frame(width: 28, height: 28)
        }.tip("筆")
        .softButton()
        .buttonBorderShape(.circle)
        .accessibilityLabel(tr("筆"))
        // (an iPad: beside the button; a phone: from the bottom)
        .popover(isPresented: $open) { PenSheet().frame(idealWidth: 370, idealHeight: 640) }
    }
}

/// 筆, 顏色 and 字體 together, from the bottom of a phone's screen
private struct PenSheet: View {
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    PenSettings(compact: true)
                    InkColorPicker(compact: true)
                    VStack(alignment: .leading, spacing: 14) {
                        Text(tr("字體")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                        Picker(tr("字體"), selection: $fontStyle) {
                            ForEach(Kaiti.styles.indices, id: \.self) { Text(trs(Kaiti.styles[$0].name)).tag($0) }
                        }.tip("字體")
                        .fitSegments()
                    }
                    .padding(18)
                    .frame(width: 330)
                }
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(tr("筆"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}


/// 筆畫編號 (設定 or the pen's pop-over): a small circled number by the start of each stroke, in the stroke's own
/// colour, just above where it starts (or beside it), never on top of a line
struct StrokeNumbers: View {
    let drawing: PKDrawing
    @AppStorage(HandInk.numbersKey) private var on = false
    @AppStorage(HandInk.pressureKey) private var level = 1
    @AppStorage(HandInk.sizeKey) private var size = HandInk.sizeDefault
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(HandInk.colorKey) private var inkColor = 0

    static func circled(_ n: Int) -> String {
        switch n {
        case 1...20: return String(UnicodeScalar(0x2460 + n - 1)!)
        case 21...35: return String(UnicodeScalar(0x3251 + n - 21)!)
        case 36...50: return String(UnicodeScalar(0x32B1 + n - 36)!)
        default: return "\(n)"
        }
    }

    /// where each number goes: the first place around the stroke's start (above first) with no line near it
    static func places(_ d: PKDrawing, size: CGSize) -> [CGPoint] {
        let pts: [CGPoint] = d.strokes.flatMap { s in
            s.path.interpolatedPoints(by: .distance(3)).map { $0.location.applying(s.transform) }
        }
        let r: CGFloat = 8, gap: CGFloat = 13
        let dirs: [CGVector] = [CGVector(dx: 0, dy: -1), CGVector(dx: -0.7, dy: -0.7), CGVector(dx: 0.7, dy: -0.7),
                                CGVector(dx: -1, dy: 0), CGVector(dx: 1, dy: 0), CGVector(dx: -0.7, dy: 0.7),
                                CGVector(dx: 0.7, dy: 0.7), CGVector(dx: 0, dy: 1)]
        var taken: [CGPoint] = []
        return d.strokes.map { s in
            guard let first = s.path.first?.location.applying(s.transform) else { return .zero }
            var best = CGPoint(x: first.x, y: first.y - gap), bestRoom: CGFloat = -1
            for dist in [gap, gap * 1.6, gap * 2.3] {
                for v in dirs {
                    let c = CGPoint(x: first.x + v.dx * dist, y: first.y + v.dy * dist)
                    guard c.x > r, c.y > r, c.x < size.width - r, c.y < size.height - r else { continue }
                    let room = min(pts.map { hypot($0.x - c.x, $0.y - c.y) }.min() ?? 99,
                                   taken.map { hypot($0.x - c.x, $0.y - c.y) - r }.min() ?? 99)
                    if room > r + 2 { taken.append(c); return c }
                    if room > bestRoom { best = c; bestRoom = room }
                }
            }
            taken.append(best)
            return best
        }
    }

    var body: some View {
        if on && !drawing.strokes.isEmpty {
            GeometryReader { g in
                let at = Self.places(drawing, size: g.size)
                ForEach(at.indices, id: \.self) { i in
                    Text(Self.circled(i + 1))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(uiColor: HandInk.tool(stroke: i, rainbow: rainbow, pen: level, size: size).color))
                        .position(at[i])
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - 自由寫字: a whole sheet of squares

/// a sheet of writing squares with no space between them (the size chosen with the slider, also very small); type a
/// sentence and its characters fill the squares, faint, to write over (calligraphy practice). The pen, its colour and
/// the 字體 are the same as everywhere; only here there's 上一筆 (take back the last stroke).
struct FreeWritingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("freeWritingCell") private var cell = 90.0
    @AppStorage("freeWritingText") private var text = ""
    @AppStorage("handwritingTrace") private var trace = true
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    @State private var drawing = PKDrawing()
    @State private var clearCount = 0
    @State private var page = 0
    @State private var kaiti = Kaiti.ready
    @State private var editing = false

    private var chars: [String] { text.filter { !$0.isWhitespace && !$0.isNewline }.map(String.init) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "square.grid.3x3").foregroundStyle(T.muted)
                    Slider(value: $cell, in: 28...200, step: 2)
                    Text("\(Int(cell))").latFont(13).monospacedDigit().foregroundStyle(T.muted).frame(width: 34)
                }
                .padding(.horizontal)
                HStack(spacing: 8) {
                    TextField(tr("輸入要描的句子"), text: $text)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: text) { page = 0 }
                    if !text.isEmpty {
                        Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(T.muted) }.tip("#清除文字")
                            .buttonStyle(.fangPlain)
                    }
                }
                .padding(.horizontal)
                GeometryReader { g in
                    let s = CGFloat(cell)
                    let cols = max(1, Int(g.size.width / s)), rows = max(1, Int(g.size.height / s))
                    let w = CGFloat(cols) * s, h = CGFloat(rows) * s
                    let perPage = cols * rows
                    let pages = max(1, (chars.count + perPage - 1) / max(perPage, 1))
                    ZStack(alignment: .topLeading) {
                        // the squares (米字格), no space between them
                        Path { p in
                            for c in 0...cols { p.move(to: CGPoint(x: CGFloat(c) * s, y: 0)); p.addLine(to: CGPoint(x: CGFloat(c) * s, y: h)) }
                            for r in 0...rows { p.move(to: CGPoint(x: 0, y: CGFloat(r) * s)); p.addLine(to: CGPoint(x: w, y: CGFloat(r) * s)) }
                        }
                        .stroke(T.fnEdge, lineWidth: 1.2)
                        Path { p in
                            for r in 0..<rows {
                                for c in 0..<cols {
                                    let x = CGFloat(c) * s, y = CGFloat(r) * s
                                    p.move(to: CGPoint(x: x + s / 2, y: y)); p.addLine(to: CGPoint(x: x + s / 2, y: y + s))
                                    p.move(to: CGPoint(x: x, y: y + s / 2)); p.addLine(to: CGPoint(x: x + s, y: y + s / 2))
                                    if s >= 60 {
                                        p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + s, y: y + s))
                                        p.move(to: CGPoint(x: x + s, y: y)); p.addLine(to: CGPoint(x: x, y: y + s))
                                    }
                                }
                            }
                        }
                        .stroke(T.fnEdge.opacity(0.6), style: StrokeStyle(lineWidth: 0.8, dash: [4, 4]))
                        // the sentence's characters, faint, one per square
                        if trace {
                            ForEach(0..<min(perPage, max(0, chars.count - page * perPage)), id: \.self) { i in
                                // (drawn by the app in the font chosen, like 手寫練習's character)
                                Image(uiImage: Kaiti.image(chars[page * perPage + i], side: max(s, 1), scale: 2, color: UIColor(T.btnInk)))
                                    .resizable()
                                    .opacity(0.25)
                                    .frame(width: s, height: s)
                                    .position(x: CGFloat(i % cols) * s + s / 2, y: CGFloat(i / cols) * s + s / 2)
                            }
                            .id("\(kaiti)\(fontStyle)")
                        }
                        WritingPad(clearCount: clearCount, initial: drawing) { d in drawing = d }
                            .frame(width: w, height: h)
                        StrokeNumbers(drawing: drawing).frame(width: w, height: h)
                    }
                    .frame(width: w, height: h)
                    .background(RoundedRectangle(cornerRadius: 4).fill(T.fn.opacity(0.75)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if pages > 1 {
                            HStack(spacing: 14) {
                                Button { page = max(0, page - 1); clearPage() } label: { Image(systemName: "chevron.left") }.tip("#上一頁")
                                    .disabled(page == 0)
                                Text("\(page + 1)／\(pages)").latFont(14).monospacedDigit()
                                Button { page = min(pages - 1, page + 1); clearPage() } label: { Image(systemName: "chevron.right") }.tip("#下一頁")
                                    .disabled(page >= pages - 1)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Capsule().fill(T.fn.opacity(0.95)))
                            .offset(y: 18)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .noStarBursts()
            }
            .appBackground()
            .navigationTitle(tr("自由寫字"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // 上一筆: only in 自由寫字
                    Button { undo() } label: { Label(tr("上一筆"), systemImage: "arrow.uturn.backward") }.barTip("上一筆")
                        .disabled(drawing.strokes.isEmpty)
                    Button { clearPage() } label: { Label(tr("清掉"), systemImage: "eraser") }.barTip("清掉")
                        .disabled(drawing.strokes.isEmpty)
                    PenTools()
                    Button { withAnimation(.easeInOut(duration: 0.25)) { trace.toggle() } } label: {
                        Label(tr("描字"), systemImage: "character.cursor.ibeam").foregroundStyle(trace ? T.btnInk : T.muted)
                    }.barTip("描字")
                    .accessibilityValue(trace ? trs("開") : trs("關"))
                }
            }
            .onAppear { if !Kaiti.ready { Kaiti.prepare { ok in kaiti = ok } } }
        }
    }

    private func undo() {
        guard !drawing.strokes.isEmpty else { return }
        drawing = PKDrawing(strokes: Array(drawing.strokes.dropLast()))
        clearCount += 1
    }

    private func clearPage() {
        drawing = PKDrawing()
        clearCount += 1
    }
}

// MARK: - 四字格手寫 (華語): a 四字格 (成語) from its meaning, written character by character

/// the 四字格 to write: 成語 from the dictionary (CC-CEDICT marks them "idiom"), the most common first, and the four-character
/// words of 練習範圍
enum IdiomList {
    nonisolated(unsafe) private static var cache: (n: Int, keys: [String])?
    /// every 成語 of four 漢字, the most common first (the dictionary's order)
    static func idioms(_ d: ZhDict) -> [String] {
        if let c = cache, c.n == d.entries.count { return c.keys }
        var out: [String] = []
        for e in d.entries where isFour(e.h) && (e.en ?? "").contains("(idiom)") { out.append(e.k) }
        cache = (d.entries.count, out)
        return out
    }
    /// four characters, all 漢字 (the same test as Store.canWrite, which belongs to the main thread)
    static func isFour(_ h: String) -> Bool { h.count == 4 && h.unicodeScalars.allSatisfy { $0.properties.isUnifiedIdeograph } }
}

struct IdiomWriteView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @AppStorage("idiomSource") private var source = "mine"
    @AppStorage("idiomCount") private var count = 10
    @AppStorage("idiomReading") private var showReading = true
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    /// the round (nil = choosing)
    @State private var queue: [Card]?
    @State private var idx = 0
    @State private var answered = false
    @State private var wasRight = false
    @State private var right = 0
    @State private var missed: [Card] = []
    /// written wrong once already: it came back at the end of the round
    @State private var again: Set<String> = []
    @State private var added = false

    private var commonKeys: [String] { store.zh.map { Array(IdiomList.idioms($0).prefix(300)) } ?? [] }
    private var allKeys: [String] { store.zh.map { IdiomList.idioms($0) } ?? [] }
    private var mine: [Card] { store.practiceCards.filter { IdiomList.isFour($0.h) } }

    var body: some View {
        NavigationStack {
            Group {
                if let q = queue {
                    if idx < q.count { play(q[idx], q.count) } else { done(q) }
                } else { setup }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .appBackground()
            .navigationTitle(tr("四字格手寫"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                }
            }
        }
    }

    // ── choosing ──
    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HelpNote(tr("看意思（和讀音）寫出整個四字格，一個字一個字寫，寫完對答案。寫錯的會在這一輪最後再出現一次。"))
                    .ffFont(.subheadline).foregroundStyle(T.muted)
                Picker(tr("要寫的四字格"), selection: $source) {
                    // (the 不熟 page's chosen words: an 影片詞組 of words marked in a show's subtitles, say)
                    Text(store.practiceGroup == Store.familiarScope ? tr("熟悉的詞（\(mine.count)）") : tr("不熟：\(store.practiceName)（\(mine.count)）")).tag("mine")
                    Text(tr("常見的成語（\(commonKeys.count)）")).tag("common")
                    Text(tr("所有成語（\(allKeys.count)）")).tag("all")
                }.tip("要寫的四字格")
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
                Text(tr("每輪數量")).ffFont(.footnote).foregroundStyle(T.muted)
                Picker(tr("每輪數量"), selection: $count) {
                    ForEach([5, 10, 20, 30], id: \.self) { Text("\($0)").tag($0) }
                }.tip("每輪數量")
                .fitSegments()
                Toggle(tr("顯示讀音"), isOn: $showReading).tip("顯示讀音")
                Button { start() } label: {
                    Label(tr("開始寫"), systemImage: "pencil.and.scribble").frame(maxWidth: .infinity, minHeight: 44)
                }.tip("開始寫")
                .prominentButton(T.btnEdge)
                .disabled(pool().isEmpty)
                if pool().isEmpty {
                    Text(source == "mine" ? tr("「\(store.practiceName)」沒有四字詞") : trs("未安裝華語詞典或沒有成語"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    private func pool() -> [Card] {
        switch source {
        case "mine": return mine
        case "all": return allKeys.compactMap { store.card(for: $0) }
        default: return commonKeys.compactMap { store.card(for: $0) }
        }
    }

    private func start() {
        let p: [Card]
        if source == "all" {
            // (thousands: only the cards of the ones picked are made)
            p = allKeys.shuffled().prefix(count).compactMap { store.card(for: $0) }
        } else {
            p = Array(pool().shuffled().prefix(count))
        }
        guard !p.isEmpty else { return }
        idx = 0; right = 0; missed = []; again = []; answered = false; added = false
        queue = p
    }

    /// its meaning, with the 四字格 itself left out (the dictionary's meanings often quote it)
    private func meaning(_ c: Card, hide: Bool) -> (p: String, t: String) {
        var m = store.practiceMeaning(c)
        m.t = m.t.replacingOccurrences(of: "(idiom) ", with: "").replacingOccurrences(of: "(idiom)", with: "")
        if hide { m.t = m.t.replacingOccurrences(of: c.h, with: "＿＿＿＿") }
        return m
    }

    // ── writing one ──
    // (no scrolling here: a finger writing in the squares would move the page)
    private func play(_ c: Card, _ n: Int) -> some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(tr("第 \(idx + 1)／\(n) 個")).ffFont(.footnote, .semibold).foregroundStyle(T.muted)
                    Spacer()
                    Text(tr("寫對 \(right)")).ffFont(.footnote, .semibold).foregroundStyle(T.greenInk)
                }
                Panel {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 14) {
                            KaitiText(text: answered ? c.h : "＿＿＿＿", size: 46, color: answered ? (wasRight ? T.greenInk : T.rustInk) : T.muted)
                            if showReading || answered {
                                Text(store.cardRom(c, rom, place)).latFont(20).toneGlow().foregroundStyle(T.readingInk)
                            }
                            Spacer(minLength: 0)
                        }
                        let m = meaning(c, hide: !answered)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if !m.p.isEmpty { Chip(text: m.p) }
                            Text(m.t).ffFont(.body).foregroundStyle(T.glyph).fixedSize(horizontal: false, vertical: true)
                        }
                        // (where you met it: the subtitle line, the 四字格 left out until answered; its second-language
                        // line and the video)
                        if let s = store.foundSentences(c.k).last(where: { $0.contains(c.h) }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(answered ? s : s.replacingOccurrences(of: c.h, with: "＿＿＿＿")).ffFont(.subheadline).foregroundStyle(T.blueInk)
                                let tr2 = store.foundTranslation(s)
                                if !tr2.isEmpty { Text(tr2).ffFont(.footnote).foregroundStyle(T.muted) }
                                if let src = store.foundSource(s) { Text("— " + src).ffFont(.caption2).foregroundStyle(T.muted).lineLimit(2) }
                            }
                            .padding(.top, 2)
                        }
                    }
                }
                WordWriteArea(chars: c.h.map(String.init), answered: answered, dontKnow: { miss(c) }) { ok in grade(c, ok) }
                    .id("\(idx)|\(c.k)")
                if answered {
                    FitRow(spacing: 12) {
                        if !wasRight, store.status(c) == nil || store.status(c) == 0 {
                            Button { store.addUnknown([c.k]) } label: {
                                Label(tr("加入不熟"), systemImage: "star").frame(maxWidth: .infinity, minHeight: 44)
                            }.tip("加入不熟")
                            .softButton()
                        }
                        Button { next() } label: {
                            Label(tr("下一個"), systemImage: "chevron.right").frame(maxWidth: .infinity, minHeight: 44)
                        }.tip("下一個")
                        .prominentButton(T.btnEdge)
                    }
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding()
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
    }

    private func miss(_ c: Card) {
        if !missed.contains(where: { $0.k == c.k }) { missed.append(c) }
    }
    private func grade(_ c: Card, _ ok: Bool) {
        wasRight = ok
        withAnimation(.snappy) { answered = true }
        if ok { right += 1 }
        else {
            miss(c)
            // (once more at the end of the round)
            if !again.contains(c.k), var q = queue { again.insert(c.k); q.append(c); queue = q }
        }
    }
    private func next() {
        answered = false
        withAnimation(.snappy) { idx += 1 }
    }

    // ── the end of the round ──
    private func done(_ q: [Card]) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(tr("寫完了")).ffFont(.title, .bold).foregroundStyle(T.glyph)
                Text(tr("寫對 \(right)／\(q.count)")).ffFont(.title3).foregroundStyle(T.greenInk)
                if !missed.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("寫錯的字")).ffFont(.headline).foregroundStyle(T.glyph)
                        ForEach(missed, id: \.k) { c in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                KaitiText(text: c.h, size: 26, color: T.blueInk)
                                Text(store.cardRom(c, rom, place)).latFont(15).foregroundStyle(T.readingInk)
                                Spacer(minLength: 0)
                            }
                        }
                        Button { store.addUnknown(missed.map(\.k)); added = true } label: {
                            Label(added ? trs("加好了") : trs("全部加入不熟"), systemImage: added ? "checkmark" : "star")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.tip("加好了")
                        .softButton()
                        .disabled(added)
                    }
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.7)))
                }
                FitRow(spacing: 12) {
                    Button { queue = nil } label: {
                        Label(tr("換一組"), systemImage: "square.grid.3x3").frame(maxWidth: .infinity, minHeight: 44)
                    }.tip("換一組")
                    .softButton()
                    Button { start() } label: {
                        Label(tr("再寫一輪"), systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity, minHeight: 44)
                    }.tip("再寫一輪")
                    .prominentButton(T.btnEdge)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }
}

/// squares (米字格) to write a word in when the app doesn't know the word — 一起玩 and 詞龍: the same squares as the
/// other games', with the same pen (PenTools: 筆, 顏色, 延遲, 筆畫編號) and 格子大小; start with one, add one per
/// character (加一個格子), take the last away, clear one. The drawings and the squares' side are given back.
struct GameWriteSquares: View {
    @Binding var drawings: [PKDrawing]
    /// the side of a square, for drawing them somewhere else at the same size
    @Binding var side: CGFloat
    /// changes when everything should be cleared (a new question)
    var reset = 0
    @AppStorage("handwritingTestPadSize") private var fixedSize = 300.0
    @State private var clears: [Int] = [0]
    @State private var cur = 0
    @State private var avail: CGFloat = 0
    @State private var seenReset = 0
    @Environment(\.horizontalSizeClass) private var hSize

    private var wide: Bool { hSize == .regular }
    private func sideFor(_ n: Int) -> CGFloat {
        let want = CGFloat(min(max(fixedSize, 140), 640))
        guard avail > 0 else { return want }
        let gap: CGFloat = 12
        return max(110, min(want, (avail - gap * CGFloat(max(n, 1) - 1)) / CGFloat(max(n, 1))))
    }

    var body: some View {
        VStack(spacing: 10) {
            if wide {
                // iPad: every square at once, side by side
                let s = sideFor(drawings.count)
                HStack(spacing: 12) {
                    ForEach(drawings.indices, id: \.self) { i in square(i).frame(width: s, height: s) }
                }
                .frame(maxWidth: .infinity)
            } else {
                // phone: one big square; the others small above it (tap one to write it again)
                if drawings.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(drawings.indices, id: \.self) { i in
                            ZStack {
                                RoundedRectangle(cornerRadius: 10).fill(T.fn.opacity(0.75))
                                // (drawn from the strokes' points: making a picture of a canvas's drawing here, while
                                // the canvas is being taken away and a new one made, stopped the app on iPhone)
                                if drawings.indices.contains(i), !drawings[i].strokes.isEmpty, side > 0 {
                                    InkLinesView(lines: InkLine.from(drawings[i], side: side)).padding(3)
                                }
                            }
                            .frame(width: 52, height: 52)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(i == cur ? T.btnEdge : T.fnEdge, lineWidth: i == cur ? 2.5 : 1))
                            .onTapGesture { cur = i }
                        }
                    }
                }
                let at = min(max(cur, 0), max(drawings.count - 1, 0))
                square(at).id(at).frame(width: sideFor(1), height: sideFor(1)).frame(maxWidth: .infinity)
            }
            FitRow(spacing: 10) {
                Button { clear(wide ? nil : cur) } label: {
                    Label(wide && drawings.count > 1 ? trs("全部清除") : trs("清掉"), systemImage: "eraser").frame(maxWidth: .infinity, minHeight: 38)
                }.tip("全部清除")
                .softButton()
                Button { removeLast() } label: { Label(tr("少一格"), systemImage: "minus.square").frame(maxWidth: .infinity, minHeight: 38) }.tip("少一格")
                    .softButton().disabled(drawings.count < 2)
                Button { add() } label: { Label(tr("加一個格子"), systemImage: "plus.square").frame(maxWidth: .infinity, minHeight: 38) }.tip("加一個格子")
                    .softButton().disabled(drawings.count >= 8)
            }
            HStack(spacing: 10) {
                Image(systemName: "square.resize.down").foregroundStyle(T.muted)
                Slider(value: $fixedSize, in: 140...640).tint(T.btnEdge).accessibilityLabel(tr("格子大小"))
                Image(systemName: "square.resize.up").foregroundStyle(T.muted)
                PenButton()
            }
            .frame(maxWidth: 420)
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { avail = g.size.width }.onChange(of: g.size.width) { avail = g.size.width }
        })
        .onAppear { sync() }
        .onChange(of: reset) { sync() }
    }

    private func sync() {
        guard seenReset != reset || clears.count != drawings.count else { return }
        seenReset = reset
        if drawings.isEmpty { drawings = [PKDrawing()] }
        clears = drawings.indices.map { (clears.indices.contains($0) ? clears[$0] : 0) + 1 }
        cur = 0
    }

    private func square(_ i: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.75))
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                    p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: h))
                    p.move(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: 0, y: h))
                }
                .stroke(T.fnEdge, style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
                .onAppear { side = w }
                .onChange(of: w) { side = w }
            }
            if i < clears.count, i < drawings.count {
                WritingPad(clearCount: clears[i], initial: drawings[i]) { d in
                    if i < drawings.count { drawings[i] = d }
                }
                StrokeNumbers(drawing: drawings[i])
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(wide || drawings.count < 2 ? T.fnEdge : T.btnEdge.opacity(0.6), lineWidth: 1.5))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .noStarBursts()
        .accessibilityLabel(tr("第 \(i + 1) 個字"))
    }

    private func clear(_ i: Int?) {
        for j in drawings.indices where i == nil || i == j {
            drawings[j] = PKDrawing()
            if j < clears.count { clears[j] += 1 }
        }
    }
    private func add() {
        guard drawings.count < 8 else { return }
        clears.append(0)
        drawings.append(PKDrawing())
        // (the new square once the list has it: on iPhone the big square is made again for it)
        DispatchQueue.main.async { cur = max(drawings.count - 1, 0) }
    }
    private func removeLast() {
        guard drawings.count > 1 else { return }
        cur = min(cur, drawings.count - 2)
        drawings.removeLast(); if clears.count > drawings.count { clears.removeLast() }
    }

    /// a square's writing as a picture (in the colours as written)
    static func picture(_ d: PKDrawing, _ side: CGFloat) -> UIImage {
        var img = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            img = d.image(from: CGRect(x: 0, y: 0, width: max(side, 1), height: max(side, 1)), scale: 2)
        }
        return img
    }
}

/// someone's writing in squares, as they wrote it (一起玩: the answer on the others' screens)
/// one stroke of someone's writing in a square, as sent between the players (the same as the Android and computer
/// versions'): its colour ("#rrggbb") and its points, x, y, width, x, y, width…, as parts of the square's side
struct InkLine: Codable {
    var c: String
    var p: [Double]

    /// one square's writing as lines (side: the square's side in points)
    static func from(_ d: PKDrawing, side: CGFloat) -> [InkLine] {
        guard side > 0 else { return [] }
        return d.strokes.map { s in
            var p: [Double] = []
            for q in s.path.interpolatedPoints(by: .distance(3)) {
                let at = q.location.applying(s.transform)
                p += [Double(at.x / side), Double(at.y / side), Double(max(q.size.width, 1) / side)]
            }
            return InkLine(c: hex(s.ink.color), p: p)
        }
    }
    static func hex(_ u: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
        func h(_ v: CGFloat) -> String { String(format: "%02x", Int((min(max(v, 0), 1) * 255).rounded())) }
        return "#" + h(r) + h(g) + h(b)
    }
    var color: Color {
        let t = c.hasPrefix("#") ? String(c.dropFirst()) : c
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return Color(white: 0.1) }
        return Color(hex: v)
    }
}

/// strokes drawn from their points (InkLine: parts of the square's side)
struct InkLinesView: View {
    let lines: [InkLine]
    var body: some View {
        Canvas { ctx, sz in
            let w = min(sz.width, sz.height)
            for l in lines {
                let n = l.p.count / 3
                func pt(_ k: Int) -> CGPoint { CGPoint(x: l.p[k * 3] * w, y: l.p[k * 3 + 1] * w) }
                if n == 1 {
                    let r = max(l.p[2] * w / 2, 0.75)
                    ctx.fill(Path(ellipseIn: CGRect(x: pt(0).x - r, y: pt(0).y - r, width: r * 2, height: r * 2)), with: .color(l.color))
                }
                if n >= 2 {
                    for k in 1..<n {
                        var seg = Path(); seg.move(to: pt(k - 1)); seg.addLine(to: pt(k))
                        ctx.stroke(seg, with: .color(l.color), style: StrokeStyle(lineWidth: max(l.p[k * 3 + 2] * w, 0.75), lineCap: .round))
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// someone's writing in squares, as they wrote it (一起玩: the answer on the others' screens)
struct WrittenSquares: View {
    let squares: [[InkLine]]
    var size: CGFloat = 120
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(squares.indices, id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.75))
                    GeometryReader { g in
                        let w = g.size.width, h = g.size.height
                        Path { p in
                            p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                            p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                        }
                        .stroke(T.fnEdge, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    }
                    Canvas { ctx, sz in
                        let w = sz.width
                        for l in squares[i] {
                            let n = l.p.count / 3
                            func pt(_ k: Int) -> CGPoint { CGPoint(x: l.p[k * 3] * w, y: l.p[k * 3 + 1] * w) }
                            if n == 1 {
                                let r = max(l.p[2] * w / 2, 1)
                                ctx.fill(Path(ellipseIn: CGRect(x: pt(0).x - r, y: pt(0).y - r, width: r * 2, height: r * 2)), with: .color(l.color))
                            }
                            if n >= 2 {
                                for k in 1..<n {
                                    var seg = Path(); seg.move(to: pt(k - 1)); seg.addLine(to: pt(k))
                                    ctx.stroke(seg, with: .color(l.color), style: StrokeStyle(lineWidth: max(l.p[k * 3 + 2] * w, 1), lineCap: .round))
                                }
                            }
                        }
                    }
                }
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
            }
        }
    }
}
