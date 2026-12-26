package com.unoki99.fangfang.engine

import kotlin.math.ln

/**
 * 華語 split into words, the same way as the iPhone app (ZhSegment.swift) and the Safari / Firefox add-on (zhseg.js):
 * the words most likely together, each costing by how common it is (its place in the dictionary, 0 the most common),
 * so 是正確的 is 是 正確 的, not 是正 確 的 (是正 is a rare, old word). Numbers stay together (一三一, 三分之一), a word
 * written with a variant character is found (台灣 → 臺灣), and a run of loose "sound" characters is one foreign name
 * (歐巴馬, 莎士比亞). Measured on 華語 text split by hand: see apple/tools/zh_segment.md.
 */
object ZhSegment {
    /** a piece: [start, end) of the characters; kind WORD (form: as written, or with the variant), NUM, NAME, OTHER */
    enum class Kind { WORD, NUM, NAME, OTHER }
    class Token(val start: Int, val end: Int, val kind: Kind, val form: String?)

    // a variant character, and how the dictionary writes it (only where that finds real words more than it misleads)
    private const val VAR_PAIRS = "台臺份分沈沉佈布佔占裏裡週周舖鋪樑梁砲炮祇只嚐嘗曬晒畫劃勳勛癡痴饑飢歎嘆鉅巨勾鉤盪蕩閑閒僱雇粘黏箇個歛斂游遊拚拼藉借燄焰喫吃砂沙伕夫鍊鏈呆待醣糖搥捶唸念鎌鐮"
    // how much a character is used for writing foreign sounds rather than in words (learned from CC-CEDICT's
    // transliterated names against ordinary text): "score:characters"
    private const val SOUND = "4.6:婭珞 4.4:賚 4.3:喀帕 4.2:忒斡腓茱 4.0:涅茲 3.9:迪 3.8:俾厄塔奎尼斯爾瑪瓦赫迦 3.7:亞曼洛狄盎盧薩陝霍 3.6:圭埃姆弗戈托拉汀諾 3.5:亨伯勒坎坦敖斐桑潘穆莎阿韋 3.4:伊噶孜巴庇撒納肋萊蒂錫 3.3:凱呂瑟緬耶茨鄂魯 3.2:克堡娜滬芭蘭貝賈邁 3.1:奧妮德摩朗杜琳莉鮑 3.0:勃卡島森沃罕羅菲 2.9:丹佩烏里 2.8:丁吉旺欽泰特珊紐艾達遜雅頓馬 2.7:倫喇塞孟布廷徽敦沁波祿芬蒲邦 2.6:威昆柏漠灶莫蘇蜀麥 2.5:俄傑努捷昂杭瓊甸疆米維 2.4:佐利奈寺庫扎林柯梅浦蒙雷 2.3:哈墨奴宋慕旗普柴禪翰隆魏黎龐 2.2:夫屯干格沙河猶翁贊辛 2.1:印古堪契岡彼朱汗瑞瓜福索臘麗 2.0:博卜哥嘉川彌族津浩狐盆芝茅西賓 1.9:乃察歐氏漢甘荷貢 1.8:伐佛凡哲廉恩戴松蓮錦 1.7:丘匹唐喬士安密寧耳蓋賴陶默 1.6:列加坡夏尚徹木班脈齊 1.5:君圖培奉康拿根棉登語谷郎 1.4:偉帖昌榮洪溫田盟葉赤騰 1.3:仁基富尤希席惠拜海烈縣肯豪陵 1.2:京依奇揚旦李梁派申皮群胡舒龍 1.1:南宗市查省科莊震額 1.0:勞土孔孫山愛朝港滿灣珠盛竹美藏賽鐵 0.9:北屏州慶比江若華 0.8:什底搜洞湖聖 0.7:內園帝提約路門黑 0.6:台右呼固城季左智義臺費釋雄黨 0.5:區半史毛法王畢立絲脫靈青 0.4:切多支施獎秋菜 0.3:令地寶座文易東留良英衛農那飛 0.2:劇度廣樓毒治獨略謝 0.1:剛思日明曲病草萬連金香"
    private const val NUM = "〇零一二三四五六七八九十百千萬億兩廿卅幾"
    private const val C = 30.0
    private const val K = -2.0
    private const val LATE = 1.0
    private const val VP = 2.0
    private const val NUMCOST = 2.0
    private const val UNKNOWN = 6.0
    private const val MAXL = 12
    private const val RARE = 20000
    private const val NAME_AVG = 1.5

    private val variant: Map<Int, String> = HashMap<Int, String>().also { m ->
        val a = VAR_PAIRS.codePoints().toArray()
        var i = 0
        while (i + 1 < a.size) { m[a[i]] = String(Character.toChars(a[i + 1])); i += 2 }
    }
    private val sound: Map<String, Double> = HashMap<String, Double>().also { m ->
        for (part in SOUND.split(" ")) {
            val k = part.indexOf(':')
            val v = part.substring(0, k).toDouble()
            part.substring(k + 1).codePoints().forEach { m[String(Character.toChars(it))] = v }
        }
    }
    private val nums: Set<String> = NUM.codePoints().toArray().map { String(Character.toChars(it)) }.toSet()

    fun isHan(ch: String): Boolean {
        if (ch.isEmpty()) return false
        val c = ch.codePointAt(0)
        return (c in 0x3400..0x4DBF) || (c in 0x4E00..0x9FFF) || (c in 0xF900..0xFAFF) || (c in 0x20000..0x3FFFF) || c == 0x3007
    }

    /** the word with its variant characters as the dictionary writes them, or null when it has none */
    fun varForm(w: String): String? {
        val sb = StringBuilder(); var any = false
        var i = 0
        while (i < w.length) {
            val cp = w.codePointAt(i)
            val s = variant[cp]
            if (s != null) { sb.append(s); any = true } else sb.appendCodePoint(cp)
            i += Character.charCount(cp)
        }
        return if (any) sb.toString() else null
    }

    private class Found(val rank: Int, val form: String, val viaVariant: Boolean)

    /**
     * chars: the text's characters (one string each). rank(w): where the word is in the dictionary (0 the most
     * common), or null when it isn't a word. nc: how many words are common (past it, the rare ones); n: how many words.
     */
    fun split(chars: List<String>, rank: (String) -> Int?, nc: Int, n: Int): List<Token> {
        val len = chars.size
        val best = DoubleArray(len + 1) { Double.POSITIVE_INFINITY }
        val back = IntArray(len + 1)
        val kind = arrayOfNulls<Kind>(len + 1)
        val form = arrayOfNulls<String>(len + 1)
        best[0] = 0.0
        fun look(w: String): Found? {
            rank(w)?.let { return Found(it, w, false) }
            val v = varForm(w) ?: return null
            return rank(v)?.let { Found(it, v, true) }
        }
        fun set(e: Int, c: Double, i: Int, k: Kind, f: String?) {
            if (c < best[e]) { best[e] = c; back[e] = i; kind[e] = k; form[e] = f }
        }
        for (i in 0 until len) {
            val b = best[i]
            if (b == Double.POSITIVE_INFINITY) continue
            if (!isHan(chars[i])) { set(i + 1, b, i, Kind.OTHER, null); continue }
            var found = false
            val w = StringBuilder()
            var l = 1
            while (l <= MAXL && i + l <= len) {
                val ch = chars[i + l - 1]
                if (!isHan(ch)) break
                w.append(ch)
                val f = look(w.toString())
                if (f != null) {
                    found = true
                    var c = ln(f.rank + C) + K
                    if (f.rank >= nc) c += LATE
                    if (f.viaVariant) c += VP
                    set(i + l, b + c, i, Kind.WORD, f.form)
                }
                l++
            }
            // a number: two or more numeral characters together (and 三分之一)
            if (chars[i] in nums) {
                var j = i
                while (j < len && chars[j] in nums) j++
                for (e in i + 2..j) set(e, b + NUMCOST, i, Kind.NUM, null)
                if (j + 2 < len && chars[j] == "分" && chars[j + 1] == "之" && chars[j + 2] in nums) {
                    var k = j + 2
                    while (k < len && chars[k] in nums) k++
                    set(k, b + NUMCOST, i, Kind.NUM, null)
                }
            }
            if (!found) set(i + 1, b + ln(n + C) + K + UNKNOWN, i, Kind.OTHER, null)
        }
        val toks = ArrayList<Token>()
        var j = len
        while (j > 0) { val i = back[j]; toks.add(Token(i, j, kind[j]!!, form[j])); j = i }
        toks.reverse()
        // foreign names: runs of loose pieces (one character, or a rare word) all of "sound" characters
        fun loose(t: Token): Boolean {
            if (t.kind == Kind.NUM) return false
            for (k in t.start until t.end) if (!isHan(chars[k]) || !sound.containsKey(chars[k])) return false
            if (t.end - t.start == 1) return true
            if (t.kind != Kind.WORD) return false
            val f = look(t.form!!) ?: return false
            return f.rank >= RARE
        }
        val out = ArrayList<Token>()
        var i = 0
        while (i < toks.size) {
            var e = i
            while (e < toks.size && loose(toks[e])) e++
            if (e - i >= 2) {
                val s = toks[i].start; val end = toks[e - 1].end
                var sum = 0.0
                for (k in s until end) sum += sound[chars[k]]!!
                if (sum / (end - s) >= NAME_AVG) { out.add(Token(s, end, Kind.NAME, null)); i = e; continue }
            }
            out.add(toks[i]); i++
        }
        return out
    }
}
