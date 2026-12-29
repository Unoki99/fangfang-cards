import SwiftUI

// 語法點 → 匯出 PDF: every grammar point of the language as a card (its title in tone colours with its reading,
// its level, its explanation's boxes, its sentences in tone colours with readings and translations, what it's
// linked to), laid out in a grid on A4 pages, upright or on its side, on paper or in the app's own colours.

struct GrammarExportSheet: View {
    let points: [GrammarPoint]
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("grammarPDFLandscape") private var landscape = false
    @AppStorage("grammarPDFPaper") private var paper = true
    @AppStorage("grammarPDFFull") private var full = true
    @State private var url: URL?
    @State private var busy = false
    @State private var pages = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(tr("方向"), selection: $landscape) {
                        Label(tr("直式"), systemImage: "rectangle.portrait").tag(false)
                        Label(tr("橫式"), systemImage: "rectangle").tag(true)
                    }.tip("方向")
                    .fitSegments()
                    Picker(tr("顏色"), selection: $paper) {
                        Text(tr("白色（列印）")).tag(true)
                        Text(tr("App 主題")).tag(false)
                    }.tip("顏色")
                    Picker(tr("內容"), selection: $full) {
                        Text(tr("完整")).tag(true)
                        Text(tr("精簡")).tag(false)
                    }.tip("內容")
                } footer: {
                    HelpNote(tr("每個語法點一張卡片，排成格子：直式一行兩張，橫式一行三張。A4，頁數不限。"))
                }
                Section {
                    if let url {
                        ShareLink(item: url) {
                            Label(tr("分享（\(pages) 頁）"), systemImage: "square.and.arrow.up")
                                .ffFont(.body, .semibold)
                        }.tip("分享（{0} 頁）")
                    } else {
                        Button {
                            make()
                        } label: {
                            HStack {
                                Label(busy ? tr("製作 PDF 中…") : tr("製作 PDF（\(points.count)）"), systemImage: "doc.richtext")
                                    .ffFont(.body, .semibold)
                                if busy { Spacer(); ProgressView() }
                            }
                        }.tip("製作 PDF 中…")
                        .disabled(busy || points.isEmpty)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("匯出 PDF"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
            // (a setting changed: the PDF made again)
            .onChange(of: landscape) { url = nil }
            .onChange(of: paper) { url = nil }
            .onChange(of: full) { url = nil }
        }
        .presentationDetents([.medium, .large])
    }

    private func make() {
        busy = true
        // (a moment for the spinner to show before the work)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 50_000_000)
            let r = GrammarPDF.make(points, store: store, landscape: landscape, paper: paper, full: full)
            url = r?.url
            pages = r?.pages ?? 0
            busy = false
        }
    }
}

@MainActor
enum GrammarPDF {
    static let margin: CGFloat = 28
    static let gap: CGFloat = 10
    static let head: CGFloat = 30
    static let foot: CGFloat = 20

    /// the PDF, and how many pages it has
    static func make(_ points: [GrammarPoint], store: Store, landscape: Bool, paper: Bool, full: Bool) -> (url: URL, pages: Int)? {
        // (on paper: 卷軸's light colours while it's drawn, the app's own put back after)
        let was = (AppTheme.current, AppTheme.paper)
        if paper { AppTheme.current = .scroll; AppTheme.paper = true }
        defer { AppTheme.current = was.0; AppTheme.paper = was.1 }

        let page = landscape ? CGSize(width: 842, height: 595) : CGSize(width: 595, height: 842)
        let cols = landscape ? 3 : 2
        let cw = (page.width - margin * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let avail = page.height - margin * 2 - head - foot
        let all = Dictionary(points.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let sorted = points.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let cards = sorted.map { GrammarPDFCard(point: $0, store: store, full: full, all: all) }

        // each card's height at its width
        let hs: [CGFloat] = cards.map { c in
            let r = ImageRenderer(content: c.frame(width: cw))
            r.proposedSize = ProposedViewSize(width: cw, height: nil)
            var h: CGFloat = 0
            r.render { s, _ in h = s.height }
            return min(h, avail)
        }
        // rows of the grid (as tall as their tallest card), then pages of rows
        var rows: [(ix: [Int], h: CGFloat)] = []
        for s in stride(from: 0, to: cards.count, by: cols) {
            let ix = Array(s..<min(s + cols, cards.count))
            rows.append((ix, ix.map { hs[$0] }.max() ?? 0))
        }
        var pages: [[Int]] = [[]]
        var y: CGFloat = 0
        for (ri, r) in rows.enumerated() {
            if !pages[pages.count - 1].isEmpty, y + r.h > avail { pages.append([]); y = 0 }
            pages[pages.count - 1].append(ri)
            y += r.h + gap
        }

        let name = trs(Lang.names[max(0, min(Lang.current, Lang.names.count - 1))])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(trs("語法點") + "（\(name)）.pdf")
        try? FileManager.default.removeItem(at: url)
        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        let date = Date().formatted(date: .abbreviated, time: .omitted)
        for (pi, rs) in pages.enumerated() {
            let v = GrammarPDFPage(size: page, title: trs("語法點") + " · " + name, date: date, number: "\(pi + 1) / \(pages.count)") {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(rs, id: \.self) { ri in
                        HStack(alignment: .top, spacing: gap) {
                            ForEach(rows[ri].ix, id: \.self) { i in
                                cards[i].frame(width: cw, height: rows[ri].h, alignment: .top).clipped()
                            }
                        }
                    }
                }
            }
            let r = ImageRenderer(content: v)
            r.proposedSize = ProposedViewSize(page)
            r.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return (url, pages.count)
    }

    /// a fixed size (not the app's text size): the 字體 chosen for the 漢字
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if UserDefaults.standard.integer(forKey: DictFont.key) > 0, let f = DictFont.font(size, weight: weight) { return f }
        return .system(size: size, weight: weight, design: AppTheme.current.fontDesign)
    }

    static func joined(_ ps: [AttributedString]) -> AttributedString { ps.reduce(into: AttributedString()) { $0 += $1 } }
}

/// one page: its background, a line at the top (語法點 · the language, the date), the cards, the page number
private struct GrammarPDFPage<C: View>: View {
    let size: CGSize
    let title: String
    let date: String
    let number: String
    @ViewBuilder let content: C

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(GrammarPDF.font(13, .semibold)).foregroundStyle(T.glyph)
                Spacer()
                Text(trs("方方詞卡") + " · " + date).font(.system(size: 9)).foregroundStyle(T.muted)
            }
            .frame(height: GrammarPDF.head - 8, alignment: .top)
            Rectangle().fill(T.fnEdge).frame(height: 0.75).padding(.bottom, 8)
            content
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Text(number).font(.system(size: 9)).foregroundStyle(T.muted)
            }
            .frame(height: GrammarPDF.foot, alignment: .bottom)
        }
        .padding(GrammarPDF.margin)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(T.bg)
        .environment(\.colorScheme, AppTheme.scheme)
    }
}

/// one grammar point, as a card
struct GrammarPDFCard: View {
    let point: GrammarPoint
    let store: Store
    let full: Bool
    let all: [UUID: GrammarPoint]

    var body: some View {
        let p = point
        let ink = GrammarInk.pieces(p.title, store: store)
        let ai = p.aiSections
        let ids = full ? GrammarRubric.all.map(\.id) : ["summary", "form"]
        let boxes = ids.compactMap { id -> (String, String, String)? in
            let o = p.own(id), a = ai[id] ?? ""
            return o.isEmpty && a.isEmpty ? nil : (id, o, a)
        }
        let examples = full ? p.good : Array(p.good.prefix(3))
        let linked = p.links.compactMap { all[$0] }
        return VStack(alignment: .leading, spacing: 7) {
            // the title in tone colours, its reading, its level
            Text(GrammarPDF.joined(ink.pieces)).font(GrammarPDF.font(20, .semibold))
            if let r = ink.reading, !r.characters.isEmpty {
                Text(r).font(T.lat(9.5)).foregroundStyle(T.readingInk)
            }
            HStack(spacing: 6) {
                GrammarLevelBar(level: p.level)
                if let a = p.accuracy { Text(tr("最近答對 \(Int(a * 100))%")).font(.system(size: 7.5)).foregroundStyle(T.muted) }
            }
            ForEach(boxes, id: \.0) { b in
                VStack(alignment: .leading, spacing: 2) {
                    Text(GrammarRubric.title(b.0)).font(.system(size: 7.5, weight: .bold)).foregroundStyle(T.muted)
                    if !b.1.isEmpty { Text(b.1).font(GrammarPDF.font(9)).foregroundStyle(T.glyph) }
                    if !b.2.isEmpty { Text(b.2).font(GrammarPDF.font(9)).foregroundStyle(T.glyph.opacity(b.1.isEmpty ? 1 : 0.8)) }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(T.bg.opacity(0.6)))
            }
            if !examples.isEmpty {
                Text(tr("例句")).font(.system(size: 7.5, weight: .bold)).foregroundStyle(T.muted).padding(.top, 2)
                ForEach(examples) { e in
                    let x = GrammarInk.pieces(e.text, store: store, pattern: p.pattern, codes: e.codes, trans: e.trans, base: T.linkInk)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(GrammarPDF.joined(x.pieces)).font(GrammarPDF.font(11))
                        if let r = x.reading, !r.characters.isEmpty { Text(r).font(T.lat(7.5)).foregroundStyle(T.readingInk) }
                        if !e.trans.isEmpty { Text(e.trans).font(GrammarPDF.font(8)).foregroundStyle(T.muted) }
                    }
                }
            }
            if !linked.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(tr("易混淆")).font(.system(size: 7.5, weight: .bold)).foregroundStyle(T.muted)
                    Text(linked.map(\.title).joined(separator: "、")).font(GrammarPDF.font(9)).foregroundStyle(T.glyph)
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(T.fn.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.fnEdge, lineWidth: 0.75))
    }
}
