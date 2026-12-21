import SwiftUI

// MARK: - 重點: lines of a note marked with the 螢光筆, and all of them together under the headings they're in

enum NoteMarkStyle {
    /// a highlighter's yellow, soft enough for the text on it to read well in the dark and on paper
    static var fill: Color { Color(hex: 0xf2c94c).opacity(AppTheme.paper ? 0.45 : 0.26) }
    static var edge: Color { Color(hex: 0xf2c94c).opacity(0.8) }
    static var ink: Color { Color(hex: 0xf2c94c) }
}

extension View {
    /// a line that can be marked: highlighted when it is; with the 螢光筆 on, a tap marks it (or takes it off)
    func noteMark(on: Bool, marking: Bool, flash: Bool, toggle: @escaping () -> Void) -> some View {
        modifier(NoteMarkModifier(on: on, marking: marking, flash: flash, toggle: toggle))
    }
}

private struct NoteMarkModifier: ViewModifier {
    let on: Bool
    let marking: Bool
    let flash: Bool
    let toggle: () -> Void

    func body(content: Content) -> some View {
        content
            // (the mark drawn a little wider than the line, without moving it)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(on ? NoteMarkStyle.fill : Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(flash ? NoteMarkStyle.edge : (marking && !on ? T.fnEdge.opacity(0.6) : Color.clear),
                                style: StrokeStyle(lineWidth: flash ? 2 : 1, dash: marking && !on && !flash ? [4, 3] : [])))
                    .padding(.horizontal, -6).padding(.vertical, -2)
            }
            // (with the 螢光筆 on, the whole line takes the tap: its words don't open the dictionary meanwhile)
            .overlay {
                if marking {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.snappy) { toggle() }
                        }
                }
            }
            .animation(.snappy, value: on)
            .animation(.easeOut(duration: 0.4), value: flash)
    }
}

/// a group of marked lines: the headings they're under, then the lines
struct NoteMarkGroup: Identifiable {
    var id: String
    var path: [(title: String, number: String?, level: Int)]
    var items: [(block: NoteBlock, line: Int, text: String)]

    /// a note's marks, grouped under the headings they're in (in the note's order)
    static func of(_ n: Note) -> [NoteMarkGroup] {
        var out: [NoteMarkGroup] = []
        for p in n.placedMarks {
            let path = n.path(before: p.block)
            let id = path.map { $0.title }.joined(separator: "\u{1}")
            let b = n.blocks[p.block]
            if let last = out.last, last.id == id {
                out[out.count - 1].items.append((b, p.line, p.mark.text))
            } else {
                out.append(NoteMarkGroup(id: id + "\u{2}\(out.count)", path: path, items: [(b, p.line, p.mark.text)]))
            }
        }
        return out
    }
}

/// all the 重點 of a note, under their headings; tap one: back in the note, at that line
struct NoteMarksView: View {
    let noteID: UUID
    let onJump: (String) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var notes = Notes.shared
    @AppStorage("noteReadings") private var readings = true
    @State private var exporting = false

    var body: some View {
        NavigationStack {
            Group {
                if let n = notes.note(noteID) {
                    let groups = NoteMarkGroup.of(n)
                    if groups.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "highlighter").font(.system(size: 34)).foregroundStyle(NoteMarkStyle.ink)
                            Text(tr("還沒有重點")).ffFont(.headline).foregroundStyle(T.glyph)
                            Text(tr("按筆記上面的螢光筆，再點你想多看幾次的那幾行。標過的行會出現在這裡，跟它們所在的標題放在一起。"))
                                .ffFont(.subheadline).foregroundStyle(T.muted).multilineTextAlignment(.center)
                        }
                        .padding(30)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 18) {
                                ForEach(groups) { g in group(n, g) }
                            }
                            .padding(.horizontal, 20).padding(.vertical, 16)
                            .frame(maxWidth: 720, alignment: .leading)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .appBackground()
            .navigationTitle(tr("重點"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("完成")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { exporting = true } label: { Image(systemName: "square.and.arrow.up") }
                        .disabled(notes.note(noteID)?.placedMarks.isEmpty ?? true)
                        .accessibilityLabel(tr("匯出 PDF"))
                }
            }
            .sheet(isPresented: $exporting) {
                if let n = notes.note(noteID) { NoteExportSheet(note: n, onlyMarks: true).environmentObject(store) }
            }
        }
    }

    private func group(_ n: Note, _ g: NoteMarkGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // the headings it's under: the outer ones small, the nearest one bigger
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(g.path.enumerated()), id: \.offset) { i, h in
                    let last = i == g.path.count - 1
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        if let num = h.number {
                            Text(num).font(.system(size: last ? 15 : 12, weight: .bold, design: .rounded))
                                .foregroundStyle(NoteTreeView.tint(num)).monospacedDigit()
                        }
                        Text(h.title).font(.system(size: last ? 18 : 13, weight: last ? .semibold : .medium))
                            .foregroundStyle(last ? T.glyph : T.muted)
                    }
                    .padding(.leading, CGFloat(i) * 10)
                }
                if g.path.isEmpty { Text(n.title).ffFont(.headline).foregroundStyle(T.glyph) }
            }
            ForEach(Array(g.items.enumerated()), id: \.offset) { _, it in
                Button {
                    dismiss()
                    let j = "mark-\(it.block.id.uuidString)|\(it.line)"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onJump(j) }
                } label: { line(it.block, it.line, it.text) }
                .buttonStyle(.fangPlain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.5)))
        .overlay(alignment: .leading) {
            if let num = g.path.first(where: { $0.number != nil })?.number {
                RoundedRectangle(cornerRadius: 2).fill(NoteTreeView.tint(num)).frame(width: 3).padding(.vertical, 12)
            }
        }
    }

    /// a marked line, in tone colours with its reading, on the highlighter's yellow
    private func line(_ b: NoteBlock, _ li: Int, _ s: String) -> some View {
        let l = NoteInk.line(s, store: store, scope: "\(b.id.uuidString)|\(li)")
        return VStack(alignment: .leading, spacing: 2) {
            Text(l.pieces.reduce(into: AttributedString()) { $0 += $1 }).scaledFont(b.kind == .example ? 18 : 17)
                .multilineTextAlignment(.leading)
            if readings, let r = l.reading { Text(r).latFont(12).foregroundStyle(T.readingInk) }
            if b.kind == .example, !b.trans.isEmpty { Text(b.trans).ffFont(.footnote).foregroundStyle(T.muted) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(NoteMarkStyle.fill))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
