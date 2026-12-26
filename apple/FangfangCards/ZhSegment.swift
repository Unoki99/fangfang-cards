import Foundation

/// 華語 split into words, the same way as the add-on (zhseg.js) and Android / Windows (ZhSegment.kt): the words most
/// likely together, each costing by how common it is (its place in the dictionary, 0 the most common), so 是正確的 is
/// 是 正確 的, not 是正 確 的 (是正 is a rare, old word). Numbers stay together (一三一, 三分之一), a word written with a
/// variant character is found (台灣 → 臺灣), and a run of loose "sound" characters is one foreign name (歐巴馬,
/// 莎士比亞). Measured on 華語 text split by hand: see apple/tools/zh_segment.md.
enum ZhSegment {
    enum Kind { case word, num, name, other }
    /// a piece: [start, end) of the characters; form: the word as the dictionary has it (as written, or with the variant)
    struct Token { let start: Int; let end: Int; let kind: Kind; let form: String? }

    // a variant character, and how the dictionary writes it (only where that finds real words more than it misleads)
    private static let varPairs = "台臺份分沈沉佈布佔占裏裡週周舖鋪樑梁砲炮祇只嚐嘗曬晒畫劃勳勛癡痴饑飢歎嘆鉅巨勾鉤盪蕩閑閒僱雇粘黏箇個歛斂游遊拚拼藉借燄焰喫吃砂沙伕夫鍊鏈呆待醣糖搥捶唸念鎌鐮"
    // how much a character is used for writing foreign sounds rather than in words (learned from CC-CEDICT's
    // transliterated names against ordinary text): "score:characters"
    private static let soundTable = "4.6:婭珞 4.4:賚 4.3:喀帕 4.2:忒斡腓茱 4.0:涅茲 3.9:迪 3.8:俾厄塔奎尼斯爾瑪瓦赫迦 3.7:亞曼洛狄盎盧薩陝霍 3.6:圭埃姆弗戈托拉汀諾 3.5:亨伯勒坎坦敖斐桑潘穆莎阿韋 3.4:伊噶孜巴庇撒納肋萊蒂錫 3.3:凱呂瑟緬耶茨鄂魯 3.2:克堡娜滬芭蘭貝賈邁 3.1:奧妮德摩朗杜琳莉鮑 3.0:勃卡島森沃罕羅菲 2.9:丹佩烏里 2.8:丁吉旺欽泰特珊紐艾達遜雅頓馬 2.7:倫喇塞孟布廷徽敦沁波祿芬蒲邦 2.6:威昆柏漠灶莫蘇蜀麥 2.5:俄傑努捷昂杭瓊甸疆米維 2.4:佐利奈寺庫扎林柯梅浦蒙雷 2.3:哈墨奴宋慕旗普柴禪翰隆魏黎龐 2.2:夫屯干格沙河猶翁贊辛 2.1:印古堪契岡彼朱汗瑞瓜福索臘麗 2.0:博卜哥嘉川彌族津浩狐盆芝茅西賓 1.9:乃察歐氏漢甘荷貢 1.8:伐佛凡哲廉恩戴松蓮錦 1.7:丘匹唐喬士安密寧耳蓋賴陶默 1.6:列加坡夏尚徹木班脈齊 1.5:君圖培奉康拿根棉登語谷郎 1.4:偉帖昌榮洪溫田盟葉赤騰 1.3:仁基富尤希席惠拜海烈縣肯豪陵 1.2:京依奇揚旦李梁派申皮群胡舒龍 1.1:南宗市查省科莊震額 1.0:勞土孔孫山愛朝港滿灣珠盛竹美藏賽鐵 0.9:北屏州慶比江若華 0.8:什底搜洞湖聖 0.7:內園帝提約路門黑 0.6:台右呼固城季左智義臺費釋雄黨 0.5:區半史毛法王畢立絲脫靈青 0.4:切多支施獎秋菜 0.3:令地寶座文易東留良英衛農那飛 0.2:劇度廣樓毒治獨略謝 0.1:剛思日明曲病草萬連金香"
    private static let numChars = "〇零一二三四五六七八九十百千萬億兩廿卅幾"
    private static let C = 30.0, K = -2.0, LATE = 1.0, VP = 2.0, NUMCOST = 2.0, UNKNOWN = 6.0
    private static let MAXL = 12, RARE = 20000, NAME_AVG = 1.5

    private static let variant: [String: String] = {
        var m: [String: String] = [:]
        let a = varPairs.unicodeScalars.map { String($0) }
        var i = 0
        while i + 1 < a.count { m[a[i]] = a[i + 1]; i += 2 }
        return m
    }()
    private static let sound: [String: Double] = {
        var m: [String: Double] = [:]
        for part in soundTable.split(separator: " ") {
            guard let k = part.firstIndex(of: ":"), let v = Double(part[part.startIndex..<k]) else { continue }
            for u in part[part.index(after: k)...].unicodeScalars { m[String(u)] = v }
        }
        return m
    }()
    private static let nums: Set<String> = Set(numChars.unicodeScalars.map { String($0) })

    static func isHan(_ ch: String) -> Bool {
        guard let c = ch.unicodeScalars.first?.value else { return false }
        return (0x3400...0x4DBF).contains(c) || (0x4E00...0x9FFF).contains(c) || (0xF900...0xFAFF).contains(c)
            || (0x20000...0x3FFFF).contains(c) || c == 0x3007
    }

    /// the word with its variant characters as the dictionary writes them, or nil when it has none
    static func varForm(_ w: String) -> String? {
        var out = "", any = false
        for u in w.unicodeScalars {
            if let s = variant[String(u)] { out += s; any = true } else { out.unicodeScalars.append(u) }
        }
        return any ? out : nil
    }

    /// chars: the text's characters (one string each, by unicode scalar). rank(w): where the word is in the
    /// dictionary (0 the most common), or nil when it isn't a word. nc: how many words are common (past it, the rare
    /// ones); n: how many words.
    static func split(_ chars: [String], rank: @escaping (String) -> Int?, nc: Int, n: Int) -> [Token] {
        let len = chars.count
        var best = [Double](repeating: .infinity, count: len + 1)
        var back = [Int](repeating: 0, count: len + 1)
        var kind = [Kind](repeating: .other, count: len + 1)
        var form = [String?](repeating: nil, count: len + 1)
        best[0] = 0
        func look(_ w: String) -> (rank: Int, form: String, viaVariant: Bool)? {
            if let r = rank(w) { return (r, w, false) }
            guard let v = varForm(w), let r = rank(v) else { return nil }
            return (r, v, true)
        }
        func put(_ e: Int, _ c: Double, _ i: Int, _ k: Kind, _ f: String?) {
            if c < best[e] { best[e] = c; back[e] = i; kind[e] = k; form[e] = f }
        }
        for i in 0..<len {
            let b = best[i]
            if b == .infinity { continue }
            if !isHan(chars[i]) { put(i + 1, b, i, .other, nil); continue }
            var found = false
            var w = ""
            var l = 1
            while l <= MAXL && i + l <= len {
                let ch = chars[i + l - 1]
                if !isHan(ch) { break }
                w += ch
                if let f = look(w) {
                    found = true
                    var c = log(Double(f.rank) + C) + K
                    if f.rank >= nc { c += LATE }
                    if f.viaVariant { c += VP }
                    put(i + l, b + c, i, .word, f.form)
                }
                l += 1
            }
            // a number: two or more numeral characters together (and 三分之一)
            if nums.contains(chars[i]) {
                var j = i
                while j < len && nums.contains(chars[j]) { j += 1 }
                if j >= i + 2 { for e in (i + 2)...j { put(e, b + NUMCOST, i, .num, nil) } }
                if j + 2 < len && chars[j] == "分" && chars[j + 1] == "之" && nums.contains(chars[j + 2]) {
                    var k = j + 2
                    while k < len && nums.contains(chars[k]) { k += 1 }
                    put(k, b + NUMCOST, i, .num, nil)
                }
            }
            if !found { put(i + 1, b + log(Double(n) + C) + K + UNKNOWN, i, .other, nil) }
        }
        var toks: [Token] = []
        var j = len
        while j > 0 { let i = back[j]; toks.append(Token(start: i, end: j, kind: kind[j], form: form[j])); j = i }
        toks.reverse()
        // foreign names: runs of loose pieces (one character, or a rare word) all of "sound" characters
        func loose(_ t: Token) -> Bool {
            if t.kind == .num { return false }
            for k in t.start..<t.end where !isHan(chars[k]) || sound[chars[k]] == nil { return false }
            if t.end - t.start == 1 { return true }
            guard t.kind == .word, let fm = t.form, let f = look(fm) else { return false }
            return f.rank >= RARE
        }
        var out: [Token] = []
        var i = 0
        while i < toks.count {
            var e = i
            while e < toks.count && loose(toks[e]) { e += 1 }
            if e - i >= 2 {
                let s = toks[i].start, end = toks[e - 1].end
                var sum = 0.0
                for k in s..<end { sum += sound[chars[k]] ?? 0 }
                if sum / Double(end - s) >= NAME_AVG { out.append(Token(start: s, end: end, kind: .name, form: nil)); i = e; continue }
            }
            out.append(toks[i]); i += 1
        }
        return out
    }
}
