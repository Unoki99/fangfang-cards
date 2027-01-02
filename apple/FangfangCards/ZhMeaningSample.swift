import SwiftUI

// 設定 → 語言與讀音: a card of a word as the settings under it make it look (字形, 拼寫, 讀音, 詞表), with its two
// languages' names over their meanings: tap one to choose another, or swap them. The first is on the left on the cards and
// in the entries, and the only one in lists and practice, as in the row at the bottom.

/// the card itself: the word, its reading, the two languages and their meanings, a list's row
/// (languages: 0 中文, 1 瑞典文, 2 英文)
struct MeaningSampleCard<Corner: View>: View {
    let word: AttributedString
    let reading: AttributedString
    /// 台語: the 方音 line
    var under: AttributedString? = nil
    /// 日語: the word with its reading over it, in the word's place
    var large: AnyView? = nil
    /// the ones shown, the first one first (one only: the other is 不顯示)
    let langs: [Int]
    /// the ones that can be chosen
    let all: [Int]
    /// the second place can be left empty
    var canHide = false
    let name: (Int) -> String
    let meanings: (Int) -> [String]
    /// between the meanings in a list's row
    var joint: (Int) -> String = { $0 == 2 ? "; " : "、" }
    let choose: ([Int]) -> Void
    @ViewBuilder let corner: () -> Corner

    /// another language in a place (nil: nothing); the one in the other place already: they change places
    private func put(_ lang: Int?, _ place: Int) {
        var l = langs
        guard let lang else { choose([l[0]]); return }
        if place >= l.count { if l[0] != lang { choose([l[0], lang]) }; return }
        guard l[place] != lang else { return }
        if l.count == 2, l[1 - place] == lang { l.swapAt(0, 1) } else { l[place] = lang }
        choose(l)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    if let large { large.toneGlow() } else { Text(word).toneGlow().scaledFont(46, weight: .medium) }
                    if !reading.characters.isEmpty { Text(reading).latFont(20).toneGlow().foregroundStyle(T.readingInk) }
                    if let under, !under.characters.isEmpty { Text(under).latFont(17).toneGlow().foregroundStyle(T.readingInk) }
                }
                Spacer(minLength: 0)
                corner()
            }
            Rectangle().fill(T.fnEdge).frame(height: 2)
            // the two languages: the buttons over their columns
            HStack(spacing: 8) {
                picker(0).frame(maxWidth: .infinity)
                Button { if langs.count == 2 { choose([langs[1], langs[0]]) } } label: {
                    Image(systemName: "arrow.left.arrow.right").ffFont(.footnote, .semibold).frame(width: 24, height: 24)
                }.tip("對調")
                .softButton().buttonBorderShape(.circle)
                .disabled(langs.count < 2)
                .accessibilityLabel(tr("對調"))
                picker(1).frame(maxWidth: .infinity)
            }
            HStack(alignment: .top, spacing: 16) {
                column(langs[0])
                if langs.count > 1 { column(langs[1]) }
            }
            Rectangle().fill(T.fnEdge).frame(height: 1)
            // a list's row: only the first language
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("列表與練習")).ffFont(.caption2).foregroundStyle(T.muted)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(word).ffFont(.body, .semibold)
                    Text(meanings(langs[0]).joined(separator: joint(langs[0]))).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.fn.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.fnEdge, lineWidth: 1.5))
        .padding(.vertical, 6)
    }

    private func picker(_ place: Int) -> some View {
        let now: Int? = place < langs.count ? langs[place] : nil
        return Menu {
            ForEach(all, id: \.self) { i in
                Button { put(i, place) } label: {
                    if now == i { Label(name(i), systemImage: "checkmark") } else { Text(name(i)) }
                }
            }
            if canHide && place == 1 {
                Button { put(nil, place) } label: {
                    if now == nil { Label(tr("不顯示"), systemImage: "checkmark") } else { Text(tr("不顯示")) }
                }
            }
        } label: { SampleMenuLabel(text: now.map(name) ?? tr("不顯示"), wide: true) }
        .tip(place == 0 ? "優先顯示" : "解釋語言")
        .softButton()
    }

    private func column(_ lang: Int) -> some View {
        let c: (fill: Color, edge: Color, ink: Color) = lang == 0 ? (T.olive, T.oliveEdge, T.oliveInk) : lang == 1 ? (T.svFill, T.svEdge, T.svInk) : (T.blue, T.blueEdge, T.blueInk)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(meanings(lang).enumerated()), id: \.offset) { i, t in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Chip(text: "\(i + 1)", fill: c.fill, edge: c.edge, ink: c.ink).monospacedDigit()
                    Text(t).ffFont(.subheadline).foregroundStyle(T.glyph.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// a menu's button on a sample card
private struct SampleMenuLabel: View {
    let text: String
    var wide = false
    var body: some View {
        HStack(spacing: 6) {
            Text(text).lineLimit(1).minimumScaleFactor(0.7)
            Image(systemName: "chevron.down").ffFont(.caption2, .semibold)
        }
        .ffFont(.subheadline, .semibold)
        .frame(maxWidth: wide ? .infinity : nil, minHeight: 24)
    }
}

/// 華語's
struct ZhMeaningSample: View {
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @AppStorage(ZhMeaning.key) private var second = false
    @AppStorage("zhRom") private var zhRom = 0
    @AppStorage(Simp.key) private var simplified = false
    @AppStorage(ToneColors.key) private var toneSys = 0

    /// 0 中文, 1 瑞典文, 2 英文
    private static let pairs = [[0, 2], [0, 1], [1, 2]]
    private var langs: [Int] {
        let p = Self.pairs[min(max(pair, 0), 2)]
        return second ? [p[1], p[0]] : p
    }
    private func choose(_ l: [Int]) {
        guard let p = Self.pairs.firstIndex(where: { Set($0) == Set(l) }) else { return }
        withAnimation(.snappy) { pair = p; second = Self.pairs[p][1] == l[0] }
        store.objectWillChange.send()
    }
    private func name(_ l: Int) -> String { [trs("中文"), trs("瑞典文"), trs("英文")][l] }

    // (written for the sample, so it's there whichever language is open)
    private static let key = "研究\tㄧㄢˊ ㄐㄧㄡˋ"
    private static let meanings = [["仔細探求事物的道理。", "商量、考慮。"], ["studera, forska", "forskning"], ["to study, to research", "research"]]
    private func han(_ s: String) -> String { simplified ? UILang.toHans(s) : s }
    private func meaning(_ l: Int) -> [String] { Self.meanings[l].map { l == 0 ? han($0) : $0 } }
    private var card: Card? { store.lang == 1 ? store.card(for: Self.key) : nil }
    private var word: AttributedString {
        if let card { return store.cardHan(card, -1, base: T.linkInk) }
        var a = AttributedString(han("研究"))
        a.foregroundColor = T.linkInk
        return a
    }
    private var reading: AttributedString {
        if let card { return store.cardRom(card, 0, -1) }
        let tw = store.zhPlace == 0
        return AttributedString(zhRom == 1 ? (tw ? "ㄧㄢˊ ㄐㄧㄡˋ" : "ㄧㄢˊ ㄐㄧㄡ") : (tw ? "yánjiù" : "yánjiū"))
    }
    private var level: String? {
        guard store.lang == 1, let e = store.zh?.entry(Self.key), e.level(store.zhList) > 0 else { return nil }
        return UILang.label(Lang.levelName(store.zhList, e.level(store.zhList)))
    }

    var body: some View {
        MeaningSampleCard(word: word, reading: reading, langs: langs, all: [0, 1, 2], name: name, meanings: meaning,
                          joint: { $0 == 0 ? "" : "; " }, choose: choose) {
            if let level { Chip(text: level, fill: T.blue, edge: T.blueEdge, ink: T.blueInk) }
        }
    }
}

/// 台語's: 糜, said very differently from place to place (muê, muâi, bê, bêr), with the 腔口 chosen on the card: each
/// place with its reading in the menu. The readings are the dictionary's own.
struct TwMeaningSample: View {
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.twKey) private var english = false
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(HongimLine.showKey) private var showHongim = true
    @AppStorage(HongimTone1.key) private var tone1 = true
    @AppStorage(ToneColors.key) private var toneSys = 0

    private static let han = "糜"
    private static let meanings = [0: ["稀飯、粥。"], 2: ["rice porridge, congee"]]
    private var key: String? { store.dict?.hanMap[Self.han]?.first.map { Self.han + "\t" + $0 } }
    private func reading(_ sys: Int, _ p: Int) -> AttributedString {
        guard let d = store.dict, let key else { return AttributedString() }
        return d.wordText(key, sys, p)
    }
    private func label(_ p: Int) -> String {
        let n = p < 0 ? tr("通行") : trs(PLACE_NAMES[p])
        let r = String(reading(TwRom.lat(rom), p).characters)
        return r.isEmpty ? n : n + "　" + r
    }

    var body: some View {
        MeaningSampleCard(word: word, reading: reading(TwRom.lat(rom), place),
                          under: rom != 3 && showHongim ? reading(3, place) : nil,
                          langs: english ? [2, 0] : [0, 2], all: [0, 2],
                          name: { $0 == 0 ? trs("華語") : trs("英文") }, meanings: { Self.meanings[$0] ?? [] },
                          choose: { l in withAnimation(.snappy) { english = l[0] == 2 }; store.objectWillChange.send() }) {
            Menu {
                ForEach(Array(-1..<PLACE_NAMES.count), id: \.self) { p in
                    Button { place = p } label: {
                        if place == p { Label(label(p), systemImage: "checkmark") } else { Text(label(p)) }
                    }
                }
            } label: {
                SampleMenuLabel(text: place >= 0 && place < PLACE_NAMES.count ? trs(String(PLACE_NAMES[place].prefix(2))) : tr("通行"))
            }.tip("腔口")
            .softButton()
        }
        // (the readings are in the dictionary: read now when it hasn't been)
        .onAppear { store.loadDict() }
    }
    private var word: AttributedString {
        if let d = store.dict, let key { return d.hanText(key, place, base: T.linkInk) }
        var a = AttributedString(Self.han)
        a.foregroundColor = T.linkInk
        return a
    }
}

/// 客語's: 食飯, its 腔 chosen on the card, each with its reading in the menu
struct HakMeaningSample: View {
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.hakKey) private var english = false
    @AppStorage(Lang.hakRomKey) private var rom = 0
    @AppStorage(ToneColors.key) private var toneSys = 0

    private static let han = ["食", "飯"]
    private static let meanings = [0: ["吃飯。", "維持生活。"], 2: ["to eat, to have a meal", "to make a living"]]
    /// (written for the sample: another 腔 or language's dictionary doesn't have to be open) each 腔's letters and tone marks
    private static let said: [[(letters: String, tone: Int, mark: String)]] = [
        [("siid", 8, ""), ("fan", 3, "")], [("shid", 8, "ˋ"), ("pon", 7, "＋")], [("shid", 8, "ˋ"), ("pon", 3, "ˋ")],
        [("shed", 8, ""), ("pon", 7, "ˊ")], [("shied", 8, "ˋ"), ("pon", 7, "")], [("siid", 8, ""), ("fan", 3, "")],
    ]
    private var accent: Int { min(max(store.hakAccent, 0), Self.said.count - 1) }
    /// the syllables as the dictionary writes them ("siid⁸₀"), for their colours
    private func code(_ a: Int) -> [String] {
        let up = ["⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸"], down = ["₀", "₁", "₂", "₃", "₄", "₅"]
        return Self.said[a].map { $0.letters + up[$0.tone] + down[a] }
    }
    private func reading(_ a: Int) -> AttributedString {
        let tints = ZhDict.hakTints(code(a), toneSys) ?? [:]
        var out = AttributedString()
        for (i, s) in Self.said[a].enumerated() {
            let t = rom == 1 ? ZhDict.hakZhuyin(s.letters, tone: s.tone) ?? s.letters : s.letters
            var x = AttributedString((i == 0 ? "" : " ") + t + s.mark)
            if let c = tints["\(i)"] { x.swiftUI.foregroundColor = c }
            out += x
        }
        return out
    }
    private var word: AttributedString {
        let tints = ZhDict.hakTints(code(accent), toneSys) ?? [:]
        var out = AttributedString()
        for (i, h) in Self.han.enumerated() {
            var x = AttributedString(h)
            x.swiftUI.foregroundColor = tints["\(i)"] ?? T.linkInk
            out += x
        }
        return out
    }
    private func label(_ a: Int) -> String { trs(Lang.hakAccents[a]) + "　" + String(reading(a).characters) }

    var body: some View {
        MeaningSampleCard(word: word, reading: reading(accent), langs: english ? [2, 0] : [0, 2], all: [0, 2],
                          name: { $0 == 0 ? trs("華語") : trs("英文") }, meanings: { Self.meanings[$0] ?? [] },
                          choose: { l in withAnimation(.snappy) { english = l[0] == 2 }; store.objectWillChange.send() }) {
            Menu {
                ForEach(Array(Self.said.indices), id: \.self) { a in
                    Button { store.hakAccent = a } label: {
                        if accent == a { Label(label(a), systemImage: "checkmark") } else { Text(label(a)) }
                    }
                }
            } label: { SampleMenuLabel(text: trs(Lang.hakAccents[accent])) }.tip("腔")
            .softButton()
        }
    }
}

/// 瑞典語's (betala) and 英語's (answer: its British and American readings differ)
struct SvMeaningSample: View {
    let en: Bool
    @EnvironmentObject var store: Store
    @AppStorage(SvGuess.showKey) private var svShow = 0
    @AppStorage(MeaningOrder.svKey) private var svEnglishFirst = false
    @AppStorage(MeaningOrder.enKey) private var enFirst = 0
    @AppStorage(Lang.enShowEnKey) private var enShowEn = true
    @AppStorage(Lang.enShowZhKey) private var enShowZh = true
    @AppStorage(Lang.enShowSvKey) private var enShowSv = false
    @AppStorage(Lang.svRomKey) private var svRom = 0
    @AppStorage(SvIpa.key) private var svIpa = true
    @AppStorage(Lang.enRomKey) private var enRom = 0
    @AppStorage(ToneColors.key) private var toneSys = 0

    private var langs: [Int] { Array(MeaningOrder.langs(en: en).prefix(2)) }
    private func choose(_ l: [Int]) {
        withAnimation(.snappy) {
            if en {
                enFirst = l[0]
                enShowZh = l.contains(0); enShowSv = l.contains(1); enShowEn = l.contains(2)
            } else {
                svShow = l.count == 2 ? 0 : l[0] == 0 ? 1 : 2
                svEnglishFirst = l[0] == 2
            }
        }
        // (the cards are made with their meanings in this order)
        if store.lang == (en ? 6 : 5) { store.simplifiedChanged() } else { store.objectWillChange.send() }
    }
    private static let sv = [0: ["付錢、付款", "償還"], 2: ["to pay", "to pay back"]]
    private static let english = [0: ["回答", "答案"], 1: ["svara", "svar"], 2: ["to reply", "a reply; a solution"]]
    private var text: String { en ? "answer" : "betala" }
    private var card: Card? { store.lang == (en ? 6 : 5) ? store.card(for: text + (en ? "\t英" : "\t瑞")) : nil }
    private var word: AttributedString {
        if let card { return store.cardHan(card, -1, base: T.linkInk) }
        var a = AttributedString(text)
        a.foregroundColor = T.linkInk
        return a
    }
    private var reading: AttributedString {
        if let card { return store.cardRom(card, 0, -1) }
        if en { return AttributedString(ZhDict.enIpa(["ˈɑːnsə", "ˈænsɚ"])) }
        return SvIpa.after(AttributedString(svRom == 0 ? "be-tal-a" : ""), "betala\t瑞vb")
    }

    var body: some View {
        MeaningSampleCard(word: word, reading: reading, langs: langs, all: en ? [0, 1, 2] : [0, 2], canHide: true,
                          name: { [trs("中文"), trs("瑞典文"), trs("英文")][$0] },
                          meanings: { (en ? Self.english : Self.sv)[$0] ?? [] }, choose: choose) { EmptyView() }
    }
}
