import SwiftUI

// MARK: - 筆記 → 匯出 PDF: a note as it looks in the app (its title, the content map, numbered headings in their
// branch colours, the words in tone colours with their readings, the boxes, the sentences, the 重點 highlighted),
// on A4 pages, on paper or in the app's own colours; or only its 重點, under the headings they're in.

struct NoteExportSheet: View {
    let note: Note
    var onlyMarks = false
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    /// 0 dark grey (the default), 1 the app's own colours
    @AppStorage("notePDFLook") private var look = 0
    @AppStorage("notePDFReadings") private var readings = true
    @State private var marksOnly = false
    @State private var url: URL?
    @State private var busy = false
    @State private var pages = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // what goes in: the whole note, or only its 重點 (under their headings)
                    Picker(tr("內容"), selection: $marksOnly) {
                        Text(tr("整篇筆記")).tag(false)
                        Text(note.placedSaves.isEmpty ? tr("只有重點") : tr("重點（\(note.placedSaves.count) 行）", en: "Highlights (\(note.placedSaves.count))")).tag(true)
                    }.tip("內容")
                    .fitSegments()
                    .disabled(note.placedSaves.isEmpty)
                }
                Section {
                    Picker(tr("顏色"), selection: $look) {
                        Text(tr("深灰")).tag(0)
                        Text(tr("App 主題")).tag(1)
                    }.tip("顏色")
                    Toggle(tr("讀音"), isOn: $readings).tip("讀音")
                }
                Section {
                    if let url {
                        ShareLink(item: url) {
                            Label(tr("分享（\(pages) 頁）"), systemImage: "square.and.arrow.up").ffFont(.body, .semibold)
                        }.tip("分享（{0} 頁）")
                    } else {
                        Button { make() } label: {
                            HStack {
                                Label(busy ? tr("製作 PDF 中…") : tr("做 PDF"), systemImage: "doc.richtext").ffFont(.body, .semibold)
                                if busy { Spacer(); ProgressView() }
                            }
                        }.tip("製作 PDF 中…")
                        .disabled(busy)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("匯出 PDF"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
            .onAppear { marksOnly = onlyMarks && !note.placedSaves.isEmpty }
            .onChange(of: look) { url = nil }
            .onChange(of: readings) { url = nil }
            .onChange(of: marksOnly) { url = nil }
        }
        .presentationDetents([.medium, .large])
    }

    private func make() {
        busy = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 50_000_000)
            let r = NotePDF.make(note, store: store, gray: look == 0, readings: readings, marksOnly: marksOnly)
            url = r?.url
            pages = r?.pages ?? 0
            busy = false
        }
    }
}

@MainActor
enum NotePDF {
    static let page = CGSize(width: 595, height: 842)
    static let margin: CGFloat = 40
    static let head: CGFloat = 26
    static let foot: CGFloat = 20
    static var width: CGFloat { page.width - margin * 2 }

    /// one piece of a page: what's drawn, the room before it, whether it must stay with the piece after it
    struct Piece {
        var view: AnyView
        var before: CGFloat
        var keep = false
    }

    /// the pages' colour: dark grey, or the theme's own
    static var ground: Color = .black

    static func make(_ n: Note, store: Store, gray: Bool, readings: Bool, marksOnly: Bool) -> (url: URL, pages: Int)? {
        let was = (AppTheme.current, AppTheme.paper)
        // (dark grey: the night theme's inks, on a soft dark grey that prints and reads well on a screen)
        if gray { AppTheme.current = .night; AppTheme.paper = false }
        ground = gray ? Color(hex: 0x2a2b2f) : T.bg
        defer { AppTheme.current = was.0; AppTheme.paper = was.1 }

        let ps = marksOnly ? marksPieces(n, store: store, readings: readings) : pieces(n, store: store, readings: readings)
        let avail = page.height - margin * 2 - head - foot
        // each piece's height at the page's width (one too tall for a page: made smaller to fit)
        var sized: [(Piece, CGFloat)] = []
        for p in ps {
            var h: CGFloat = 0
            let r = ImageRenderer(content: p.view.frame(width: width, alignment: .leading))
            r.proposedSize = ProposedViewSize(width: width, height: nil)
            r.render { s, _ in h = s.height }
            if h > avail {
                let k = avail / h
                let v = AnyView(p.view.frame(width: width, alignment: .leading).scaleEffect(k, anchor: .topLeading)
                    .frame(width: width, height: avail, alignment: .topLeading))
                sized.append((Piece(view: v, before: p.before, keep: p.keep), avail))
            } else { sized.append((p, h)) }
        }
        // pages: pieces one after another; a heading never left alone at the bottom
        var pages: [[Int]] = [[]]
        var y: CGFloat = 0
        for i in sized.indices {
            let (p, h) = sized[i]
            let gap = pages[pages.count - 1].isEmpty ? 0 : p.before
            var need = gap + h
            if p.keep, i + 1 < sized.count { need += sized[i + 1].0.before + sized[i + 1].1 }
            if !pages[pages.count - 1].isEmpty && y + need > avail {
                pages.append([]); y = 0
                y += h
            } else { y += gap + h }
            pages[pages.count - 1].append(i)
        }

        let safe = n.title.replacingOccurrences(of: "/", with: "／")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe + (marksOnly ? "（" + trs("重點") + "）" : "") + ".pdf")
        try? FileManager.default.removeItem(at: url)
        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        let date = Date().formatted(date: .abbreviated, time: .omitted)
        for (pi, ix) in pages.enumerated() {
            let v = NotePDFPage(title: pi == 0 ? "" : n.title, date: date, number: "\(pi + 1) / \(pages.count)") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(ix.enumerated()), id: \.offset) { j, i in
                        sized[i].0.view
                            .frame(width: width, alignment: .leading)
                            .padding(.top, j == 0 ? 0 : sized[i].0.before)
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

    // MARK: the pieces

    private static func font(_ size: CGFloat, _ w: Font.Weight = .regular) -> Font { GrammarPDF.font(size, w) }
    private static func joined(_ ps: [AttributedString]) -> AttributedString { GrammarPDF.joined(ps) }

    /// a line of writing in tone colours, its reading under it (marked: on the highlighter's yellow)
    private static func line(_ s: String, scope: String, store: Store, size: CGFloat, weight: Font.Weight = .regular,
                             base: Color = T.glyph, readings: Bool, marked: Bool, color: Int = 0) -> AnyView {
        let l = NoteInk.line(s, store: store, scope: scope, base: base)
        return AnyView(
            VStack(alignment: .leading, spacing: 1) {
                Text(joined(l.pieces)).font(font(size, weight)).fixedSize(horizontal: false, vertical: true)
                if readings, let r = l.reading { Text(r).font(T.lat(size * 0.62)).foregroundStyle(T.readingInk).fixedSize(horizontal: false, vertical: true) }
            }
            .background {
                if marked { RoundedRectangle(cornerRadius: 4).fill(NoteMarkStyle.fill(color)).padding(.horizontal, -4).padding(.vertical, -1.5) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        )
    }

    private static func heading(_ text: String, number: String?, level: Int, store: Store, scope: String, readings: Bool) -> AnyView {
        let size: CGFloat = [20, 16, 14][min(max(level, 0), 2)]
        return AnyView(
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let number {
                        Text(number).font(.system(size: size * 0.8, weight: .bold, design: .rounded))
                            .foregroundStyle(NoteTreeView.tint(number))
                    }
                    line(text, scope: scope, store: store, size: size, weight: .semibold, readings: readings, marked: false)
                }
                if level < 2 { Rectangle().fill(level == 0 ? T.fnEdge : T.fnEdge.opacity(0.5)).frame(height: 0.75) }
            }
        )
    }

    /// the whole note, piece by piece
    static func pieces(_ n: Note, store: Store, readings: Bool) -> [Piece] {
        var out: [Piece] = [Piece(view: title(n, store: store, readings: readings, sub: nil), before: 0)]
        if !n.tree.isEmpty {
            out.append(Piece(view: AnyView(NoteTreeView(note: n, onOpen: { _ in }, still: true).environmentObject(store)), before: 14))
        }
        let nums = NoteTreeView.numbers(n.tree)
        let spots = n.markedSpots
        let colours = n.markColours
        for b in n.blocks {
            switch b.kind {
            case .heading where b.key.isEmpty && !n.tree.isEmpty && b.sense == 2:
                // (a grammar pattern's form, as a tag)
                let v = line(b.text, scope: "\(b.id.uuidString)|0", store: store, size: 14, weight: .semibold, readings: readings, marked: false)
                out.append(Piece(view: AnyView(v.fixedSize(horizontal: true, vertical: false).frame(maxWidth: width, alignment: .leading)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7).fill(T.btn.opacity(0.35)))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(T.btnEdge.opacity(0.5), lineWidth: 0.75))),
                    before: 10, keep: true))
            case .heading:
                let level = min(max(b.sense, 0), 2)
                out.append(Piece(view: heading(b.text, number: nums[b.key], level: level, store: store, scope: "\(b.id.uuidString)|0", readings: readings),
                                 before: [20, 14, 10][level], keep: true))
            case .text:
                for (li, s) in Note.lines(b).enumerated() {
                    if s.trimmingCharacters(in: .whitespaces).isEmpty { out.append(Piece(view: AnyView(Color.clear.frame(height: 4)), before: 0)); continue }
                    out.append(Piece(view: line(s, scope: "\(b.id.uuidString)|\(li)", store: store, size: 12, readings: readings,
                                                marked: spots.contains("\(b.id.uuidString)|\(li)"), color: colours["\(b.id.uuidString)|\(li)"] ?? 0), before: li == 0 ? 8 : 3))
                }
                if !b.trans.isEmpty { out.append(Piece(view: AnyView(Text(b.trans).font(font(10)).foregroundStyle(T.muted)), before: 3)) }
            case .callout:
                let ls = Note.lines(b)
                let v = VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(ls.enumerated()), id: \.offset) { li, s in
                        line(s, scope: "\(b.id.uuidString)|\(li)", store: store, size: 12.5, readings: readings,
                             marked: spots.contains("\(b.id.uuidString)|\(li)"), color: colours["\(b.id.uuidString)|\(li)"] ?? 0)
                    }
                    if !b.trans.isEmpty { Text(b.trans).font(font(10)).foregroundStyle(T.muted) }
                }
                .padding(.vertical, 8).padding(.leading, 12).padding(.trailing, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(T.olive.opacity(0.35)))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(T.oliveEdge).frame(width: 3).padding(.vertical, 5) }
                out.append(Piece(view: AnyView(v), before: 10))
            case .example:
                out.append(Piece(view: example(b.text, trans: b.trans, scope: "\(b.id.uuidString)|0", store: store, readings: readings,
                                               marked: spots.contains("\(b.id.uuidString)|0"), color: colours["\(b.id.uuidString)|0"] ?? 0), before: 7))
            case .table:
                out.append(Piece(view: AnyView(NoteTableView(rows: b.rows, still: true, size: 10.5).frame(maxWidth: width, alignment: .leading)), before: 10))
            case .diagram:
                if let d = b.diagram { out.append(Piece(view: AnyView(NoteDiagramView(diagram: d, still: true, size: 10.5).frame(maxWidth: width)), before: 10)) }
            case .sample:
                out.append(Piece(view: AnyView(NoteSampleView(block: b, size: 12.5).frame(maxWidth: .infinity, alignment: .leading)), before: 7))
            case .meaning:
                out.append(Piece(view: meaning(b, store: store, readings: readings), before: 10))
            }
        }
        return out
    }

    /// only the 重點, under the headings they're in
    static func marksPieces(_ n: Note, store: Store, readings: Bool) -> [Piece] {
        var out: [Piece] = [Piece(view: title(n, store: store, readings: readings, sub: trs("重點")), before: 0)]
        for g in NoteMarkGroup.of(n) {
            for (i, h) in g.path.enumerated() {
                out.append(Piece(view: heading(h.title, number: h.number, level: min(i, 2), store: store, scope: "path|\(h.title)", readings: readings),
                                 before: i == 0 ? 18 : 8, keep: true))
            }
            for (j, it) in g.items.enumerated() {
                let v = it.block.kind == .example
                    ? example(it.text, trans: it.block.trans, scope: "\(it.block.id.uuidString)|0", store: store, readings: readings, marked: true, color: it.color)
                    : it.block.kind == .table ? AnyView(NoteTableView(rows: it.block.rows, still: true, size: 10.5))
                    : it.block.kind == .diagram ? AnyView(it.block.diagram.map { NoteDiagramView(diagram: $0, still: true, size: 10.5) })
                    : it.block.kind == .sample ? AnyView(NoteSampleView(block: it.block, size: 12.5))
                    : line(it.text, scope: "\(it.block.id.uuidString)|\(it.line)", store: store, size: 12.5, readings: readings, marked: true, color: it.color)
                out.append(Piece(view: v, before: j == 0 ? 8 : 6))
            }
        }
        return out
    }

    private static func title(_ n: Note, store: Store, readings: Bool, sub: String?) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 6) {
                line(n.title, scope: "t:\(n.id.uuidString)", store: store, size: 26, weight: .semibold, readings: readings, marked: false)
                HStack(spacing: 8) {
                    if let sub {
                        Text(sub).font(font(11, .bold)).foregroundStyle(NoteMarkStyle.ink)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(NoteMarkStyle.fill))
                    }
                    if !n.theme.isEmpty {
                        Text(n.theme).font(font(10)).foregroundStyle(T.muted)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(T.fn))
                    }
                    Text(n.edited.formatted(date: .abbreviated, time: .omitted)).font(font(10)).foregroundStyle(T.muted)
                }
            }
        )
    }

    private static func example(_ text: String, trans: String, scope: String, store: Store, readings: Bool, marked: Bool, color: Int = 0) -> AnyView {
        AnyView(
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(T.linkInk.opacity(0.5)).frame(width: 2)
                VStack(alignment: .leading, spacing: 2) {
                    line(text, scope: scope, store: store, size: 13, base: T.linkInk, readings: readings, marked: marked, color: color)
                    if !trans.isEmpty { Text(trans).font(font(10)).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 10)
        )
    }

    /// a meaning as the dictionary shows it: the word and its reading, the meaning, its sentences
    private static func meaning(_ b: NoteBlock, store: Store, readings: Bool) -> AnyView {
        var head = AttributedString(b.word.isEmpty ? Dict.hanOf(b.key) : b.word)
        head.swiftUI.foregroundColor = T.glyph
        var reading: AttributedString?
        if store.isZh, let z = store.zh, let e = z.entry(b.key) {
            head = z.hanText(e.h, e.syl(store.zhPlace), base: T.glyph)
            reading = z.reading(e.syl(store.zhPlace), store.zhRom)
        } else if let d = store.dict, b.key.contains("\t") {
            let rom = UserDefaults.standard.integer(forKey: "rom")
            let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
            if ToneColors.system != 0 { head = d.wordHanToneText(b.key, place, system: ToneColors.system, base: T.glyph) }
            reading = d.wordText(b.key, rom, place)
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(head).font(font(18, .semibold))
                    if readings, let reading { Text(reading).font(T.lat(11)).foregroundStyle(T.readingInk) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if b.sense > 0 { Text("\(b.sense).").font(font(10, .bold)).foregroundStyle(T.muted) }
                    if !b.pos.isEmpty {
                        Text(b.pos).font(font(9)).foregroundStyle(T.muted)
                            .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(T.fn))
                    }
                    Text(b.text).font(font(11.5)).foregroundStyle(T.glyph).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(b.examples) { e in
                    example(e.text, trans: e.trans, scope: "\(b.id.uuidString)|ex|\(e.id.uuidString)", store: store, readings: readings, marked: false)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(T.fn.opacity(0.55)))
        )
    }
}

/// one page: its background, the note's title at the top (not on the first page, where it's big), the page number
private struct NotePDFPage<C: View>: View {
    let title: String
    let date: String
    let number: String
    @ViewBuilder let content: C

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(GrammarPDF.font(10, .semibold)).foregroundStyle(T.muted).lineLimit(1)
                Spacer()
                Text(trs("方方詞卡") + " · " + date).font(.system(size: 8)).foregroundStyle(T.muted)
            }
            .frame(height: NotePDF.head - 8, alignment: .top)
            .padding(.bottom, 8)
            content
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Text(number).font(.system(size: 8)).foregroundStyle(T.muted)
            }
            .frame(height: NotePDF.foot, alignment: .bottom)
        }
        .padding(NotePDF.margin)
        .frame(width: NotePDF.page.width, height: NotePDF.page.height, alignment: .topLeading)
        .background(NotePDF.ground)
        .environment(\.colorScheme, AppTheme.scheme)
    }
}
