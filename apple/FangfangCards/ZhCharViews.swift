import SwiftUI

// MARK: - 華語 character cards: a character with its meanings from 教育部《重編國語辭典修訂本》

/// a character's page (from a character card): every reading with its meanings, the words with it, and the
/// card's buttons
struct ZhCharView: View {
    let dict: ZhDict
    let ch: String
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            if let i = dict.charIndex[ch] {
                ZhCharBody(dict: dict, char: dict.chars[i]).dictFontArea()
                    .padding()
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            } else {
                Text(tr("查無此字")).foregroundStyle(T.muted).padding()
            }
        }
        .appBackground()
        .navigationTitle(ch)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RomButton() } }
    }
}

/// the same in a sheet from the bottom
struct ZhCharSheet: View {
    let dict: ZhDict
    let ch: String
    /// the dictionary's entry for a character, read its usual way
    static func entry(_ dict: ZhDict, _ ch: String) -> ZhEntry? {
        let zy = dict.charIndex[ch].map { dict.chars[$0].readings.first?.zy ?? "" } ?? ""
        return dict.entry(char: ch, zy: zy)
    }
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Group {
                // straight to the 兩岸 dictionary's entry for the usual reading (with the character card's buttons
                // and 《重編國語辭典》 at the bottom), not a page that only leads to it
                if !dict.isJa, let e = ZhCharSheet.entry(dict, ch) {
                    ZhEntryView(dict: dict, key: e.k)
                } else {
                    ZhCharView(dict: dict, ch: ch)
                }
            }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
            .zhEntryPages(dict)
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}

struct ZhCharBody: View {
    let dict: ZhDict
    let char: ZhChar
    @EnvironmentObject var store: Store

    /// (a word named in a meaning, tapped)
    @State private var seeing: ZhKey?

    private var key: String { Lang.charKey(char.h) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 14) {
                    Text(dict.hanText(char.h, [char.readings[0].zy], base: T.glyph)).scaledFont(64, weight: .semibold).toneGlow()
                    PlayButton(path: "tts:" + char.h)
                    Spacer()
                }
                HStack(spacing: 8) {
                    CardMarkButtons(key: key)
                    let known = store.zhCharSets().known.contains(char.h)
                    if known { Chip(text: tr("在熟悉的詞裡"), fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
                }
                FitRow(spacing: 6) {
                    if char.hsk > 0 { Chip(text: tr("漢字 ") + Lang.hskName(char.hsk), fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
                    if char.tocfl > 0 { Chip(text: tr("漢字 ") + UILang.label("TOCFL " + Lang.tocflName(char.tocfl)), fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
                    if let r = char.radical { Text(tr("部首 \(r)")).ffFont(.footnote).foregroundStyle(T.muted) }
                    if let n = char.strokes { Text(tr("\(n) 畫")).ffFont(.footnote).foregroundStyle(T.muted) }
                }
                if !dict.isJa { InputCodesRow(han: char.h) }
            }
            ForEach(Array(char.readings.enumerated()), id: \.offset) { _, r in reading(r) }
            words
            Text(dict.isJa ? tr("資料：KANJIDIC2（EDRDG，CC BY-SA 4.0）。讀音：片假名是音讀，平假名是訓讀。") : dict.isHak ? tr("資料：教育部《臺灣客語辭典》（CC BY-ND 3.0 TW）的單字詞條。") : dict.isYue ? tr("資料：開放詞典《開放粵語字典》（CC BY 3.0）。") : tr("資料：教育部《重編國語辭典修訂本》（CC BY-ND 3.0 TW），g0v 萌典整理。只收字的解釋和用例，引用的古書省略。"))
                .ffFont(.caption2).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $seeing) { k in ZhEntrySheet(dict: dict, key: k.k).environmentObject(store) }
        .defWordsOpen()
    }

    private func reading(_ r: ZhChar.Reading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(dict.reading([r.zy], store.zhRom)).latFont(22).toneGlow().foregroundStyle(T.readingInk)
                Text(dict.reading([r.zy], store.zhRom == 0 ? 1 : 0)).ffFont(.subheadline).foregroundStyle(T.purpleInk)
                if let l = r.label { Chip(text: l, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                Spacer(minLength: 4)
                // the 兩岸 dictionary's entry for the character read this way
                if let e = dict.entry(char: char.h, zy: r.zy), e.tw.first == r.zy {
                    NavigationLink(value: ZhKey(k: e.k)) {
                        Label(tr("詞典"), systemImage: "character.book.closed").ffFont(.caption, .semibold).foregroundStyle(T.oliveInk)
                    }.tip("詞典")
                }
            }
            ForEach(Array(r.defs.enumerated()), id: \.offset) { i, d in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(i + 1).").ffFont(.subheadline, .bold).foregroundStyle(T.muted)
                    if !d.pos.isEmpty { Chip(text: d.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                    SeeText(text: d.text, me: char.h, find: { dict.seeKey($0) }, open: { seeing = ZhKey(k: $0) })
                        .ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
    }

    /// the cards' words with this character (the word list's, in order)
    @ViewBuilder private var words: some View {
        let ws = Array(store.cards.lazy.filter { Lang.charOf($0.k) == nil && $0.h.count > 1 && $0.h.contains(char.h) }.prefix(40))
        if !ws.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("有這個字的詞")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                FlowLayout(spacing: 6) {
                    ForEach(ws, id: \.k) { c in
                        NavigationLink(value: ZhKey(k: c.k)) {
                            HStack(spacing: 4) {
                                Text(c.h).foregroundStyle(statusInk(c))
                                Text(store.cardRom(c, 0, -1)).latFont(12).foregroundStyle(T.readingInk.opacity(0.85))
                            }
                            .ffFont(.subheadline)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(T.fn.opacity(0.8)))
                        }.tip("#詞條")
                        .buttonStyle(.fangPlain)
                    }
                }
            }
        }
    }

    private func statusInk(_ c: Card) -> Color {
        switch store.status(c) {
        case 1?: return Color(hex: 0x6eaaff)
        case 2?: return Color(hex: 0xffa94d)
        default: return T.glyph
        }
    }
}

/// a character's card (漢字卡): 加到「不熟」/ 在「不熟」/ 熟悉, and its 部首 and strokes; in its dictionary entry
struct ZhCharCardRow: View {
    let dict: ZhDict
    let ch: String
    @EnvironmentObject var store: Store
    var body: some View {
        if let i = dict.charIndex[ch] {
            let char = dict.chars[i]
            let key = Lang.charKey(ch)
            VStack(alignment: .leading, spacing: 6) {
                CardMarkButtons(key: key, charCard: true, keys: false)
                FitRow(spacing: 6) {
                    if char.hsk > 0 { Chip(text: tr("漢字 ") + Lang.hskName(char.hsk), fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
                    if char.tocfl > 0 { Chip(text: tr("漢字 ") + UILang.label("TOCFL " + Lang.tocflName(char.tocfl)), fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
                    if let r = char.radical { Text(tr("部首 \(r)")).ffFont(.footnote).foregroundStyle(T.muted) }
                    if let n = char.strokes { Text(tr("\(n) 畫")).ffFont(.footnote).foregroundStyle(T.muted) }
                }
            }
        }
    }
}

// MARK: - 學習進度 → 認識的漢字: every character, and which you know

struct ZhCharListView: View {
    @EnvironmentObject var store: Store
    @State private var filter = 0        // 0 all, 1 熟悉, 2 不熟, 3 not seen
    @State private var game = false
    @State private var open: CharRef?
    @State private var query = ""

    struct CharRef: Identifiable { let ch: String; var id: String { ch } }

    var body: some View {
        let sets = store.zhCharSets()
        let shown = sets.all.filter { ch in
            switch filter {
            case 1: return sets.known.contains(ch)
            case 2: return sets.unknown.contains(ch)
            case 3: return !sets.known.contains(ch) && !sets.unknown.contains(ch)
            default: return true
            }
        }.filter { query.isEmpty || query.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SplitPotionBar(known: sets.all.isEmpty ? 0 : Double(sets.known.count) / Double(sets.all.count),
                               unknown: sets.all.isEmpty ? 0 : Double(sets.unknown.count) / Double(sets.all.count), label: trs("認識的漢字"))
                Picker("", selection: $filter) {
                    Text(tr("全部 \(sets.all.count)", en: "All")).tag(0)
                    Text(tr("熟悉 \(sets.known.count)")).tag(1)
                    Text(tr("不熟 \(sets.unknown.count)", en: "Learning \(sets.unknown.count)")).tag(2)
                    Text(tr("沒看過", en: "New")).tag(3)
                }.tip("#篩選")
                .fitSegments()
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                    TextField(tr("搜尋漢字"), text: $query)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .clearButton($query)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.fnEdge, lineWidth: 1))
                if !query.isEmpty && shown.isEmpty {
                    Text(tr("沒有「\(query)」")).ffFont(.footnote).foregroundStyle(T.muted)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 6)], spacing: 6) {
                    ForEach(shown, id: \.self) { ch in
                        let k = sets.known.contains(ch), u = sets.unknown.contains(ch)
                        Text(ch).scaledFont(24)
                            .foregroundStyle(k ? Color(hex: 0xcfe2ff) : (u ? Color(hex: 0xffe1c2) : T.glyph))
                            .frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 10).fill(k ? Color(hex: 0x4f7dff).opacity(0.35)
                                                                               : (u ? Color(hex: 0xffa94d).opacity(0.3) : T.fn.opacity(0.7))))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(k ? Color(hex: 0x6eaaff) : (u ? Color(hex: 0xffa94d) : T.fnEdge), lineWidth: 1))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                            // tap: its dictionary entry (only that: a tap held a moment too long used to mark it
                            // 熟悉); 熟悉 / 不熟 from the menu that holding it opens
                            .onTapGesture { open = CharRef(ch: ch) }
                            .contextMenu {
                                Button { open = CharRef(ch: ch) } label: { Label(tr("看詞典"), systemImage: "character.book.closed") }
                                if !k {
                                    Button { withAnimation(.snappy) { _ = store.setCharKnown(ch, true) } } label: {
                                        Label(tr("標為熟悉"), systemImage: "checkmark")
                                    }
                                }
                                if k || !u {
                                    Button { withAnimation(.snappy) { _ = store.setCharKnown(ch, false) } } label: {
                                        Label(tr("標成不熟"), systemImage: "questionmark")
                                    }
                                }
                            }
                            .accessibilityElement()
                            .accessibilityLabel(ch + (k ? trs("，熟悉") : (u ? trs("，不熟") : "")))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { open = CharRef(ch: ch) }
                            .accessibilityAction(named: k ? trs("標成不熟") : trs("標為熟悉")) { _ = store.setCharKnown(ch, !k) }
                    }
                }
                HelpNote(tr("點一個字看它在詞典裡的解釋；按住一個字可以從選單把它標成熟悉或不熟。藍色 = 熟悉（在熟悉的詞裡，或漢字卡往右滑；熟悉的詞裡的字，漢字卡也會自動標成熟悉）；橘色 = 不熟（只在不熟的詞或漢字卡裡）；沒有顏色 = 還沒看過。這裡是所有可以滑的卡片裡的字（詞卡和漢字卡，每個字只算一次），照卡片的順序排。"))
                    .ffFont(.caption).foregroundStyle(T.muted)
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("認識的漢字"))
        .navigationBarTitleDisplayMode(.inline)
        // 猜字義: a game for fun, nothing marked
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { game = true } label: { Label(tr("猜字義"), systemImage: "gamecontroller") }.barTip("猜字義")
                    .disabled(store.zh == nil)
            }
        }
        .fullScreenCover(isPresented: $game) {
            if let z = store.zh { CharMeaningGame(dict: z).environmentObject(store) }
        }
        .sheet(item: $open) { r in
            if let z = store.zh { ZhCharOrWordSheet(dict: z, ch: r.ch).environmentObject(store) }
        }
    }
}

/// a character from the list: its character card's page, or (a rare one without a card) its dictionary entry
struct ZhCharOrWordSheet: View {
    let dict: ZhDict
    let ch: String
    var body: some View {
        if dict.charIndex[ch] != nil {
            ZhCharSheet(dict: dict, ch: ch)
        } else if let e = dict.entry(char: ch, zy: "") {
            ZhEntrySheet(dict: dict, key: e.k)
        } else {
            Text(tr("查無此字")).foregroundStyle(T.muted).padding()
        }
    }
}


// MARK: - 猜字義: a character, which meaning is it? (for fun: nothing is marked 熟悉 or 不熟)

struct CharMeaningGame: View {
    let dict: ZhDict
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var ch = ""
    @State private var options: [String] = []
    @State private var answer = 0
    @State private var picked: Int?
    @State private var right = 0
    @State private var wrong = 0
    /// the characters, the most common first (the order of the cards)
    @State private var pool: [String] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack {
                        Label("\(right)", systemImage: "checkmark").foregroundStyle(T.blueInk)
                        Label("\(wrong)", systemImage: "xmark").foregroundStyle(T.rustInk)
                        Spacer()
                    }
                    .ffFont(.subheadline, .semibold)
                    Text(ch).scaledFont(96, weight: .semibold).foregroundStyle(T.glyph)
                        .frame(maxWidth: .infinity, minHeight: 140)
                        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.7)))
                    ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                        Button { pick(i) } label: {
                            Text(o).ffFont(.body).multilineTextAlignment(.leading)
                                .foregroundStyle(ink(i))
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.75)))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(edge(i), lineWidth: 2))
                        }.tip("#答案")
                        .buttonStyle(.fangPlain)
                        .disabled(picked != nil)
                    }
                    if picked != nil {
                        if let z = dict.charIndex[ch].map({ dict.chars[$0] }) {
                            Text(dict.reading([z.readings[0].zy], store.zhRom)).latFont(20).foregroundStyle(T.readingInk)
                        }
                        Button { next() } label: {
                            Text(tr("下一題")).ffFont(.headline).frame(maxWidth: .infinity, minHeight: 46)
                                .background(Capsule().fill(T.btn)).foregroundStyle(T.btnInk)
                        }.tip("下一題")
                        .buttonStyle(.fangPlain)
                    }
                    HelpNote(tr("好玩的：答對答錯都不會改字是熟悉還是不熟。常用的字出現得比較多。")).ffFont(.caption).foregroundStyle(T.muted)
                }
                .padding()
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(tr("猜字義"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
        }
        .onAppear {
            if pool.isEmpty { pool = store.zhCharSets().all.filter { dict.charIndex[$0] != nil && meaning($0) != nil } }
            if ch.isEmpty { next() }
        }
    }

    private func ink(_ i: Int) -> Color {
        guard let p = picked else { return T.glyph }
        if i == answer { return T.blueInk }
        return i == p ? T.rustInk : T.muted
    }
    private func edge(_ i: Int) -> Color {
        guard let p = picked else { return T.fnEdge }
        if i == answer { return T.blueEdge }
        return i == p ? T.rustEdge : T.fnEdge
    }

    /// a character's meaning, short: English when the app is in English and there is one, else Chinese
    private func meaning(_ c: String) -> String? {
        if UILang.english, let e = ZhCharSheet.entry(dict, c), let first = e.enList.first { return first }
        guard let i = dict.charIndex[c], let d = dict.chars[i].readings.first?.defs.first?.text else { return nil }
        var t = d.components(separatedBy: "。").first ?? d
        if t.count > 40 { t = String(t.prefix(39)) + "…" }
        return t.isEmpty ? nil : t
    }

    /// the next character: the common ones more often (weight by place in the list)
    private func pickChar() -> String? {
        guard !pool.isEmpty else { return nil }
        let ws = pool.indices.map { 1.0 / Double($0 + 40) }
        var r = Double.random(in: 0..<ws.reduce(0, +))
        for (i, w) in ws.enumerated() { r -= w; if r <= 0 { return pool[i] } }
        return pool.last
    }

    private func next() {
        picked = nil
        guard let c = pickChar(), let m = meaning(c) else { return }
        ch = c
        var opts = [m]
        var tries = 0
        while opts.count < 4 && tries < 60 {
            tries += 1
            if let o = pool.randomElement(), o != c, let om = meaning(o), !opts.contains(om) { opts.append(om) }
        }
        opts.shuffle()
        options = opts
        answer = opts.firstIndex(of: m) ?? 0
    }

    private func pick(_ i: Int) {
        guard picked == nil else { return }
        picked = i
        if i == answer { right += 1 } else { wrong += 1 }
    }
}
