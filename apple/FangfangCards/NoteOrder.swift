import SwiftUI

// MARK: - 排順序: pick lines and parts of a note in order (1, 2, 3…); everything picked after 1 is moved right under 1,
// in that order, between 1 and what used to come after it

/// one thing that can be picked: a line of a paragraph, or a whole block (a heading, a table, a 圖解, a meaning…)
struct NoteOrderPiece: Identifiable {
    /// "block|line" (a whole block: line -1)
    var id: String
    var block: Int
    var line: Int
    var text: String
}

enum NoteOrder {
    /// the note in pieces: a paragraph (or 重點框) line by line, anything else whole
    static func pieces(_ n: Note) -> [NoteOrderPiece] {
        var out: [NoteOrderPiece] = []
        for (bi, b) in n.blocks.enumerated() {
            if (b.kind == .text || b.kind == .callout) && b.text.contains("\n") {
                for (li, s) in Note.lines(b).enumerated() {
                    out.append(NoteOrderPiece(id: "\(b.id.uuidString)|\(li)", block: bi, line: li, text: s))
                }
            } else {
                let t = b.kind == .meaning ? "\(b.word)：\(b.text)" : b.plain
                out.append(NoteOrderPiece(id: "\(b.id.uuidString)|-1", block: bi, line: -1, text: t))
            }
        }
        return out
    }

    /// the pieces picked (in the order picked) moved under the first one; paragraphs whose lines end up side by side
    /// put together again. The 螢光筆's marks go with their lines
    static func apply(_ n: inout Note, order: [String]) {
        guard order.count >= 2 else { return }
        let ps = pieces(n)
        let byID = Dictionary(ps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard let anchor = byID[order[0]] else { return }
        let moving = order.dropFirst().compactMap { byID[$0] }
        let movingIDs = Set(moving.map(\.id))
        // (each piece's group: a line stays with the paragraph it's in; lines put under a line of a paragraph join it)
        struct Item { var piece: NoteOrderPiece; var group: Int }
        var seq: [Item] = []
        let anchorJoins = anchor.line >= 0
        for p in ps where !movingIDs.contains(p.id) {
            seq.append(Item(piece: p, group: p.block))
            if p.id == anchor.id {
                for m in moving {
                    let joins = anchorJoins && m.line >= 0 && n.blocks[m.block].kind == n.blocks[anchor.block].kind
                    seq.append(Item(piece: m, group: joins ? anchor.block : m.block))
                }
            }
        }
        // the blocks again: side-by-side pieces of one group, one block (the first time a block is made: its own id,
        // so what points to it stays; again: a copy with an id of its own)
        var blocks: [NoteBlock] = []
        var used = Set<Int>()
        var i = 0
        while i < seq.count {
            let it = seq[i]
            if it.piece.line < 0 {
                // a whole block, as it was
                var b = n.blocks[it.piece.block]
                if !used.insert(it.piece.block).inserted { b.id = UUID() }
                blocks.append(b)
                i += 1
                continue
            }
            var j = i
            while j < seq.count, seq[j].piece.line >= 0, seq[j].group == it.group { j += 1 }
            var b = n.blocks[it.group]
            if b.kind != .text && b.kind != .callout { b = NoteBlock(kind: .text) }
            b.text = seq[i..<j].map(\.piece.text).joined(separator: "\n")
            if !used.insert(it.group).inserted { b.id = UUID(); b.trans = "" }
            blocks.append(b)
            i = j
        }
        // (the marks: found again by their words, in the block they were in, or else the one their line went to)
        func spot(_ b: NoteBlock, _ t: String) -> Int? { Note.lines(b).firstIndex(of: t) ?? (b.plain == t ? 0 : nil) }
        func moved(_ list: [NoteMark]) -> [NoteMark] {
            var out: [NoteMark] = []
            for m in list {
                if let b = blocks.first(where: { $0.id == m.block }), let li = spot(b, m.text) {
                    var x = m; x.line = li; out.append(x)
                } else if let b = blocks.first(where: { spot($0, m.text) != nil }), let li = spot(b, m.text) {
                    var x = m; x.block = b.id; x.line = li; out.append(x)
                }
            }
            return out
        }
        // (the 螢光筆's colours and 重點 both)
        let marks = moved(n.marks), saves = moved(n.saves)
        n.blocks = blocks
        n.marks = marks
        n.saves = saves
    }
}

/// 排順序: the note's lines and parts to tap in order; each picked shows its number
struct NoteOrderPicker: View {
    let note: Note
    @Binding var order: [String]

    var body: some View {
        let ps = NoteOrder.pieces(note)
        ForEach(ps) { p in
            let b = note.blocks[p.block]
            let n = order.firstIndex(of: p.id).map { $0 + 1 }
            Button {
                withAnimation(.snappy) {
                    if let k = order.firstIndex(of: p.id) { order.remove(at: k) } else { order.append(p.id) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    ZStack {
                        Circle().fill(n == nil ? Color.clear : (n == 1 ? T.greenInk : T.blueInk))
                        Circle().stroke(n == nil ? T.fnEdge : Color.clear, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        if let n { Text("\(n)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(T.bg) }
                    }
                    .frame(width: 24, height: 24)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    VStack(alignment: .leading, spacing: 2) {
                        if p.line <= 0, b.kind != .text {
                            Text(kindName(b.kind)).ffFont(.caption2, .bold).foregroundStyle(T.muted)
                        }
                        Text(p.text.isEmpty ? " " : p.text)
                            .font(.system(size: b.kind == .heading ? 18 : 15, weight: b.kind == .heading ? .semibold : .regular))
                            .foregroundStyle(T.glyph)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }.tip("#搬移順序")
            .buttonStyle(.fangPlain)
            .listRowBackground(n == 1 ? T.greenInk.opacity(0.12) : (n != nil ? T.blueInk.opacity(0.1) : nil))
        }
    }

    private func kindName(_ k: NoteBlock.Kind) -> String {
        switch k {
        case .heading: tr("標題")
        case .callout: tr("重點框")
        case .meaning: tr("意思")
        case .example, .sample: tr("例句")
        case .table: tr("表格")
        case .diagram: tr("圖解")
        case .text: ""
        }
    }
}
