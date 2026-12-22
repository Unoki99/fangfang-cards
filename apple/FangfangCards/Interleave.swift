import SwiftUI

// MARK: - 結合鑲嵌: two words woven into one (生活 + 龍虎 → 生龍活虎), or one word with a character after each of its
// syllables (憑藉 + 心 + 筆 → 憑心藉筆)

enum Interleave {
    /// 1: ABAB, two words woven together; 2: ABAC, one word with a character after each of its syllables; 3: AABB,
    /// each character said twice (迂迂曲曲: 迂曲, or its two characters when they aren't a word together)
    struct Split: Hashable {
        let kind: Int
        let parts: [String]
        /// which part each of the four characters belongs to
        var owners: [Int] {
            switch kind {
            case 1: [0, 1, 0, 1]
            case 2: [0, 1, 0, 2]
            default: parts.count == 1 ? [0, 0, 0, 0] : [0, 0, 1, 1]
            }
        }
    }
    /// an expression of the list: its entry (華語: its index; 台語: its key) and its parts
    struct ZhItem: Hashable { let i: Int; let s: Split }
    struct TwItem: Hashable { let k: String; let s: Split }

    /// a four-character expression taken apart: its 1st and 3rd characters a word, and its 2nd and 4th one too
    /// (ABAB) or each a word of its own (ABAC). Not when it's simply two words one after the other (中國人民 is
    /// 中國 + 人民, not 中人 + 國民), nor a character said twice (人山人海, 不知不覺: another kind of expression)
    static func split(_ q: String, isWord: (String) -> Bool) -> Split? {
        let cs = Array(q)
        guard cs.count == 4, q.unicodeScalars.allSatisfy({ Zhuyin.isHan($0) }) else { return nil }
        // AABB: 迂迂曲曲 → 迂曲
        if cs[0] == cs[1] && cs[2] == cs[3] && cs[0] != cs[2] {
            let base = String([cs[0], cs[2]])
            return Split(kind: 3, parts: isWord(base) ? [base] : [String(cs[0]), String(cs[2])])
        }
        guard cs[0] != cs[2], cs[1] != cs[3] else { return nil }
        let a = String([cs[0], cs[2]])
        guard isWord(a) else { return nil }
        if isWord(String(cs[0...1])) && isWord(String(cs[2...3])) { return nil }
        let b = String([cs[1], cs[3]])
        if isWord(b) { return Split(kind: 1, parts: [a, b]) }
        guard isWord(String(cs[1])), isWord(String(cs[3])) else { return nil }
        return Split(kind: 2, parts: [a, String(cs[1]), String(cs[3])])
    }

    static func kindName(_ kind: Int) -> String {
        kind == 1 ? tr("兩個詞交錯（ABAB）") : kind == 2 ? tr("一個詞嵌兩個字（ABAC）") : tr("每個字說兩次（AABB）")
    }
    /// a list's title: 結合鑲嵌 (ABAB), 疊字 (AABB)
    static func title(_ kind: Int) -> String { kind == 3 ? tr("疊字 AABB") : tr("結合鑲嵌") }

    /// each part's colour (the first word's characters, the second's, the third's)
    static func ink(_ part: Int) -> Color { [T.greenInk, T.pinkInk, T.blueInk][min(part, 2)] }

    // the dictionary's ABAB and AABB expressions (kept: worked out once). Not ABAC: any four-character word whose 1st and
    // 3rd characters make a word fits it (也就是說), so it's only for taking apart one the dictionary doesn't have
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
                if let s = split(e.h, isWord: { d.byHan[$0] != nil }), s.kind != 2 { seen.insert(e.h); out.append(ZhItem(i: i, s: s)) }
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
                if let s = split(w[0], isWord: { d.hanMap[$0] != nil }), s.kind != 2 { seen.insert(w[0]); out.append(TwItem(k: w[0] + "\t" + w[1], s: s)) }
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
    let split: Interleave.Split
    var size: CGFloat = 40
    var body: some View {
        let own = split.owners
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
            InterleaveWord(word: word, split: split)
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

private struct InterleaveExplain: View {
    let kind: Int
    var body: some View {
        let (w, s) = kind == 3 ? ("迂迂曲曲", Interleave.Split(kind: 3, parts: ["迂曲"]))
                               : ("生龍活虎", Interleave.Split(kind: 1, parts: ["生活", "龍虎"]))
        HStack(spacing: 10) {
            InterleaveWord(word: w, split: s, size: 20)
            InterleaveParts(parts: s.parts, size: 14)
        }
        .padding(.vertical, 4)
    }
}

/// 結合鑲嵌 / 疊字 (華語, 客語, 粵語): the dictionary's four-character expressions made of words woven together (ABAB), or
/// with each character said twice (AABB)
struct ZhInterleavePage: View {
    let dict: ZhDict
    /// 1: 結合鑲嵌 (ABAB); 3: 疊字 (AABB)
    let kind: Int
    @State private var all: [Interleave.ZhItem]? = nil
    @State private var query = ""
    var body: some View {
        let list = (all ?? []).filter { x in
            x.s.kind == kind && (query.isEmpty || dict.entries[x.i].h.contains(query) || x.s.parts.contains(query))
        }
        List {
            Section {
                InterleaveExplain(kind: kind)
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
        .navigationTitle(Interleave.title(kind))
        .navigationBarTitleDisplayMode(.inline)
        .task { if all == nil { all = await Interleave.zhList(dict) } }
    }
}

/// 結合鑲嵌 (台語)
struct TwInterleavePage: View {
    let dict: Dict
    /// 1: 結合鑲嵌 (ABAB); 3: 疊字 (AABB)
    let kind: Int
    @State private var all: [Interleave.TwItem]? = nil
    @State private var query = ""
    var body: some View {
        let list = (all ?? []).filter { x in
            x.s.kind == kind && (query.isEmpty || x.k.contains(query) || x.s.parts.contains(query))
        }
        List {
            Section {
                InterleaveExplain(kind: kind)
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
        .navigationTitle(Interleave.title(kind))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
        .task { if all == nil { all = await Interleave.twList(dict) } }
    }
}

/// (a ZhInterleavePage pushed by value)
struct ZhInterleaveRef: Hashable { let kind: Int }
