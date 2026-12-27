import SwiftUI

/// the rows of a long list (thousands of words), a part at a time: the first ones, then more as the end comes near.
/// (With every row given to the list at once, it went through all of them each time a word was opened or marked, and
/// the press felt stuck.)
struct LongRows<Item, ID: Hashable, Row: View>: View {
    private let items: [Item]
    private let id: KeyPath<Item, ID>
    private let row: (Item) -> Row
    @State private var shown = 120

    init(_ items: [Item], id: KeyPath<Item, ID>, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.id = id
        self.row = row
    }

    var body: some View {
        ForEach(items.prefix(shown), id: id) { row($0) }
        if items.count > shown {
            ProgressView()
                .frame(maxWidth: .infinity)
                .id("more\(shown)")
                .onAppear { shown += 240 }
        }
    }
}

extension LongRows where Item: Identifiable, ID == Item.ID {
    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.init(items, id: \.id, row: row)
    }
}
