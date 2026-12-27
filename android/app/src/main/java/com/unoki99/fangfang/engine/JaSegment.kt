package com.unoki99.fangfang.engine

// MARK: - 日語: the text split into words (the same as the iPhone app's JaSegment.swift)
//
// Every way of cutting the text into the dictionary's words (and their forms, and runs of numbers, letters, katakana
// and kanji it doesn't have) is weighed, each word as a kind of word (noun, verb, particle…), and the cut that costs
// least is taken: few words, common ones, spelt the way they usually are, and kinds of words that follow each other
// the way they do in real Japanese (a particle after a noun, not a noun after the particle で, like で|すね). How
// often each kind follows another was counted in UD Japanese-GSD (CC BY-SA 4.0); the costs were tried out on it, on
// KWDLC and on everyday sentences.

/** a kind of word (its bit: 1 shl ordinal) */
enum class JaKind { N, V, A, ADV, P, AUX, C, D, I, X, NUM, SUF, PRE, VT, COP, BOS, EOS;
    val bit: Int get() = 1 shl ordinal
}

class JaSegmenter(private val dict: ZhDict) {
    class Cand(val e: Int, val kinds: Int, val cost: Double, val base: String?)
    class Piece(val text: String, val e: Int?, val base: String?, val kind: JaKind = JaKind.N)

    companion object {
        /** what one kind of word costs after another (row: the one before) */
        val follow: Array<DoubleArray> = arrayOf(
            doubleArrayOf(1.01, 3.89, 4.01, 4.65, 0.45, 4.27, 4.70, 5.63, 7.31, 1.72, 2.61, 1.75, 4.12, 3.50, 0.70, 8.08, 6.29),   // N (→ VT lower: songs leave out the particle, 涙流して)
            doubleArrayOf(0.80, 2.71, 3.12, 4.31, 1.27, 1.75, 5.83, 4.52, 7.19, 0.55, 3.40, 3.86, 3.50, 3.66, 1.75, 7.19, 5.39),   // V
            doubleArrayOf(0.97, 2.22, 2.86, 4.24, 1.55, 6.13, 4.24, 5.01, 6.13, 1.51, 4.24, 2.27, 3.50, 2.72, 0.65, 6.13, 6.13),   // A
            doubleArrayOf(0.87, 1.24, 1.53, 2.54, 1.50, 2.89, 5.81, 3.68, 5.81, 1.51, 2.46, 3.68, 2.61, 1.84, 1.75, 5.81, 5.81),   // ADV
            doubleArrayOf(0.70, 1.00, 2.17, 2.68, 1.73, 2.89, 7.13, 3.77, 7.90, 1.74, 2.50, 6.77, 3.00, 1.74, 3.10, 7.90, 6.53),   // P
            doubleArrayOf(1.67, 4.76, 3.99, 4.76, 0.56, 1.37, 4.76, 4.76, 5.53, 0.95, 4.40, 3.40, 3.99, 4.40, 2.39, 5.53, 5.53),   // AUX
            doubleArrayOf(0.80, 3.04, 2.85, 2.91, 1.32, 5.11, 5.11, 2.85, 5.11, 0.62, 2.38, 5.11, 3.21, 3.74, 5.11, 5.11, 5.11),   // C
            doubleArrayOf(0.04, 5.22, 2.97, 4.46, 4.10, 5.22, 5.22, 5.22, 5.22, 3.86, 3.24, 5.22, 3.16, 5.22, 5.22, 5.22, 5.22),   // D
            doubleArrayOf(1.83, 2.60, 2.60, 2.60, 1.47, 2.60, 2.60, 2.60, 1.83, 0.62, 2.60, 2.60, 2.60, 2.60, 2.60, 2.60, 2.60),   // I
            doubleArrayOf(0.65, 3.11, 2.77, 2.59, 2.04, 5.98, 3.82, 2.95, 5.55, 2.80, 2.18, 5.28, 3.00, 3.96, 4.34, 7.34, 0.66),   // X
            doubleArrayOf(0.26, 6.39, 4.71, 5.26, 2.53, 6.39, 6.39, 6.39, 6.39, 1.95, 2.26, 1.21, 5.03, 5.62, 4.33, 6.39, 6.39),   // NUM
            doubleArrayOf(1.39, 3.73, 3.98, 4.06, 0.35, 3.37, 4.45, 4.97, 6.51, 1.67, 3.22, 2.35, 3.94, 4.53, 1.70, 6.51, 6.51),   // SUF
            doubleArrayOf(0.30, 1.96, 2.37, 4.78, 5.55, 5.55, 5.55, 5.55, 5.55, 4.42, 1.04, 4.42, 3.41, 3.06, 5.55, 5.55, 5.55),   // PRE
            doubleArrayOf(1.49, 0.30, 2.72, 2.97, 1.89, 3.60, 5.52, 4.23, 6.29, 1.85, 3.10, 6.29, 3.98, 2.34, 6.29, 6.29, 6.29),   // VT
            doubleArrayOf(1.02, 0.99, 2.59, 3.46, 1.25, 1.81, 5.50, 4.90, 6.27, 1.10, 3.82, 6.27, 3.21, 2.60, 6.27, 6.27, 5.50),   // COP
            doubleArrayOf(0.32, 2.93, 2.61, 1.96, 5.56, 6.69, 1.77, 2.13, 5.15, 2.68, 1.69, 6.69, 2.63, 3.79, 6.69, 6.69, 6.69),   // BOS
            doubleArrayOf(1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98, 1.98),   // EOS
        )

        // what a word costs: a word, a rare one, a common one by how common (JMdict's 1…48), and the rest
        private const val WORD = 2.5; private const val RARE = 0.6; private const val RANK = 0.015; private const val UK = 0.3
        private const val UK_SHORT = 1.5; private const val FUNC = 0.5; private const val EXP = 15.0; private const val UNKNOWN = 4.0
        private const val KAT_RUN = 1.0; private const val KAN_RUN = 3.0; private const val NUM_RUN = 0.5; private const val FORM = 0.2
        private const val STEM = 0.6; private const val KANA_READ = 2.0; private const val OLD = 3.0; private const val RARE_KANA = 1.5
        private const val PRT_START = 3.0; private const val RARE_PHRASE = 8.0; private const val UNCLASSED = 1.5; private const val SPOKEN = 0.3
        private const val FORM2 = 0.5; private const val ONE_KANA = 2.0; private const val KANA_READ2 = 2.0; private const val COL_PRT = 1.5
        private const val COP_FORM = 1.5; private const val OKURI = 1.5; private const val N_DESU = 4.0; private const val M_KANA = 1.0
        private const val EXP_MIXED = 15.0; private const val SHORTER = 1.5; private const val STARTS_WORD = 2.0; private const val OTHER_KANJI = 1.0

        private val particles = setOf("は", "が", "を", "に", "で", "と", "の", "も", "へ", "や", "か")
        /** kana that only ends a word (after kanji: 住|んで is 住んで) */
        private val okurigana = "んっいうえおぐすずつぶむるれろわべせけげびみりきぎ".cps().toSet()
        /** particles made of several words */
        private val compounds = setOf("において", "における", "について", "によって", "による", "により", "によれば", "によると", "にとって", "に対して", "に対し", "に対する",
            "にたいして", "に関して", "に関する", "にわたって", "に渡って", "につれて", "にしたがって", "に従って", "に伴って", "として", "とともに", "と共に",
            "に基づいて", "を通して", "をめぐって", "を巡って")
        /** words that are particles only now and then, and nouns (or endings) nearly always */
        private val notParticles = setOf("こと", "もの", "等", "よう", "え", "ところを")
        private val oneKana = setOf("は", "が", "を", "に", "へ", "と", "の", "も", "や", "か", "で")
        private val limits = setOf("ほど", "のみ", "くらい", "ぐらい", "だけ", "まで", "ばかり", "しか", "など", "さえ", "こそ", "すら", "とか", "ずつ")
        private val pointing = setOf("この", "その", "あの", "どの")
        /** what follows a で cut off です: す, しょう, した, and a particle after it (すか) */
        private fun desuTail(t: String?): Pair<String, String>? {
            if (t == null) return null
            for (h in listOf("しょう", "した", "す")) if (t.startsWith(h) && t.drop(h.length) in setOf("", "か", "よ", "ね", "が", "から", "けど")) return h to t.drop(h.length)
            return null
        }
        private val closing = setOf("」", "』", "）", ")", "”", "\"", "》", "〉", "】", "％", "%")
        /** conjunctions that are two words after a word: では → で and は */
        private val conjSplit: Map<String, Triple<String, JaKind, String>> = mapOf("では" to Triple("で", JaKind.P, "は"), "ですが" to Triple("です", JaKind.COP, "が"),
            "だが" to Triple("だ", JaKind.COP, "が"), "ですから" to Triple("です", JaKind.COP, "から"), "だから" to Triple("だ", JaKind.COP, "から"),
            "すると" to Triple("する", JaKind.V, "と"), "だけど" to Triple("だ", JaKind.COP, "けど"), "ですけど" to Triple("です", JaKind.COP, "けど"),
            "とは" to Triple("と", JaKind.P, "は"), "でも" to Triple("で", JaKind.P, "も"))
        /** expressions that work as endings: 見て|ください */
        private val auxExp = setOf("下さい", "ください", "ちゃう", "じゃう", "ちまう")
        /** particles after the て form are words of their own: 食べて|も, 食べて|から */
        private val prtAfterTe = listOf("ても", "でも", "てから")
        private val stems = mapOf("く" to "き", "ぐ" to "ぎ", "す" to "し", "つ" to "ち", "ぬ" to "に", "ぶ" to "び", "む" to "み", "る" to "り", "う" to "い")
        private val copula = mapOf("でした" to "です", "でしょう" to "です", "でしょ" to "です", "でして" to "です", "でしたら" to "です",
            "だった" to "だ", "だろう" to "だ", "だろ" to "だ", "だったら" to "だ", "じゃない" to "だ", "ではない" to "だ", "じゃなかった" to "だ",
            "ではなかった" to "だ", "であった" to "だ", "である" to "だ", "でない" to "だ", "なら" to "だ", "ならば" to "だ")
        /** said quickly: たら, たり (行ったら, 食べたり); ている as てる, てしまう as ちゃう, ておく as とく, each with its endings */
        private val spokenEnds: List<Pair<String, String>> = run {
            val r = mutableListOf("たら" to "た", "だら" to "だ", "たり" to "た", "だり" to "だ")
            val sets = listOf(
                Triple("て", "で", listOf("る", "た", "て", "ない", "なかった", "ます", "ました", "ません", "ませんでした", "たら", "れば")),
                Triple("ちゃ", "じゃ", listOf("う", "った", "って", "います", "いました", "いません", "わない", "おう", "えば", "ったら")),
                Triple("と", "ど", listOf("く", "いた", "いて", "きます", "きました", "こう", "かない")))
            for ((t, d, rest) in sets) for (x in rest) { r += (t + x) to "て"; r += (d + x) to "で" }
            r
        }

        private fun cp(c: String) = c.firstCp()
        private fun isKanji(c: String) = JaKana.isKanji(cp(c))
        private fun isHira(c: String) = JaKana.isHiragana(cp(c))
        private fun isKata(c: String) = JaKana.isKatakana(cp(c))
        fun jaLetter(c: String) = isKanji(c) || isHira(c) || isKata(c) || c == "ー" || c == "々"
        private fun kanaOnly(cs: List<String>) = cs.all { isHira(it) || isKata(it) || it == "ー" }
        /** (katakana letters, not ー or ・) */
        private fun hasKatakanaLetter(cs: List<String>) = cs.any { cp(it) in 0x30A1..0x30FA }

        private enum class Run { KANJI, KATA, HIRA, DIGIT, LATIN, OTHER }
        private fun runOf(c: String): Run {
            val v = cp(c)
            return when {
                isKanji(c) -> Run.KANJI
                isKata(c) || c == "ー" -> Run.KATA
                isHira(c) -> Run.HIRA
                v in 0x30..0x39 || v in 0xFF10..0xFF19 -> Run.DIGIT
                v in 0x41..0x5A || v in 0x61..0x7A || v in 0xFF21..0xFF3A || v in 0xFF41..0xFF5A -> Run.LATIN
                else -> Run.OTHER
            }
        }

        fun kinds(jp: List<String>): Int {
            var g = 0
            for (c in jp) {
                g = g or when {
                    c.startsWith("v1") || c.startsWith("v5") || c.startsWith("vk") || c.startsWith("vz") || c.startsWith("vs-i") || c.startsWith("vs-s")
                        || c.startsWith("vr") || c.startsWith("vn") -> JaKind.V.bit
                    c == "adj-i" || c == "adj-ix" -> JaKind.A.bit
                    c == "adj-na" -> JaKind.A.bit or JaKind.N.bit
                    c in setOf("n", "n-adv", "n-t", "n-pr", "pn", "ctr", "adj-no", "vs", "unc") -> JaKind.N.bit
                    c == "num" -> JaKind.NUM.bit
                    c == "n-suf" || c == "suf" -> JaKind.SUF.bit
                    c == "pref" || c == "n-pref" -> JaKind.PRE.bit
                    c == "adv" || c == "adv-to" -> JaKind.ADV.bit
                    c == "prt" -> JaKind.P.bit
                    c == "conj" -> JaKind.C.bit
                    c == "int" -> JaKind.I.bit
                    c == "adj-pn" -> JaKind.D.bit
                    c == "cop" -> JaKind.COP.bit
                    c == "aux-v" || c == "aux" || c == "aux-adj" -> JaKind.AUX.bit
                    else -> 0
                }
            }
            return g
        }
    }

    private val wordMemo = HashMap<String, List<Cand>>()
    private val formMemo = HashMap<String, List<Cand>>()
    private val phraseMemo = HashMap<String, Boolean>()

    private fun entry(i: Int) = dict.entries[i]
    private fun common(e: ZhEntry) = e.hsk > 0
    private fun uk(e: ZhEntry) = "*uk" in e.jp
    private fun ids(w: String): List<Int> = dict.byHan[w] ?: emptyList()
    private fun idsRead(w: String): List<Int> = dict.jaReadAs(JaKana.hiragana(w))

    /** a common word (of two letters or more, or one kanji) */
    private fun known(x: String): Boolean {
        val cs = x.cps()
        if (!(cs.size >= 2 || (cs.size == 1 && isKanji(cs[0])))) return false
        return (ids(x) + idsRead(x)).any { common(entry(it)) }
    }
    private fun knownForm(x: String) = known(x) || JaGrammar.deinflect(x).any { known(it.first) }

    /** a phrase of words and particles: a particle at its start or end (これは, とする), or between two words (見に行く,
     *  ことができる, 居心地がいい); loose: whatever comes after the particle in the middle */
    private fun phrase(h: String, loose: Boolean): Boolean {
        val key = (if (loose) "1" else "0") + h
        phraseMemo[key]?.let { return it }
        val cs = h.cps()
        var r = false
        if (cs.size >= 2) {
            if (cs[0] in particles && knownForm(cs.drop(1).joinToString(""))) r = true
            else if (cs.last() in particles && known(cs.dropLast(1).joinToString(""))) r = true
            else for (k in 1 until cs.size - 1) {
                if (cs[k] !in particles) continue
                val a = cs.take(k).joinToString(""); val b = cs.drop(k + 1).joinToString("")
                if (known(a) && (loose || known(b) || JaGrammar.deinflect(b).any { known(it.first) })) { r = true; break }
            }
        }
        phraseMemo[key] = r
        return r
    }

    /** the dictionary's words written w */
    fun words(w: String): List<Cand> {
        wordMemo[w]?.let { return it }
        val out = ArrayList<Cand>()
        val seen = HashSet<Int>()
        val wc = w.cps()
        val kana = kanaOnly(wc)
        fun take(i: Int, extra: Double) {
            if (!seen.add(i)) return
            val e = entry(i)
            var g = kinds(e.jp)
            if (e.h in auxExp) g = JaKind.AUX.bit
            val com = common(e)
            var c = WORD + (if (com) RANK * e.hsk else RARE) + extra
            // (old words, and rare words in kana spelt otherwise: いの of 維那 in 広いの, いと of 異図)
            if (!com && ("*arch" in e.jp || "*obs" in e.jp)) c += OLD
            if (!com && kana && e.h != w) c += RARE_KANA
            // (a hiragana word starting with a particle (はそん, はま of は|まだ) only when it's written so)
            if (wc.isNotEmpty() && wc[0] in particles && wc.all { isHira(it) } && e.h != w && wc.size > 1 &&
                (!uk(e) || (wc.size <= 2 && (g and JaKind.N.bit.inv()) == 0))) c += PRT_START
            // (particles and endings are the commonest words of all: は, が, です)
            val fn = (g and (JaKind.P.bit or JaKind.AUX.bit or JaKind.COP.bit)) != 0
            if (fn && !com && ("*col" in e.jp || "*fam" in e.jp)) c += COL_PRT
            // (a word in another spelling with fewer kana: 切 of 切り isn't 切ない's 切)
            if (e.h != w && !kana && wc.size < e.h.cps().size) c += SHORTER
            if (fn && wc.all { isHira(it) }) c -= FUNC
            // (one hiragana that's not a particle or an ending: こ|とも isn't こと|も)
            else if (wc.size == 1 && isHira(wc[0]) && (g and (JaKind.PRE.bit or JaKind.SUF.bit)) == 0) c += ONE_KANA
            val exp = "exp" in e.jp
            val onlyExp = exp && g == 0
            // (a character JMdict hasn't classed (混 of 混んで))
            if (e.jp.isNotEmpty() && e.jp.all { it == "unc" || it.startsWith("*") }) c += UNCLASSED
            // (an expression made of words and particles (見に行く, ことができる, これは, とする) is its words: kept whole
            // only when nothing else fits; te-form grammar written as one (ても良い) too)
            if (onlyExp || (exp && (e.h.startsWith("て") || e.h.startsWith("で")) && e.h.cps().size > 2)) c += EXP
            else if (exp && phrase(e.h, true)) c += if (com) EXP_MIXED else EXP
            else if (!com && phrase(e.h, false)) c += RARE_PHRASE
            if (g == 0) g = JaKind.N.bit
            out.add(Cand(i, g, c, null))
        }
        // (kana spellings of kanji words are taken below, with what kana words cost)
        for (i in ids(w)) if (!(kana && entry(i).h != w && !kanaOnly(entry(i).h.cps()))) take(i, 0.0)
        if (kana) {
            // (kana: a word written so, or one usually written in kana (脛 → すね); not just any word read so, not a
            // katakana word in hiragana (ますか isn't マスカ), and not with its katakana turned to hiragana)
            val mixed = wc.any { isKata(it) } && wc.any { isHira(it) }
            val kataLetters = hasKatakanaLetter(wc)
            if (!mixed) for (i in idsRead(w)) {
                val e = entry(i)
                val noun = (kinds(e.jp) and (JaKind.N.bit or JaKind.SUF.bit).inv()) == 0
                val veryCommon = common(e) && e.hsk <= 10
                val hKana = kanaOnly(e.h.cps())
                when {
                    e.h == w || (w in e.eq && hKana) -> take(i, 0.0)
                    hKana -> {}
                    // (a kanji word's kana spelling (肝 たん): like a word usually written in kana)
                    w in e.eq -> take(i, UK + (if (wc.size <= 2 && noun && !veryCommon) UK_SHORT else 0.0) + (if (wc.size <= 2 && noun) M_KANA else 0.0))
                    // (a word written in kanji, in hiragana here: ふつう, われわれ, ぜひ; and the commonest two-kana ones: ぼく)
                    !uk(e) && !kataLetters && (wc.size >= 3 || (common(e) && (kinds(e.jp) and JaKind.ADV.bit) != 0)) -> take(i, KANA_READ)
                    !uk(e) && !kataLetters && wc.size == 2 && kinds(e.jp) != JaKind.NUM.bit && common(e) && (e.hsk <= 20 || (kinds(e.jp) and JaKind.SUF.bit) != 0) -> take(i, KANA_READ2)
                    // (a short word in hiragana that's mostly written so but isn't one of the commonest: すね of です|ね)
                    uk(e) && !kataLetters -> take(i, UK + (if (wc.size <= 2 && noun && !veryCommon) UK_SHORT else 0.0))
                }
            }
        }
        wordMemo[w] = out
        return out
    }

    private fun kindOf(c: JaClass, w: String): Int = when (c) {
        JaClass.AdjI, JaClass.AdjII, JaClass.AdjNa -> JaKind.A.bit
        else -> if (w.endsWith("て") || w.endsWith("で")) JaKind.VT.bit else JaKind.V.bit
    }

    /** forms of words (食べた, 書いて, でした) */
    fun forms(w: String): List<Cand> {
        formMemo[w]?.let { return it }
        val out = ArrayList<Cand>()
        val wc = w.cps()
        copula[w]?.let { b -> for (x in words(b)) out.add(Cand(x.e, JaKind.COP.bit, x.cost + FORM - COP_FORM, b)) }
        var first = true
        val prtAfter = prtAfterTe.any { w.endsWith(it) && wc.size > it.cps().size }
        if (!prtAfter) for ((b, end) in JaGrammar.deinflect(w)) {
            // (できる alone is 出来る, not する's)
            if (end == "できる" && wc.size <= 3) continue
            var got = false
            for (x in words(b)) {
                // (a class that has the ending: いらない is 要る, not いる)
                val c = JaGrammar.classOf(entry(x.e))?.first ?: continue
                if (!JaGrammar.fits(c, end)) continue
                // (the verb written so first: 遊んで is 遊ぶ, not 荒む, which can be written 遊む)
                val other = if (entry(x.e).h != b && b.cps().any { isKanji(it) }) OTHER_KANJI else 0.0
                out.add(Cand(x.e, kindOf(c, w), x.cost + FORM + other + (if (first) 0.0 else FORM2), b))
                got = true
            }
            if (got) first = false
        }
        // (ござる, なさる, くださる, いらっしゃる, おっしゃる: い before ます (ございます, いらっしゃいました))
        if (wc.size >= 3) {
            val k = (1 until wc.size - 1).firstOrNull { wc[it] == "い" && wc[it + 1] == "ま" }
            if (k != null) {
                val head = wc.take(k).joinToString(""); val rest = wc.drop(k + 1).joinToString("")
                val dictForm = head + "る"
                for (x in words(dictForm)) {
                    val e = entry(x.e)
                    if (!("v5aru" in e.jp || dictForm.endsWith("ござる") || dictForm.endsWith("さる") || dictForm.endsWith("しゃる"))) continue
                    for (y in forms(head + "り" + rest)) if (y.e == x.e) out.add(y)
                }
            }
        }
        for ((end, te) in spokenEnds) {
            if (!(w.endsWith(end) && wc.size > end.cps().size)) continue
            val st = w.dropLast(end.length) + te
            for (x in forms(st)) if ((x.kinds and JaKind.VT.bit) != 0 || te == "た" || te == "だ") out.add(Cand(x.e, JaKind.V.bit, x.cost + SPOKEN, x.base))
        }
        // (a verb's 連用形 alone: 行き, 亡くし, 見 (見に行く), 食べ (食べ始める))
        if (wc.isNotEmpty()) {
            val last = wc.last()
            for ((u, s) in stems) if (s == last) {
                val b = wc.dropLast(1).joinToString("") + u
                for (x in words(b)) if (JaGrammar.classOf(entry(x.e))?.first is JaClass.Godan) out.add(Cand(x.e, JaKind.V.bit, x.cost + STEM, b))
            }
        }
        for (x in words(w + "る")) if (JaGrammar.classOf(entry(x.e))?.first == JaClass.Ichidan) out.add(Cand(x.e, JaKind.V.bit, x.cost + STEM, w + "る"))
        formMemo[w] = out
        return out
    }

    private class Edge(val j: Int, val kind: Int, val cost: Double, val e: Int?, val base: String?)

    fun split(text: String): List<Piece> {
        val chars = text.cps()
        val n = chars.size
        if (n == 0) return emptyList()
        val longest = minOf(dict.maxLen + 4, 14)
        val edges = Array(n) { ArrayList<Edge>() }
        val runs = chars.map { runOf(it) }
        val all = JaKind.values()
        fun add(i: Int, j: Int, kinds: Int, cost: Double, e: Int?, base: String?) {
            for (k in all) if ((kinds and k.bit) != 0) edges[i].add(Edge(j, k.ordinal, cost, e, base))
        }
        for (i in 0 until n) {
            val k = runs[i]
            if (k == Run.KANJI || k == Run.HIRA || k == Run.KATA) {
                var len = 1
                while (len <= minOf(longest, n - i)) {
                    val last = chars[i + len - 1]
                    if (!jaLetter(last)) break
                    val w = chars.subList(i, i + len).joinToString("")
                    // (a word ending in kanji, then kana that only ends words (住|んで, 会|い): more likely one word)
                    var extra = 0.0
                    if (i + len < n && isKanji(last)) {
                        val next = chars[i + len]
                        var ends = next in okurigana
                        if (next == "く") {
                            val n1 = chars.getOrNull(i + len + 1); val n2 = chars.getOrNull(i + len + 2)
                            // (not くん after a name: 田中くん; but 行くんだ)
                            val kun = n1 == "ん" && !(n2?.let { it in setOf("で", "だ", "じ") } ?: true)
                            ends = !kun
                        }
                        if (ends) extra += OKURI
                    }
                    // (ん of んです, んだ: の said quickly)
                    if (w == "ん" && i + 1 < n && chars[i + 1] in setOf("で", "だ", "じ") && !(i > 0 && chars[i - 1] in setOf("さ", "く", "ゃ"))) extra -= N_DESU
                    for (x in words(w)) add(i, i + len, x.kinds, x.cost + extra, x.e, null)
                    if ((len >= 2 && isHira(last)) || (isKanji(last) && len <= 2)) for (x in forms(w)) add(i, i + len, x.kinds, x.cost, x.e, x.base)
                    len++
                }
            }
            // runs: numbers, letters (one word); katakana and kanji the dictionary may not have (a name)
            if (i == 0 || runs[i - 1] != k) {
                var j = i
                while (j < n && runs[j] == k) j++
                when (k) {
                    Run.DIGIT -> add(i, j, JaKind.NUM.bit, NUM_RUN, null, null)
                    Run.LATIN -> add(i, j, JaKind.N.bit, NUM_RUN, null, null)
                    Run.KATA -> add(i, j, JaKind.N.bit, WORD + KAT_RUN, null, null)
                    Run.KANJI -> {
                        // (a run of kanji as one word only when no kana but a particle or a name's さん follows it)
                        val after = chars.subList(j, minOf(n, j + 3)).joinToString("")
                        val kanaAfter = j < n && isHira(chars[j]) && chars[j] !in particles &&
                            listOf("さん", "くん", "ちゃん", "さま", "たち").none { after.startsWith(it) }
                        if (j - i >= 2 && !kanaAfter) add(i, j, JaKind.N.bit, WORD + KAN_RUN, null, null)
                    }
                    else -> {}
                }
            }
            // (an unknown kanji before kana that only ends words is the start of a word: 飛|んで isn't)
            var okU = if (k == Run.KANJI && i + 1 < n && chars[i + 1] in okurigana) OKURI else 0.0
            // (an unknown kanji that starts a word the dictionary has (逃 of 逃して): that word is likelier)
            if (k == Run.KANJI && edges[i].any { it.e != null && it.j > i + 1 }) okU += STARTS_WORD
            add(i, i + 1, if (k == Run.OTHER) JaKind.X.bit else JaKind.N.bit, (if (k == Run.OTHER) 0.5 else UNKNOWN) + okU, null, null)
        }
        // best[i][kind]: the least cost to reach i ending in a word of that kind, and how
        val kc = all.size
        val best = Array(n + 1) { DoubleArray(kc) { Double.POSITIVE_INFINITY } }
        val backI = Array(n + 1) { IntArray(kc) { -1 } }
        val backK = Array(n + 1) { IntArray(kc) }
        val backE = Array(n + 1) { IntArray(kc) }
        best[0][JaKind.BOS.ordinal] = 0.0
        for (i in 0 until n) {
            for ((ei, ed) in edges[i].withIndex()) {
                for (pg in 0 until kc) {
                    if (best[i][pg] == Double.POSITIVE_INFINITY) continue
                    val c = best[i][pg] + ed.cost + follow[pg][ed.kind]
                    if (c < best[ed.j][ed.kind]) { best[ed.j][ed.kind] = c; backI[ed.j][ed.kind] = i; backK[ed.j][ed.kind] = pg; backE[ed.j][ed.kind] = ei }
                }
            }
        }
        var endK = -1; var endC = Double.POSITIVE_INFINITY
        for (g in 0 until kc) {
            if (best[n][g] == Double.POSITIVE_INFINITY) continue
            val c = best[n][g] + follow[g][JaKind.EOS.ordinal]
            if (c < endC) { endC = c; endK = g }
        }
        if (endK < 0) return listOf(Piece(text, null, null))
        val out = ArrayList<Piece>()
        var j = n; var g = endK
        while (j > 0 && backI[j][g] >= 0) {
            val i = backI[j][g]
            val ed = edges[i][backE[j][g]]
            out.add(Piece(chars.subList(i, j).joinToString(""), ed.e, ed.base, JaKind.values()[ed.kind]))
            val pg = backK[j][g]
            j = i; g = pg
        }
        return tidy(out.reversed())
    }

    // MARK: the particles put right after the cut

    /** [p] a word of the kind given with this spelling (null: the dictionary doesn't have it) */
    private fun wordOf(w: String, kinds: Int): Int? = words(w).filter { (it.kinds and kinds) != 0 }.minByOrNull { it.cost }?.e
        ?: ids(w).firstOrNull()

    /** what the cut leaves unclear, decided by what stands around it: a particle pair taken for a conjunction (これ|では:
     *  で and は), する's し and して after a noun (勉強|し), こと and もの (nouns, not the particles they can also be), の, と, は
     *  taken for rare nouns, and the particles made of several words (について, によって, として) in one piece */
    private fun tidy(ps: List<Piece>): List<Piece> {
        val nounish = setOf(JaKind.N, JaKind.SUF, JaKind.NUM, JaKind.PRE)
        fun p(t: String) = Piece(t, wordOf(t, JaKind.P.bit), null, JaKind.P)
        val out = ArrayList<Piece>()
        var i = 0
        while (i < ps.size) {
            val x = ps[i]
            val before = out.lastOrNull()
            val open = before == null || (before.kind == JaKind.X && before.text !in closing)
            // について, によって, に対して…: one particle
            if (!open) {
                var t = ""; var hit = 0; var whole = ""
                for (j in i until minOf(ps.size, i + 4)) { t += ps[j].text; if (t in compounds) { hit = j + 1; whole = t } }
                if (hit > 0 && ids(whole).ifEmpty { idsRead(whole) }.isNotEmpty()) {
                    val next = ps.getOrNull(hit)
                    val went = whole == "について" && next != null && next.kind in setOf(JaKind.V, JaKind.VT) && next.text.take(1) in setOf("き", "く", "こ", "い", "行", "来")
                    val trying = whole.startsWith("と") && whole != "とともに" && before!!.kind !in nounish && before.kind != JaKind.X
                    if (!went && !trying) {
                        val e = ids(whole).ifEmpty { idsRead(whole) }.first()
                        out.add(Piece(whole, e, null, JaKind.P)); i = hit; continue
                    }
                }
            }
            // の|です cut as ので|す, で|しょう: です (でしょう, でした)
            val after = ps.getOrNull(i + 1)?.text
            val tail = if (x.kind == JaKind.P && x.text in setOf("で", "ので", "んで")) desuTail(after) else null
            if (tail != null) {
                if (x.text != "で") out.add(p(x.text.dropLast(1)))
                val whole = "で" + tail.first
                out.add(Piece(whole, wordOf("です", JaKind.COP.bit), if (whole == "です") null else "です", JaKind.COP))
                if (tail.second.isNotEmpty()) out.add(p(tail.second))
                i += 2; continue
            }
            // (この, その…: not 九 and the like)
            if (x.text in pointing && x.kind != JaKind.D) { out.add(Piece(x.text, wordOf(x.text, JaKind.D.bit), null, JaKind.D)); i++; continue }
            if (x.text == "ほうが" && x.kind == JaKind.N) { out.add(Piece("ほう", wordOf("ほう", JaKind.N.bit), null, JaKind.N)); out.add(p("が")); i++; continue }
            // 春に|なると: なる と, not 鳴門
            if (x.text == "なると" && x.kind == JaKind.N && !open) { out.add(Piece("なる", wordOf("なる", JaKind.V.bit), null, JaKind.V)); out.add(p("と")); i++; continue }
            // 見に行く, 迎えに来た: three words, に in the middle
            val at = if (x.kind == JaKind.V || x.kind == JaKind.VT) maxOf(x.text.indexOf("に行"), x.text.indexOf("に来")) else -1
            if (at > 0) {
                val a = x.text.substring(0, at); val b = x.text.substring(at + 1)
                val f = forms(a).firstOrNull { (it.kinds and JaKind.V.bit) != 0 }
                val g = words(b).firstOrNull { (it.kinds and JaKind.V.bit) != 0 } ?: forms(b).firstOrNull()
                if (f != null && g != null) {
                    out.add(Piece(a, f.e, f.base, JaKind.V)); out.add(p("に")); out.add(Piece(b, g.e, g.base, x.kind)); i++; continue
                }
            }
            // (the よう of ような, ように cut in two)
            if (x.text == "よ" && after == "う") { out.add(Piece("よう", wordOf("よう", JaKind.N.bit), null, JaKind.N)); i += 2; continue }
            when {
                // これ|では, 雨|ですが: a conjunction only at the start of a sentence (or after 、)
                x.kind == JaKind.C && !open && conjSplit.containsKey(x.text) -> {
                    val (a, k, b) = conjSplit.getValue(x.text)
                    out.add(if (k == JaKind.P) p(a) else Piece(a, wordOf(a, k.bit), null, k))
                    out.add(p(b))
                }
                // 勉強|し, 勉強|して: する's
                (x.text == "し" && x.kind != JaKind.V && before != null && (before.kind in nounish || before.kind == JaKind.P || before.kind == JaKind.ADV)) ||
                    (x.text == "して" && x.kind != JaKind.VT && before != null) ->
                    out.add(Piece(x.text, wordOf("する", JaKind.V.bit), "する", if (x.text == "し") JaKind.V else JaKind.VT))
                x.kind == JaKind.P && x.text in notParticles -> out.add(Piece(x.text, wordOf(x.text, JaKind.N.bit), null, JaKind.N))
                // 私|の taken for 野, 猫|と for 斗…; だけ, ほど, のみ as nouns or suffixes
                !open && ((x.text in oneKana && x.kind in setOf(JaKind.N, JaKind.SUF, JaKind.NUM, JaKind.PRE, JaKind.I)) ||
                    (x.text in limits && x.kind in setOf(JaKind.N, JaKind.SUF, JaKind.ADV))) -> out.add(p(x.text))
                x.text == "や" && x.kind == JaKind.COP && !open && i + 1 < ps.size && (ps[i + 1].kind in setOf(JaKind.N, JaKind.D, JaKind.NUM, JaKind.PRE, JaKind.A) || ps[i + 1].text in setOf("、", "，", ",")) -> out.add(p("や"))
                else -> out.add(x)
            }
            i++
        }
        return out
    }
}
