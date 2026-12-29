import SwiftUI

// MARK: - a note's tables (試算表), 圖解 (boxes and arrows) and highlighted example sentences, and the AI making them
// from lines you pick

/// a 圖解: boxes (each with a few words, and a line more if needed) and arrows between them, drawn in rows: a box
/// below the ones it comes from
struct NoteDiagram: Codable, Equatable {
    struct Node: Codable, Equatable, Identifiable {
        var id: String
        var label: String
        var detail = ""
        init(id: String, label: String, detail: String = "") { self.id = id; self.label = label; self.detail = detail }
        enum CodingKeys: String, CodingKey { case id, label, detail }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = c.nv(.id, UUID().uuidString); label = c.nv(.label, ""); detail = c.nv(.detail, "")
        }
    }
    struct Edge: Codable, Equatable, Hashable {
        var from: String
        var to: String
        var label = ""
        init(from: String, to: String, label: String = "") { self.from = from; self.to = to; self.label = label }
        enum CodingKeys: String, CodingKey { case from, to, label }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            from = c.nv(.from, ""); to = c.nv(.to, ""); label = c.nv(.label, "")
        }
    }
    var nodes: [Node] = []
    var edges: [Edge] = []
    init(nodes: [Node], edges: [Edge]) { self.nodes = nodes; self.edges = edges }
    enum CodingKeys: String, CodingKey { case nodes, edges }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        nodes = c.nv(.nodes, []); edges = c.nv(.edges, [])
    }

    /// what it says, in words: each box, then each arrow
    var plain: String {
        let by = Dictionary(nodes.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
        let ns = nodes.map { $0.label + ($0.detail.isEmpty ? "" : "（\($0.detail)）") }
        let es = edges.compactMap { e -> String? in
            guard let a = by[e.from], let b = by[e.to] else { return nil }
            return "\(a) → \(b)" + (e.label.isEmpty ? "" : "（\(e.label)）")
        }
        return (ns + es).joined(separator: "\n")
    }

    /// the boxes in rows: each as low as the longest way to it from a box nothing points to (arrows going back up,
    /// in a cycle, left out of it)
    var layers: [[Node]] {
        let ids = nodes.map(\.id)
        var depth: [String: Int] = [:]
        var incoming: [String: [String]] = [:]
        for e in edges where e.from != e.to && ids.contains(e.from) && ids.contains(e.to) { incoming[e.to, default: []].append(e.from) }
        var visiting = Set<String>()
        func d(_ id: String) -> Int {
            if let x = depth[id] { return x }
            if visiting.contains(id) { return 0 }
            visiting.insert(id)
            let x = (incoming[id] ?? []).map { d($0) + 1 }.max() ?? 0
            visiting.remove(id)
            depth[id] = x
            return x
        }
        for id in ids { _ = d(id) }
        let n = (depth.values.max() ?? 0) + 1
        var out = Array(repeating: [Node](), count: n)
        for node in nodes { out[depth[node.id] ?? 0].append(node) }
        return out.filter { !$0.isEmpty }
    }

    static func from(_ any: Any?) -> NoteDiagram? {
        guard let o = any as? [String: Any] else { return nil }
        var seen = Set<String>()
        let ns = (o["nodes"] as? [[String: Any]] ?? []).compactMap { n -> Node? in
            let id = n["id"].map { "\($0)" } ?? ""
            let l = (n["label"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !l.isEmpty, seen.insert(id).inserted else { return nil }
            return Node(id: id, label: l, detail: (n["detail"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let es = (o["edges"] as? [[String: Any]] ?? []).compactMap { e -> Edge? in
            let f = e["from"].map { "\($0)" } ?? "", t = e["to"].map { "\($0)" } ?? ""
            guard seen.contains(f), seen.contains(t), f != t else { return nil }
            return Edge(from: f, to: t, label: (e["label"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return ns.count >= 2 ? NoteDiagram(nodes: ns, edges: es) : nil
    }
}

enum NoteTable {
    /// the AI's rows made even (every row as long as the longest; empty cells "")
    static func from(_ any: Any?) -> [[String]] {
        let raw = (any as? [String: Any])?["rows"] ?? any
        let rows = (raw as? [[Any]] ?? []).map { r in r.map { ($0 as? String ?? "\($0)").trimmingCharacters(in: .whitespacesAndNewlines) } }
            .filter { !$0.isEmpty }
        let w = rows.map(\.count).max() ?? 0
        guard rows.count >= 2, w >= 1 else { return [] }
        return rows.map { $0 + Array(repeating: "", count: w - $0.count) }
    }
}

// MARK: - how they look

/// a table: its first row the headings, the rest one under the other, lines between them; sideways when wide
struct NoteTableView: View {
    let rows: [[String]]
    /// drawn once (匯出 PDF): as wide as the page, nothing to scroll
    var still = false
    var size: CGFloat = 16
    /// (字形 chosen: drawn again when it changes)
    var script = NoteScript.mode

    var body: some View {
        if still { grid } else { ScrollView(.horizontal, showsIndicators: false) { grid } }
    }

    private var grid: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { c, cell in
                        Text(NoteScript.show(cell))
                            .font(.system(size: size, weight: r == 0 ? .semibold : .regular))
                            .foregroundStyle(r == 0 ? T.btnInk : T.glyph)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: 70, maxWidth: still ? .infinity : 240, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .background(r == 0 ? T.btn.opacity(0.45) : (r % 2 == 0 ? T.fn.opacity(0.35) : Color.clear))
                            .overlay(alignment: .leading) { if c > 0 { Rectangle().fill(T.fnEdge.opacity(0.6)).frame(width: 0.75) } }
                            .textSelection(.enabled)
                    }
                }
                if r < rows.count - 1 {
                    Rectangle().fill(T.fnEdge.opacity(r == 0 ? 0.9 : 0.5)).frame(height: r == 0 ? 1 : 0.75).gridCellUnsizedAxes(.horizontal)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.fnEdge, lineWidth: 1))
    }
}

/// where each box of a 圖解 is (for the arrows)
private struct NoteNodeKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { a, _ in a })
    }
}

/// a 圖解: its boxes in rows, each row in its colour (the 內容圖's), the arrows drawn behind them, their words on them
struct NoteDiagramView: View {
    let diagram: NoteDiagram
    var still = false
    var size: CGFloat = 15
    var script = NoteScript.mode

    var body: some View {
        let layers = diagram.layers
        VStack(spacing: 34) {
            ForEach(Array(layers.enumerated()), id: \.offset) { li, row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row) { n in box(n, tint: Color(hex: NoteTreeView.palette[li % NoteTreeView.palette.count])) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 8)
        .backgroundPreferenceValue(NoteNodeKey.self) { anchors in
            GeometryReader { g in
                ZStack {
                    ForEach(diagram.edges, id: \.self) { e in
                        if let a = anchors[e.from], let b = anchors[e.to] { arrow(g[a], g[b], e.label) }
                    }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.4)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(T.fnEdge.opacity(0.6), lineWidth: 1))
    }

    private func box(_ n: NoteDiagram.Node, tint: Color) -> some View {
        VStack(spacing: 3) {
            Text(NoteScript.show(n.label)).font(.system(size: size, weight: .semibold)).foregroundStyle(T.glyph)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if !n.detail.isEmpty {
                Text(NoteScript.show(n.detail)).font(.system(size: size * 0.78)).foregroundStyle(T.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: 200)
        .background(RoundedRectangle(cornerRadius: 10).fill(T.bg.opacity(0.85)))
        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.18)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.85), lineWidth: 1.5))
        .anchorPreference(key: NoteNodeKey.self, value: .bounds) { [n.id: $0] }
    }

    /// an arrow from one box to another: down from its bottom to the other's top (sideways, or back up, curved)
    @ViewBuilder private func arrow(_ a: CGRect, _ b: CGRect, _ label: String) -> some View {
        let down = b.minY > a.maxY - 1
        let up = b.maxY < a.minY + 1
        let p0 = down ? CGPoint(x: a.midX, y: a.maxY) : up ? CGPoint(x: a.midX, y: a.minY) : CGPoint(x: b.midX > a.midX ? a.maxX : a.minX, y: a.midY)
        let p1 = down ? CGPoint(x: b.midX, y: b.minY) : up ? CGPoint(x: b.midX, y: b.maxY) : CGPoint(x: b.midX > a.midX ? b.minX : b.maxX, y: b.midY)
        let c0 = down || up ? CGPoint(x: p0.x, y: (p0.y + p1.y) / 2) : CGPoint(x: (p0.x + p1.x) / 2, y: p0.y - 18)
        let c1 = down || up ? CGPoint(x: p1.x, y: (p0.y + p1.y) / 2) : CGPoint(x: (p0.x + p1.x) / 2, y: p1.y - 18)
        let ink = T.muted.opacity(0.85)
        Path { p in p.move(to: p0); p.addCurve(to: p1, control1: c0, control2: c1) }
            .stroke(ink, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        // the head, pointing the way the curve comes in
        let ang = atan2(p1.y - c1.y, p1.x - c1.x)
        Path { p in
            p.move(to: p1)
            p.addLine(to: CGPoint(x: p1.x - 8 * cos(ang - 0.45), y: p1.y - 8 * sin(ang - 0.45)))
            p.move(to: p1)
            p.addLine(to: CGPoint(x: p1.x - 8 * cos(ang + 0.45), y: p1.y - 8 * sin(ang + 0.45)))
        }
        .stroke(ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        if !label.isEmpty {
            Text(NoteScript.show(label)).font(.system(size: size * 0.72, weight: .medium)).italic().foregroundStyle(T.muted)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Capsule().fill(T.bg.opacity(0.9)))
                .fixedSize()
                .position(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
        }
    }
}

/// an example sentence with what it shows highlighted (each part in a colour of its own), its translation, and why
struct NoteSampleView: View {
    let block: NoteBlock
    var size: CGFloat = 19
    var script = NoteScript.mode

    /// the sentence with its **…** parts highlighted
    static func styled(_ text: String, size: CGFloat) -> AttributedString {
        var out = AttributedString()
        for (i, part) in text.components(separatedBy: "**").enumerated() where !part.isEmpty {
            var a = AttributedString(part)
            a.font = .system(size: size, weight: i % 2 == 1 ? .bold : .regular)
            if i % 2 == 1 {
                let c = (i / 2) % NoteMarkStyle.colours.count
                a.foregroundColor = NoteMarkStyle.base(c)
                a.backgroundColor = NoteMarkStyle.fill(c)
            } else {
                a.foregroundColor = T.linkInk
            }
            out += a
        }
        return out
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5).fill(T.linkInk.opacity(0.5)).frame(width: 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.styled(NoteScript.show(block.text), size: size)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !block.trans.isEmpty {
                    Text(block.trans).font(.system(size: size * 0.78)).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
                }
                if !block.word.isEmpty {
                    Label(block.word, systemImage: "lightbulb").font(.system(size: size * 0.72)).foregroundStyle(T.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// a table being written: each cell a box; rows and columns added or taken off
struct NoteTableEditor: View {
    @Binding var rows: [[String]]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("表格")).ffFont(.caption2, .bold).foregroundStyle(T.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(rows[r].indices, id: \.self) { c in
                                TextField(r == 0 ? tr("標題") : "", text: Binding(
                                    get: { r < rows.count && c < rows[r].count ? rows[r][c] : "" },
                                    set: { v in if r < rows.count && c < rows[r].count { rows[r][c] = v } }), axis: .vertical)
                                    .font(.system(size: 15, weight: r == 0 ? .semibold : .regular))
                                    .padding(6).frame(width: 130, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(r == 0 ? T.btn.opacity(0.4) : T.fn.opacity(0.6)))
                            }
                        }
                    }
                }
            }
            FitRow(spacing: 8) {
                Button { rows.append(Array(repeating: "", count: rows.first?.count ?? 2)) } label: { Label(tr("加一列"), systemImage: "plus") }.tip("加一列")
                Button { for i in rows.indices { rows[i].append("") } } label: { Label(tr("加一欄"), systemImage: "plus") }.tip("加一欄")
                Spacer()
                Menu {
                    Button(tr("刪除末列"), role: .destructive) { if rows.count > 2 { rows.removeLast() } }
                    Button(tr("刪除末欄"), role: .destructive) {
                        if (rows.first?.count ?? 0) > 1 { for i in rows.indices { rows[i].removeLast() } }
                    }
                } label: { Image(systemName: "minus.circle") }.tip("#刪列欄")
            }
            .ffFont(.caption, .semibold)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - the AI: a 圖解, example sentences or a table for the lines picked, fitted into the note

enum NoteAI {
    enum Make: String, CaseIterable, Identifiable {
        case diagram, samples, table
        var id: String { rawValue }
        var title: String { switch self { case .diagram: tr("圖解"); case .samples: tr("例句"); case .table: tr("表格") } }
        var icon: String { switch self { case .diagram: "point.3.connected.trianglepath.dotted"; case .samples: "text.quote"; case .table: "tablecells" } }
    }

    /// the lines picked ("block|line"), in the note's order: their block, line and words
    static func picked(_ n: Note, _ spots: Set<String>) -> [(block: Int, line: Int, text: String)] {
        var out: [(block: Int, line: Int, text: String)] = []
        for (bi, b) in n.blocks.enumerated() {
            let ls = b.kind == .table || b.kind == .diagram || b.kind == .sample ? [b.plain] : Note.lines(b)
            for (li, s) in ls.enumerated() where spots.contains("\(b.id.uuidString)|\(li)") { out.append((bi, li, s)) }
        }
        return out
    }

    /// what's made, put after the last block picked; that block's writing changed as little as it takes to go with
    /// it. The new blocks' ids (the first one to go to)
    @MainActor
    static func make(_ what: Make, noteID: UUID, spots: Set<String>) async throws -> UUID? {
        guard let n = Notes.shared.note(noteID) else { return nil }
        let pick = picked(n, spots)
        guard let last = pick.last else { return nil }
        let at = last.block
        let here = n.blocks[at]
        let path = n.path(before: at).map(\.title).joined(separator: " > ")
        // (a little around it: the block before and after, so it fits in)
        let around = [at - 1, at, at + 1].filter { n.blocks.indices.contains($0) }.map { n.blocks[$0].plain }.joined(separator: "\n\n")
        let rewrite = here.kind == .text || here.kind == .callout
        let ask: String
        switch what {
        case .diagram:
            ask = """
            Make a clear diagram (圖解) that explains the lines picked: what they're about, as boxes and arrows (a process,
            causes and effects, parts of a whole, how forms relate…). 3–9 boxes; each box's label 1–5 words, detail
            optional and short; arrows go from one box to the next with a few words saying how (or no words).
            "diagram": {"nodes": [{"id": "a", "label": "...", "detail": "..."}], "edges": [{"from": "a", "to": "b", "label": "..."}]}
            """
        case .samples:
            ask = """
            Make 3–5 natural example sentences that show what the lines picked explain, in \(GrammarFind.langName(n.lang))
            when the note is about it (otherwise in the note's language). In each sentence wrap the exact part that shows
            it in **double asterisks** (one or two parts, not the whole sentence). Give each a translation into the
            note's language, and in "why" one short sentence saying what it shows.
            "samples": [{"text": "...**...**...", "trans": "...", "why": "..."}]
            """
        case .table:
            ask = """
            Make a table that sums up or compares what the lines picked explain (forms side by side, cases, rules with
            examples…). The first row is the column headings; 2–6 columns; each cell short.
            "table": {"rows": [["heading", "heading"], ["...", "..."]]}
            """
        }
        let fit = rewrite ? "Also give \"revised\": the paragraph the last picked line is in, changed as little as possible so it leads into what you made (it goes right after it), and doesn't repeat what that now shows. Keep its line breaks and every line you don't need to change exactly as it is. The paragraph is:\n" + here.text : ""
        let prompt = """
        A learner of \(GrammarFind.langName(n.lang)) is reading their study note "\(n.title)"\(path.isEmpty ? "" : " (under: \(path))").
        They picked these lines and want them explained better:
        \(pick.map { "» " + $0.text }.joined(separator: "\n"))
        Around them in the note:
        \(around)

        \(ask)
        \(fit)
        Write in the same language as the note (keep words of the language studied as they are). Make it look like part
        of the note, not like an answer: no greetings, no remarks about the request.
        Answer with one JSON object with \(what == .diagram ? "\"diagram\"" : what == .samples ? "\"samples\"" : "\"table\"")\(rewrite ? " and \"revised\"" : "").
        """
        let j = try await Gemini.ask(prompt, think: true)
        var add: [NoteBlock] = []
        switch what {
        case .diagram:
            if let d = NoteDiagram.from(j["diagram"]) { var b = NoteBlock(kind: .diagram); b.diagram = d; add.append(b) }
        case .samples:
            for s in j["samples"] as? [[String: Any]] ?? [] {
                let t = (s["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                var b = NoteBlock(kind: .sample, text: t)
                b.trans = (s["trans"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                b.word = (s["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                add.append(b)
            }
        case .table:
            let rows = NoteTable.from(j["table"])
            if !rows.isEmpty { var b = NoteBlock(kind: .table); b.rows = rows; add.append(b) }
        }
        guard !add.isEmpty else { throw NoteMakerError.empty }
        // (the note as it is now: it may have changed meanwhile)
        guard var now = Notes.shared.note(noteID), let i = now.blocks.firstIndex(where: { $0.id == here.id }) else { return nil }
        if rewrite, let r = (j["revised"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty,
           now.blocks[i].text == here.text {
            now.blocks[i].text = r
        }
        now.blocks.insert(contentsOf: add, at: i + 1)
        Notes.shared.update(now)
        return add.first?.id
    }
}

extension View {
    /// a line that can be picked for the AI: outlined while picking, filled when picked; a tap picks it (or not)
    func notePick(on: Bool, picking: Bool, toggle: @escaping () -> Void) -> some View {
        self
            .background {
                if picking {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(on ? T.blueInk.opacity(0.18) : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 6)
                            .stroke(on ? T.blueInk : T.fnEdge.opacity(0.6), style: StrokeStyle(lineWidth: on ? 1.5 : 1, dash: on ? [] : [4, 3])))
                        .padding(.horizontal, -6).padding(.vertical, -2)
                }
            }
            .overlay {
                if picking {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.snappy) { toggle() }
                        }
                }
            }
    }
}
