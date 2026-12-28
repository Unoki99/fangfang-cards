package com.unoki99.fangfang.engine

import java.text.Normalizer

// The full 方方 dictionary (the same data as the website), for 轉換 and 詞典.
// A word is identified by its key "漢字\tcodes" (codes = the 通行 reading as syllable codes).

class CmpRow(val place: Int, val han: String, val codes: String)
class CmpEntry(val zh: String, val rows: List<CmpRow>)

/** how often each reading of a character appears in the example sentences, alone (u) and after (l) / before (r) another */
class CtxRaw(val u: Map<String, Int>, val l: Map<String, Int>, val r: Map<String, Int>)

class DefsRaw(val t: List<String>, val m: Map<String, Int>)

class DictRaw(
    val words: List<List<String>>,
    val syl: Map<String, List<String>>,
    val tl: Map<String, List<String>>,
    val pj: Map<String, String>,
    val defs: DefsRaw,
    val pos: Map<String, String>,
    val ex: Map<String, List<List<List<String>>>>,
    val reg: Map<String, String>,
    val own: List<String>,
    val au: Map<String, Int>,
    val gl: List<List<String>>,
    val freq: Map<String, Double>,
    val places: List<String>,
    val alt: Map<String, List<List<String>>>,
    val dia: Map<String, Map<String, String>>,
    val tok: Map<String, String>,
    val sub: List<String>,
    val typ: Map<String, Int>,
    val sy: Map<String, Map<String, List<String>>>,
    val an: Map<String, Map<String, List<String>>>,
    val variants: Map<String, List<String>>,
    val cmp: List<CmpEntry>,
    val names: Map<String, List<List<String>>>,
    val sur: Map<String, List<List<String>>>,
    val types: List<String>?,
    val cats: List<String>?,
    val cat: Map<String, List<Int>>?,
    val ctx: CtxRaw?,
    val dia2: Map<String, Map<String, List<String>>>?,
    val dex: Map<String, String>?,
    /** per meaning place readings: key -> meaning index -> place -> codes (足「非常」: 臺南 tsok) */
    val sdia: Map<String, Map<String, Map<String, String>>>? = null,
    /** 方言詞 (words only some places say, from 詞彙比較): key -> the places that say it */
    val loc: Map<String, List<Int>>? = null,
    /** 方言詞: key -> the usual words for its meaning (看「臭柿仔」、「柑仔蜜」) */
    val lstd: Map<String, List<String>>? = null,
) {
    companion object {
        fun parse(text: String): DictRaw {
            val j = JReader(text)
            var words: List<List<String>> = emptyList()
            var syl: Map<String, List<String>> = emptyMap()
            var tl: Map<String, List<String>> = emptyMap()
            var pj: Map<String, String> = emptyMap()
            var defs = DefsRaw(emptyList(), emptyMap())
            var pos: Map<String, String> = emptyMap()
            var ex: Map<String, List<List<List<String>>>> = emptyMap()
            var reg: Map<String, String> = emptyMap()
            var own: List<String> = emptyList()
            var au: Map<String, Int> = emptyMap()
            var gl: List<List<String>> = emptyList()
            var freq: Map<String, Double> = emptyMap()
            var places: List<String> = emptyList()
            var alt: Map<String, List<List<String>>> = emptyMap()
            var dia: Map<String, Map<String, String>> = emptyMap()
            var tok: Map<String, String> = emptyMap()
            var sub: List<String> = emptyList()
            var typ: Map<String, Int> = emptyMap()
            var sy: Map<String, Map<String, List<String>>> = emptyMap()
            var an: Map<String, Map<String, List<String>>> = emptyMap()
            var variants: Map<String, List<String>> = emptyMap()
            var cmp: List<CmpEntry> = emptyList()
            var names: Map<String, List<List<String>>> = emptyMap()
            var sur: Map<String, List<List<String>>> = emptyMap()
            var types: List<String>? = null
            var cats: List<String>? = null
            var cat: Map<String, List<Int>>? = null
            var ctx: CtxRaw? = null
            var dia2: Map<String, Map<String, List<String>>>? = null
            var dex: Map<String, String>? = null
            var sdia: Map<String, Map<String, Map<String, String>>>? = null
            var loc: Map<String, List<Int>>? = null
            var lstd: Map<String, List<String>>? = null
            j.obj { k ->
                when (k) {
                    "words" -> words = j.strList2()
                    "syl" -> syl = j.strListMap()
                    "tl" -> tl = j.strListMap()
                    "pj" -> pj = j.strMap()
                    "defs" -> {
                        var t: List<String> = emptyList(); var m: Map<String, Int> = emptyMap()
                        j.obj { kk -> when (kk) { "t" -> t = j.strList(); "m" -> m = j.intMap(); else -> j.skip() } }
                        defs = DefsRaw(t, m)
                    }
                    "pos" -> pos = j.strMap()
                    "ex" -> ex = j.map { j.list { j.list { j.strList() } } }
                    "reg" -> reg = j.strMap()
                    "own" -> own = j.strList()
                    "au" -> au = j.intMap()
                    "gl" -> gl = j.strList2()
                    "freq" -> freq = j.doubleMap()
                    "places" -> places = j.strList()
                    "alt" -> alt = j.map { j.strList2() }
                    "dia" -> dia = j.map { j.strMap() }
                    "tok" -> tok = j.strMap()
                    "sub" -> sub = j.strList()
                    "typ" -> typ = j.intMap()
                    "sy" -> sy = j.map { j.strListMap() }
                    "an" -> an = j.map { j.strListMap() }
                    "var" -> variants = j.strListMap()
                    "cmp" -> cmp = j.list {
                        j.beginArray()
                        j.hasNext(); val zh = j.nextString()
                        j.hasNext()
                        val rows = j.list {
                            j.beginArray()
                            j.hasNext(); val p = j.nextInt()
                            j.hasNext(); val h = j.nextString()
                            j.hasNext(); val c = j.nextString()
                            while (j.hasNext()) j.skip()
                            j.endArray()
                            CmpRow(p, h, c)
                        }
                        while (j.hasNext()) j.skip()
                        j.endArray()
                        CmpEntry(zh, rows)
                    }
                    "names" -> names = j.map { j.strList2() }
                    "sur" -> sur = j.map { j.strList2() }
                    "types" -> types = j.strList()
                    "cats" -> cats = j.strList()
                    "cat" -> cat = j.map { j.intList() }
                    "ctx" -> {
                        var u: Map<String, Int> = emptyMap(); var l: Map<String, Int> = emptyMap(); var r: Map<String, Int> = emptyMap()
                        j.obj { kk -> when (kk) { "u" -> u = j.intMap(); "l" -> l = j.intMap(); "r" -> r = j.intMap(); else -> j.skip() } }
                        ctx = CtxRaw(u, l, r)
                    }
                    "dia2" -> dia2 = j.map { j.strListMap() }
                    "dex" -> dex = j.strMap()
                    "sdia" -> sdia = j.map { j.map { j.strMap() } }
                    "loc" -> loc = j.map { j.intList() }
                    "lstd" -> lstd = j.strListMap()
                    else -> j.skip()
                }
            }
            return DictRaw(words, syl, tl, pj, defs, pos, ex, reg, own, au, gl, freq, places, alt, dia, tok, sub, typ,
                sy, an, variants, cmp, names, sur, types, cats, cat, ctx, dia2, dex, sdia, loc, lstd)
        }
    }
}

/** one meaning of a word, ready to show */
class DictSense(val n: Int, val pos: String, val text: String, val ex: List<List<String>>, val syn: List<String>, val ant: List<String>,
                /** a local word (方言詞): the usual words its meaning was taken from (看：某、牽手) */
                val see: List<String> = emptyList())

/** a reading choice for a word in the converter */
data class Opt(
    val han: String?,
    val codes: List<String>?,
    val parent: String? = null,   // the word's key, for alternative readings and variant characters
    val label: String? = null,    // 又 / 俗 / 合
    val tokens: String? = null,
)

class Gloss(val t: String, val ex: Boolean)

/** an example sentence that uses a word: [漢字, template, 華語, audio], and the entry it's listed under */
data class SentenceHit(val ex: List<String>, val entry: String, val word: String)

class VocabCandidate(val han: String, val codes: List<String>, var auto: Boolean)

class Localized(val han: String, val tpl: String, val swapped: Set<Int>, val words: Map<Int, String>)

/** a text piece: (text, mark) — mark 0 plain, 1 guessed, 2 a word the place says differently */
class Piece(val text: String, val mark: Int)

class Dict(val raw: DictRaw, private val prefs: KeyValue) {
    val baseKeys: Set<String> = raw.words.map { it[0] + "\t" + it[1] }.toHashSet()
    val own: Set<String> = raw.own.toHashSet()
    val subst: Set<String> = raw.sub.toHashSet()
    /** places where 台羅 o is always said ㄜ (臺南, 高雄) */
    val orPlaces: Set<Int> = raw.places.indices.filter { raw.places[it].startsWith("臺南") || raw.places[it].startsWith("高雄") }.toSet()
    val hanMap = HashMap<String, MutableList<String>>()       // 漢字 -> codes strings
    val codeMap = HashMap<String, MutableList<String>>()      // codes string -> 漢字
    val hanAlt = HashMap<String, MutableList<Opt>>()
    val altParent = HashMap<String, String>()
    var maxHan = 1; private set
    var maxSyl = 1; private set
    val zyRev = HashMap<String, MutableList<String>>()
    val zyRev0 = HashMap<String, MutableList<String>>()
    val latRev = HashMap<String, MutableList<String>>()
    val tlRev = HashMap<String, MutableList<String>>()
    val pojRev = HashMap<String, MutableList<String>>()
    var maxZy = 1; private set
    val plainRev = HashMap<String, MutableList<String>>()
    val gl = HashMap<String, List<Gloss>>()
    val termIndex = HashMap<String, MutableList<String>>()
    private val pairCount = HashMap<String, Int>()
    val catWords = HashMap<Int, MutableList<String>>()
    val catCounts: Map<Int, Int> get() = catWords.mapValues { it.value.size }
    /** a usual word -> the 方言詞 that point to it (臭柿仔 -> 柑仔得, 虎井蜜 …), in the dictionary's order */
    val localOf: Map<String, List<String>> by lazy {
        val m = LinkedHashMap<String, MutableList<String>>()
        // (the 輕聲 one of a pair first: 的 ê → 的 --ê)
        for (w in raw.words) if (w.size == 2 && w[1].contains("--")) {
            val k = w[0] + "\t" + w[1]; val plain = w[0] + "\t" + codesOf(k)
            if (baseKeys.contains(plain)) m.getOrPut(plain) { ArrayList() }.add(k)
        }
        val ls = raw.lstd
        if (ls != null) for (w in raw.words) if (w.size == 2) {
            val k = w[0] + "\t" + w[1]
            for (s in ls[k] ?: emptyList()) { val l = m.getOrPut(s) { ArrayList() }; if (!l.contains(k)) l.add(k) }
        }
        m
    }

    companion object {
        val taigiCommon: Set<String> = "阮咱恁怹伊我你佇欲咧予共佮毋袂會閣攏遮遐啥厝媠囝仔个的矣嘛猶抑煞較足誠真去來看講聽想做食飯人有無是佗遐爾按怎彼這".cps().toSet()

        private fun push(m: HashMap<String, MutableList<String>>, k: String, v: String) {
            val a = m[k]
            if (a != null) { if (!a.contains(v)) a.add(v) } else m[k] = mutableListOf(v)
        }

        fun nfc(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFC)
        fun nfd(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFD)

        /** a romanized syllable without tone: lower case, no marks, no tone number */
        fun plainKey(s: String): String {
            val t = ConvertEngine.pojOO(nfd(s.lowercase())).replace("ⁿ", "nn")
            val sb = StringBuilder()
            var i = 0
            while (i < t.length) {
                val cp = t.codePointAt(i)
                if (!(cp in 0x300..0x36F) && !(cp in '0'.code..'9'.code)) sb.appendCodePoint(cp)
                i += Character.charCount(cp)
            }
            return sb.toString()
        }

        private val ingRe = Regex("ing(?=\\d)")
        private val ikRe = Regex("ik(?=\\d)")
        fun tl2poj(s: String): String {
            var t = s
            if (t.startsWith("tsh")) t = "chh" + t.drop(3) else if (t.startsWith("ts")) t = "ch" + t.drop(2)
            t = t.replace("ua", "oa").replace("ue", "oe")
            t = ingRe.replaceFirst(t, "eng")
            t = ikRe.replaceFirst(t, "ek")
            return t
        }

        /** a key's syllables (the 輕聲 one of a pair, 的\t-- e5, without its "--") */
        fun codesOf(key: String): String {
            val i = key.indexOf('\t'); if (i < 0) return ""
            val s = key.substring(i + 1)
            return if (s.contains("--")) s.split(' ').filter { it.isNotEmpty() && it != "--" }.joinToString(" ") else s
        }
        fun hanOf(key: String): String { val i = key.indexOf('\t'); return if (i < 0) key else key.substring(0, i) }

        /** pairs where the 華語 meaning matches but the words don't mean the same in a sentence */
        val wrongPairs = setOf("無夠→較無一半", "穡頭→職業", "開講→畫虎𡳞", "烏白講→臭彈")
        /** words used in this many example sentences or more are never swapped */
        const val commonCutoff = 100

        private val bracketRe = Regex("[（(][^）)]*[）)]")
        /** a 各地講法 meaning's 華語 words: notes in brackets dropped, alternatives split */
        fun conceptTerms(zh: String): List<String> {
            val t = bracketRe.replace(zh, "")
            return t.split('、', '，', ',', ' ').filter { it.isNotEmpty() }
        }

        fun swapOffKey(han: String, place: Int) = "$place|$han"

        private val tplCodeRe = Regex("\\{\\^?([^}]*)\\}")
        private val tplSpanRe = Regex("\\{[^}]*\\}")

        /** the codes in a template (without ^) */
        fun tplCodes(tpl: String): List<String> = tplCodeRe.findAll(tpl).map { it.groupValues[1] }.toList()

        /** the template with syllables lower..<upper replaced by ＿＿ (for 例句填空) */
        fun blanked(tpl: String, lo: Int, hi: Int): String {
            val spans = tplSpanRe.findAll(tpl).map { it.range }.toList()
            if (lo < 0 || hi > spans.size || lo >= hi) return tpl
            return tpl.substring(0, spans[lo].first) + "＿＿" + tpl.substring(spans[hi - 1].last + 1)
        }

        /** words that look like 離合詞 but are normal verbs (picked by hand): their last syllable changes tone */
        val notVerbWithNoun: Set<String> = setOf(
            "不服\tpuD4 hoG8", "交流\tkU1 diu5", "代理\ttI7 di2", "佩服\tpue7 hoG8", "保領\tpø2 dNia2",
            "信任\tsiD3 ziB7", "修理\tsiu1 di2", "克服\tKiøG4 hoG8", "再會\tcI3 hue7", "包領\tpU1 dNia2",
            "委任\tui2 ziB7", "安眠\taD1 biD5", "對指\ttui3 ci2", "對相\ttui3 sioG3", "對頭誤\ttui3 TU5 go7",
            "徛黃\tKia7 G5", "必叉\tpiD4 Ce1", "拑牢牢\tKNi5 tiU5 tiU5", "指教\tci2 kU3", "掩崁\taB1 KaB3",
            "掰會\tpue2 hue7", "搬運\tpNua1 uD7", "撙節\tcuD2 caD4", "擔任\ttaB1 ziB7", "支理\tci1 di2",
            "敗露\tpI7 do7", "整理\tciøG2 di2", "料理\tdiU7 di2", "明品\tbiøG5 PiD2", "暗崁\taB3 KaB3",
            "暴露\tpoG8 do7", "檢點\tkiaB2 tiaB2", "毋知影\tB7 cI1 Nia2", "發表\thuaD4 piU2", "相干\tsioG1 kaD1",
            "相會\tsioG1 hue7", "知影\tcI1 Nia2", "管理\tkuaD2 di2", "纘袂牢\tcaD3 be7 tiU5", "處理\tCu2 di2",
            "請教\tCiøG2 kU3", "貓貓相\tdNiU1 dNiU1 sioG3", "負擔\thu7 taB1", "辦理\tpaD7 di2", "違背\tui5 pue7",
            "金金相\tkiB1 kiB1 sioG3", "體會\tTe2 hue7",
        )

        /** the word classes in the dictionary, plus 離合詞 (verbs that end in a noun: 洗身軀, 食飯) */
        val wordClasses = listOf("名詞", "動詞", "離合詞", "形容詞", "副詞", "量詞", "時間詞", "代詞", "數詞", "方位詞",
            "介詞", "連詞", "助詞", "疑問詞", "嘆詞", "擬聲詞", "擬態詞", "熟語")
    }

    init {
        // syllables for input
        for ((c, v) in raw.syl) {
            val z = v[0]; val l = v[1]
            push(zyRev, z, c)
            maxZy = maxOf(maxZy, z.codePointCount(0, z.length))
            if (c.contains("ø")) push(zyRev, z.replace("ㄜ", "ㄛ"), c)
            if (z.endsWith("ˉ")) push(zyRev0, z.dropLast(1), c)
            push(latRev, nfc(l).lowercase(), c)
        }
        for ((c, v) in raw.tl) {
            if (v.size <= 1) continue
            push(tlRev, v[1], c)
            // (the nasal oo as 台羅 writes it, onn; oonn still found)
            tlStandard(v[1]).let { if (it != v[1]) push(tlRev, it, c) }
            push(pojRev, tl2poj(v[1]), c)
            push(plainRev, plainKey(v[1]), c)
            push(plainRev, plainKey(tl2poj(v[1])), c)
        }
        for ((c, v) in raw.syl) push(plainRev, plainKey(v[1]), c)
        // words
        val light = ArrayList<Pair<String, String>>()
        for (w in raw.words) {
            if (w.size != 2) continue
            val h = w[0]; val c = w[1]
            // (the 輕聲 one of a pair, 的\t-- e5: a choice of the other one, below)
            if (c.contains("--")) { light.add(h to c); continue }
            push(hanMap, h, c); push(codeMap, c, h)
            maxHan = maxOf(maxHan, h.cpCount)
            maxSyl = maxOf(maxSyl, c.split(' ').size)
        }
        // the 輕聲 one of a pair (的 --ê, beside 的 ê): another choice for the same characters and syllables (轉換)
        for ((h, c) in light) {
            val k = h + "\t" + c; val clean = codesOf(k); val plain = h + "\t" + clean
            if (hanMap[h]?.contains(clean) == true) {
                hanAlt.getOrPut(h) { ArrayList() }.add(Opt(h, clean.split(' '), k, "輕聲", raw.tok[k]))
            } else {
                push(hanMap, h, clean); push(codeMap, clean, h)
                altParent[plain] = k
            }
            maxHan = maxOf(maxHan, h.cpCount)
        }
        maxHan = minOf(maxHan, 12)
        for (w in raw.words) {
            if (w.size != 2) continue
            val hs = w[0].cps(); val cs = w[1].split(' ')
            if (hs.size != cs.size) continue
            for (k in hs.indices) { val key = hs[k] + "|" + cs[k]; pairCount[key] = (pairCount[key] ?: 0) + 1 }
        }
        for ((c, list) in codeMap) {
            val sorted = list.sortedByDescending { score(it, c) }
            list.clear(); list.addAll(sorted)
        }
        val rank = mapOf("白" to 0, "俗" to 1, "" to 2, "文" to 3)
        for ((h, list) in hanMap) {
            if (h.cpCount == 1 && list.size > 1) {
                val sorted = list.sortedBy { rank[raw.reg[h + "\t" + it] ?: ""] ?: 2 }
                list.clear(); list.addAll(sorted)
            }
        }
        // other readings and dialect readings: typing them finds the word too
        for (w in raw.words) {
            if (w.size != 2) continue
            val h = w[0]; val c = w[1]; val k = h + "\t" + c
            val extra = ArrayList<Opt>()
            for (a in raw.alt[k] ?: emptyList()) {
                if (a.isEmpty()) continue
                extra.add(Opt(h, a[0].split(' '), k, if (a.size > 1 && a[1].isNotEmpty()) a[1] else "又", if (a.size > 2) a[2] else null))
            }
            for ((_, dc) in raw.dia[k] ?: emptyMap()) {
                if (dc == c) continue
                altParent[h + "\t" + dc] = k
                push(codeMap, dc, h)
            }
            for (o in extra) {
                val cs = o.codes!!.joinToString(" ")
                if (cs == c) continue
                altParent[h + "\t" + cs] = k
                push(codeMap, cs, h)
                maxSyl = maxOf(maxSyl, o.codes.size)
                hanAlt.getOrPut(h) { ArrayList() }.add(o)
            }
        }
        // variant characters (異用字)
        for ((v, keys) in raw.variants) {
            if (hanMap[v] != null) continue
            for (k in keys) {
                val tab = k.indexOf('\t'); if (tab < 0) continue
                val c = codesOf(k)
                push(hanMap, v, c)
                altParent[v + "\t" + c] = k
                maxHan = maxOf(maxHan, v.cpCount)
            }
        }
        for ((k, cs) in raw.cat ?: emptyMap()) for (c in cs) catWords.getOrPut(c) { ArrayList() }.add(k)
        // 華語 glossary
        for (e in raw.gl) {
            if (e.size != 2) continue
            val arr = e[1].split('|').map { s -> if (s.startsWith("~")) Gloss(s.drop(1), true) else Gloss(s, false) }
            gl[e[0]] = arr
            for (x in arr) push(termIndex, x.t, e[0])
        }
    }

    fun charScore(ch: String, c: String): Double =
        Math.log(1.0 + (pairCount["$ch|$c"] ?: 0)) + 0.45 * (raw.freq[ch] ?: 0.0) + (if (taigiCommon.contains(ch)) 6.0 else 0.0)

    fun score(h: String, c: String): Double {
        val hs = h.cps(); val cs = c.split(' ')
        if (hs.size != cs.size || hs.isEmpty()) return 0.0
        var s = 0.0
        for (i in hs.indices) s += charScore(hs[i], cs[i])
        return s / hs.size
    }

    // MARK: 自訂 (your own words)

    var userKeys: Set<String> = emptySet(); private set
    fun isUser(key: String) = userKeys.contains(key)

    /** your own words' meanings and example sentences (自訂: key -> [meaning, example]) */
    @Volatile var userInfo: Map<String, List<String>> = emptyMap()

    @Synchronized
    fun setUserWords(keys: Set<String>) {
        val wanted = keys.filter { !baseKeys.contains(it) && altParent[it] == null && it.contains('\t') }.toSet()
        if (wanted == userKeys) return
        for (k in userKeys - wanted) {
            val h = hanOf(k); val c = codesOf(k)
            hanMap[h]?.remove(c); if (hanMap[h]?.isEmpty() == true) hanMap.remove(h)
            codeMap[c]?.remove(h); if (codeMap[c]?.isEmpty() == true) codeMap.remove(c)
        }
        for (k in wanted - userKeys) {
            val h = hanOf(k); val c = codesOf(k)
            if (hanMap[h]?.contains(c) != true) hanMap.getOrPut(h) { ArrayList() }.add(c)
            if (codeMap[c]?.contains(h) != true) codeMap.getOrPut(c) { ArrayList() }.add(h)
            maxHan = maxOf(maxHan, minOf(h.cpCount, 12))
            maxSyl = maxOf(maxSyl, c.split(' ').size)
        }
        userKeys = wanted
    }

    // MARK: keys

    fun keyOf(o: Opt): String? {
        val h = o.han ?: return null
        val codes = o.codes ?: return null
        if (o.parent != null) return o.parent
        val k = h + "\t" + codes.joinToString(" ")
        return if (baseKeys.contains(k)) k else (altParent[k] ?: k)
    }

    // MARK: rendering (same rules as fangcore.js)

    /** 台羅: the nasal oo is written onn (hōnn, not hōonn): a nasal o is always the open one */
    private fun tlStandard(s: String): String {
        if (!s.contains("nn")) return s
        val d = java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD)
        val r = TL_OONN.replace(d) { m -> m.groupValues[1] + m.groupValues[2] }
        return if (r == d) s else java.text.Normalizer.normalize(r, java.text.Normalizer.Form.NFC)
    }

    /** sys: 0 皓羅, 1 台羅, 2 白話字, 3 方音; place: -1 = 通行 */
    fun syl(c: String, sys: Int, place: Int): String {
        val s = raw.syl[c] ?: return c
        return when (sys) {
            3 -> EngineSettings.hongimSyllable(if (place >= 0 && c.contains("ø") && !orPlaces.contains(place)) s[0].replace("ㄜ", "ㄛ") else s[0])
            1 -> raw.tl[c]?.firstOrNull()?.let { tlStandard(it) } ?: s[1]
            2 -> raw.pj[c] ?: s[1]
            else -> s[1]
        }
    }
    fun isCode(t: String) = raw.syl.containsKey(t)

    fun codesFor(key: String, place: Int): String {
        // (新竹, which says some 字 with -ir and -i both: the -ir one first, the -i one 也講)
        irForms(key, place)?.let { return it.first }
        // (your own word: each 字 as the place says it, the same rules as the dictionary's words put together from
        // their 字 (轉換); before, it kept the 通行 reading everywhere)
        if (place >= 0 && isUser(key)) composedCodes(key, place)?.let { return it }
        return statedCodes(key, place)
    }

    /** how many syllables a word has (its 輕聲 mark not counted) */
    fun sylCount(key: String): Int = codesOf(key).split(' ').filter { it.isNotEmpty() }.size

    /** 轉換, one 字 at a time: a word whose 字 and syllables pair up one to one (and more than one of them) */
    fun canSplit(key: String): Boolean {
        val n = sylCount(key)
        return n > 1 && hanOf(key).codePointCount(0, hanOf(key).length) == n
    }

    /** a word the dictionary has no place readings for (轉換 put it together from its 字): each 字 as the place
     *  says it; null when the dictionary has the word's own */
    fun composedCodes(key: String, place: Int): String? {
        if (place < 0 || raw.dia[key] != null || !canSplit(key)) return null
        return (0 until sylCount(key)).joinToString(" ") { sylAt(key, it, place).code }
    }

    /** syllable j of a word as place says it, and whether that's a guess. The word's own place readings when the
     *  dictionary has them; else that 字's own (charKey: the 字's entry it came from) */
    fun sylAt(key: String, j: Int, place: Int): SylAt {
        val base = codesOf(key).split(' ').filter { it.isNotEmpty() }
        if (j !in base.indices) return SylAt("", false, null)
        if (place < 0) return SylAt(base[j], false, null)
        if (raw.dia[key] != null) {
            val c = codesFor(key, place).split(' ').filter { it.isNotEmpty() }
            return if (c.size == base.size) SylAt(c[j], guessedSyllables(key, place).contains(j), null) else SylAt(base[j], false, null)
        }
        val h = hanOf(key)
        val han = ArrayList<String>()
        var i = 0
        while (i < h.length) { val n = Character.charCount(h.codePointAt(i)); han.add(h.substring(i, i + n)); i += n }
        if (han.size != base.size) return SylAt(base[j], false, null)
        val k0 = han[j] + "\t" + base[j]
        val ck = if (baseKeys.contains(k0)) k0 else (altParent[k0] ?: k0)
        if (raw.dia[ck] == null || sylCount(ck) != 1) return SylAt(base[j], false, null)
        val c = codesFor(ck, place).split(' ').filter { it.isNotEmpty() }
        if (c.size != 1) return SylAt(base[j], false, null)
        return SylAt(c[0], guessedSyllables(ck, place).isNotEmpty(), ck)
    }

    /** a place's reading as the dictionary has it (no -ir / -i swapped) */
    private fun statedCodes(key: String, place: Int): String {
        if (place >= 0) raw.dia[key]?.get(place.toString())?.let { return it }
        return codesOf(key)
    }

    fun tokensFor(key: String, place: Int, codes: String? = null): List<String> {
        val cs = (codes ?: codesFor(key, place)).split(' ').filter { it.isNotEmpty() }
        val base = raw.tok[key] ?: return cs
        var i = 0
        return base.split(' ').filter { it.isNotEmpty() }.map { t ->
            val cap = t.startsWith("^"); val c = if (cap) t.drop(1) else t
            if (!isCode(c)) t else {
                val n = if (i < cs.size) cs[i] else c
                i++
                (if (cap) "^" else "") + n
            }
        }
    }

    private fun cap1(s: String): String = if (s.isEmpty()) s else {
        val n = Character.charCount(s.codePointAt(0))
        s.substring(0, n).uppercase() + s.substring(n)
    }

    fun render(tokens: List<String>, sys: Int, place: Int): String {
        val out = StringBuilder()
        var prevCode = false; var prevRaw = ""; var light = false
        for (t in tokens) {
            val cap = t.startsWith("^"); val c = if (cap) t.drop(1) else t
            if (isCode(c)) {
                // (方音: no "-" between syllables; a space when asked; the light tone with ˙ before it)
                if (prevCode) out.append(if (sys == 3) EngineSettings.hongimGap(prevRaw) else "-")
                var s = syl(c, sys, place)
                if (sys == 3) { prevRaw = raw.syl[c]?.firstOrNull() ?: ""; if (light) s = EngineSettings.hongimLight(s) }
                if (cap && sys != 3) s = cap1(s)
                out.append(s); prevCode = true
            } else if (t == "--") { if (sys != 3) { out.append("--"); prevCode = false }; light = true }
            else if (t == "_") { out.append(" "); prevCode = false; light = false }
            else if (t.startsWith("~")) { out.append(t.drop(1)); prevCode = false; light = false }
            else { out.append(t); prevCode = false; light = false }
        }
        return out.toString()
    }

    fun word(key: String, sys: Int, place: Int): String = render(tokensFor(key, place), sys, place)

    fun sameSound(common: String, local: String, place: Int): Boolean =
        common == local || (orPlaces.contains(place) && common.replace("ø", "ɵ") == local)

    fun differsFromCommon(key: String, place: Int): Boolean {
        if (place < 0) return false
        val dc = if (irAndI(place)) codesFor(key, place) else raw.dia[key]?.get(place.toString()) ?: return false
        val a = codesOf(key).split(' '); val b = dc.split(' ')
        if (a.size != b.size) return true
        return b.indices.any { !sameSound(a[it], b[it], place) }
    }

    fun guessedSyllables(key: String, place: Int): Set<Int> {
        if (place < 0) return emptySet()
        // (your own word: a 字 whose place reading is itself worked out by rule)
        if (isUser(key) && raw.dia[key] == null && canSplit(key))
            return (0 until sylCount(key)).filter { sylAt(key, it, place).guessed }.toSet()
        val out = HashSet<Int>()
        val dc = if (isStated(key, place)) null else raw.dia[key]?.get(place.toString())
        if (dc != null) {
            val a = codesOf(key).split(' '); val b = dc.split(' ')
            if (a.size != b.size) return b.indices.toSet()
            b.indices.filterTo(out) { !sameSound(a[it], b[it], place) }
        }
        // (新竹: a 字 it says both ways, given the -ir way where the dictionary has the -i one for the word (來去
        // lâi-khìr): that -ir is assumed, so 推測, unless it's how 通行 says it)
        irForms(key, place)?.let { f ->
            val s = statedCodes(key, place).split(' '); val c = f.first.split(' '); val a = codesOf(key).split(' ')
            if (s.size == c.size && a.size == c.size) for (j in c.indices) if (s[j] != c[j] && a[j] != c[j]) out.add(j)
        }
        return out
    }

    /** the word as (text, guessed) pieces, so guessed syllables can be coloured */
    fun wordPieces(key: String, sys: Int, place: Int): List<Pair<String, Boolean>> {
        val g = guessedSyllables(key, place)
        if (g.isEmpty()) return listOf(Pair(word(key, sys, place), false))
        val out = ArrayList<Pair<String, Boolean>>()
        fun put(t: String, guessed: Boolean) {
            if (t.isEmpty()) return
            val l = out.lastOrNull()
            if (l != null && l.second == guessed) out[out.size - 1] = Pair(l.first + t, guessed) else out.add(Pair(t, guessed))
        }
        var prevCode = false; var n = 0; var prevRaw = ""; var light = false
        for (t in tokensFor(key, place)) {
            val cap = t.startsWith("^"); val c = if (cap) t.drop(1) else t
            if (isCode(c)) {
                if (prevCode) put(if (sys == 3) EngineSettings.hongimGap(prevRaw) else "-", false)
                var s = syl(c, sys, place)
                if (sys == 3) { prevRaw = raw.syl[c]?.firstOrNull() ?: ""; if (light) s = EngineSettings.hongimLight(s) }
                if (cap && sys != 3) s = cap1(s)
                put(s, g.contains(n)); n++; prevCode = true
            } else if (t == "--") { if (sys != 3) { put("--", false); prevCode = false }; light = true }
            else if (t == "_") { put(" ", false); prevCode = false; light = false }
            else if (t.startsWith("~")) { put(t.drop(1), false); prevCode = false; light = false }
            else { put(t, false); prevCode = false; light = false }
        }
        return out
    }

    fun codes(cs: String, sys: Int, place: Int, tokens: String? = null): String =
        render((tokens ?: cs).split(' ').filter { it.isNotEmpty() }, sys, place)

    private val evidenceCache = java.util.concurrent.ConcurrentHashMap<String, List<String>>()
    /** 讀音推測來源: the dictionary's words that have the 字 ch said `code` in the place, the dictionary stating it
     *  (the most common first) */
    fun placeEvidence(ch: String, code: String, place: Int): List<String> {
        val ck = ch + "\u0001" + code + "\u0001" + place
        evidenceCache[ck]?.let { return it }
        val out = ArrayList<String>()
        for (k in raw.dia.keys) {
            val han = hanOf(k).cps()
            if (ch !in han || han.size != sylCount(k) || !(isStated(k, place) || place < 0)) continue
            val pc = codesFor(k, place).split(' ').filter { it.isNotEmpty() }
            if (pc.size != han.size) continue
            if (han.indices.any { han[it] == ch && pc[it] == code }) out.add(k)
        }
        out.sortWith(compareByDescending<String> { raw.freq[it] ?: 0.0 }.thenBy { it })
        evidenceCache[ck] = out
        return out
    }

    fun isStated(key: String, place: Int): Boolean {
        if (place < 0) return false
        val s = raw.dex?.get(key) ?: return false
        return s.contains(place.toString())
    }

    fun sentencePieces(tpl: String, sys: Int, place: Int = -1, han: String? = null): List<Pair<String, Boolean>> =
        examplePieces(tpl, sys, place, han, null).map { Pair(it.text, it.mark == 1) }

    /** an example sentence in 羅馬字 as pieces: mark 0 plain, 1 guessed local reading, 2 a word the place says differently */
    fun examplePieces(tpl: String, sys: Int, place: Int = -1, han: String? = null, zh: String? = null): List<Piece> {
        var t = tpl
        if (place >= 0 && han != null) {
            val loc = localizedExample(han, tpl, place, zh)
            t = dialectTemplate(loc.han, loc.tpl, place)
        }
        val out = ArrayList<Piece>()
        fun put(x: String, m: Int) {
            if (x.isEmpty()) return
            val l = out.lastOrNull()
            if (l != null && l.mark == m) out[out.size - 1] = Piece(l.text + x, m) else out.add(Piece(x, m))
        }
        var i = 0
        while (true) {
            val open = t.indexOf('{', i); if (open < 0) break
            val close = t.indexOf('}', open); if (close < 0) break
            put(t.substring(i, open), 0)
            var c = t.substring(open + 1, close)
            val cap = c.startsWith("^")
            if (cap) c = c.drop(1)
            var m = 0
            if (c.startsWith("?")) { m = 1; c = c.drop(1) } else if (c.startsWith("!")) { m = 2; c = c.drop(1) }
            var s = if (isCode(c)) syl(c, sys, place) else c
            if (cap) s = cap1(s)
            put(s, m)
            i = close + 1
        }
        put(t.substring(i), 0)
        return out
    }

    // MARK: words each place says differently (各地講法)

    private val vocabLock = Any()
    private var vocabIndex: Map<String, List<Int>>? = null
    private var synHan: Map<String, Set<String>> = emptyMap()

    private fun ensureVocabIndexLocked() {
        if (vocabIndex != null) return
        val idx = HashMap<String, MutableList<Int>>()
        for ((i, e) in raw.cmp.withIndex()) for (h in e.rows.map { it.han }.toSet()) idx.getOrPut(h) { ArrayList() }.add(i)
        vocabIndex = idx
        val syn = HashMap<String, MutableSet<String>>()
        for ((k, m) in raw.sy) {
            val a = hanOf(k)
            for (list in m.values) for (other in list) {
                val b = hanOf(other)
                if (a != b) { syn.getOrPut(a) { HashSet() }.add(b); syn.getOrPut(b) { HashSet() }.add(a) }
            }
        }
        synHan = syn
    }

    fun vocabCandidates(word: String, place: Int, zh: String?): List<VocabCandidate> {
        if (zh.isNullOrEmpty()) return emptyList()
        if (sentenceCount(word) >= commonCutoff) return emptyList()
        val concepts: List<Int>; val syns: Set<String>
        synchronized(vocabLock) {
            ensureVocabIndexLocked()
            concepts = vocabIndex?.get(word) ?: emptyList()
            syns = synHan[word] ?: emptySet()
        }
        val out = ArrayList<VocabCandidate>()
        for (i in concepts) {
            val matched = conceptTerms(raw.cmp[i].zh).filter { zh.contains(it) }
            if (matched.isEmpty()) continue
            val rows = raw.cmp[i].rows.filter { it.place == place }
            if (rows.isEmpty()) continue
            if (rows.any { it.han == word }) return emptyList()
            val strong = matched.any { it.cpCount > 1 } && raw.cmp[i].rows.map { it.han }.toSet().size < 6
            for (r in rows) {
                if (wrongPairs.contains(word + "→" + r.han)) continue
                val codes = r.codes.split(' ').filter { it.isNotEmpty() }
                if (codes.isEmpty() || codes.size != r.han.cpCount || !codes.all { isCode(it) }) continue
                val auto = strong && !r.han.contains(word) && !word.contains(r.han) && !syns.contains(r.han)
                val j = out.indexOfFirst { it.han == r.han }
                if (j >= 0) out[j].auto = out[j].auto || auto else out.add(VocabCandidate(r.han, codes, auto))
            }
        }
        return out
    }

    fun vocabOptions(word: String, place: Int, zh: String?): List<Pair<String, List<String>>> =
        vocabCandidates(word, place, zh).map { Pair(it.han, it.codes) }

    private var wordCounts: Map<String, Int>? = null

    fun sentenceCount(word: String): Int {
        synchronized(vocabLock) {
            ensureVocabIndexLocked()
            if (wordCounts == null) {
                val counts = HashMap<String, Int>()
                val listed = vocabIndex ?: emptyMap()
                for (senses in raw.ex.values) for (exs in senses) for (e in exs) {
                    if (e.size <= 1) continue
                    for (w in sentenceWords(e[0], e[1]).toSet()) if (listed.containsKey(w)) counts[w] = (counts[w] ?: 0) + 1
                }
                wordCounts = counts
            }
            return wordCounts?.get(word) ?: 0
        }
    }

    /** a template's syllables: codes (without ^), whether capitalised, the text before each, and where each sits */
    class TplToken(val start: Int, val end: Int, val codeStart: Int, val code: String, val cap: Boolean, val sep: String)

    fun tplTokens(tpl: String): List<TplToken> {
        val out = ArrayList<TplToken>()
        var i = 0; var prevEnd = 0
        while (true) {
            val open = tpl.indexOf('{', i); if (open < 0) break
            val close = tpl.indexOf('}', open); if (close < 0) break
            var start = open + 1
            val cap = start < close && tpl[start] == '^'
            if (cap) start++
            out.add(TplToken(open, close + 1, start, tpl.substring(start, close), cap, tpl.substring(prevEnd, open)))
            prevEnd = close + 1; i = prevEnd
        }
        return out
    }

    private fun hanIndices(chars: List<String>): List<Int> = chars.indices.filter { ConvertEngine.isHan(chars[it].firstCp()) }

    /** syllables grouped into words by the dashes */
    private fun groupsOf(seps: List<String>): List<MutableList<Int>> {
        val groups = ArrayList<MutableList<Int>>()
        for (n in seps.indices) {
            if (n > 0 && (seps[n] == "-" || seps[n] == "--")) groups[groups.size - 1].add(n) else groups.add(mutableListOf(n))
        }
        return groups
    }

    private fun sentenceWords(han: String, tpl: String): List<String> {
        val chars = han.cps()
        val hanIdx = hanIndices(chars)
        val tks = tplTokens(tpl)
        if (tks.isEmpty() || tks.size != hanIdx.size) return emptyList()
        val codes = tks.map { it.code }
        val groups = groupsOf(tks.map { it.sep })
        val out = ArrayList<String>()
        for (g in groups) {
            var a = 0
            while (a < g.size) {
                var step = 1
                for (L in (g.size - a) downTo 1) {
                    val seg = g.subList(a, a + L)
                    val w = seg.joinToString("") { chars[hanIdx[it]] }
                    val k = w + "\t" + seg.joinToString(" ") { codes[it] }
                    if (baseKeys.contains(k) || altParent[k] != null) { out.add(w); step = L; break }
                }
                a += step
            }
        }
        return out
    }

    // your choices in the word picker: "place|original word" -> chosen word (the original = keep it)
    private var choiceCache: Pair<String, Map<String, String>> = Pair("", emptyMap())
    fun swapChoices(): Map<String, String> {
        val r = prefs.getString("ff-swaps") ?: ""
        synchronized(vocabLock) {
            if (r != choiceCache.first) {
                val m = try { if (r.isEmpty()) emptyMap() else JReader(r).strMap() } catch (_: Exception) { emptyMap() }
                choiceCache = Pair(r, m)
            }
            return choiceCache.second
        }
    }

    private var offCache: Pair<String, Set<String>> = Pair("", emptySet())
    fun swapsOff(): Set<String> {
        val r = prefs.getString("ff-swap-off") ?: ""
        synchronized(vocabLock) {
            if (r != offCache.first) {
                val s = try { if (r.isEmpty()) emptySet() else JReader(r).strList().toSet() } catch (_: Exception) { emptySet() }
                offCache = Pair(r, s)
            }
            return offCache.second
        }
    }

    fun vocabSwap(word: String, place: Int, zh: String?): Pair<String, List<String>>? {
        val cands = vocabCandidates(word, place, zh)
        if (cands.isEmpty()) return null
        swapChoices()["$place|$word"]?.let { c ->
            if (c == word) return null
            cands.firstOrNull { it.han == c }?.let { return Pair(it.han, it.codes) }
        }
        return cands.firstOrNull { it.auto }?.let { Pair(it.han, it.codes) }
    }

    /** the example with the words the place says differently swapped in */
    fun localizedExample(han: String, tpl: String, place: Int, zh: String?): Localized {
        val chars = han.cps()
        val hanIdx = hanIndices(chars)
        val tks = tplTokens(tpl)
        if (tks.isEmpty() || tks.size != hanIdx.size) return Localized(han, tpl, emptySet(), emptyMap())
        val off = swapsOff().contains(swapOffKey(han, place))
        val groups = groupsOf(tks.map { it.sep })
        val origin = HashMap<Int, String>()
        class Swap(val len: Int, val han: String, val codes: List<String>)
        val swaps = HashMap<Int, Swap>()
        val kept = HashMap<Int, Pair<Int, String>>()
        for (g in groups) {
            var a = 0
            while (a < g.size) {
                var step = 1
                for (L in (g.size - a) downTo 1) {
                    val seg = g.subList(a, a + L)
                    val w = seg.joinToString("") { chars[hanIdx[it]] }
                    val k = w + "\t" + seg.joinToString(" ") { tks[it].code }
                    if (baseKeys.contains(k) || altParent[k] != null) {
                        val r = if (!off) vocabSwap(w, place, zh) else null
                        if (r != null) { swaps[seg[0]] = Swap(L, r.first, r.second); origin[seg[0]] = w }
                        else if (vocabOptions(w, place, zh).isNotEmpty()) kept[seg[0]] = Pair(L, w)
                        step = L; break
                    }
                }
                a += step
            }
        }
        if (swaps.isEmpty() && kept.isEmpty()) return Localized(han, tpl, emptySet(), emptyMap())
        // new template
        val outT = StringBuilder()
        var n = 0
        while (n < tks.size) {
            outT.append(tks[n].sep)
            val s = swaps[n]
            if (s != null) {
                outT.append(s.codes.withIndex().joinToString("-") { (j, c) -> "{" + (if (j == 0 && tks[n].cap) "^" else "") + "!" + c + "}" })
                n += s.len
            } else {
                outT.append(tpl.substring(tks[n].start, tks[n].end))
                n++
            }
        }
        outT.append(tpl.substring(tks[tks.size - 1].end))
        // new 漢字
        val outH = ArrayList<String>()
        val swapped = HashSet<Int>(); val skip = HashSet<Int>(); val words = HashMap<Int, String>()
        val pos = HashMap<Int, Int>()
        for ((s, ci) in hanIdx.withIndex()) pos[ci] = s
        for ((ci, ch) in chars.withIndex()) {
            if (skip.contains(ci)) continue
            val syl = pos[ci]
            if (syl != null) {
                val k = kept[syl]
                if (k != null) {
                    for (j in 0 until k.first) {
                        if (syl + j >= hanIdx.size) break
                        words[outH.size] = k.second; outH.add(chars[hanIdx[syl + j]]); if (j > 0) skip.add(hanIdx[syl + j])
                    }
                    continue
                }
                val s = swaps[syl]
                if (s != null) {
                    for (c in s.han.cps()) { swapped.add(outH.size); words[outH.size] = origin[syl] ?: ""; outH.add(c) }
                    for (j in 1 until maxOf(s.len, 1)) if (syl + j < hanIdx.size) skip.add(hanIdx[syl + j])
                    continue
                }
            }
            outH.add(ch)
        }
        return Localized(outH.joinToString(""), outT.toString(), swapped, words)
    }

    fun sentence(tpl: String, sys: Int, place: Int = -1, han: String? = null): String =
        sentencePieces(tpl, sys, place, han).joinToString("") { it.first }

    /** an example sentence's 漢字 split into words: (text, dictionary key or null) */
    fun exampleWords(han: String, tpl: String): List<Pair<String, String?>> {
        val tks = tplTokens(tpl)
        val codes = tks.map { it.code }
        val chars = han.cps()
        val hanIdx = hanIndices(chars)
        if (codes.isEmpty() || codes.size != hanIdx.size) return listOf(Pair(han, null))
        val keyOf = arrayOfNulls<String>(codes.size)
        val groups = groupsOf(tks.map { it.sep })
        fun key(seg: List<Int>) = seg.joinToString("") { chars[hanIdx[it]] } + "\t" + seg.joinToString(" ") { codes[it] }
        fun found(k: String): String? = if (baseKeys.contains(k)) k else altParent[k]
        for (g in groups) {
            var a = 0
            while (a < g.size) {
                var step = 1
                for (L in (g.size - a) downTo 1) {
                    val k = found(key(g.subList(a, a + L)))
                    if (k != null) {
                        for (n in g.subList(a, a + L)) keyOf[n] = k
                        step = L; break
                    }
                }
                a += step
            }
        }
        val out = ArrayList<Pair<String, String?>>()
        var n = 0; var lastGroup = -1
        val groupOf = IntArray(codes.size)
        for ((gi, g) in groups.withIndex()) for (x in g) groupOf[x] = gi
        for ((i, ch) in chars.withIndex()) {
            if (n < hanIdx.size && hanIdx[n] == i) {
                val k = keyOf[n]
                val last = out.lastOrNull()
                if (last != null && last.second == k && k != null && groupOf[n] == lastGroup) {
                    out[out.size - 1] = Pair(last.first + ch, k)
                } else out.add(Pair(ch, k))
                lastGroup = groupOf[n]
                n++
            } else {
                val last = out.lastOrNull()
                if (last != null && last.second == null) out[out.size - 1] = Pair(last.first + ch, null) else out.add(Pair(ch, null))
                lastGroup = -1
            }
        }
        return out
    }

    /** 例句填空 sentence in 羅馬字 for a place: the word's syllables blanked out, the rest in local readings */
    fun blankSentencePieces(tpl: String, han: String, codes: List<String>, sys: Int, place: Int): List<Pair<String, Boolean>>? {
        val base = tplCodes(tpl)
        if (codes.isEmpty() || base.size < codes.size) return null
        val at = (0..(base.size - codes.size)).firstOrNull { base.subList(it, it + codes.size) == codes } ?: return null
        val t = if (place >= 0) dialectTemplate(han, tpl, place) else tpl
        return sentencePieces(blanked(t, at, at + codes.size), sys, place)
    }

    fun hasGuess(tpl: String, han: String, place: Int): Boolean {
        if (place < 0) return false
        val t = dialectTemplate(han, tpl, place)
        return t.contains("{?") || t.contains("{^?")
    }

    private val dialectCache = HashMap<String, String>()

    fun dialectTemplate(han: String, tpl: String, place: Int): String {
        val ck = "$place|$tpl"
        synchronized(dialectCache) { dialectCache[ck]?.let { return it } }
        val r = makeDialectTemplate(han, tpl, place)
        synchronized(dialectCache) { dialectCache[ck] = r }
        return r
    }

    private fun makeDialectTemplate(han: String, tpl: String, place: Int): String {
        val hs = han.cps().filter { ConvertEngine.isHan(it.firstCp()) }
        val tks = tplTokens(tpl)
        if (tks.isEmpty() || tks.size != hs.size) return tpl
        val groups = groupsOf(tks.map { it.sep })
        val rep = HashMap<Int, String>()
        fun key(seg: List<Int>) = seg.joinToString("") { hs[it] } + "\t" + seg.joinToString(" ") { tks[it].code }
        fun use(seg: List<Int>, k: String, whole: Boolean) {
            val dc = raw.dia[k]?.get(place.toString()) ?: return
            val cs = dc.split(' ')
            if (cs.size != seg.size) return
            val sure = whole && isStated(k, place)
            for ((j, n) in seg.withIndex()) rep[n] = if (sure || sameSound(tks[n].code, cs[j], place)) cs[j] else "?" + cs[j]
        }
        for (g in groups) {
            if (baseKeys.contains(key(g))) { use(g, key(g), true); continue }
            val parts = ArrayList<List<Int>>()
            var from = 0
            for ((j, n) in g.withIndex()) if (j > 0 && tks[n].sep == "--") { parts.add(g.subList(from, j)); from = j }
            parts.add(g.subList(from, g.size))
            for (part in parts) {
                if (baseKeys.contains(key(part))) { use(part, key(part), true); continue }
                var a = 0
                while (a < part.size) {
                    var step = 1
                    for (L in (part.size - a) downTo 1) {
                        val seg = part.subList(a, a + L); val k = key(seg)
                        if (baseKeys.contains(k)) { use(seg, k, false); step = L; break }
                    }
                    a += step
                }
            }
        }
        if (rep.isEmpty()) return tpl
        val sb = StringBuilder(tpl)
        for (n in tks.indices.reversed()) {
            val c = rep[n] ?: continue
            sb.replace(tks[n].codeStart, tks[n].end - 1, c)
        }
        return sb.toString()
    }

    /** the place's other way(s) of saying the word, as codes */
    fun alsoSaid(key: String, place: Int): List<String> {
        if (place < 0) return emptyList()
        val base = raw.dia2?.get(key)?.get(place.toString()) ?: emptyList()
        // (新竹: a 字 it says both ways: the -i way too)
        val f = irForms(key, place) ?: return base
        return if (f.second == f.first || f.second in base) base else base + f.second
    }

    /** places that say -ir and -i both (新竹: 去 khì and khìr): neither is the only one there */
    fun irAndI(place: Int): Boolean = raw.places.getOrNull(place)?.startsWith("新竹") == true

    /** the 字 新竹 itself is recorded saying both ways, -i and -ir (the 字's own entry, one syllable: 去 khì, 也講
     *  khìr): "去|khi3" → "khɨ3". Only these; never from how other places say a word */
    @Volatile private var irPairsMade: Map<String, String>? = null
    @Synchronized private fun irPairs(place: Int): Map<String, String> {
        irPairsMade?.let { return it }
        val m = HashMap<String, String>()
        val p = place.toString()
        for ((k, d) in raw.dia) {
            val mine = d[p] ?: continue
            val han = hanOf(k)
            if (han.codePointCount(0, han.length) != 1 || mine.contains(' ')) continue
            val all = listOf(mine) + (raw.dia2?.get(k)?.get(p) ?: emptyList())
            for (x in all) if (x.contains('ɨ')) { val i = x.replace('ɨ', 'i'); if (i in all) m["$han|$i"] = x }
        }
        irPairsMade = m
        return m
    }

    /** 新竹: a word with a 字 新竹 says both ways: (the -ir way, the -i way); null when there's none */
    private fun irForms(key: String, place: Int): Pair<String, String>? {
        if (place < 0 || !irAndI(place)) return null
        val stated = statedCodes(key, place).split(' ').filter { it.isNotEmpty() }
        val h = hanOf(key)
        val han = ArrayList<String>()
        var i = 0
        while (i < h.length) { val n = Character.charCount(h.codePointAt(i)); han.add(h.substring(i, i + n)); i += n }
        if (han.size != stated.size) return null
        val pairs = irPairs(place)
        val main = stated.toMutableList(); val alt = stated.toMutableList()
        var any = false
        for (j in stated.indices) {
            val iForm = stated[j].replace('ɨ', 'i')
            val ir = pairs[han[j] + "|" + iForm] ?: continue
            main[j] = ir; alt[j] = iForm; any = true
        }
        return if (any) Pair(main.joinToString(" "), alt.joinToString(" ")) else null
    }

    class OtherReading(val label: String, val codes: String, val tokens: String?)

    fun others(key: String, place: Int): List<OtherReading> {
        val out = ArrayList<OtherReading>()
        val main = codesOf(key); val shown = codesFor(key, place)
        for (x in alsoSaid(key, place)) if (x != shown) out.add(OtherReading("也講", x, null))
        // (a 方言詞 has no 通行 reading: its places' readings are in the row of places)
        if (raw.loc?.get(key) == null && differsFromCommon(key, place) && !alsoSaid(key, place).contains(main)) out.add(OtherReading("通行", main, raw.tok[key]))
        for (a in raw.alt[key] ?: emptyList()) {
            // (the same syllables in another way, 輕聲 or not: 的 --ê / ê 第5義)
            if (a.isEmpty() || (a[0] == shown && !(a.size > 2 && a[2] != (raw.tok[key] ?: a[0])))) continue
            out.add(OtherReading(if (a.size > 1 && a[1].isNotEmpty()) a[1] else "又", a[0], if (a.size > 2) a[2] else null))
        }
        return out
    }

    // MARK: sentences with a word

    private var sentenceIndex: Map<String, List<Pair<List<String>, String>>>? = null

    fun sentences(keys: List<String>, limit: Int = 300): List<SentenceHit> {
        if (keys.isEmpty()) return emptyList()
        val idx: Map<String, List<Pair<List<String>, String>>>
        synchronized(this) {
            if (sentenceIndex == null) {
                val m = HashMap<String, MutableList<Pair<List<String>, String>>>()
                for ((entry, senses) in raw.ex) for (exs in senses) for (e in exs) {
                    if (e.size <= 1) continue
                    val seen = HashSet<String>()
                    for (p in exampleWords(e[0], e[1])) {
                        val k = p.second ?: continue
                        if (seen.add(k)) m.getOrPut(k) { ArrayList() }.add(Pair(e, entry))
                    }
                }
                sentenceIndex = m
            }
            idx = sentenceIndex!!
        }
        val out = ArrayList<SentenceHit>(); val seenHan = HashSet<String>()
        for (k in keys) for (h in idx[k] ?: emptyList()) if (seenHan.add(h.first[0])) out.add(SentenceHit(h.first, h.second, k))
        return out.sortedBy { it.ex[0].cpCount }.take(limit)
    }

    // MARK: meanings

    private val numRe = Regex("^\\d+\\.\\s*")

    fun senses(key: String): List<DictSense> {
        val di = raw.defs.m[key] ?: run {
            // one of your own words: its meaning (and example), as you wrote them
            val i = userInfo[key] ?: return emptyList()
            val m = i.getOrElse(0) { "" }; val x = i.getOrElse(1) { "" }
            if (m.isEmpty() && x.isEmpty()) return emptyList()
            val text = m + (if (x.isEmpty()) "" else (if (m.isEmpty()) "" else "\n") + com.unoki99.fangfang.tr("例：") + x)
            return listOf(DictSense(1, "", text, emptyList(), emptyList(), emptyList()))
        }
        val pos = (raw.pos[key] ?: "").split("|")
        val sy = raw.sy[key] ?: emptyMap(); val an = raw.an[key] ?: emptyMap()
        return raw.defs.t[di].split("\n").withIndex().map { (i, line) ->
            val exs = raw.ex[key]?.let { if (i < it.size) it[i] else null } ?: emptyList()
            val syn = sy[i.toString()] ?: emptyList()
            val text = tidyPlaceList(numRe.find(line)?.let { line.substring(it.range.last + 1) } ?: line, syn)
            val see = if (raw.loc?.get(key) != null) seeWords(key, text, syn) else emptyList()
            if (see.isNotEmpty()) {
                // a local word (家內): the meaning of the usual words it points to (看「某」、「牽手」), then 看： them
                DictSense(i + 1, if (i < pos.size) pos[i] else "", localMeaning(key, text, see), exs, syn.filter { it !in see },
                    an[i.toString()] ?: emptyList(), see)
            } else DictSense(i + 1, if (i < pos.size) pos[i] else "", text, exs, syn, an[i.toString()] ?: emptyList())
        }
    }

    private val placeListRe = Regex("^華語：([^。]+)。\\s*各地講法：(.+?)。?\\s*$")

    /** a meaning the dictionary wrote out as a list (批瓦批: 「華語：打水漂。各地講法：搧水沫 siàn-tsuí-bī (鹿港)、…」): the
     *  華語 word as the meaning, like the other entries; the places' words are the linked words under it already, so
     *  only the ones that aren't (no entry of their own) are kept, on a short line of their own */
    private fun tidyPlaceList(text: String, syn: List<String>): String {
        val m = placeListRe.find(text) ?: return text
        val zh = m.groupValues[1].trim()
        val linked = syn.map { hanOf(it) }.toSet()
        val rest = m.groupValues[2].split("、").map { it.trim() }
            .filter { item -> item.isNotEmpty() && item.substringBefore(' ') !in linked }
        return zh + "。" + (if (rest.isEmpty()) "" else "\n" + com.unoki99.fangfang.tr("也講：") + rest.joinToString("、") + "。")
    }

    private val seeRe = Regex("看((?:「[^」]+」、?)+)。?\\s*$")
    private val seeWordRe = Regex("「([^」]+)」")

    /** the usual words a local word's meaning points to (看「某」、「牽手」): their keys, those with a meaning first */
    private fun seeWords(key: String, text: String, syn: List<String>): List<String> {
        val m = seeRe.find(text) ?: return emptyList()
        val hans = seeWordRe.findAll(m.groupValues[1]).map { it.groupValues[1] }.toList()
        val out = ArrayList<String>()
        for (h in hans) {
            val k = syn.firstOrNull { hanOf(it) == h && it != key }
                ?: hanMap[h]?.map { c -> h + "\t" + c }?.firstOrNull { raw.defs.m[it] != null && it != key }
            if (k != null && k !in out) out.add(k)
        }
        return out
    }

    private val loopGuard = ThreadLocal<Boolean>()

    /** a local word's meaning: what's before 看「…」 (the 華語 word, 妻子), else from the usual words' meanings: the one
     *  with the word's 華語 meaning (詞彙比較) in it, else their first */
    private fun localMeaning(key: String, text: String, see: List<String>): String {
        val before = text.substring(0, seeRe.find(text)?.range?.first ?: 0).trim().trimEnd('。')
        if (before.isNotEmpty()) return "$before。"
        val zh = raw.cmp.firstOrNull { e -> e.rows.any { it.han == hanOf(key) } }?.zh ?: ""
        if (loopGuard.get() == true) return text
        loopGuard.set(true)
        try {
            val all = see.flatMap { k -> senses(k).map { it.text } }.filter { it.isNotEmpty() && !seeRe.containsMatchIn(it) }
            val best = (if (zh.isNotEmpty()) all.firstOrNull { it.contains(zh) } else null) ?: all.firstOrNull()
            return best ?: (if (zh.isNotEmpty()) "$zh。" else text)
        } finally { loopGuard.set(false) }
    }

    /** (word -> the words whose meanings list it as 近義 / 反義: the word, which meaning, 近 or 反) */
    data class BackLink(val key: String, val sense: Int, val syn: Boolean)
    private val backLinks: Map<String, List<BackLink>> by lazy {
        val idx = HashMap<String, MutableList<BackLink>>()
        for ((src, m) in raw.sy) for ((s, list) in m) for (t in list) idx.getOrPut(t) { ArrayList() }.add(BackLink(src, s.toIntOrNull() ?: -1, true))
        for ((src, m) in raw.an) for ((s, list) in m) for (t in list) idx.getOrPut(t) { ArrayList() }.add(BackLink(src, s.toIntOrNull() ?: -1, false))
        idx.mapValues { (_, v) -> v.sortedWith(compareBy({ if (it.syn) 0 else 1 }, { it.key })) }
    }
    /** a word the dictionary lists only as another word's 近義 or 反義, with no meaning of its own (光龐龐) */
    fun linkedFrom(key: String): List<BackLink> = backLinks[key] ?: emptyList()

    fun wordLinks(key: String): Pair<List<String>, List<String>> {
        fun pick(m: Map<String, List<String>>?): List<String> {
            if (m == null) return emptyList()
            return (m["e"] ?: emptyList()).filter { x -> !m.any { it.key != "e" && it.value.contains(x) } }
        }
        return Pair(pick(raw.sy[key]), pick(raw.an[key]))
    }

    fun defText(key: String): String? = raw.defs.m[key]?.let { raw.defs.t[it] }
        ?: userInfo[key]?.firstOrNull()?.takeIf { it.isNotEmpty() }      // (one of your own words: the meaning you gave it)

    // MARK: 方言詞 and 各地講法

    /** a 方言詞's places, short (金門, 臺南・高雄); null: not one */
    fun placeLabel(key: String): String? = raw.loc?.get(key)?.takeIf { it.isNotEmpty() }?.let { placeNames(it) }
    /** a reading with fewer syllables than the word has characters: a 合音 (佗位 tuē) */
    fun isContraction(codes: String, key: String): Boolean =
        codes.split(' ').count { isCode(it) } < Dict.hanOf(key).codePointCount(0, Dict.hanOf(key).length)

    class Usage(val said: Set<Int>, val other: Map<Int, String>)
    private val usageCache = java.util.concurrent.ConcurrentHashMap<String, java.util.Optional<Usage>>()
    /** where a usual word is the one said (詞彙比較: 讀書 in 鹿港, 三峽, 臺北 …), and what the other places say instead
     *  (宜蘭 → 讀冊); null: said everywhere, or the dictionary doesn't compare it */
    fun usage(key: String): Usage? = usageCache.getOrPut(key) {
        val han = hanOf(key)
        val said = HashSet<Int>(); var other = HashMap<Int, String>(); val zhs = ArrayList<String>()
        if (raw.loc?.get(key) == null) {
            for (e in raw.cmp) {
                if (e.rows.none { it.han == han }) continue
                val mine = e.rows.filter { it.han == han && keyOf(Opt(it.han, it.codes.split(' ').filter { c -> c.isNotEmpty() })) == key }
                if (mine.isEmpty()) continue
                zhs.add(e.zh)
                for (r in mine) said.add(r.place)
                for (r in e.rows) if (r.han != han && r.han.isNotEmpty() && r.place !in other) other[r.place] = r.han
            }
            for (p in said) other.remove(p)
            // (a word of several meanings, compared only for one that isn't its first: said everywhere for the rest)
            val ss = if (other.isEmpty()) emptyList() else senses(key)
            if (ss.size > 1 && zhs.none { ss[0].text.contains(it) }) other = HashMap()
        }
        java.util.Optional.ofNullable(if (said.isEmpty() || other.isEmpty()) null else Usage(said, other))
    }.orElse(null)

    fun placeNames(ps: List<Int>, most: Int = 3): String =
        ps.take(most).joinToString("・") { if (it < raw.places.size) com.unoki99.fangfang.tr(raw.places[it].take(2)) else "" } +
            (if (ps.size > most) "…" else "")
    /** words places say differently (詞彙比較): 轉換 marks them (各地講法) */
    val sayingHans: Set<String> by lazy {
        val s = HashSet<String>()
        for (e in raw.cmp) { val hs = e.rows.filter { it.codes.isNotEmpty() }.map { it.han }.toSet(); if (hs.size > 1) s.addAll(hs) }
        s
    }
    /** the same syllables said another way, with or without 輕聲 (的 --ê: "/ê"), each after a "/" */
    fun otherSpellings(key: String, sys: Int, place: Int): String {
        val c = codesOf(key)
        val sb = StringBuilder()
        for (a in raw.alt[key] ?: emptyList()) if (a.size > 2 && a[0] == c) sb.append("/").append(render(a[2].split(' ').filter { it.isNotEmpty() }, sys, place))
        return sb.toString()
    }
    /** the keys, each 方言詞 right after the usual word it points to */
    fun withLocal(keys: List<String>): List<String> {
        val out = ArrayList<String>(); val seen = HashSet<String>()
        for (k in keys) {
            if (seen.add(k)) out.add(k)
            for (l in localOf[k] ?: emptyList()) if (seen.add(l)) out.add(l)
        }
        return out
    }
    class Saying(val zh: String, val words: List<Pair<String, List<Int>>>)
    /** 各地講法: for each meaning (華語) a word is compared under in 詞彙比較, the words the places say for it (the
     *  ones most places say first), each with the places that say it */
    fun sayings(han: String): List<Saying> {
        val out = ArrayList<Saying>()
        for (e in raw.cmp) {
            if (e.rows.none { it.han == han }) continue
            val order = ArrayList<String>(); val by = HashMap<String, MutableList<Int>>()
            for (r in e.rows) {
                if (r.codes.isEmpty()) continue
                val k = keyOf(Opt(r.han, r.codes.split(' '))) ?: continue
                if (raw.defs.m[k] == null && !baseKeys.contains(k)) continue
                if (by[k] == null) order.add(k)
                val l = by.getOrPut(k) { ArrayList() }
                if (!l.contains(r.place)) l.add(r.place)
            }
            if (order.size <= 1) continue
            val words = order.withIndex().sortedWith(compareBy({ -by[it.value]!!.size }, { it.index }))
                .map { Pair(it.value, by[it.value]!!.sorted()) }
            out.add(Saying(e.zh, words))
            if (out.size >= 4) break
        }
        return out
    }

    // MARK: word classes

    fun isVerbWithNoun(key: String): Boolean {
        if (notVerbWithNoun.contains(key)) return false
        val pos = raw.pos[key] ?: return false
        if (!pos.split("|")[0].contains("動詞")) return false
        val hs = hanOf(key).cps(); val cs = codesOf(key).split(' ')
        if (hs.size != cs.size || hs.size <= 1) return false
        for (L in 1 until hs.size) {
            val k = hs.takeLast(L).joinToString("") + "\t" + cs.takeLast(L).joinToString(" ")
            val p = raw.pos[k]
            if (baseKeys.contains(k) && p != null && p.split("|")[0].contains("名詞")) return true
        }
        return false
    }

    private val classCache = HashMap<String, List<String>>()
    fun wordsOfClass(c: String): List<String> = synchronized(classCache) {
        classCache.getOrPut(c) {
            if (c == "離合詞") raw.pos.keys.filter { isVerbWithNoun(it) }
            else raw.pos.mapNotNull { (k, v) -> if (v.split("|").any { it.contains(c) }) k else null }
        }
    }
}

/** a tiny key-value store (the app's settings), so the engine doesn't depend on Android */
interface KeyValue {
    fun getString(key: String): String?
    fun putString(key: String, value: String)
}

/** (台羅 oonn → onn: the o with its tone mark, the second o) */
private val TL_OONN = Regex("([oO])([\u0300-\u036f]*)o(?=nn)")

/** one syllable of a word as a place says it (轉換, one 字 at a time) */
data class SylAt(val code: String, val guessed: Boolean, val charKey: String?)
