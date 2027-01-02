import SwiftUI

/// The big swipeable card: 漢字, romanization, 方音, audio, meanings and one example.
struct WordCard: View {
    let card: Card
    var isTop = true
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage("hideMeaning") private var hideMeaning = false
    @AppStorage(CardLook.hideReadingKey) private var hideReading = false
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @AppStorage(ZhMeaning.twKey) private var twEnglish = false
    @AppStorage(ZhMeaning.hakKey) private var hakEnglish = false
    @AppStorage(JaLook.readingKey) private var jaReading = 0
    @AppStorage(JaLook.pitchKey) private var jaPitch = true
    @State private var revealed = false
    @State private var showDetail = false
    @EnvironmentObject var store: Store
    /// 日語: the word's entry (not a kanji card)
    private var ja: ZhEntry? { store.lang == 4 && Lang.charOf(card.k) == nil ? store.zh?.entry(card.k) : nil }

    /// the characters' size: big, smaller for longer words
    @Environment(\.compactCard) private var compact
    private var hanSize: CGFloat {
        let s: CGFloat = switch card.h.count { case 1: 150; case 2: 120; case 3: 92; case 4: 74; default: 58 }
        return compact ? s * 0.5 : s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            // the top: the meanings (numbered), and ▶
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    if hideMeaning && !revealed {
                        Text(tr("顯示意思")).ffFont(.headline).foregroundStyle(T.muted)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    } else {
                        // 華語: the 詞類 (from the word lists)
                        if card.isZh, let pos = store.zh?.entry(card.k)?.pos, !pos.isEmpty {
                            HStack(spacing: 6) { ForEach(pos, id: \.self) { Chip(text: $0) } }
                        }
                        if card.isZh, let z = ZhCardMeanings(card: card, n: compact ? 2 : 4, zhSecond: zhEnglish, pair: pair, store: store) {
                            // 華語: in the two languages 設定 says, as in its entry
                            z
                        } else if let ens = englishMeanings {
                            // 設定 → 主要解釋: 英文: the word's own meanings and the English side by side
                            // (as in the dictionary's entries and on the home card)
                            let n = compact ? 2 : 4
                            let k = Lang.kind(card.k)
                            MeaningsOverview(zh: card.d.prefix(n).enumerated().map { (n: $0.offset + 1, t: shownDef(card.k, $0.offset, $0.element.t)) },
                                             zhLabel: tr(k == 0 ? "台" : k == 3 ? "客" : "華"),
                                             en: Array(ens.prefix(n)))
                        } else if svSplit {
                            // 瑞典語 / 英語: the Chinese meaning (中, or 中≈ guessed from the English) beside the English
                            // ones, as in the dictionary (英語: its Swedish words a third column)
                            let n = compact ? 2 : 4
                            let m = card.svColumns
                            MeaningsOverview(zh: m.zh.prefix(n).enumerated().map { (n: $0.offset + 1, t: $0.element) },
                                             zhLabel: m.zhLabel,
                                             en: Array(m.en.prefix(n)), sv: Array(m.sv.prefix(n)),
                                             svFirst: ja != nil && card.d.first?.p == "瑞", zhLast: ja != nil && card.d.first?.p != "中")
                        } else {
                            let n = compact ? 2 : 4
                            ForEach(Array(card.d.prefix(n).enumerated()), id: \.offset) { i, d in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    NumBadge(n: i + 1)
                                    if !d.p.isEmpty { Chip(text: d.p) }
                                    Text(shownDef(card.k, i, d.t)).foregroundStyle(T.glyph).lineLimit(compact ? 1 : 2)
                                }
                            }
                            if card.d.count > n {
                                Text(tr("還有 \(card.d.count - n) 個意思")).ffFont(.caption).foregroundStyle(T.muted)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let a = card.audio { PlayButton(path: a, size: 44, onCard: true) }
            }
            Rectangle().fill(T.fnEdge).frame(height: 2)

            // the word, big in the middle, and how it's read
            Spacer(minLength: 0)
            VStack(spacing: compact ? 4 : 10) {
                let hidden = (hideReading || (ja != nil && jaReading == 2)) && !revealed
                if let ja, let d = store.zh {
                    // 日語: its reading over the kanji when 設定 says so (or when it was hidden, once tapped)
                    JaCardWord(cells: d.jaHeadCells(ja, base: T.linkInk, over: jaReading != 0 && !hidden, mode: store.zhRom), size: hanSize).toneGlow()
                } else {
                    Text(store.cardHan(card, place, base: T.linkInk)).toneGlow()
                        .scaledFont(hanSize, weight: .medium)
                        .lineLimit(1).minimumScaleFactor(0.3)
                }
                if hidden {
                    // 設定 → 卡片上不顯示讀音: tap the card to see it
                    Text(tr("顯示讀音")).ffFont(.subheadline).foregroundStyle(T.muted)
                } else if ja == nil || jaReading == 0 {
                    Text(store.cardRom(card, rom, place)).latFont(compact ? 22 : 34).toneGlow().foregroundStyle(T.readingInk)
                        // (瑞典語: a long word's morphemes and IPA on two lines)
                        .lineLimit(store.lang == 5 ? 2 : 1).multilineTextAlignment(.center).minimumScaleFactor(0.5)
                    if !card.isZh {
                        Text(store.cardZy(card, place)).scaledFont(20).toneGlow().foregroundStyle(T.purpleInk).hongimLine()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    if let x = store.alsoSaid(card, rom, place).first {
                        HStack(spacing: 6) {
                            Chip(text: tr("也講"), fill: T.twFill, edge: T.twEdge, ink: T.twInk)
                            Text(x.rom).latFont(15).foregroundStyle(T.readingInk.opacity(0.85))
                        }
                    } else if let o = card.o?.first {
                        HStack(spacing: 6) {
                            Chip(text: o.l)
                            Text(rom == 3 ? HongimTone1.apply(o.z) : o.r[min(max(rom, 0), 2)]).latFont(15).foregroundStyle(T.readingInk.opacity(0.85))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack {
                CardChips(card: card, place: place)
                Spacer()
                Button { showDetail = true } label: {
                    Label(tr("詳細"), systemImage: "text.book.closed")
                        .ffFont(.footnote, .semibold)
                        .foregroundStyle(T.greenInk)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                }.tip("詳細")
                .buttonStyle(.fangPlain)   // frosted, so it doesn't stretch while the card moves
            }
        }
        .padding(compact ? 12 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(CardSurface(frosted: isTop))
        .contentShape(RoundedRectangle(cornerRadius: 28))
        .onTapGesture { revealed.toggle() }
        .sheet(isPresented: $showDetail) { CardSheet(card: card).environmentObject(store) }
    }
}

extension WordCard {
    /// 華語 cards with 主要解釋 = 英文: the English meanings (nil = show the 華語 ones)
    var englishMeanings: [String]? {
        _ = (zhEnglish, twEnglish, hakEnglish)      // (redrawn when 設定 changes)
        guard Lang.charOf(card.k) == nil else { return nil }
        return store.englishMeanings(card)
    }
    /// 瑞典語 / 英語 with a Chinese meaning (or 英語's Swedish words): shown side by side with the English
    var svSplit: Bool {
        (store.isSv || store.isJa) && Lang.charOf(card.k) == nil && card.d.contains { $0.p == "中" || $0.p == "中≈" || $0.p == "瑞" }
    }
}

extension Card {
    /// 瑞典語 / 英語: the card's meanings by language (中, or 中≈ guessed from the English; 瑞; the rest are English)
    var svColumns: (zh: [String], zhLabel: String, en: [String], sv: [String]) {
        let zhP: Set<String> = ["中", "中≈"]
        func parts(_ ds: [Def], _ sep: String) -> [String] {
            ds.flatMap { $0.t.components(separatedBy: CharacterSet(charactersIn: sep)) }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let zhD = d.filter { zhP.contains($0.p) }
        let en = d.filter { !zhP.contains($0.p) && $0.p != "瑞" && !$0.t.isEmpty }.map(\.t)
        return (parts(zhD, "、；"), zhD.first?.p ?? trs("中"), en, parts(d.filter { $0.p == "瑞" }, "、"))
    }
}

/// 設定 → 卡片與練習
enum CardLook {
    /// the cards don't show the reading until you tap them
    static let hideReadingKey = "hideReading"
}

/// Green / rust glow from the side you swipe toward, plus a soft highlight under the finger.
/// Kept separate from WordCard so dragging only redraws this, not the whole card.
struct CardLight: View {
    let swipe: CGFloat        // -1 … 1
    /// swiped down (熟悉): 0 … 1
    var down: CGFloat = 0
    let touch: CGPoint?

    var body: some View {
        let low = down > 0
        let color = low ? T.familiarEdge : swipe > 0 ? T.knownEdge : T.unknownEdge
        let a = Double(min(low ? down : abs(swipe), 1))
        return GeometryReader { g in
            ZStack {
                if a > 0.02 {
                    LinearGradient(colors: [color.opacity(0.55 * a), color.opacity(0)],
                                   startPoint: low ? .bottom : swipe > 0 ? .trailing : .leading,
                                   endPoint: low ? .top : swipe > 0 ? .leading : .trailing)
                    RoundedRectangle(cornerRadius: 28).strokeBorder(color.opacity(0.9 * a), lineWidth: 3)
                }
                if let p = touch, g.size.width > 0, g.size.height > 0 {
                    RadialGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0)],
                                   center: UnitPoint(x: p.x / g.size.width, y: p.y / g.size.height),
                                   startRadius: 0, endRadius: 200)
                        .blendMode(.plusLighter)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .allowsHitTesting(false)
    }
}

/// Everything about one word: all meanings and all examples.
struct CardDetail: View {
    let card: Card
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Panel {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(card.h).scaledFont(44, weight: .medium).foregroundStyle(T.blueInk)
                                Spacer()
                                CardChips(card: card, place: place)
                                if let a = card.audio { PlayButton(path: a, size: 40) }
                            }
                            Text(store.cardRom(card, rom, place)).latFont(24).foregroundStyle(T.readingInk)
                            Text(store.cardZy(card, place)).scaledFont(17).foregroundStyle(T.purpleInk).hongimLine()
                            // other readings, and the 通行 one when a place is shown
                            ForEach(Array(store.alsoSaid(card, rom, place).enumerated()), id: \.offset) { _, x in
                                OtherRow(label: trs("也講"), rom: x.rom, zy: x.zy)
                            }
                            if store.cardDiffers(card, place), store.dict?.raw.loc?[card.k] == nil, !store.alsoSaid(card, rom, place).contains(where: { $0.rom == card.rom(rom) }) {
                                OtherRow(label: trs("通行"), rom: card.rom(rom), zy: card.zy())
                            }
                            // 華語: the 國語 / 普通話 / 四川話 readings that aren't shown, where they differ
                            if card.isZh, let d = store.zh {
                                ForEach(Array(store.zhOtherReadings(card).enumerated()), id: \.offset) { _, o in
                                    OtherRow(label: o.label, rom: d.readingPlain(o.syl, store.zhRom), zy: "")
                                }
                            }
                            ForEach(Array((card.o ?? []).enumerated()), id: \.offset) { _, o in
                                OtherRow(label: o.l, rom: rom == 3 ? HongimTone1.apply(o.z) : o.r[min(max(rom, 0), 2)], zy: HongimTone1.apply(o.z))
                            }
                            if let cs = card.cats, !cs.isEmpty {
                                HStack(spacing: 6) {
                                    ForEach(cs, id: \.self) { i in
                                        if let t = store.topics.first(where: { $0.id == i }) { Chip(text: t.name, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                                    }
                                }
                                .padding(.top, 2)
                            }
                            Text(statusText).ffFont(.caption).foregroundStyle(T.muted).padding(.top, 4)
                        }
                    }
                    ForEach(Array(card.d.enumerated()), id: \.offset) { i, d in
                        Panel {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    NumBadge(n: i + 1)
                                    if !d.p.isEmpty { Chip(text: d.p) }
                                    Text(shownDef(card.k, i, d.t)).foregroundStyle(T.glyph)
                                }
                                LinkRows(sy: d.sy, an: d.an)
                                ForEach(Array(d.x.enumerated()), id: \.offset) { _, x in
                                    PracticeExample(card: card, x: x)
                                }
                            }
                        }
                    }
                    if store.cardHasGuess(card, place) { GuessNote() }
                    if card.sy != nil || card.an != nil {
                        Panel { LinkRows(sy: card.sy, an: card.an) }
                    }
                    if card.t == "臺華共同" {
                        Text(tr("臺華共同詞，意思同華語")).ffFont(.footnote).foregroundStyle(T.muted)
                    }
                    HStack(spacing: 12) {
                        Button { store.mark(card, known: false, undoable: false); dismiss() } label: {
                            Label(tr("不熟"), systemImage: "xmark").frame(maxWidth: .infinity)
                        }.tip("不熟")
                        .prominentButton(T.rustEdge)
                        Button { store.mark(card, WordMark.familiar, undoable: false); dismiss() } label: {
                            Label(tr("熟悉"), systemImage: "eye").frame(maxWidth: .infinity)
                        }.tip("熟悉")
                        .prominentButton(T.oliveEdge)
                        Button { store.mark(card, known: true, undoable: false); dismiss() } label: {
                            Label(tr("認識"), systemImage: "checkmark").frame(maxWidth: .infinity)
                        }.tip("認識")
                        .prominentButton(T.greenEdge)
                    }
                    .padding(.top, 4)
                }
                .padding()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .appBackground()
            .navigationTitle(card.h)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { RomButton() }
                ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.barTip("完成") }
            }
        }
    }

    private var statusText: String {
        switch store.status(card) {
        case 1?: return trs("認識")
        case WordMark.familiar?: return tr("熟悉（連續答對 \(store.streak(card)) 次）")
        case 2?: return tr("不熟（連續答對 \(store.streak(card)) 次）")
        default: return trs("未看過")
        }
    }
}

/// One row in the 不熟 / 認識 lists.
struct WordRow: View {
    let card: Card
    @EnvironmentObject var store: Store
    var streak: Int? = nil
    var goal: Int = 3
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(card.h).ffFont(.title3, .medium).foregroundStyle(T.blueInk)
                    Text(store.cardRom(card, rom, place)).latFont(16).foregroundStyle(T.readingInk)
                    Text(store.cardZy(card, place)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                    // 四川話: where the reading is from (no box: Wiktionary)
                    if card.isZh, store.lang == 1, store.zhPlace == 2, let k = SichuanChip.kind(card.zc == nil ? nil : (card.zcKind ?? 0)) {
                        SichuanChip(kind: k, small: true)
                    }
                }
                // (主要解釋 = 英文: the English here too)
                Text(store.practiceMeaning(card).t).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
            }
            Spacer()
            if store.status(card) == WordMark.familiar {
                Chip(text: tr("熟悉"), fill: T.familiarFill, edge: T.familiarEdge, ink: T.familiarInk)
            }
            if let s = streak {
                HStack(spacing: 3) {
                    ForEach(0..<goal, id: \.self) { i in
                        Circle().fill(i < s ? T.greenInk : T.fnEdge).frame(width: 7, height: 7)
                    }
                }
                .accessibilityLabel(tr("答對 \(s) 次"))
            }
        }
        .padding(.vertical, 2)
    }
}


/// 白/文/俗, 替, 臺華共同, and the place when its reading is shown
struct CardChips: View {
    let card: Card
    let place: Int
    @EnvironmentObject var store: Store
    var body: some View {
        HStack(spacing: 4) {
            RegChip(reg: card.g)
            if card.s == 1 { Chip(text: tr("替"), fill: T.rust, edge: T.rustEdge, ink: T.rustInk) }
            if let t = card.t { Chip(text: t, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
            // 四川話: no 四川話 reading (the 普通話 one is shown: orange), a guessed one (pink) or a predicted one (yellow)
            if card.isZh, store.lang == 1, store.zhPlace == 2, let k = SichuanChip.kind(card.zc == nil ? nil : (card.zcKind ?? 0)) {
                SichuanChip(kind: k)
            }
            if store.cardDiffers(card, place), place < store.places.count {
                Chip(text: String(store.places[place].prefix(2)), fill: T.twFill, edge: T.twEdge, ink: T.twInk)
                if store.isGuessed(card, place) { Chip(text: tr("推測"), fill: T.fn, edge: T.fnEdge, ink: T.muted) }
            }
        }
    }
}

struct OtherRow: View {
    let label: String
    let rom: String
    let zy: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Chip(text: label)
            Text(rom).latFont(17).foregroundStyle(T.readingInk)
            Text(zy).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
        }
    }
}

/// 近義 / 反義 words
struct LinkRows: View {
    let sy: [[String]]?
    let an: [[String]]?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(trs("近"), sy)
            row(trs("反"), an)
        }
    }
    @ViewBuilder private func row(_ name: String, _ list: [[String]]?) -> some View {
        if let list, !list.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Chip(text: name, fill: T.blue, edge: T.blueEdge, ink: T.blueInk)
                Text(list.map { $0.count > 1 && !$0[1].isEmpty ? "\($0[0]) \($0[1])" : $0[0] }.joined(separator: "、"))
                    .ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85))
            }
        }
    }
}


/// 詳細 / a word from the lists: the dictionary entry in a sheet from the bottom, like everywhere else
/// (the card's own details until the dictionary has loaded)
struct CardSheet: View {
    let card: Card
    @EnvironmentObject var store: Store
    var body: some View {
        Group {
            if card.isZh, let z = store.zh, let ch = Lang.charOf(card.k), z.charIndex[ch] != nil {
                ZhCharSheet(dict: z, ch: ch)
            } else if card.isZh, let z = store.zh, z.entry(card.k) != nil {
                ZhEntrySheet(dict: z, key: card.k)
            } else if let d = store.dict, d.raw.defs.m[card.k] != nil || d.baseKeys.contains(card.k) {
                WordEntrySheet(dict: d, key: card.k)
            } else {
                CardDetail(card: card)
                    .presentationDetents([.medium, .large])
                    .presentationContentInteraction(.scrolls)
                    .presentationDragIndicator(.visible)
            }
        }
        .onAppear { if !card.isZh { store.loadDict() } }
    }
}

/// 四川話: a word without a 四川話 reading (orange: the 普通話 one is shown), with one guessed from its characters
/// (pink), or with one predicted from the sound changes (yellow). `kind`: 0 none, 1 guessed, 2 predicted
struct SichuanChip: View {
    let kind: Int
    /// small: the short word, for a list of results
    var small = false
    /// the box to show for a reading's kind (nil = no reading: 0; Wiktionary's: none)
    static func kind(_ scKind: Int?) -> Int? {
        guard let k = scKind else { return 0 }
        return k == 0 ? nil : k
    }
    static func colours(_ kind: Int) -> (fill: Color, edge: Color, ink: Color) {
        switch kind {
        case 1: return (Color(hex: 0x5a2346), ToneColors.pink, Color(hex: 0xffc9e4))
        case 2: return (Color(hex: 0x57501a), ToneColors.yellow, Color(hex: 0xfff1a8))
        default: return (Color(hex: 0x5c3f1a), ToneColors.orange, Color(hex: 0xffd29a))
        }
    }
    var body: some View {
        let c = Self.colours(kind)
        let text = small ? [tr("普通話"), tr("推算"), tr("預測")][min(max(kind, 0), 2)]
                         : [tr("普通話"), tr("四川話（推算）"), tr("四川話（預測）")][min(max(kind, 0), 2)]
        Chip(text: text, fill: c.fill, edge: c.edge, ink: c.ink)
    }
}

/// 四川話: the same, as a box with a sentence (a word's page)
struct SichuanNote: View {
    let kind: Int
    var body: some View {
        let c = SichuanChip.colours(kind)
        Text([tr("無四川話讀音，顯示普通話"),
              tr("四川話讀音是推算的：照每個字在其他詞裡的四川話讀音拼起來，可能不對。"),
              tr("四川話讀音是預測的：有的字沒有任何四川話讀音的資料，照普通話和四川話一般的語音對應（聲母、韻母、聲調，入聲字照粵語判斷）推出來的，常常會錯。")][min(max(kind, 0), 2)])
            .ffFont(.footnote)
            .foregroundStyle(c.ink)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(c.fill.opacity(0.9)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(c.edge, lineWidth: 1.5))
    }
}
