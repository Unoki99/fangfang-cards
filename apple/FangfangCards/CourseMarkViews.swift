import SwiftUI

// MARK: - grammar you don't know yet, in the dictionary's sentences: underlined, with its name under the sentence (tap: its
// page of 語法課程)

private struct CourseMarksKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// (off in 語法課程's own pages: there the point is what's being asked)
    var courseMarks: Bool {
        get { self[CourseMarksKey.self] }
        set { self[CourseMarksKey.self] = newValue }
    }
}

/// the names of the points under a sentence
struct CourseMarkTags: View {
    let points: [CoursePoint]
    @EnvironmentObject var store: Store
    @State private var shown: CoursePoint?
    var body: some View {
        if !points.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(points) { p in
                    Button { shown = p } label: {
                        HStack(spacing: 5) {
                            Text(GrammarCourse.levels[min(max(p.level, 0), 5)]).font(.system(size: 10, weight: .heavy, design: .rounded))
                            Text(p.title).ffFont(.caption)
                        }
                        .foregroundStyle(T.unknownInk)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(T.unknownInk.opacity(0.1)))
                        .overlay(Capsule().stroke(T.unknownInk.opacity(0.45), lineWidth: 1))
                    }.tip("#句中語法")
                    .buttonStyle(.fangPlain)
                }
            }
            .padding(.top, 2)
            .sheet(item: $shown) { p in
                NavigationStack { CoursePointView(point: p, close: true) }.environmentObject(store).environment(\.practiceOpener, nil).macTextSize()
            }
        }
    }
}

extension AttributedString {
    /// the characters of this piece that are inside one of the places, underlined (from: where the piece begins in the
    /// sentence)
    func courseMarked(from: Int, _ places: [Range<Int>]) -> AttributedString {
        let n = characters.count
        var out = self
        for r in places {
            let a = max(r.lowerBound - from, 0), b = min(r.upperBound - from, n)
            guard a < b else { continue }
            let lo = out.characters.index(out.startIndex, offsetBy: a), hi = out.characters.index(out.startIndex, offsetBy: b)
            out[lo..<hi].underlineStyle = Text.LineStyle(pattern: .solid, color: T.unknownInk)
        }
        return out
    }
}
