import SwiftUI

// MARK: - 結合鑲嵌: two words woven into one (生活 + 龍虎 → 生龍活虎), or one word with a character after each of its
// syllables (憑藉 + 心 + 筆 → 憑心藉筆)

enum Interleave {
    /// 1: ABAB, two words woven together; 2: ABAC, one word with a character after each of its syllables; 3: AABB,
    /// each character said twice (迂迂曲曲: 迂曲, or its two characters when they aren't a word together); 4: ABB, a
    /// character and a doubled one after it (毛茸茸: 毛, 茸茸)
    struct Split: Hashable {
        let kind: Int
        let parts: [String]
        /// which part each of the characters belongs to
        var owners: [Int] {
            switch kind {
            case 1: [0, 1, 0, 1]
            case 2: [0, 1, 0, 2]
            case 4: [0, 1, 1]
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
    /// a list's title: 結合鑲嵌 (ABAB), 疊字 (AABB), 疊字 (ABB)
    static func title(_ kind: Int) -> String { kind == 4 ? tr("疊字 ABB") : kind == 3 ? tr("疊字 AABB") : tr("結合鑲嵌") }
    /// the lists of 依詞類列出, in order
    static let lists = [1, 3, 4]

    /// each part's colour (the first word's characters, the second's, the third's)
    static func ink(_ part: Int) -> Color { [T.greenInk, T.pinkInk, T.blueInk][min(part, 2)] }

    // the dictionary's ABAB, AABB and ABB expressions (kept: worked out once). Not ABAC: any four-character word whose 1st and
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
            for (i, e) in d.entries.enumerated() where (e.h.count == 4 || e.h.count == 3) && !seen.contains(e.h) {
                if e.h.count == 3 {
                    if AbbWords.fits(e.h), AbbWords.isAdjective(e.h, pos: e.pos, senses: e.senseTexts, en: e.en) {
                        seen.insert(e.h); out.append(ZhItem(i: i, s: AbbWords.split(e.h)))
                    }
                    continue
                }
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
            for w in d.raw.words where w.count == 2 && (w[0].count == 4 || w[0].count == 3) && !seen.contains(w[0]) {
                if w[0].count == 3 {
                    // (the few without a word class are other ways to say one that has it: 紅朱朱, 金爍爍)
                    let k = w[0] + "\t" + w[1], pos = d.raw.pos[k] ?? ""
                    if AbbWords.fits(w[0]), AbbWords.isAdjective(w[0], pos: pos.isEmpty ? [] : [pos], senses: ["形容"], en: nil) {
                        seen.insert(w[0]); out.append(TwItem(k: k, s: AbbWords.split(w[0])))
                    }
                    continue
                }
                if let s = split(w[0], isWord: { d.hanMap[$0] != nil }), s.kind != 2 { seen.insert(w[0]); out.append(TwItem(k: w[0] + "\t" + w[1], s: s)) }
            }
            return out
        }.value
        twKept[ObjectIdentifier(d)] = l
        return l
    }
}

// MARK: - 疊字 ABB: a word with a doubled character after it, that says how something is (毛茸茸 = 毛 + 茸茸)

/// which of a dictionary's ABB words are adjectives (毛茸茸, 冷冰冰; not 老太太, 打哈哈). The word class says so where the
/// dictionary has one (台語 nearly always, 客語 often); 華語 has it only for the words on the HSK / TOCFL lists and 粵語
/// never, so there it goes by how the meaning is written (形容…, …的樣子), and a few words are chosen by hand.
/// The same rules in Android's Interleave.kt.
enum AbbWords {
    static func fits(_ h: String) -> Bool {
        let u = Array(h.unicodeScalars)
        return u.count == 3 && u[1] == u[2] && u[0] != u[1] && u.allSatisfy { Zhuyin.isHan($0) }
    }
    static func split(_ h: String) -> Interleave.Split {
        let cs = Array(h)
        return Interleave.Split(kind: 4, parts: [String(cs[0]), String(cs[1...2])])
    }
    /// pos: its word classes; senses: its meanings; en: its English
    static func isAdjective(_ h: String, pos: [String], senses: @autoclosure () -> [String], en: String?) -> Bool {
        if h.hasPrefix("一") || never.contains(h) { return false }
        if !pos.isEmpty { return pos.contains { $0.contains("形容詞") || $0.contains("擬態詞") } }
        if always.contains(h) { return true }
        let all = senses()
        // (（英）…: an English meaning standing in for a missing one)
        let zh = all.filter { t in !t.hasPrefix("（英）") && t.unicodeScalars.contains { Zhuyin.isHan($0) } }
        if !zh.isEmpty {
            return zh.contains { t in
                if has(t, sound) { return false }
                return has(t, describes) || has(String(t.prefix { $0 != "。" && $0 != "；" }), degree)
            }
        }
        let e = en ?? all.first ?? ""
        return !e.isEmpty && !has(e, notDescribing)
    }
    private static func has(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    private static let describes = "形容|的樣子|的模樣|貌[。；，]|的感覺|的狀態"
    private static let degree = "很|非常|極[^限]|十分|的$"
    private static let sound = "擬聲|模擬|的聲音|聲響|之聲|吆喝聲"
    /// an English meaning that's a thing, a person, something done or a sound
    private static let notDescribing = #"^\W*(to |n[.:;)]|noun|v[.:;)]|verb|a little|an? (thick stack|group|blindfold)|sometimes|gradually|not only|at intervals)|\(onom|nickname|baby talk|kiddie|child's word|\(\d{4}|brand|actress|game|hide.and.seek|doll|mother|father|grand|wife|sister|brother|uncle|lady|man;|chimpanzee|gorilla|chihuahua|silkworm|concubine|hooligan|\bcake|play house|multiplication|framework|^baby|drizzle|cash|oops|what is|a little bit|galilee|waikiki|rococo|cartoon|county|sound|better watch|take a bath|good-for-nothing"#
    /// adjectives whose meaning isn't written in one of those ways
    private static let always: Set<String> = Set("""
        不鄧鄧 不騰騰 乾剝剝 亂鬆鬆 信仃仃 信的的 傻楞楞 厚疊疊 口慷慷 口輕輕 口震震 喘吁吁 喜衝衝 嘴勺勺 嘴喳喳 嘴喵喵 嘴廟廟 嘴𠴕𠴕
        坦蕩蕩 天晡晡 天暗暗 好恬恬 好端端 好點點 孤丁丁 孤伶伶 孤另另 孤調調 弱怯怯 心喐喐 心在在 心思思 心攘攘 心驚驚 念孜孜 急匆匆
        急攘攘 急旋旋 急穰穰 恃定定 恃架架 愁㤕㤕 愁勞勞 意孜孜 慢哼哼 慶烚烚 懵閉閉 戰索索 括剌剌 新束束 新簇簇 暈陀陀 氣丕丕 氣吁吁
        氣咻咻 氣絲絲 活喇喇 活脫脫 滑碌碌 漠楞楞 烏瀡瀡 爛膎膎 爽歪歪 牙屎屎 生煞煞 瘦擘擘 皮堅堅 皮韌韌 目䁅䁅 目橫橫 目眈眈 盲摸摸
        直瞪瞪 眼厲厲 眼啤啤 眼坦坦 眼愕愕 眼掘掘 眼橫橫 眼盯盯 眼直直 眼睜睜 矇査査 矇茶茶 硬生生 碧沉沉 碧澄澄 空落落 笑呵呵 笑哈哈
        笑嘻嘻 笑噳噳 笑弛弛 笑連連 糊突突 美甘甘 翠生生 聲失失 聲痷痷 背寒寒 背熊熊 膽在在 臭亨亨 花撲撲 苦哈哈 苦啾啾 草𢎙𢎙 蒙查查
        蔫呼呼 蕩悠悠 虎急急 赤巴巴 軟怯怯 軟趴趴 醉厭厭 醜剌剌 鐵錚錚 震揗揗 震騰騰 霧煞煞 青荷荷 面阻阻 響噹噹 頭磬磬 頭頕頕 鬧垓垓
        鬧荒荒 麻嗖嗖 黑油油
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
    /// not adjectives, whatever the meaning looks like
    private static let never: Set<String> = Set("""
        不剌剌 吼叱叱 呼噓噓 唿喇喇 喬寶寶 嘵叱叱 噗嚕嚕 噗碌碌 坐定定 夾娃娃 少奶奶 尾指指 愛誰誰 撲唐唐 撲簌簌 日晝晝 曲躬躬 柴哇哇
        柴娃娃 死翹翹 洋娃娃 激恬恬 畫圈圈 習大大 老太太 老爺爺 腹便便 趕迸迸 躡悄悄 轉磨磨 錢多多 阿某某 骨都都 魚肉肉
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
    /// 華語: old words, nearly all from plays and novels of the 元 and 明, listed after the ones in use now
    static let rare: Set<String> = Set("""
        㑳憋憋 七林林 不登登 不鄧鄧 不騰騰 乾剝剝 乾支支 亂岔岔 亂擾擾 亂攛攛 亂鬆鬆 亮灼灼 光了了 光塌塌 光撻撻 光朗朗 光油油 光綽綽
        光緻緻 光耀耀 冷丁丁 冷呵呵 冷噓噓 冷霜霜 凍剝剝 凍欽欽 勃騰騰 卒律律 另巍巍 呆登登 呆答答 呆緻緻 呆鄧鄧 喜恣恣 困騰騰 大盼盼
        大設設 媚姿姿 嫩綽綽 孤丁丁 孤另另 孤調調 寒慘慘 寒抖抖 實拍拍 寬綽綽 弱怯怯 心攘攘 忙劫劫 忙哈哈 念孜孜 怒烘烘 怔呵呵 急攘攘
        急旋旋 急波波 急煎煎 急穰穰 急簌簌 急颭颭 急鬆鬆 悄冥冥 悶厭厭 悶昏昏 悶沌沌 悶淹淹 悶騰騰 惡哏哏 惱巴巴 惱忿忿 愁戚戚 意孜孜
        意遲遲 慢哼哼 憋支支 懶設設 戰索索 括剌剌 撲登登 撲鄧鄧 撲騰騰 擻抖抖 文㑳㑳 明丟丟 明幌幌 明汪汪 昏慘慘 昏鄧鄧 暖溶溶 望巴巴
        格地地 格登登 楞柯柯 樂嘻嘻 死挺挺 氣丕丕 氣勃勃 氣囊囊 氣氳氳 氣狠狠 氣絲絲 氣騰騰 汗溶溶 油幌幌 油晃晃 活喇喇 浪淘淘 涎瞪瞪
        涎鄧鄧 涼森森 涼珊珊 淡濛濛 清耿耿 滑碌碌 滴屑屑 滴流流 漠楞楞 漫騰騰 火剌剌 火崩崩 火焰焰 火雜雜 焰騰騰 熱剌剌 獃磕磕 生剌剌
        生煞煞 疙顫顫 病厭厭 痛殺殺 瘦岩岩 瘦巖巖 瘦怯怯 瘦懨懨 瘦括括 癢如如 白了了 白泠泠 白漭漭 白蓬蓬 白鄧鄧 的溜溜 直桶桶 直蹶蹶
        眼愕愕 眼懸懸 眼瞪瞪 矻睜睜 破殺殺 破設設 碎紛紛 碧沉沉 磣可可 磣磕磕 穩拍拍 窄弓弓 窄鱉鱉 窮滴滴 立欽欽 笑咍咍 笑迷迷 篤簌簌
        篤速速 精晃晃 糊突突 紅冬冬 紅灼灼 美甘甘 翻滾滾 膩格格 花撲撲 苦啾啾 苦孜孜 荒冗冗 蕩悠悠 薄怯怯 薄溼溼 薄生生 虎彪彪 虎急急
        血瀝瀝 赤力力 赤巴巴 赤津津 赤資資 足律律 跳躥躥 軟怯怯 輕嬝嬝 辣豁豁 迷忽忽 退怯怯 邈冥冥 醉兀兀 醉厭厭 醜剌剌 長攙攙 雲莽莽
        青湛湛 青鴉鴉 靜巉巉 靜落落 靜蕩蕩 面團團 頂括括 骨岩岩 骨崖崖 骨溜溜 鬧垓垓 鬧荒荒 鬱沉沉 鬼促促 黃森森 黃甘甘 黑漫漫 黑鬒鬒
        齊臻臻
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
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
        let (w, s) = kind == 4 ? ("毛茸茸", AbbWords.split("毛茸茸"))
                               : kind == 3 ? ("迂迂曲曲", Interleave.Split(kind: 3, parts: ["迂曲"]))
                               : ("生龍活虎", Interleave.Split(kind: 1, parts: ["生活", "龍虎"]))
        HStack(spacing: 10) {
            InterleaveWord(word: w, split: s, size: 20)
            InterleaveParts(parts: s.parts, size: 14)
        }
        .padding(.vertical, 4)
    }
}

/// 結合鑲嵌 / 疊字 (華語, 客語, 粵語): the dictionary's four-character expressions made of words woven together (ABAB), or
/// with each character said twice (AABB); and the adjectives with a doubled character at the end (ABB)
struct ZhInterleavePage: View {
    let dict: ZhDict
    /// 1: 結合鑲嵌 (ABAB); 3: 疊字 (AABB); 4: 疊字 (ABB)
    let kind: Int
    @State private var all: [Interleave.ZhItem]? = nil
    @State private var query = ""

    private func rows(_ list: [Interleave.ZhItem]) -> some View {
        ForEach(list.prefix(1500), id: \.i) { x in
            NavigationLink(value: ZhKey(k: dict.entries[x.i].k)) {
                VStack(alignment: .leading, spacing: 4) {
                    ZhWordRow(dict: dict, entry: dict.entries[x.i])
                    InterleaveRowParts(s: x.s)
                }
            }
        }
    }

    var body: some View {
        let found = (all ?? []).filter { x in
            x.s.kind == kind && (query.isEmpty || dict.entries[x.i].h.contains(query) || x.s.parts.contains(query))
        }
        // (華語's 疊字 ABB: the old words after the ones in use now)
        let parted = kind == 4 && Lang.current == 1
        let list = parted ? found.filter { !AbbWords.rare.contains(dict.entries[$0.i].h) } : found
        let rare = parted ? found.filter { AbbWords.rare.contains(dict.entries[$0.i].h) } : []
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
                Section(tr("\(list.count) 個詞")) { rows(list) }
                    .listRowBackground(T.fn.opacity(0.7))
                if !rare.isEmpty {
                    Section(tr("少見的詞（\(rare.count)）")) { rows(rare) }
                        .listRowBackground(T.fn.opacity(0.7))
                }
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
    /// 1: 結合鑲嵌 (ABAB); 3: 疊字 (AABB); 4: 疊字 (ABB)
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
