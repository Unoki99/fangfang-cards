import ActivityKit
import SwiftUI
import WidgetKit

// 動態島的歌詞: the line being sung in the Dynamic Island (and on the Lock Screen). The app sends each new line while
// the song plays; holding the island opens it wide: the line with its reading, its words to tap (the app opens on the
// word in 詞典), and the next line dimmed.

@main
struct FangfangIslandBundle: WidgetBundle {
    var body: some Widget { LyricsIslandWidget() }
}

private extension Color {
    init?(hex: String?) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self = Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// the runs one after another, each in its colour
private func coloured(_ runs: [LyricsIslandAttributes.Run], _ base: Color) -> Text {
    runs.reduce(Text("")) { $0 + Text($1.t).foregroundColor(Color(hex: $1.c) ?? base) }
}

/// the words side by side, on as many lines as they need
private struct Flow: Layout {
    var spacing: CGFloat = 2
    var lineSpacing: CGFloat = 2
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > w { y += line + lineSpacing; x = 0; line = 0 }
            x += z.width + spacing
            line = max(line, z.height)
            widest = max(widest, x)
        }
        return CGSize(width: min(widest, w), height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > b.minX && x + z.width > b.maxX { y += line + lineSpacing; x = b.minX; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing
            line = max(line, z.height)
        }
    }
}

/// the line being sung (each word a link to it in 詞典), its reading, and the next line dimmed
private struct LyricsLines: View {
    let state: LyricsIslandAttributes.ContentState
    var size: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if state.words.isEmpty {
                Text("♪").font(.system(size: size, weight: .bold)).foregroundColor(.white.opacity(0.6))
            } else {
                Flow {
                    ForEach(Array(state.words.enumerated()), id: \.offset) { _, w in
                        if let u = URL(string: "fangfangcards://word?q=" + (w.q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) {
                            Link(destination: u) { coloured(w.runs, .white).font(.system(size: size, weight: .bold)) }
                        } else {
                            coloured(w.runs, .white).font(.system(size: size, weight: .bold))
                        }
                    }
                }
            }
            if !state.reading.isEmpty {
                coloured(state.reading, .white.opacity(0.8)).font(.system(size: size * 0.55, weight: .medium)).lineLimit(2)
            }
            if !state.next.isEmpty {
                Text(state.next).font(.system(size: size * 0.68, weight: .semibold)).foregroundColor(.white.opacity(0.4)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LyricsIslandWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsIslandAttributes.self) { ctx in
            // the Lock Screen
            LyricsLines(state: ctx.state, size: 22)
                .padding(16)
                .activityBackgroundTint(Color.black.opacity(0.78))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let all = ctx.state.words.flatMap(\.runs)
            // (closed: the line split around the camera, as much as fits each side)
            let chars = all.flatMap { r in r.t.map { (String($0), r.c) } }
            let half = (chars.count + 1) / 2
            let left = chars.prefix(half).map { LyricsIslandAttributes.Run(t: $0.0, c: $0.1) }
            let right = chars.dropFirst(half).map { LyricsIslandAttributes.Run(t: $0.0, c: $0.1) }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LyricsLines(state: ctx.state, size: 24)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                coloured(left, .white).font(.system(size: 15, weight: .bold)).lineLimit(1)
            } compactTrailing: {
                coloured(right, .white).font(.system(size: 15, weight: .bold)).lineLimit(1)
            } minimal: {
                // (beside another app's island, e.g. Apple Music's: the start of the line, as much as the small space holds)
                if chars.isEmpty {
                    Text("詞").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                } else {
                    coloured(chars.prefix(2).map { LyricsIslandAttributes.Run(t: $0.0, c: $0.1) }, .white)
                        .font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .widgetURL(URL(string: "fangfangcards://lyrics"))
        }
    }
}
