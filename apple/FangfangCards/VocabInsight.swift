import SwiftUI

// MARK: how many words you know (every language), and what they're made of

extension Store {
    /// the 認識 words of every language (the whole dictionary's: swiped, marked in the dictionary, from lyrics,
    /// videos or Safari 查詞; not the character cards): how many, per language (0 台語 … 6 英語)
    func knownWordsByLang() -> [Int: Int] {
        var out: [Int: Int] = [:]
        for l in 0..<Lang.names.count { out[l] = 0 }
        let c = Store.wordCounts(progress.status)
        for (l, n) in c.known.enumerated() { out[l] = n }
        return out.filter { $0.value > 0 }
    }
    /// every language's words, 認識 and 不熟: the character cards (漢字卡) counted as words too, since a character
    /// is a word of its own; but one only once: not when the same character is already one of your one-character
    /// words (好 the word and 好 the character card are one word). `chars`: the 認識 characters counted that way
    nonisolated static func wordCounts(_ status: [String: Int]) -> (known: [Int], unknown: [Int], chars: [Int], familiar: [Int]) {
        let n = Lang.names.count
        var known = Array(repeating: 0, count: n), unknown = known, chars = known, familiar = known
        var singles = Array(repeating: Set<String>(), count: n)
        for (k, s) in status where s != 0 {
            guard Lang.charOf(k) == nil else { continue }
            let l = min(max(Lang.kind(k), 0), n - 1)
            if WordMark.knows(s) { known[l] += 1 } else { unknown[l] += 1 }
            if s == WordMark.familiar { familiar[l] += 1 }
            if let h = k.split(separator: "\t", maxSplits: 1).first, h.count == 1 { singles[l].insert(String(h)) }
        }
        for (k, s) in status where s != 0 {
            guard let ch = Lang.charOf(k) else { continue }
            let l = min(max(Lang.kind(k), 0), n - 1)
            guard !singles[l].contains(ch) else { continue }
            if WordMark.knows(s) { known[l] += 1; chars[l] += 1 } else { unknown[l] += 1 }
            if s == WordMark.familiar { familiar[l] += 1 }
        }
        return (known, unknown, chars, familiar)
    }
    /// the language shown: how many of its 認識 words are characters known only from the character cards
    func knownCharCount() -> Int {
        let c = Store.wordCounts(progress.status).chars
        return lang < c.count ? c[lang] : 0
    }
    /// the language shown: its 認識 words' keys, the character cards' too (a character you know already as a
    /// one-character word left out: VocabAnalysis counts each written form once)
    func knownWordKeys() -> [String] {
        progress.status.compactMap { k, v in WordMark.knows(v) && Lang.kind(k) == lang ? k : nil }
    }
    /// of the language shown's 認識 words, how many are on the word list chosen (HSK / TOCFL …)
    func knownOnList() -> Int {
        let st = progress.status
        // (the list's character cards too, a character only once, as wordCounts does)
        var singles = Set<String>()
        for (k, v) in st where WordMark.knows(v) && Lang.charOf(k) == nil && Lang.kind(k) == lang {
            if let h = k.split(separator: "\t", maxSplits: 1).first, h.count == 1 { singles.insert(String(h)) }
        }
        return cards.reduce(0) { n, c in
            guard WordMark.knows(st[c.k]) else { return n }
            if let ch = Lang.charOf(c.k), singles.contains(ch) { return n }
            return n + 1
        }
    }
    /// how common a word is: its place among the language's words, the most common 1 (nil: a rare word, or not known)
    nonisolated static func commonRank(_ key: String, zh: ZhDict?, taigi: [String: Int]) -> Int? {
        if let d = zh {
            guard let i = d.index[key], i < d.cardCount else { return nil }
            return i + 1
        }
        return taigi[key].map { $0 + 1 }
    }
}

/// the 認識 words, sorted out: single characters, words made of other words you know, and words of their own
struct VocabAnalysis: Sendable {
    struct Word: Sendable, Hashable {
        let key: String
        let head: String
        /// the words you know it's made of (empty: not made of them)
        let parts: [String]
        let rank: Int?
    }
    struct Part: Sendable, Hashable {
        let head: String
        let key: String
        /// how many of your words have it as a part
        let uses: Int
        let rank: Int?
        /// those words
        let words: [Word]
    }
    var total = 0
    var single: [Word] = []
    var composed: [Word] = []
    var alone: [Word] = []
    var parts: [Part] = []

    nonisolated static func make(keys: [String], lang: Int, zh: ZhDict?, taigi: [String: Int]) -> VocabAnalysis {
        let latin = lang == 5 || lang == 6
        func head(_ k: String) -> String {
            let h = k.split(separator: "\t", maxSplits: 1).first.map(String.init) ?? k
            return latin ? h.lowercased() : h
        }
        func isHan(_ c: Character) -> Bool { c.unicodeScalars.first.map { Zhuyin.isHan($0) } ?? false }
        // (a character card whose character you know already as a one-character word: the same word, left out)
        let wordHeads = Set(keys.filter { Lang.charOf($0) == nil }.map(head))
        let keys = keys.filter { k in Lang.charOf(k).map { !wordHeads.contains($0) } ?? true }
        // the words you know, by how they're written (the more common reading's key kept for each)
        var keyOf: [String: String] = [:]
        var rankOf: [String: Int] = [:]
        for k in keys {
            let h = head(k)
            let r = Store.commonRank(k, zh: zh, taigi: taigi)
            if let r { rankOf[k] = r }
            if let o = keyOf[h], let ro = rankOf[o], r == nil || ro <= r! { continue }
            keyOf[h] = k
        }
        let heads = Set(keyOf.keys)
        let maxLen = latin ? 24 : 12
        var a = VocabAnalysis()
        a.total = keys.count
        var uses: [String: [Word]] = [:]
        for k in keys {
            let h = head(k)
            let cs = Array(h)
            let r = rankOf[k]
            if cs.count == 1 && isHan(cs[0]) {
                a.single.append(Word(key: k, head: h, parts: [], rank: r))
                continue
            }
            // the fewest words you know that make it up, end to end (瑞典語: an s may join two of them, as in
            // arbetsdag); the word itself doesn't count, a part of one letter only if it's a 漢字
            let n = cs.count
            var best = [Int](repeating: Int.max, count: n + 1)
            var prev = [Int](repeating: -1, count: n + 1)
            var joint = [Bool](repeating: false, count: n + 1)
            best[0] = 0
            if n >= 2 {
                for i in 0..<n where best[i] != Int.max {
                    for len in 1...min(maxLen, n - i) {
                        let j = i + len
                        if i == 0 && j == n { continue }
                        if len == 1 && !isHan(cs[i]) { continue }
                        guard heads.contains(String(cs[i..<j])) else { continue }
                        if best[i] + 1 < best[j] { best[j] = best[i] + 1; prev[j] = i; joint[j] = false }
                    }
                    if lang == 5, i > 0, i + 1 < n, cs[i] == "s", best[i] < best[i + 1] {
                        best[i + 1] = best[i]; prev[i + 1] = i; joint[i + 1] = true
                    }
                }
            }
            guard best[n] != Int.max, best[n] >= 2 else {
                a.alone.append(Word(key: k, head: h, parts: [], rank: r))
                continue
            }
            var parts: [String] = []
            var j = n
            while j > 0 {
                let i = prev[j]
                if !joint[j] { parts.insert(String(cs[i..<j]), at: 0) }
                j = i
            }
            let w = Word(key: k, head: h, parts: parts, rank: r)
            a.composed.append(w)
            for p in Set(parts) { uses[p, default: []].append(w) }
        }
        func byRank(_ x: Word, _ y: Word) -> Bool {
            switch (x.rank, y.rank) {
            case let (p?, q?): return p != q ? p < q : x.head < y.head
            case (_?, nil): return true
            case (nil, _?): return false
            default: return x.head < y.head
            }
        }
        a.single.sort(by: byRank); a.composed.sort(by: byRank); a.alone.sort(by: byRank)
        a.parts = uses.map { p, ws in
            let k = keyOf[p] ?? p
            return Part(head: p, key: k, uses: ws.count, rank: rankOf[k], words: ws.sorted(by: byRank))
        }
        .sorted { x, y in
            if x.uses != y.uses { return x.uses > y.uses }
            return (x.rank ?? .max, x.head) < (y.rank ?? .max, y.head)
        }
        return a
    }
}

/// how common a word is, said in a few words (the place among the language's words)
func commonLabel(_ r: Int?) -> String {
    guard let r else { return trs("少用") }
    if r <= 1000 { return tr("很常用・第 \(r)") }
    if r <= 5000 { return tr("常用・第 \(r)") }
    return tr("較少用・第 \(r)")
}

private let composedTint = Color(hex: 0x6eaaff)
private let aloneTint = Color(hex: 0xa66bff)
private let singleTint = Color(hex: 0x3fd6c6)

/// 學習進度's first box: all the words you know in the language shown (the whole dictionary's, not only the word
/// list's), the other languages' too; tap: what they're made of
struct KnownTotalCard: View {
    @EnvironmentObject var store: Store
    @State private var byLang: [Int: Int] = [:]
    @State private var onList = 0
    @State private var chars = 0
    /// how well: 認識, 熟悉, and the 不熟 ones
    @State private var marks = MarkCount()
    @State private var grown = false

    var body: some View {
        let total = byLang[store.lang] ?? 0
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                Text(tr("全部認識的詞")).ffFont(.headline).foregroundStyle(T.glyph)
                Spacer()
                Text("\(total)").ffFont(.title, .bold).foregroundStyle(T.glyph)
                    .contentTransition(.numericText())
            }
            // how well you know them: 認識 and 熟悉 (and the ones in 不熟, for how many there are of each)
            if marks.total > 0 {
                SplitPotionBar(known: marks.k, familiar: marks.f, unknown: marks.u, height: 18, label: trs("全部認識的詞"))
                MarkLegend(count: marks, new: false)
            }
            // (華語 / 英語: how many of them are on the word list chosen)
            if (store.lang == 1 || store.isEn) && total > 0 {
                let off = max(0, total - onList)
                GeometryReader { g in
                    HStack(spacing: 2) {
                        Capsule().fill(composedTint)
                            .frame(width: grown ? max(4, g.size.width * CGFloat(onList) / CGFloat(total)) : 4)
                        Capsule().fill(aloneTint.opacity(0.8))
                            .frame(width: grown && off > 0 ? max(4, g.size.width * CGFloat(off) / CGFloat(total) - 2) : 0)
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 8)
                FitRow(spacing: 12) {
                    legend(composedTint, tr("\(Lang.listNames[min(store.zhList, Lang.listNames.count - 1)]) 詞表裡 \(onList)"))
                    legend(aloneTint, tr("詞表外 \(off)"))
                }
            }
            // every language you know words of
            let langs = byLang.keys.filter { (byLang[$0] ?? 0) > 0 }.sorted()
            if langs.count > 1 {
                FlowLayout(spacing: 6) {
                    ForEach(langs, id: \.self) { l in
                        let on = l == store.lang
                        HStack(spacing: 5) {
                            Text(trs(Lang.names[l])).ffFont(.caption, .semibold)
                            Text("\(byLang[l] ?? 0)").ffFont(.caption, .bold)
                        }
                        .foregroundStyle(on ? T.btnInk : T.glyph)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(on ? T.btn : T.fn.opacity(0.8)))
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.55)))
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .task(id: "\(store.knownCount)-\(store.familiarCount)-\(store.unknownCount)-\(store.lang)-\(store.zhList)") {
            let b = store.knownWordsByLang()
            let o = store.knownOnList()
            let c = store.knownCharCount()
            let w = Store.wordCounts(store.progress.status), l = min(store.lang, w.known.count - 1)
            let m = MarkCount(total: w.known[l] + w.unknown[l], known: w.known[l], familiar: w.familiar[l], unknown: w.unknown[l])
            withAnimation(.snappy) { byLang = b; onList = o; chars = c; marks = m }
            if !grown { withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(0.1)) { grown = true } }
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t).ffFont(.caption).foregroundStyle(T.muted)
        }
    }
}

/// 詞彙分析: the words you know, sorted out: made of other words you know, words of their own, single characters;
/// and the words that make up the most of the others, with how common they are
struct VocabInsightView: View {
    @EnvironmentObject var store: Store
    @State private var a: VocabAnalysis?
    /// 0 組合詞, 1 獨立的詞, 2 單字詞
    @State private var tab = 0
    @State private var shown = 60
    @State private var partsShown = 15
    @State private var openPart: String?
    @State private var open: VocabWordRef?
    @State private var grown = false

    private var han: Bool { store.lang <= 4 }
    private struct Kind: Identifiable { let name: String; let count: Int; let tint: Color; let id: Int }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let a {
                    if a.total == 0 {
                        Text(tr("還沒有認識的詞"))
                            .ffFont(.subheadline).foregroundStyle(T.muted)
                    } else {
                        summary(a)
                        partsBox(a)
                        wordsBox(a)
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 40)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("詞彙分析"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $open) { r in
            if store.isZh, let d = store.zh, let ch = Lang.charOf(r.id), d.charIndex[ch] != nil {
                ZhCharSheet(dict: d, ch: ch).environmentObject(store)
            } else if store.isZh, let d = store.zh, Lang.charOf(r.id) == nil {
                ZhEntrySheet(dict: d, key: r.id).environmentObject(store)
            } else if let c = store.card(for: r.id) {
                CardSheet(card: c).environmentObject(store)
            }
        }
        .task(id: "\(store.knownCount)-\(store.lang)") {
            let keys = store.knownWordKeys()
            let lang = store.lang
            let zh = store.isZh ? store.zh : nil
            let tw = store.isZh ? [:] : store.taigiRank
            let r = await Task.detached(priority: .userInitiated) {
                VocabAnalysis.make(keys: keys, lang: lang, zh: zh, taigi: tw)
            }.value
            withAnimation(.snappy) { a = r }
            try? await Task.sleep(nanoseconds: 120_000_000)
            withAnimation(.spring(response: 0.8, dampingFraction: 0.82)) { grown = true }
        }
    }

    // MARK: the three kinds, in one bar

    private func summary(_ a: VocabAnalysis) -> some View {
        var kinds = [Kind(name: trs("組合詞"), count: a.composed.count, tint: composedTint, id: 0),
                     Kind(name: trs("獨立的詞"), count: a.alone.count, tint: aloneTint, id: 1)]
        if han { kinds.append(Kind(name: trs("單字詞"), count: a.single.count, tint: singleTint, id: 2)) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(a.total)").ffFont(.largeTitle, .bold).foregroundStyle(T.glyph)
                    .contentTransition(.numericText())
                Text(tr("個\(trs(Lang.names[store.lang]))詞是認識的")).ffFont(.subheadline).foregroundStyle(T.muted)
            }
            GeometryReader { g in
                HStack(spacing: 3) {
                    ForEach(kinds) { k in
                        let w = a.total > 0 ? CGFloat(k.count) / CGFloat(a.total) : 0
                        RoundedRectangle(cornerRadius: 5)
                            .fill(k.tint.opacity(tab == k.id ? 1 : 0.55))
                            .frame(width: grown ? max(k.count > 0 ? 6 : 0, (g.size.width - 6) * w) : 0)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 14)
            HStack(spacing: 8) {
                ForEach(kinds) { k in
                    Button {
                        withAnimation(.snappy) { tab = k.id; shown = 60 }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Circle().fill(k.tint).frame(width: 8, height: 8)
                                Text(k.name).ffFont(.caption, .semibold).foregroundStyle(T.muted).buttonName(center: false)
                            }
                            Text("\(k.count)").ffFont(.title3, .bold).foregroundStyle(T.glyph)
                                .contentTransition(.numericText())
                            Text(pct(k.count, a.total)).ffFont(.caption).foregroundStyle(k.tint)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(tab == k.id ? 0.9 : 0.5)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tab == k.id ? k.tint : .clear, lineWidth: 1.5))
                    }.tip("#詞彙分類")
                    .buttonStyle(.fangPlain)
                }
            }
            HelpNote(han
                 ? tr("組合詞：整個詞可以拆成兩個以上你已經認識的詞（像「電腦」＝「電」＋「腦」，前提是這兩個你都標成認識了）。獨立的詞：拆不成你認識的詞，要單獨記。單字詞：只有一個字的詞。")
                 : tr("組合詞：整個詞可以拆成兩個以上你已經認識的詞（像 arbetsdag ＝ arbete ＋ dag 這種接起來的，瑞典語中間可以多一個 s）。獨立的詞：拆不成你認識的詞，要單獨記。"))
                .ffFont(.caption).foregroundStyle(T.muted)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.55)))
    }

    // MARK: the words that make up the most others

    @ViewBuilder private func partsBox(_ a: VocabAnalysis) -> some View {
        if !a.parts.isEmpty {
            let top = a.parts.first?.uses ?? 1
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("常用構詞成分")).ffFont(.headline).foregroundStyle(T.glyph)
                HelpNote(tr("你認識的詞裡，哪些詞當作組成的部分用得最多；旁邊是它在這個語言裡常不常用（第幾常用的詞）。點一個看用到它的詞。"))
                    .ffFont(.caption).foregroundStyle(T.muted)
                ForEach(a.parts.prefix(partsShown), id: \.head) { p in
                    partRow(p, top: top)
                }
                if a.parts.count > partsShown {
                    Button(tr("顯示更多（\(min(15, a.parts.count - partsShown))）")) {
                        withAnimation(.snappy) { partsShown += 15 }
                    }.tip("顯示更多（{0}）")
                    .softButton()
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.55)))
        }
    }

    private func partRow(_ p: VocabAnalysis.Part, top: Int) -> some View {
        let on = openPart == p.head
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { openPart = on ? nil : p.head }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Text(show(p.head)).scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                        .frame(minWidth: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        GeometryReader { g in
                            Capsule().fill(composedTint.opacity(0.85))
                                .frame(width: grown ? max(6, g.size.width * CGFloat(p.uses) / CGFloat(max(1, top))) : 0)
                        }
                        .frame(height: 6)
                        HStack(spacing: 8) {
                            Text(tr("用在 \(p.uses) 個詞裡")).ffFont(.caption).foregroundStyle(T.muted)
                            Text(commonLabel(p.rank)).ffFont(.caption, .semibold)
                                .foregroundStyle(p.rank.map { $0 <= 1000 } == true ? T.greenInk : T.muted)
                        }
                    }
                    Image(systemName: "chevron.down").ffFont(.caption).foregroundStyle(T.muted)
                        .rotationEffect(.degrees(on ? 180 : 0))
                }
                .contentShape(Rectangle())
            }.tip("用在 {0} 個詞裡")
            .buttonStyle(.fangPlain)
            if on {
                FlowLayout(spacing: 6) {
                    // the part itself first (its own entry), then the words made with it
                    wordChip(p.key, p.head, tint: composedTint, bold: true)
                    ForEach(p.words.prefix(60), id: \.key) { w in wordChip(w.key, w.head, tint: T.glyph) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: the words of one kind

    private func wordsBox(_ a: VocabAnalysis) -> some View {
        let list = tab == 0 ? a.composed : (tab == 1 ? a.alone : a.single)
        return VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: Binding(get: { tab }, set: { v in withAnimation(.snappy) { tab = v; shown = 60 } })) {
                Text(tr("組合詞")).tag(0)
                Text(tr("獨立的詞", en: "Standalone")).tag(1)
                if han { Text(tr("單字詞", en: "One character")).tag(2) }
            }.tip("#詞彙分類")
            .fitSegments()
            Text(tr("依常用度排列")).ffFont(.caption).foregroundStyle(T.muted)
            if list.isEmpty {
                Text(tr("沒有。")).ffFont(.subheadline).foregroundStyle(T.muted)
            } else if tab == 0 {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(list.prefix(shown), id: \.key) { w in composedRow(w) }
                }
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(list.prefix(shown), id: \.key) { w in
                        wordChip(w.key, w.head, tint: tab == 1 ? aloneTint : singleTint)
                    }
                }
            }
            if list.count > shown {
                Button(tr("顯示更多（\(min(60, list.count - shown))／\(list.count)）")) {
                    withAnimation(.snappy) { shown += 60 }
                }.tip("顯示更多（{0}／{1}）")
                .softButton()
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.55)))
        .id(tab)
        .transition(.opacity)
    }

    private func composedRow(_ w: VocabAnalysis.Word) -> some View {
        Button { open = VocabWordRef(id: w.key) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(show(w.head)).scaledFont(18, weight: .semibold).foregroundStyle(T.glyph)
                Text("=").ffFont(.subheadline).foregroundStyle(T.muted)
                ForEach(Array(w.parts.enumerated()), id: \.offset) { i, p in
                    if i > 0 { Text("+").ffFont(.subheadline).foregroundStyle(T.muted) }
                    Text(show(p)).scaledFont(16).foregroundStyle(composedTint)
                }
                Spacer(minLength: 4)
                Text(commonLabel(w.rank)).ffFont(.caption2).foregroundStyle(T.muted).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.7)))
            .contentShape(Rectangle())
        }.tip("#詞條")
        .buttonStyle(.fangPlain)
    }

    private func wordChip(_ key: String, _ head: String, tint: Color, bold: Bool = false) -> some View {
        Button { open = VocabWordRef(id: key) } label: {
            Text(show(head)).ffFont(.subheadline, bold ? .bold : .medium).foregroundStyle(tint)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(T.fn.opacity(0.85)))
                .overlay(Capsule().stroke(bold ? tint.opacity(0.7) : .clear, lineWidth: 1))
        }.tip("#詞條")
        .buttonStyle(.fangPlain)
    }

    private func show(_ h: String) -> String { store.isZh ? Simp.show(h) : h }
    private func pct(_ n: Int, _ t: Int) -> String { t > 0 ? "\(Int((Double(n) * 100 / Double(t)).rounded()))%" : "0%" }
}

struct VocabWordRef: Identifiable { let id: String }

// MARK: a dictionary entry's words with it in them

/// 華語 / 粵語 / 客語, an entry's second page: the dictionary's words with this one in them, the most common first,
/// in the colour of how well you know them (to learn the words around one you know)
struct ZhRelatedWords: View {
    let dict: ZhDict
    let entry: ZhEntry
    @EnvironmentObject var store: Store
    @State private var found: [Int]?

    var body: some View {
        RelatedWordsPanel(head: Simp.show(entry.h), found: found, of: entry.k,
                          status: { store.wordStatus(dict.entries[$0].k) }, length: { dict.entries[$0].h.count }) { i in
            tile(dict.entries[i])
        }
        .task(id: entry.k) {
            found = nil
            let d = dict, h = entry.h
            let r = await Task.detached(priority: .userInitiated) { () -> [Int] in
                var seen = Set<String>([h]), out: [Int] = []
                // (the dictionary's order: the more common first)
                for (i, e) in d.entries.enumerated() where e.h.count > h.count && e.h.contains(h) {
                    if seen.insert(e.h).inserted { out.append(i) }
                }
                // (the shorter words first, the more common first among the same length)
                let len = out.map { d.entries[$0].h.count }
                return out.indices.sorted { (len[$0], $0) < (len[$1], $1) }.map { out[$0] }
            }.value
            withAnimation(.snappy) { found = r }
        }
    }

    /// a word as a tile: a square per character, its reading over it; the entry's word in it on a soft band;
    /// tap: the word's entry
    private func tile(_ e: ZhEntry) -> some View {
        let s = store.wordStatus(e.k)
        let chars = Array(Simp.show(e.h))
        let syl = e.syl(store.zhPlace)
        // each 漢字 takes the next syllable ("-": 兒 sharing the one before: no reading of its own)
        var readings: [String?] = []
        var n = 0
        for c in chars {
            if c.unicodeScalars.first.map({ Zhuyin.isHan($0) }) == true, n < syl.count {
                readings.append(syl[n] == "-" ? nil : syl[n]); n += 1
            } else { readings.append(nil) }
        }
        // where the entry's word is in it
        let hc = Array(Simp.show(entry.h))
        var marked = Set<Int>()
        if hc.count <= chars.count {
            for st in 0...(chars.count - hc.count) where Array(chars[st..<(st + hc.count)]) == hc {
                for x in st..<(st + hc.count) { marked.insert(x) }
                break
            }
        }
        return NavigationLink(value: ZhKey(k: e.k)) {
            RelatedTileFace(chars: chars.map { String($0) },
                            readings: readings.map { r in r.map { dict.reading([$0], store.zhRom) } }, marked: marked, status: s)
        }.tip("#詞條")
        .buttonStyle(.fangPlain)
        .accessibilityLabel(e.h)
    }
}

/// 台語, the bottom of an entry: the dictionary's words with this one in them, said the same way (調 tiāu: not the words
/// where it's tiâu), as 華語's
struct TwRelatedWords: View {
    let dict: Dict
    let key: String
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    /// 單詞比較: a word tapped opens in the second window
    @Environment(\.compareOpen) private var compareOpen
    @State private var found: [String]?

    var body: some View {
        RelatedWordsPanel(head: Dict.hanOf(key), found: found.map { Array($0.indices) }, of: key,
                          status: { store.wordStatus(word($0)) }, length: { Dict.hanOf(word($0)).count }) { i in
            tile(word(i))
        }
        .task(id: key) {
            found = nil
            let d = dict, k = key
            let r = await Task.detached(priority: .userInitiated) { () -> [String] in
                let han = Array(Dict.hanOf(k)), codes = Dict.codesOf(k).split(separator: " ")
                guard !han.isEmpty, han.count == codes.count else { return [] }
                let text = String(han)
                var out: [(k: String, n: Int, score: Double)] = []
                for w in d.raw.defs.m.keys {
                    let h = Dict.hanOf(w)
                    guard h.count > han.count, h.contains(text) else { continue }
                    let hs = Array(h), cs = Dict.codesOf(w).split(separator: " ")
                    guard TwRelatedWords.place(of: han, codes, in: hs, cs) != nil else { continue }
                    out.append((w, hs.count, d.score(h, Dict.codesOf(w))))
                }
                // (the shorter words first, the more common first among the same length)
                out.sort { a, b in
                    if a.n != b.n { return a.n < b.n }
                    if a.score != b.score { return a.score > b.score }
                    return a.k < b.k
                }
                return out.map { $0.k }
            }.value
            withAnimation(.snappy) { found = r }
        }
    }

    private func word(_ i: Int) -> String { found.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? key }

    /// where a word's characters stand in another, read the same way (nil: not there)
    nonisolated static func place(of han: [Character], _ codes: [Substring], in hs: [Character], _ cs: [Substring]) -> Int? {
        guard hs.count == cs.count, hs.count >= han.count else { return nil }
        for st in 0...(hs.count - han.count) where han.indices.allSatisfy({ hs[st + $0] == han[$0] && cs[st + $0] == codes[$0] }) { return st }
        return nil
    }

    @ViewBuilder private func tile(_ w: String) -> some View {
        let hs = Array(Dict.hanOf(w)), own = Dict.codesOf(w).split(separator: " ")
        // (as the place chosen says it)
        let shown = dict.codesFor(w, place).split(separator: " ").map(String.init)
        let readings: [AttributedString?] = hs.indices.map { x in
            shown.count == hs.count ? AttributedString(dict.codes(shown[x], rom, place)) : nil
        }
        let mine = Array(Dict.hanOf(key))
        let st = TwRelatedWords.place(of: mine, Dict.codesOf(key).split(separator: " "), in: hs, own)
        let face = RelatedTileFace(chars: hs.map { String($0) }, readings: readings,
                                   marked: st.map { Set($0..<($0 + mine.count)) } ?? [], status: store.wordStatus(w))
        if let compareOpen {
            Button { compareOpen(w) } label: { face }.tip("#詞條").buttonStyle(.fangPlain).accessibilityLabel(Dict.hanOf(w))
        } else {
            NavigationLink(value: DictKey(k: w)) { face }.tip("#詞條").buttonStyle(.fangPlain).accessibilityLabel(Dict.hanOf(w))
        }
    }
}

/// 有「…」的詞: how many, how well you know them, and the words as tiles, the 2-character ones first
struct RelatedWordsPanel<Tile: View>: View {
    let head: String
    /// the words, by number (nil: still being looked for)
    let found: [Int]?
    /// the entry they're for (another one: from the start again)
    let of: String
    let status: (Int) -> Int
    let length: (Int) -> Int
    @ViewBuilder let tile: (Int) -> Tile
    /// 0 全部, 1 還不認識的, 2 認識的 (熟悉 ones too)
    @State private var filter = 0
    @State private var shown = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("有「\(head)」的詞")).ffFont(.headline).foregroundStyle(T.glyph)
                if let found { Text("\(found.count)").ffFont(.subheadline, .semibold).foregroundStyle(T.muted) }
                Spacer()
            }
            if let found {
                if found.isEmpty {
                    Text(tr("沒有其他含「\(head)」的詞")).ffFont(.subheadline).foregroundStyle(T.muted)
                } else {
                    let st = found.map { status($0) }
                    let known = st.filter { $0 == 1 }.count, passive = st.filter { $0 == WordMark.familiar }.count, learning = st.filter { $0 == 2 }.count
                    let list = zip(found, st).filter { filter == 0 || (filter == 1 ? !WordMark.knows($0.1) : WordMark.knows($0.1)) }.map(\.0)
                    FitRow(spacing: 12) {
                        dot(T.progressBlue, tr("認識 \(known)"))
                        dot(T.progressYellow, tr("熟悉 \(passive)"))
                        dot(T.progressOrange, tr("不熟 \(learning)"))
                        dot(T.muted, tr("未看 \(found.count - known - passive - learning)"))
                    }
                    Picker("", selection: Binding(get: { filter }, set: { v in withAnimation(.snappy) { filter = v; shown = 40 } })) {
                        Text(tr("全部")).tag(0)
                        Text(tr("未認識")).tag(1)
                        Text(tr("認識的")).tag(2)
                    }.tip("#篩選")
                    .fitSegments()
                    // the words in tiles: one square per character (its reading over it), the 2-character words
                    // first, then the 3-character ones…; each length in a grid of its own, the tiles all as wide
                    let shownList = Array(list.prefix(shown))
                    let groups = Dictionary(grouping: shownList) { length($0) }
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(groups.keys.sorted(), id: \.self) { n in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(lengthName(n)).ffFont(.caption, .bold).foregroundStyle(T.muted)
                                EvenGrid(tileWidth: CGFloat(n) * RelatedTile.cell + RelatedTile.pad * 2, spacing: 6) {
                                    ForEach(groups[n] ?? [], id: \.self) { i in tile(i) }
                                }
                            }
                        }
                    }
                    .id(filter)
                    .transition(.opacity)
                    if list.count > shown {
                        Button(tr("顯示更多（\(min(40, list.count - shown))／\(list.count)）")) {
                            withAnimation(.snappy) { shown += 40 }
                        }.tip("顯示更多（{0}／{1}）")
                        .softButton()
                    }
                    HelpNote(tr("短的詞在前，一樣長的常用的在前。藍色 = 認識，黃色 = 熟悉，橘色 = 不熟，白色 = 還沒看過；這個詞在裡面的字有底色。點一個詞看它的解釋。"))
                        .ffFont(.caption2).foregroundStyle(T.muted)
                }
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.45)))
        .onChange(of: of) { _, _ in filter = 0; shown = 40 }
    }

    private func lengthName(_ n: Int) -> String {
        switch n {
        case 2: return trs("兩個字")
        case 3: return trs("三個字")
        case 4: return trs("四個字")
        default: return tr("\(n) 個字")
        }
    }

    private func dot(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t).ffFont(.caption).foregroundStyle(T.muted)
        }
    }
}

/// a word's tile: a square per character, its reading over it, the entry's word in it on a soft band
struct RelatedTileFace: View {
    let chars: [String]
    let readings: [AttributedString?]
    let marked: Set<Int>
    /// WordMark
    let status: Int
    var body: some View {
        let ink = T.progressInk(status) ?? T.glyph
        FlowLayout(spacing: 0, lineSpacing: 0) {
            ForEach(chars.indices, id: \.self) { x in
                VStack(spacing: 0) {
                    Group {
                        if let r = readings[x] {
                            Text(r).latFont(11).lineLimit(1).minimumScaleFactor(0.6)
                        } else { Text(" ").latFont(11) }
                    }
                    .foregroundStyle(T.readingInk.opacity(0.9))
                    .frame(height: 15)
                    Text(chars[x]).font(.system(size: 22, weight: .medium)).foregroundStyle(ink)
                        .frame(height: 27)
                }
                .frame(width: RelatedTile.cell, height: RelatedTile.cell)
                .background(RoundedRectangle(cornerRadius: 7).fill(marked.contains(x) ? T.btn.opacity(0.35) : .clear))
            }
        }
        .padding(RelatedTile.pad)
        .background(RoundedRectangle(cornerRadius: 11).fill(T.fn.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(WordMark.knows(status) ? ink.opacity(0.5) : T.fnEdge.opacity(0.6), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 11))
    }
}

enum RelatedTile {
    static let cell: CGFloat = 46
    static let pad: CGFloat = 3
}

/// tiles all as wide, in even columns: as many as fit the width, spread to fill it (a tile wider than the row: as
/// wide as the row, wrapping inside)
struct EvenGrid: Layout {
    let tileWidth: CGFloat
    var spacing: CGFloat = 6

    private func columns(_ w: CGFloat) -> Int { max(1, Int((w + spacing) / (tileWidth + spacing))) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? tileWidth
        let cols = columns(w)
        let tw = min(tileWidth, w)
        var y: CGFloat = 0, row: CGFloat = 0
        for (n, s) in subviews.enumerated() {
            if n > 0 && n % cols == 0 { y += row + spacing; row = 0 }
            row = max(row, s.sizeThatFits(ProposedViewSize(width: tw, height: nil)).height)
        }
        return CGSize(width: w, height: subviews.isEmpty ? 0 : y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = bounds.width
        let cols = columns(w)
        let tw = min(tileWidth, w)
        // (the room left over shared out between the columns, so the grid fills the row evenly)
        let gap = cols > 1 ? min(spacing * 3, (w - CGFloat(cols) * tw) / CGFloat(cols - 1)) : 0
        var y = bounds.minY, row: CGFloat = 0
        for (n, s) in subviews.enumerated() {
            if n > 0 && n % cols == 0 { y += row + spacing; row = 0 }
            let c = n % cols
            let sz = s.sizeThatFits(ProposedViewSize(width: tw, height: nil))
            s.place(at: CGPoint(x: bounds.minX + CGFloat(c) * (tw + gap), y: y), proposal: ProposedViewSize(width: tw, height: sz.height))
            row = max(row, sz.height)
        }
    }
}
