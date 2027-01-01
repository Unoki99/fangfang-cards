import SwiftUI

// MARK: - 詞典 → 一行兩個詞: the dictionary's lists as boxes, two to a row (like the tiles above them)
//
// The lists' rows (DictRow, ZhWordRow) draw themselves as a box when \.entryBox is on. A box is a button, not a link:
// a list's row with two links in it opens both. The 詞典 page opens the word (EntryBoxStack), or, on iPad and Mac, the right side.

enum EntryBoxLook {
    static let key = "entryBoxes"
}

private struct EntryBoxKey: EnvironmentKey { static let defaultValue = false }
/// opens a word's page from a box
struct EntryBoxOpener { let open: (AnyHashable) -> Void }
private struct EntryBoxOpenerKey: EnvironmentKey { static let defaultValue: EntryBoxOpener? = nil }
extension EnvironmentValues {
    /// a word's row is drawn as a box
    var entryBox: Bool {
        get { self[EntryBoxKey.self] }
        set { self[EntryBoxKey.self] = newValue }
    }
    var entryBoxOpener: EntryBoxOpener? {
        get { self[EntryBoxOpenerKey.self] }
        set { self[EntryBoxOpenerKey.self] = newValue }
    }
}

/// a list's words: as boxes when the setting is on (and the page can open them), else the rows given
struct EntryBoxes<Item, Box: View, Rows: View>: View {
    let items: [Item]
    /// what a box opens (DictKey, ZhKey)
    let value: (Item) -> AnyHashable
    @ViewBuilder let box: (Item) -> Box
    @ViewBuilder let rows: () -> Rows
    @AppStorage(EntryBoxLook.key) private var on = false
    @Environment(\.entryPicker) private var picker
    @Environment(\.entryBoxOpener) private var opener
    /// (a part at a time, as in LongRows)
    @State private var shown = 120

    var body: some View {
        if on && (picker != nil || opener != nil) {
            let n = min(shown, items.count)
            ForEach(Array(stride(from: 0, to: n, by: 2)), id: \.self) { i in
                pair(i)
                    // (the list rounds off its first and last rows' corners: the boxes kept clear of that)
                    .listRowInsets(EdgeInsets(top: i == 0 ? 14 : 5, leading: 0, bottom: i + 2 >= items.count ? 14 : 5, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if items.count > shown {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .id("more\(shown)")
                    .onAppear { shown += 240 }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        } else {
            rows()
        }
    }

    /// two words, as high as the higher one; an odd one out at the end takes the whole row
    private func pair(_ i: Int) -> some View {
        HStack(spacing: 10) {
            button(items[i])
            if i + 1 < items.count { button(items[i + 1]) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ x: Item) -> some View {
        let v = value(x)
        return Button {
            if let picker { picker.pick(v) } else { opener?.open(v) }
        } label: {
            box(x)
                .environment(\.entryBox, true)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 100, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12).fill(picker?.picked == v ? T.btn.opacity(0.55) : T.fn.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }.tip("#詞條")
        .buttonStyle(.fangPlain)
    }
}

/// inside a box: the word and its reading with the frequency ring in the corner, the meaning, the marks at the bottom
struct EntryBoxLayout<Head: View, Meaning: View, Marks: View>: View {
    let key: String
    @ViewBuilder let head: Head
    @ViewBuilder let meaning: Meaning
    @ViewBuilder let marks: Marks
    /// (台語: the word and its reading on the first line when they fit, its 方音 always on the next)
    var lines: (first: AnyView, second: AnyView)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                // (a long word: its reading under it)
                ViewThatFits(in: .horizontal) {
                    if let lines {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) { lines.first }.lineLimit(1)
                            lines.second
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { head }.lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 2) { head }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FrequencyBars(key: key)
            }
            meaning.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            FlowLayout(spacing: 6) { marks }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// the 詞典 page's own stack: its boxes open words by value, as its links do (a word's page put in as a view had the
/// next page go in under it)
struct EntryBoxStack<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var path = NavigationPath()
    var body: some View {
        NavigationStack(path: $path) { content }
            .environment(\.entryBoxOpener, EntryBoxOpener { v in
                if let k = v.base as? DictKey { path.append(k) } else if let k = v.base as? ZhKey { path.append(k) }
            })
    }
}
