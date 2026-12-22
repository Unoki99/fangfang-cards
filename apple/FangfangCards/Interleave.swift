import SwiftUI

// MARK: - 結合鑲嵌: two words woven into one (生活 + 龍虎 → 生龍活虎), or one word with a character after each of its
// syllables (憑藉 + 心 + 筆 → 憑心藉筆)

enum Interleave {
    /// 1: ABAB, two words woven together; 2: ABAC, one word with a character after each of its syllables
    struct Split: Hashable {
        let kind: Int
        let parts: [String]
    }
    /// an expression of the list: its entry (華語: its index; 台語: its key) and its parts
    struct ZhItem: Hashable { let i: Int; let s: Split }
    struct TwItem: Hashable { let k: String; let s: Split }

    /// a four-character expression taken apart: its 1st and 3rd characters a word, and its 2nd and 4th one too
    /// (ABAB) or each a word of its own (ABAC). Not when it's simply two words one after the other (中國人民 is
    /// 中國 + 人民, not 中人 + 國民), nor a character said twice (人山人海, 不知不覺: another kind of expression)
    static func split(_ q: String, isWord: (String) -> Bool) -> Split? {
        let cs = Array(q)
        guard cs.count == 4, q.unicodeScalars.allSatisfy({ Zhuyin.isHan($0) }),
              cs[0] != cs[2], cs[1] != cs[3] else { return nil }
        let a = String([cs[0], cs[2]])
        guard isWord(a) else { return nil }
        if isWord(String(cs[0...1])) && isWord(String(cs[2...3])) { return nil }
        let b = String([cs[1], cs[3]])
        if isWord(b) { return Split(kind: 1, parts: [a, b]) }
        guard isWord(String(cs[1])), isWord(String(cs[3])) else { return nil }
        return Split(kind: 2, parts: [a, String(cs[1]), String(cs[3])])
    }

    static func kindName(_ kind: Int) -> String { kind == 1 ? tr("兩個詞交錯（ABAB）") : tr("一個詞嵌兩個字（ABAC）") }

    /// each part's colour (the first word's characters, the second's, the third's)
    static func ink(_ part: Int) -> Color { [T.greenInk, T.pinkInk, T.blueInk][min(part, 2)] }
    /// which part each of the four characters belongs to
    static func owners(_ kind: Int) -> [Int] { kind == 1 ? [0, 1, 0, 1] : [0, 1, 0, 2] }

    // the expressions in a dictionary (kept: worked out once)
    @MainActor private static var zhKept: [ObjectIdentifier: [ZhItem]] = [:]
    @MainActor private static var twKept: [ObjectIdentifier: [TwItem]] = [:]

    @MainActor static func zhList(_ d: ZhDict) async -> [ZhItem] {
        if let l = zhKept[ObjectIdentifier(d)] { return l }
        let box = SendBox(d)
        let l = await Task.detached(priority: .userInitiated) { () -> [ZhItem] in
            let d = box.v
            var out: [ZhItem] = []
            var seen = Set<String>()
            for (i, e) in d.entries.enumerated() where e.h.count == 4 && !seen.contains(e.h) {
                if let s = split(e.h, isWord: { d.byHan[$0] != nil }) { seen.insert(e.h); out.append(ZhItem(i: i, s: s)) }
            }
            return out
        }.value
        zhKept[ObjectIdentifier(d)] = l
        return l
    }

    @MainActor static func twList(_ d: Dict) async -> [TwItem] {
        if let l = twKept[ObjectIdentifier(d)] { return l }
        let l = await Task.detached(priority: .userInitiated) { () -> [TwItem] in
            var out: [TwItem] = []
            var seen = Set<String>()
            for w in d.raw.words where w.count == 2 && w[0].count == 4 && !seen.contains(w[0]) {
                if let s = split(w[0], isWord: { d.hanMap[$0] != nil }) { seen.insert(w[0]); out.append(TwItem(k: w[0] + "\t" + w[1], s: s)) }
            }
            return out
        }.value
        twKept[ObjectIdentifier(d)] = l
        return l
    }
}

/// an expression's characters, each in the colour of the word it comes from
struct InterleaveWord: View {
    let word: String
    let kind: Int
    var size: CGFloat = 40
    var body: some View {
        let own = Interleave.owners(kind)
        HStack(spacing: 2) {
            ForEach(Array(Array(word).enumerated()), id: \.offset) { i, c in
                Text(String(c)).scaledFont(size, weight: .medium).foregroundStyle(Interleave.ink(own[min(i, 3)]))
            }
        }
    }
}

/// the parts, each in its colour: 生活 ＋ 龍虎
struct InterleaveParts: View {
    let parts: [String]
    var size: CGFloat = 17
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Text("＋").scaledFont(size * 0.8).foregroundStyle(T.muted) }
                Text(p).scaledFont(size, weight: .semibold).foregroundStyle(Interleave.ink(i))
            }
        }
    }
}

/// 查詞: an expression the dictionary doesn't have, taken apart (its parts' words are listed under it)
struct InterleaveBlock: View {
    let word: String
    let split: Interleave.Split
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InterleaveWord(word: word, kind: split.kind)
            InterleaveParts(parts: split.parts, size: 20)
            Text(Interleave.kindName(split.kind)).ffFont(.footnote).foregroundStyle(T.muted)
        }
        .padding(.vertical, 6)
    }
}

/// a row of the list: the word as usual, then its parts
private struct InterleaveRowParts: View {
    let s: Interleave.Split
    var body: some View {
        InterleaveParts(parts: s.parts, size: 14)
    }
}

/// which expressions the list shows: all, ABAB or ABAC
private struct InterleaveKindPicker: View {
    @Binding var kind: Int
    var body: some View {
        Picker("", selection: $kind) {
            Text(tr("全部")).tag(0)
            Text("ABAB").tag(1)
            Text("ABAC").tag(2)
        }
        .pickerStyle(.segmented)
    }
}

private struct InterleaveExplain: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                InterleaveWord(word: "生龍活虎", kind: 1, size: 20)
                InterleaveParts(parts: ["生活", "龍虎"], size: 14)
            }
            HStack(spacing: 10) {
                InterleaveWord(word: "憑心藉筆", kind: 2, size: 20)
                InterleaveParts(parts: ["憑藉", "心", "筆"], size: 14)
            }
        }
        .padding(.vertical, 4)
    }
}

/// 結合鑲嵌 (華語, 客語, 粵語): the dictionary's four-character expressions made of words woven together
struct ZhInterleavePage: View {
    let dict: ZhDict
    @State private var all: [Interleave.ZhItem]? = nil
    @State private var kind = 0
    @State private var query = ""
    var body: some View {
        let list = (all ?? []).filter { x in
            (kind == 0 || x.s.kind == kind) && (query.isEmpty || dict.entries[x.i].h.contains(query) || x.s.parts.contains(query))
        }
        List {
            Section {
                InterleaveExplain()
                InterleaveKindPicker(kind: $kind)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                    TextField(tr("漢字或其中一個詞"), text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .clearButton($query)
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
            if all == nil {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            } else {
                Section(tr("\(list.count) 個詞")) {
                    ForEach(list.prefix(1500), id: \.i) { x in
                        NavigationLink(value: ZhKey(k: dict.entries[x.i].k)) {
                            VStack(alignment: .leading, spacing: 4) {
                                ZhWordRow(dict: dict, entry: dict.entries[x.i])
                                InterleaveRowParts(s: x.s)
                            }
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .appBackground()
        .navigationTitle(tr("結合鑲嵌"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if all == nil { all = await Interleave.zhList(dict) } }
    }
}

/// 結合鑲嵌 (台語)
struct TwInterleavePage: View {
    let dict: Dict
    @State private var all: [Interleave.TwItem]? = nil
    @State private var kind = 0
    @State private var query = ""
    var body: some View {
        let list = (all ?? []).filter { x in
            (kind == 0 || x.s.kind == kind) && (query.isEmpty || x.k.contains(query) || x.s.parts.contains(query))
        }
        List {
            Section {
                InterleaveExplain()
                InterleaveKindPicker(kind: $kind)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                    TextField(tr("漢字或其中一個詞"), text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .clearButton($query)
                }
            }
            .listRowBackground(T.fn.opacity(0.7))
            if all == nil {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            } else {
                Section(tr("\(list.count) 個詞")) {
                    ForEach(list.prefix(1500), id: \.k) { x in
                        EntryLink(value: DictKey(k: x.k)) {
                            VStack(alignment: .leading, spacing: 4) {
                                DictRow(dict: dict, key: x.k)
                                InterleaveRowParts(s: x.s)
                            }
                        }
                    }
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .appBackground()
        .navigationTitle(tr("結合鑲嵌"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        .task { if all == nil { all = await Interleave.twList(dict) } }
    }
}

/// (a ZhInterleavePage pushed by value)
struct ZhInterleaveRef: Hashable {}
