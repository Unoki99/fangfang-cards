import SwiftUI

// MARK: - 重點: lines of a note marked with the 螢光筆, and all of them together under the headings they're in

enum NoteMarkStyle {
    /// the highlighters: the app's own eight colours (its icon's marks): yellow, green, blue, pink, orange, red,
    /// purple, teal (the first five kept where they were, so lines already marked keep theirs)
    static let colours: [UInt32] = [0xfedf65, 0x6fdb7e, 0x6da8fc, 0xfe8bc5, 0xfba74c, 0xfd6969, 0xc29afe, 0x4ed7c3]
    static let names = ["黃", "綠", "藍", "粉紅", "橘", "紅", "紫", "青綠"]
    /// (the AI's names for them)
    static let english = ["yellow", "green", "blue", "pink", "orange", "red", "purple", "teal"]
    static func base(_ c: Int) -> Color { Color(hex: colours[min(max(c, 0), colours.count - 1)]) }
    /// soft enough for the text on it to read well in the dark and on paper
    static func fill(_ c: Int) -> Color { base(c).opacity(AppTheme.paper ? 0.45 : 0.26) }
    static func edge(_ c: Int) -> Color { base(c).opacity(0.8) }
    static var fill: Color { fill(0) }
    static var edge: Color { edge(0) }
    static var ink: Color { base(0) }
}

/// the highlighter's colours to pick from (the one picked ringed)
struct NoteMarkColours: View {
    @Binding var color: Int
    var size: CGFloat = 22
    var body: some View {
        HStack(spacing: size * 0.4) {
            ForEach(NoteMarkStyle.colours.indices, id: \.self) { i in
                Button { withAnimation(.snappy) { color = i } } label: {
                    Circle().fill(NoteMarkStyle.base(i))
                        .frame(width: size, height: size)
                        .overlay(Circle().stroke(T.glyph, lineWidth: color == i ? 2 : 0).padding(-3))
                }
                .buttonStyle(.fangPlain)
                .accessibilityLabel(trs(NoteMarkStyle.names[i]))
            }
        }
    }
}

extension View {
    /// a line that can be marked: highlighted when it is; with the 螢光筆 on, a tap marks it (or takes it off)
    func noteMark(on: Bool, color: Int = 0, marking: Bool, flash: Bool, toggle: @escaping () -> Void) -> some View {
        modifier(NoteMarkModifier(on: on, color: color, marking: marking, flash: flash, toggle: toggle))
    }
}

private struct NoteMarkModifier: ViewModifier {
    let on: Bool
    let color: Int
    let marking: Bool
    let flash: Bool
    let toggle: () -> Void

    func body(content: Content) -> some View {
        content
            // (the mark drawn a little wider than the line, without moving it)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(on ? NoteMarkStyle.fill(color) : Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(flash ? NoteMarkStyle.edge(color) : (marking && !on ? T.fnEdge.opacity(0.6) : Color.clear),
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
            .animation(.snappy, value: color)
            .animation(.easeOut(duration: 0.4), value: flash)
    }
}

extension View {
    /// a line that can be saved to 重點: a bookmark beside it when it is; with the bookmark on, a tap saves it (or not)
    func noteSave(on: Bool, saving: Bool, toggle: @escaping () -> Void) -> some View {
        self
            .overlay(alignment: .topLeading) {
                if on {
                    Image(systemName: "bookmark.fill").font(.system(size: 11)).foregroundStyle(T.blueInk)
                        .offset(x: -17, y: 4)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .background {
                if saving {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(on ? T.blueInk : T.fnEdge.opacity(0.6), style: StrokeStyle(lineWidth: on ? 1.5 : 1, dash: on ? [] : [4, 3]))
                        .padding(.horizontal, -6).padding(.vertical, -2)
                }
            }
            .overlay {
                if saving {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.snappy) { toggle() }
                        }
                }
            }
            .animation(.snappy, value: on)
    }
}

/// a group of marked lines: the headings they're under, then the lines
struct NoteMarkGroup: Identifiable {
    var id: String
    var path: [(title: String, number: String?, level: Int)]
    var items: [(block: NoteBlock, line: Int, text: String, color: Int)]

    /// a note's marks, grouped under the headings they're in (in the note's order)
    static func of(_ n: Note) -> [NoteMarkGroup] {
        var out: [NoteMarkGroup] = []
        // (重點: the lines saved; each in its highlighter colour when it has one)
        let colours = n.markColours
        for p in n.placedSaves {
            let path = n.path(before: p.block)
            let id = path.map { $0.title }.joined(separator: "\u{1}")
            let b = n.blocks[p.block]
            if let last = out.last, last.id == id {
                out[out.count - 1].items.append((b, p.line, p.mark.text, colours["\(b.id.uuidString)|\(p.line)"] ?? 0))
            } else {
                out.append(NoteMarkGroup(id: id + "\u{2}\(out.count)", path: path, items: [(b, p.line, p.mark.text, colours["\(b.id.uuidString)|\(p.line)"] ?? 0)]))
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
                            Text(tr("按筆記上面的螢光筆，再點你想多看幾次的那幾行。標過的行會出現在這裡，跟它們所在的標題放在一起。（寫筆記時塗的顏色只是顏色，不會放進來。）"))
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
                        .disabled(notes.note(noteID)?.placedSaves.isEmpty ?? true)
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
                } label: { line(it.block, it.line, it.text, it.color) }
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
    private func line(_ b: NoteBlock, _ li: Int, _ s: String, _ color: Int) -> some View {
        let l = NoteInk.line(s, store: store, scope: "\(b.id.uuidString)|\(li)")
        return VStack(alignment: .leading, spacing: 2) {
            Text(l.pieces.reduce(into: AttributedString()) { $0 += $1 }).scaledFont(b.kind == .example ? 18 : 17)
                .multilineTextAlignment(.leading)
            if readings, let r = l.reading { Text(r).latFont(12).foregroundStyle(T.readingInk) }
            if b.kind == .example, !b.trans.isEmpty { Text(b.trans).ffFont(.footnote).foregroundStyle(T.muted) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(NoteMarkStyle.fill(color)))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
