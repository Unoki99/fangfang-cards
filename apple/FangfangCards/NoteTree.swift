import SwiftUI

// MARK: - a note's diagram: the parts of what it's about, as a tree (made from files), and how parts link up

struct NoteTreeView: View {
    let note: Note
    /// a part tapped: its part of the note
    let onOpen: (String) -> Void
    /// drawn once, as it is (匯出 PDF): no buttons to fold it, no coming in
    var still = false
    @State private var collapsed: Set<String> = []
    @State private var appeared = false

    /// each branch its own colour (the headings' numbers have it too)
    static let palette: [UInt32] = [0x6eaaff, 0x3fd6c6, 0xa66bff, 0xffa94d, 0xff7aa8, 0x9ad65a, 0xf2c94c, 0x7ad0ff]
    static func tint(_ number: String) -> Color {
        let i = (Int(number.split(separator: ".").first ?? "1") ?? 1) - 1
        return Color(hex: palette[((i % palette.count) + palette.count) % palette.count])
    }
    /// each part's number by where it is ("1", "1.2", "1.2.3")
    static func numbers(_ tree: [NoteTopic]) -> [String: String] {
        var out: [String: String] = [:]
        func walk(_ ts: [NoteTopic], _ prefix: String) {
            for (i, t) in ts.enumerated() {
                let n = prefix.isEmpty ? "\(i + 1)" : "\(prefix).\(i + 1)"
                out[t.id] = n
                walk(t.children, n)
            }
        }
        walk(tree, "")
        return out
    }
    /// how a score looks: its colour
    static func scoreTint(_ s: Double) -> Color {
        s >= 0.8 ? T.greenInk : (s >= 0.5 ? Color(hex: 0xf2c94c) : T.wrongInk)
    }

    var body: some View {
        let numbers = Self.numbers(note.tree)
        let order = Dictionary(note.tree.flatMap(\.all).enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(T.muted)
                Text(tr("內容圖")).ffFont(.headline).foregroundStyle(T.glyph)
                Spacer()
                let groups = note.tree.flatMap(\.all).filter { !$0.children.isEmpty }.map(\.id)
                if !groups.isEmpty && !still {
                    Button {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                            collapsed = collapsed.isEmpty ? Set(groups) : []
                        }
                    } label: {
                        Text(collapsed.isEmpty ? tr("收起") : tr("展開")).ffFont(.caption, .semibold)
                    }.tip("收起")
                    .softButton()
                }
            }
            // the whole: the note's title
            Text(note.title).ffFont(.subheadline, .bold).foregroundStyle(T.btnInk)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.btn))
                .opacity(appeared || still ? 1 : 0)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(note.tree.enumerated()), id: \.element.id) { i, t in
                    NoteTreeNode(topic: t, number: numbers[t.id] ?? "\(i + 1)", depth: 0, last: i == note.tree.count - 1,
                                 numbers: numbers, order: order, scores: note.scores, appeared: appeared || still,
                                 collapsed: $collapsed, onOpen: onOpen)
                }
            }
            .padding(.leading, 14)
            if !note.links.isEmpty { linksView(numbers) }
            if note.tested != nil {
                FitRow(spacing: 12) {
                    legend(T.greenInk, tr("記得"))
                    legend(Color(hex: 0xf2c94c), tr("一半"))
                    legend(T.wrongInk, tr("要再看"))
                }
                .ffFont(.caption2)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge.opacity(0.6), lineWidth: 1))
        .onAppear { withAnimation(.easeOut(duration: 0.35)) { appeared = true } }
    }

    /// the links across branches: a part, how it relates, the other part
    private func linksView(_ numbers: [String: String]) -> some View {
        let byId = Dictionary(note.tree.flatMap(\.all).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("關聯")).ffFont(.caption, .bold).foregroundStyle(T.muted)
            ForEach(note.links, id: \.self) { l in
                if let a = byId[l.from], let b = byId[l.to] {
                    FlowLayout(spacing: 6) {
                        part(a, numbers[a.id] ?? "")
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.right").ffFont(.caption2, .bold)
                            if !l.label.isEmpty { Text(l.label).ffFont(.caption).italic() }
                        }
                        .foregroundStyle(T.muted)
                        .padding(.vertical, 6)
                        part(b, numbers[b.id] ?? "")
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func part(_ t: NoteTopic, _ n: String) -> some View {
        let tint = Self.tint(n)
        return Button { onOpen(t.id) } label: {
            HStack(spacing: 5) {
                Text(n).ffFont(.caption, .bold).foregroundStyle(tint).monospacedDigit()
                Text(t.title).ffFont(.caption, .semibold).foregroundStyle(T.glyph).lineLimit(1)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Capsule().fill(tint.opacity(0.15)))
            .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
        }.tip("#考試分數")
        .buttonStyle(.fangPlain)
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 7, height: 7); Text(t).foregroundStyle(T.muted) }
    }
}

/// the line to a part, in the 14 points left of its box: down the whole height (the last part's only to the box), and
/// across to the box
private struct NoteTreeLine: Shape {
    let last: Bool
    let joint: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX + 1, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + 1, y: r.minY + joint))
            p.addLine(to: CGPoint(x: r.minX + 14, y: r.minY + joint))
            if !last {
                p.move(to: CGPoint(x: r.minX + 1, y: r.minY + joint))
                p.addLine(to: CGPoint(x: r.minX + 1, y: r.maxY))
            }
        }
    }
}

/// one part of the diagram: a line from its parent, its box (number, title, how well it was known), the parts under it
struct NoteTreeNode: View {
    let topic: NoteTopic
    let number: String
    let depth: Int
    let last: Bool
    let numbers: [String: String]
    let order: [String: Int]
    let scores: [String: Double]
    let appeared: Bool
    @Binding var collapsed: Set<String>
    let onOpen: (String) -> Void

    /// where the line meets the box (its first line's middle)
    private let joint: CGFloat = 19

    var body: some View {
        let tint = NoteTreeView.tint(number)
        let shut = collapsed.contains(topic.id)
        VStack(alignment: .leading, spacing: 0) {
            box(tint, shut: shut)
                .padding(.vertical, 3)
            if !topic.children.isEmpty && !shut {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(topic.children.enumerated()), id: \.element.id) { i, c in
                        NoteTreeNode(topic: c, number: numbers[c.id] ?? "\(number).\(i + 1)", depth: depth + 1,
                                     last: i == topic.children.count - 1, numbers: numbers, order: order,
                                     scores: scores, appeared: appeared, collapsed: $collapsed, onOpen: onOpen)
                    }
                }
                .padding(.leading, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.leading, 14)
        // the line: down past this part (only to it, for the last), and across to its box. Behind the part, so it's
        // exactly as tall as the part is (beside it, it was as tall as the room guessed for it: in a long list each
        // line came out shorter than the one before, and then none at all)
        .background(alignment: .topLeading) {
            NoteTreeLine(last: last, joint: joint)
                .stroke(tint.opacity(depth == 0 ? 0.6 : 0.4), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
    }

    private func box(_ tint: Color, shut: Bool) -> some View {
        HStack(spacing: 6) {
            Button { onOpen(topic.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(number).font(.system(size: depth == 0 ? 15 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(tint).monospacedDigit()
                    Text(topic.title).font(.system(size: depth == 0 ? 16 : 14.5, weight: depth == 0 ? .semibold : .medium))
                        .foregroundStyle(T.glyph)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let s = scores[topic.id] {
                        Circle().fill(NoteTreeView.scoreTint(s)).frame(width: 8, height: 8)
                            .accessibilityLabel(tr("考試 \(Int((s * 100).rounded()))%"))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(depth == 0 ? 0.24 : 0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(depth == 0 ? 0.6 : 0.35), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 10))
            }.tip("考試 {0}%")
            .buttonStyle(.fangPlain)
            if !topic.children.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        if shut { collapsed.remove(topic.id) } else { collapsed.insert(topic.id) }
                    }
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.down").rotationEffect(.degrees(shut ? -90 : 0))
                        if shut { Text("\(topic.children.count)").monospacedDigit() }
                    }
                    .ffFont(.caption2, .bold).foregroundStyle(T.muted)
                    .padding(6)
                    .contentShape(Rectangle())
                }.tip("#收合")
                .buttonStyle(.fangPlain)
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(x: appeared ? 0 : -10)
        .animation(.spring(response: 0.5, dampingFraction: 0.85).delay(Double(order[topic.id] ?? 0) * 0.025), value: appeared)
    }
}
