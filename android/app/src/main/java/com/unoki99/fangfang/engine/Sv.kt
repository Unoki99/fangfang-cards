package com.unoki99.fangfang.engine

// MARK: - 瑞典語 (the computer version only): a word's morphemes (詞素), their colours, what each prefix, suffix and
// ending means and does, compounds and forms the dictionary doesn't have. The same as the iPhone app's
// SvMorphology.swift. sv.json (Install/swedish.js, Folkets lexikon) has the same shape as zh.json ("lang": "sv"):
// `tw` is the word's morphemes ("be:p tal:r:tala a:e"), `eq` its forms, `jp` its Chinese meanings, `pos` its class.

/** one morpheme of a Swedish word: its letters, what it is, and for a root the word it comes from (tal → tala). A
 *  phrase (hitta på) has its words' morphemes with a space between them ("_:w"). */
data class SvMorpheme(val id: Int, val text: String, val kind: Kind, val lemma: String = "") {
    enum class Kind(val code: String) { ROOT("r"), PREFIX("p"), SUFFIX("s"), LINK("l"), ENDING("e"), SPACE("w") }

    /** back to sv.json's way of writing it */
    val code: String get() = if (kind == Kind.SPACE) "_:w" else text + ":" + kind.code + (if (lemma.isEmpty()) "" else ":$lemma")
    /** the word to look up for a root (its lemma, or its own letters) */
    val word: String get() = (lemma.ifEmpty { text }).lowercase()
    /** what it is, in Chinese */
    val kindName: String get() = when (kind) {
        Kind.ROOT -> "詞根"; Kind.PREFIX -> "前綴"; Kind.SUFFIX -> "後綴"; Kind.LINK -> "連接音"; Kind.ENDING -> "詞尾"; Kind.SPACE -> ""
    }

    companion object {
        private val byCode = Kind.values().associateBy { it.code }

        /** "text:kind[:lemma]" each (empty strings: none) */
        fun parse(syl: List<String>): List<SvMorpheme> {
            val out = ArrayList<SvMorpheme>()
            for (s in syl) {
                if (s.isEmpty()) continue
                val p = s.split(":")
                if (p.size < 2 || p[0].isEmpty()) continue
                val k = byCode[p[1]] ?: continue
                out.add(SvMorpheme(out.size, if (k == Kind.SPACE) " " else p[0], k, if (p.size > 2) p[2] else ""))
            }
            return out
        }

        /** numbered again from 0 (after putting pieces together) */
        fun renumbered(ms: List<SvMorpheme>): List<SvMorpheme> = ms.mapIndexed { i, m -> m.copy(id = i) }

        /** the stem's -a before another ending is the stem's: tal|a|r → tala|r, köp|a|s → köpa|s, flick|a|n → flicka|n */
        fun mergeA(o: List<SvMorpheme>, lemma: String = ""): List<SvMorpheme> {
            val out = o.toMutableList(); var i = 0
            while (i + 2 < out.size) {
                if (out[i].kind == Kind.ROOT && out[i + 1].kind == Kind.ENDING && out[i + 1].text.lowercase() == "a" && out[i + 2].kind == Kind.ENDING) {
                    val r = out[i]
                    out[i] = r.copy(text = r.text + out[i + 1].text, lemma = r.lemma.ifEmpty { lemma })
                    out.removeAt(i + 1)
                }
                i++
            }
            return renumbered(out)
        }

        // (endings a form can have after the whole word: tala|r, köpa|s, kunna|t, flicka|n)
        private val afterWhole = setOf("r", "s", "t", "d", "de", "da", "ds", "ts", "des", "n", "na", "ns", "rna", "rnas", "dd", "dde", "tt", "nde", "ndes")
        /** the endings of words' forms */
        val formEndings = setOf("a", "e", "er", "ar", "or", "en", "et", "t", "tt", "d", "dd", "de", "dde", "te", "n", "na", "s", "r", "arna",
            "erna", "orna", "ade", "ad", "at", "it", "are", "ast", "aste", "re", "st", "ens", "ets", "ns", "es", "ts", "ds", "des", "tes", "ats", "ades",
            "ande", "ende", "ernas", "arnas", "ornas", "ers", "ars", "ors", "nas")
        // (endings of a strong form: giv|it, tänd|er)
        private val strongEndings = listOf("erna", "arna", "orna", "ernas", "arnas", "ornas", "it", "its", "en", "et", "na", "er", "ar", "or", "ens", "ets", "es")
        private fun vowel(c: String?): Boolean = c != null && c.isNotEmpty() && c in setOf("a", "e", "i", "o", "u", "y", "å", "ä", "ö", "é", "ü")

        /** a form of a word (betalade of betala, kunnat of kunna, vännen of vän, skrivit of skriva): the word's
         *  morphemes, then the rest as an ending; the letters as the form writes them (Hittade). In order: the whole
         *  word and a short ending (tala|r, köpa|s, kunna|t, flicka|n); the word without its ending (köp|er, flick|or);
         *  the word whose last root changed (kän|de of känna, fågl|ar of fågel, gla|tt of glad, giv|it of ge) */
        fun forForm(form: String, lemma: String, ms0: List<SvMorpheme>): List<SvMorpheme> {
            val orig = form.cps()
            val low = orig.joinToString("") { it.lowercase() }
            val ms = ms0.ifEmpty { listOf(SvMorpheme(0, lemma, Kind.ROOT)) }
            fun txt(l: List<SvMorpheme>): String = l.joinToString("") { it.text }.lowercase()
            fun len(s: String) = s.cps().size
            fun starts(l: List<SvMorpheme>): Boolean = l.isNotEmpty() && low.startsWith(txt(l))
            fun merge(o: List<SvMorpheme>): List<SvMorpheme> = mergeA(o, lemma)
            // the letters as the form writes them, and the rest an ending
            fun lay(l0: List<SvMorpheme>, rest0: Boolean): List<SvMorpheme> {
                val list = l0.toMutableList(); var rest = rest0
                val l = list.lastOrNull()
                if (rest && l != null) {
                    val r = low.cps().drop(len(txt(list))).joinToString("")
                    val lt = l.text.lowercase().cps()
                    val c = lt.lastOrNull()
                    val rc = r.cps()
                    // (a doubled last letter is the root's: vän → vänn|en, man → mann|en; a short verb's g / d / v: dra →
                    // drag|it, ta → tag, bli → bliv|it)
                    if ((l.kind == Kind.ROOT || l.kind == Kind.SUFFIX) && c != null && !vowel(c) && rc.size >= 2 && rc[0] == c && r !in formEndings &&
                        lt.getOrNull(lt.size - 2) != c && rc.drop(1).joinToString("") in formEndings) {
                        list[list.size - 1] = l.copy(text = l.text + rc[0], lemma = l.lemma.ifEmpty { l.text })
                    } else if (l.kind == Kind.ROOT && vowel(c) && rc.isNotEmpty() && rc[0] in setOf("g", "d", "v") && r != "d" &&
                        rc.drop(1).joinToString("") in setOf("", "it", "en", "et", "na", "a", "s")) {
                        list[list.size - 1] = l.copy(text = l.text + rc[0], lemma = l.lemma.ifEmpty { l.text })
                    }
                }
                if (txt(list).isEmpty()) rest = true
                val out = ArrayList<SvMorpheme>(); var at = 0
                for (m in list) {
                    val n = len(m.text)
                    if (at + n > orig.size) break
                    out.add(m.copy(text = orig.subList(at, at + n).joinToString("")))
                    at += n
                }
                if (rest && at < orig.size) out.add(SvMorpheme(0, orig.subList(at, orig.size).joinToString(""), Kind.ENDING))
                return renumbered(merge(out))
            }
            if (low == lemma.lowercase()) return lay(ms, false)
            val stem = ms.toMutableList(); var ends = 0
            while (stem.lastOrNull()?.kind == Kind.ENDING) { stem.removeAt(stem.size - 1); ends++ }
            val full = txt(ms)
            // 1. the whole word and a short ending
            if (starts(ms) && len(low) > len(full)) {
                val rest = low.cps().drop(len(full)).joinToString("")
                // (-ande: tal|ande, not tala|nde)
                val l = ms.last()
                if (rest.startsWith("nde") && ends == 0 && l.kind == Kind.ROOT && l.text.lowercase().endsWith("a")) {
                    val out = lay(ms.dropLast(1) + l.copy(text = l.text.dropLast(1), lemma = l.lemma.ifEmpty { lemma }), true).toMutableList()
                    val i = out.size - 1
                    if (i >= 0 && out[i].kind == Kind.ENDING) out[i] = out[i].copy(kind = Kind.SUFFIX)
                    return out
                }
                if (ends == 0 || rest in afterWhole) return lay(ms, true)
            }
            // 2. the word without its ending
            if (starts(stem)) return lay(stem, len(low) > len(txt(stem)))
            // 3. the last root changed: the parts that are there, then that root as the form has it
            var keep = ArrayList<SvMorpheme>()
            for (m in stem) { if (starts(keep + m)) keep.add(m) else break }
            if (keep.size >= stem.size) keep = ArrayList(stem.dropLast(1))
            val at = len(txt(keep))
            val r = stem.getOrNull(keep.size)
            val restAll = low.cps().drop(at).joinToString("")
            // (the word the changed root is: its own, else the rest of the word's)
            val rootWord = r?.let { if (it.lemma.isNotEmpty()) it.lemma else if (keep.size + 1 == stem.size) lemma.cps().drop(at).joinToString("") else it.text } ?: lemma
            val rt = (r?.text ?: lemma).lowercase()
            val tries = ArrayList<String>()
            for (b in (if (len(rt) > 2 && (rt.endsWith("a") || rt.endsWith("e"))) listOf(rt, rt.dropLast(1)) else listOf(rt))) {
                val bc = b.cps()
                val l = bc.lastOrNull() ?: continue
                tries.add(b)
                if (!vowel(l)) tries.add(b + l)                                                           // vän → vänn|en
                if (bc.size > 2 && bc[bc.size - 2] == l && !vowel(l)) tries.add(bc.dropLast(1).joinToString(""))   // känn → kän|de
                if (bc.size > 3 && bc[bc.size - 2] == "e" && l in setOf("l", "n", "r")) tries.add(bc.dropLast(2).joinToString("") + l)   // fågel → fågl|ar
                if (bc.size > 2 && l == "d") tries.add(bc.dropLast(1).joinToString(""))                  // glad → gla|tt
            }
            for (t in tries) {
                if (len(t) < 2 || !restAll.startsWith(t)) continue
                val rest = restAll.cps().drop(len(t)).joinToString("")
                if (rest.isNotEmpty() && rest !in formEndings) continue
                val m0 = r ?: SvMorpheme(0, t, Kind.ROOT)
                val m = m0.copy(text = t, lemma = if (m0.lemma.isEmpty() && m0.text.lowercase() != t) rootWord else m0.lemma)
                return lay(keep + m, rest.isNotEmpty())
            }
            // (a strong form: giv|it, tänd|er; else the form whole: skrev, gick)
            for (e in strongEndings) {
                if (restAll.endsWith(e) && len(restAll) - len(e) >= 3) return lay(keep + SvMorpheme(0, restAll.dropLast(e.length), Kind.ROOT, rootWord), true)
            }
            return lay(keep + SvMorpheme(0, restAll, Kind.ROOT, rootWord), false)
        }
    }
}

/** the colours: two for roots (one after the other in a compound: sjuk|hus), prefixes, suffixes, linking letters,
 *  endings. An affix on an affix takes the colour of the one next to it, darker */
object SvColors {
    val names = listOf("詞根", "第二個詞根", "前綴", "後綴", "連接音", "詞尾")
    val standard = intArrayOf(0xFFFFE991.toInt(), 0xFFFFB36B.toInt(), 0xFF6FE0CF.toInt(), 0xFFFF94C8.toInt(), 0xFFBDBDBD.toInt(), 0xFFC7A6FF.toInt())
    /** the colours chosen (設定), else the standard ones */
    @Volatile var picked: IntArray = standard.copyOf()
    fun color(i: Int): Int = picked.getOrElse(i) { standard[i] }

    private fun base(k: SvMorpheme.Kind): Int = when (k) {
        SvMorpheme.Kind.ROOT -> 0; SvMorpheme.Kind.PREFIX -> 2; SvMorpheme.Kind.SUFFIX -> 3
        SvMorpheme.Kind.LINK, SvMorpheme.Kind.SPACE -> 4; SvMorpheme.Kind.ENDING -> 5
    }

    /** which colour a morpheme takes in its word, and how many steps darker */
    fun style(m: SvMorpheme, ms: List<SvMorpheme>): Pair<Int, Int> {
        val i = ms.indexOfFirst { it.id == m.id }
        if (i < 0) return base(m.kind) to 0
        return when (m.kind) {
            SvMorpheme.Kind.ROOT -> {
                var n = 0; var j = i - 1
                while (j >= 0 && ms[j].kind != SvMorpheme.Kind.SPACE) { if (ms[j].kind == SvMorpheme.Kind.ROOT) n++; j-- }
                (if (n % 2 == 0) 0 else 1) to 0
            }
            SvMorpheme.Kind.PREFIX -> {
                var d = 0; var j = i + 1
                while (j < ms.size && ms[j].kind == SvMorpheme.Kind.PREFIX) { d++; j++ }
                2 to d
            }
            SvMorpheme.Kind.SUFFIX, SvMorpheme.Kind.ENDING -> {
                var st = i
                while (st > 0 && (ms[st - 1].kind == SvMorpheme.Kind.SUFFIX || ms[st - 1].kind == SvMorpheme.Kind.ENDING)) st--
                base(ms[st].kind) to (i - st)
            }
            else -> 4 to 0
        }
    }

    /** a colour a few steps darker (ARGB) */
    fun shade(c: Int, depth: Int): Int {
        if (depth <= 0) return c
        val r = ((c shr 16) and 0xFF) / 255f; val g = ((c shr 8) and 0xFF) / 255f; val b = (c and 0xFF) / 255f
        val max = maxOf(r, g, b); val min = minOf(r, g, b); val d = max - min
        var h = when {
            d == 0f -> 0f
            max == r -> ((g - b) / d) % 6f
            max == g -> (b - r) / d + 2f
            else -> (r - g) / d + 4f
        } / 6f
        if (h < 0) h += 1f
        val s0 = if (max == 0f) 0f else d / max
        val f = Math.pow(0.74, depth.toDouble()).toFloat()
        val s = minOf(1f, s0 * (1 + 0.18f * depth)); val v = max * f
        // (back to RGB)
        val hh = h * 6f; val sector = hh.toInt() % 6; val fr = hh - hh.toInt()
        val p = v * (1 - s); val q = v * (1 - s * fr); val t = v * (1 - s * (1 - fr))
        val (rr, gg, bb) = when (sector) { 0 -> Triple(v, t, p); 1 -> Triple(q, v, p); 2 -> Triple(p, v, t); 3 -> Triple(p, q, v); 4 -> Triple(t, p, v); else -> Triple(v, p, q) }
        return (c and 0xFF000000.toInt()) or ((rr * 255).toInt().coerceIn(0, 255) shl 16) or ((gg * 255).toInt().coerceIn(0, 255) shl 8) or (bb * 255).toInt().coerceIn(0, 255)
    }

    fun colorOf(m: SvMorpheme, ms: List<SvMorpheme>): Int { val (i, d) = style(m, ms); return shade(color(i), d) }

    /** the morphemes as coloured text (one morpheme: in `base`) */
    fun styledOf(ms: List<SvMorpheme>, base: Int?, colours: Boolean): Styled {
        val b = StyledBuilder()
        val many = ms.count { it.kind != SvMorpheme.Kind.SPACE } > 1
        for (m in ms) b.add(m.text, if (colours && many && m.kind != SvMorpheme.Kind.SPACE) colorOf(m, ms) else base)
        return b.build()
    }

    /** the morphemes with a hyphen between them (be-tal-a), each in its colour */
    fun hyphened(ms: List<SvMorpheme>, base: Int?, colours: Boolean, dash: Int?): Styled {
        val b = StyledBuilder()
        for ((i, m) in ms.withIndex()) {
            if (m.kind == SvMorpheme.Kind.SPACE) { b.add(" ", base); continue }
            if (i > 0 && ms[i - 1].kind != SvMorpheme.Kind.SPACE) b.add("-", dash)
            b.add(m.text, if (colours && ms.size > 1) colorOf(m, ms) else base)
        }
        return b.build()
    }
}

/** what a prefix, suffix, linking letter or ending means and does (Chinese; what it does; English; an example) */
class SvAffix(val zh: String, val does: String, val en: String, val ex: String) {
    /** its English in short (in, into; -ness, -ity) */
    val enShort: String get() = en.substringBefore(":").substringBefore(" (").trim()
    /** its meaning in short, in the language the meanings are shown in (設定 → 瑞典語的意思: 只有英文 → English) */
    val gloss: String get() = if (SvGuess.show == 2) enShort else zh
}

object SvAffixes {
    /** two-letter words that are parts of compounds (te|fat, el|ljus, halv|ö) */
    val twoLetter = setOf("te", "el", "is", "ek", "ko", "tå", "kö", "by", "ö", "å", "år", "ål", "öl", "ox", "bo", "sy", "bi", "ås", "ur", "ug", "rå", "ny")
    /** one of these can start a word that nothing else explains (ny|måne) */
    val short = setOf("te", "el", "is", "ek", "tå", "by", "ö", "år", "öl", "ås", "rå", "ny")
    val prefixes: Map<String, SvAffix> = mapOf(
        "o" to SvAffix("不、非", "加在形容詞或名詞前面，意思變成相反。", "un-, not: turns the meaning into its opposite", "lycklig 幸福 → olycklig 不幸"),
        "be" to SvAffix("（使動）", "把動詞變成及物動詞，或把名詞、形容詞變成動詞：對某物做某事。", "makes a verb take an object, or makes a verb of a noun or adjective", "tala 說 → betala 付錢；fri 自由 → befria 解放"),
        "för" to SvAffix("使…、過度、提前", "把形容詞或名詞變成動詞（使變得…），或表示過頭、在前。", "makes verbs (make something…), or means too much / before", "bättre 更好 → förbättra 改善"),
        "an" to SvAffix("向、對", "表示朝向、接觸或開始，常見於從德語借來的詞。", "towards, on (often in words from German)", "komma 來 → ankomma 到達"),
        "av" to SvAffix("離開、去掉", "表示分開、去除、結束。", "off, away, from", "bryta 折 → avbryta 打斷"),
        "in" to SvAffix("進、入", "表示向裡面。", "in, into", "gång 走 → ingång 入口"),
        "ut" to SvAffix("出、外", "表示向外面或做完。", "out", "gång 走 → utgång 出口"),
        "upp" to SvAffix("上、起", "表示向上、開始或完成。", "up", "gång 走 → uppgång 上升"),
        "till" to SvAffix("向、加", "表示到某處、加上或屬於。", "to, towards, added", "gång 走 → tillgång 取得、資源"),
        "över" to SvAffix("上方、超過", "表示在上面、越過或太多。", "over, above, too much", "gång 走 → övergång 過渡"),
        "under" to SvAffix("下方、不足", "表示在下面、少於。", "under, below", "gång 走 → undergång 滅亡"),
        "efter" to SvAffix("之後", "表示在後面、跟隨。", "after", "middag 午餐 → eftermiddag 下午"),
        "före" to SvAffix("之前", "表示在前面、先。", "before, fore-", "gå 走 → föregå 先於"),
        "fram" to SvAffix("向前", "表示向前、出來。", "forward, forth", "steg 步 → framsteg 進步"),
        "om" to SvAffix("重新、圍繞", "表示再一次、改變或環繞。", "re-, around, about", "göra 做 → omgöra 重做"),
        "mot" to SvAffix("相對、反", "表示對著、反對。", "against, counter-", "gift 毒 → motgift 解毒劑"),
        "med" to SvAffix("一起", "表示共同、跟隨。", "with, co-", "arbetare 工人 → medarbetare 同事"),
        "miss" to SvAffix("錯、失", "表示做錯或不好。", "mis-, wrongly", "förstå 了解 → missförstå 誤會"),
        "sam" to SvAffix("共同", "表示一起、合作。", "together, co-", "arbete 工作 → samarbete 合作"),
        "sär" to SvAffix("分開、特別", "表示分開或特殊。", "apart, special", "skilja 分 → särskilja 區分"),
        "van" to SvAffix("不好、錯", "表示不正確、不好的。", "mis-, bad", "tro 信仰 → vantro 不信"),
        "åter" to SvAffix("再、回", "表示再一次或回來。", "re-, back", "seende 見 → återseende 重逢"),
        "ur" to SvAffix("原、最初；出", "表示最早的、原始的，或向外。", "original, primeval; out of", "skog 森林 → urskog 原始森林"),
        "er" to SvAffix("（得到）", "表示得到、達到（從德語借來）。", "gain, achieve (from German)", "känna 知道 → erkänna 承認"),
        "ge" to SvAffix("（集合、完成）", "從德語借來的前綴，常沒有獨立意思。", "a prefix from German, often without its own meaning", "gemensam 共同的、gestalt 形狀"),
        "bi" to SvAffix("旁、副", "表示次要的、在旁邊的。", "by-, secondary", "sak 事 → bisak 次要的事"),
        "all" to SvAffix("全、非常", "表示全部或非常。", "all-, very", "makt 力量 → allmakt 全能"),
        "icke" to SvAffix("非", "表示不是、沒有。", "non-", "rökare 吸菸者 → icke-rökare 不吸菸的人"),
        "anti" to SvAffix("反", "表示反對、對抗。", "anti-", "kropp 身體 → antikropp 抗體"),
        "super" to SvAffix("超", "表示超過、非常。", "super-", "makt 力量 → supermakt 超級大國"),
        "mini" to SvAffix("小、迷你", "表示很小。", "mini-", "buss 巴士 → minibuss 小巴"),
        "multi" to SvAffix("多", "表示很多。", "multi-", "kulturell 文化的 → multikulturell 多元文化的"),
        "inter" to SvAffix("之間、國際", "表示在…之間。", "inter-, between", "nationell 國家的 → internationell 國際的"),
        "ex" to SvAffix("前、出", "表示以前的，或向外。", "ex-, former; out", "man 丈夫 → exman 前夫"),
        "re" to SvAffix("再、回", "表示再一次或回來。", "re-, again", "agera 行動 → reagera 反應"),
        "pre" to SvAffix("前", "表示之前。", "pre-, before", "historisk 歷史的 → prehistorisk 史前的"),
        "post" to SvAffix("後", "表示之後。", "post-, after", "modern 現代的 → postmodern 後現代的"),
        "sub" to SvAffix("下、次", "表示在下面、次一級。", "sub-, under", "kultur 文化 → subkultur 次文化"),
        "trans" to SvAffix("跨、越過", "表示穿過、轉到另一邊。", "trans-, across", "atlantisk 大西洋的 → transatlantisk 跨大西洋的"),
        "ned" to SvAffix("下、往下", "表示向下或減少。", "down", "gång 走 → nedgång 下降"),
        "ner" to SvAffix("下、往下", "ned- 的口語形式：向下。", "down (spoken form of ned-)", "ladda 裝 → nerladdning 下載"),
        "genom" to SvAffix("穿過、徹底", "表示穿過，或從頭到尾做完。", "through", "gå 走 → genomgå 經歷、檢查"),
        "hem" to SvAffix("家、回家", "表示家裡的，或回家。", "home", "resa 旅行 → hemresa 回家的旅程"),
        "bort" to SvAffix("離開、掉", "表示離開、去掉或消失。", "away, off", "resa 旅行 → bortresa 出門遠行"),
        "åt" to SvAffix("向、對", "表示朝向或針對某物。", "at, towards", "gärd 作為 → åtgärd 措施"),
        "sönder" to SvAffix("碎、壞", "表示弄壞、成碎片。", "to pieces, broken", "slagen 打過的 → sönderslagen 打碎的"),
        "de" to SvAffix("去除、反", "外來前綴：表示去掉或相反。", "de-: removing, reversing", "montera 安裝 → demontera 拆卸"),
        "dis" to SvAffix("不、分", "外來前綴：表示不、分開。", "dis-", "kvalificera 使合格 → diskvalificera 取消資格"),
        "bio" to SvAffix("生物、生命", "和生命、生物有關。", "bio-, life", "kemi 化學 → biokemi 生物化學"),
        "foto" to SvAffix("光、照片", "和光或照片有關。", "photo-", "kopia 副本 → fotokopia 影印本"),
        "mikro" to SvAffix("微", "表示很小。", "micro-", "våg 波 → mikrovåg 微波"),
        "makro" to SvAffix("宏觀、巨", "表示很大、整體的。", "macro-", "ekonomi 經濟 → makroekonomi 總體經濟學"),
        "tele" to SvAffix("遠", "表示遠距離。", "tele-, far", "kommunikation 通訊 → telekommunikation 電信"),
        "eko" to SvAffix("生態", "和環境、生態有關。", "eco-", "turism 觀光 → ekoturism 生態旅遊"),
        "geo" to SvAffix("地", "和地球、土地有關。", "geo-, earth", "fysik 物理 → geofysik 地球物理學"),
        "hyper" to SvAffix("超、過度", "表示太多、超過。", "hyper-", "aktiv 活躍的 → hyperaktiv 過動的"),
        "extra" to SvAffix("額外、特別", "表示額外的或特別的。", "extra", "jobb 工作 → extrajobb 兼差"),
        "psyko" to SvAffix("心理", "和心理、精神有關。", "psycho-", "terapi 治療 → psykoterapi 心理治療"),
        "euro" to SvAffix("歐洲", "和歐洲或歐元有關。", "Euro-", "zon 區 → eurozon 歐元區"),
        "ultra" to SvAffix("極、超", "表示極端、超過。", "ultra-", "ljud 聲音 → ultraljud 超音波"),
        "kontra" to SvAffix("反、對抗", "表示相反、對抗。", "counter-", "produktiv 有成效的 → kontraproduktiv 適得其反的"),
        "stereo" to SvAffix("立體", "表示立體的、兩聲道的。", "stereo-", "ljud 聲音 → stereoljud 立體聲"),
        "semi" to SvAffix("半", "表示一半、部分。", "semi-", "final 決賽 → semifinal 準決賽"),
        "neuro" to SvAffix("神經", "和神經有關。", "neuro-", "kirurg 外科醫生 → neurokirurg 神經外科醫生"),
        "pseudo" to SvAffix("假、偽", "表示假的、只是看起來像。", "pseudo-, false", "vetenskap 科學 → pseudovetenskap 偽科學"),
        "kvasi" to SvAffix("準、假", "表示看似如此，其實不完全是。", "quasi-", "vetenskaplig 科學的 → kvasivetenskaplig 偽科學的"),
        "auto" to SvAffix("自", "表示自己的、自動的。", "auto-, self", "biografi 傳記 → autobiografi 自傳"),
        "neo" to SvAffix("新", "表示新的、新派的。", "neo-, new", "klassicism 古典主義 → neoklassicism 新古典主義"),
        "ärke" to SvAffix("首、極", "表示最高的，或極端的。", "arch-", "biskop 主教 → ärkebiskop 大主教；fiende 敵人 → ärkefiende 死敵"),
        "mega" to SvAffix("巨", "表示非常大。", "mega-", "stad 城市 → megastad 超大城市"),
        "aero" to SvAffix("空氣、航空", "和空氣、飛行有關。", "aero-", "dynamik 動力學 → aerodynamik 空氣動力學"),
        "anglo" to SvAffix("英國", "和英國、英語有關。", "Anglo-", "saxisk 撒克遜的 → anglosaxisk 盎格魯撒克遜的"),
        "mono" to SvAffix("單", "表示一個、單一。", "mono-", "kultur 文化、栽培 → monokultur 單一栽培"),
        "poly" to SvAffix("多", "表示很多。", "poly-", "teknisk 技術的 → polyteknisk 綜合技術的"),
        "proto" to SvAffix("原、最初", "表示最早的、原型的。", "proto-", "typ 類型 → prototyp 原型"),
    )

    val suffixes: Map<String, SvAffix> = mapOf(
        "het" to SvAffix("…性、…度", "把形容詞變成名詞（en-詞）：那種性質、狀態。", "-ness, -ity: makes a noun of an adjective", "fri 自由的 → frihet 自由"),
        "ning" to SvAffix("…的行為、結果", "把動詞變成名詞（en-詞）：那個動作或它的結果。", "-ing, -tion: makes a noun of a verb", "öppna 打開 → öppning 開口"),
        "ing" to SvAffix("…的行為、結果", "把動詞變成名詞（en-詞）：那個動作或它的結果。", "-ing: makes a noun of a verb", "parkera 停車 → parkering 停車場"),
        "are" to SvAffix("…的人、…器", "把動詞變成名詞（en-詞）：做這件事的人或工具。", "-er: the one who does it, or a tool", "läsa 讀 → läsare 讀者"),
        "ande" to SvAffix("…的人；…中的", "動詞的現在分詞：正在做的（形容詞），或做這件事的人、這個動作（名詞）。", "-ing (present participle), or a noun of a verb", "studera 讀書 → studerande 學生"),
        "ende" to SvAffix("…的人；…中的", "動詞的現在分詞（長母音結尾的動詞）：正在做的，或那個動作。", "-ing (present participle of verbs in a long vowel)", "bo 住 → boende 住所、居民"),
        "lig" to SvAffix("…的、像…的", "把名詞或動詞變成形容詞。", "-ly, -ful: makes an adjective", "vän 朋友 → vänlig 友善的"),
        "ig" to SvAffix("有…的、多…的", "把名詞變成形容詞：有那樣東西的。", "-y: makes an adjective of a noun", "sol 太陽 → solig 晴朗的"),
        "isk" to SvAffix("…的、…式的", "把名詞變成形容詞：屬於、像那樣的。", "-ic, -ish: makes an adjective", "Kina 中國 → kinesisk 中國的"),
        "bar" to SvAffix("可以…的", "把動詞變成形容詞：可以被那樣做的。", "-able: can be done", "äta 吃 → ätbar 可以吃的"),
        "sam" to SvAffix("有…傾向的", "把動詞或名詞變成形容詞：常常那樣、有那種性質的。", "-some, -ful: tending to", "arbeta 工作 → arbetsam 勤勞的"),
        "lös" to SvAffix("沒有…的、無…", "把名詞變成形容詞：沒有那樣東西的。", "-less: without", "arbete 工作 → arbetslös 失業的"),
        "fri" to SvAffix("無…的、免…", "把名詞變成形容詞：沒有、不用…的。", "-free: without", "alkohol 酒精 → alkoholfri 無酒精的"),
        "full" to SvAffix("充滿…的", "把名詞變成形容詞：有很多那樣東西的。", "-ful: full of", "hopp 希望 → hoppfull 充滿希望的"),
        "aktig" to SvAffix("像…的、有點…", "把名詞或形容詞變成形容詞：像那樣的、帶一點那樣的。", "-ish, -like", "barn 小孩 → barnaktig 幼稚的"),
        "mässig" to SvAffix("依…的、…方面的", "把名詞變成形容詞：按照、關於那樣東西的。", "according to, -wise", "regel 規則 → regelmässig 有規律的"),
        "skap" to SvAffix("…關係、…身分、…感", "把名詞或形容詞變成名詞（ett-詞）：一種關係、狀態或群體。", "-ship: a relation, state or group", "vän 朋友 → vänskap 友誼"),
        "dom" to SvAffix("…狀態、…時期", "把名詞或形容詞變成名詞（en-詞）：狀態、時期或領域。", "-dom, -hood", "ung 年輕 → ungdom 青春、青年"),
        "else" to SvAffix("…的行為、結果", "把動詞變成名詞（en- 或 ett-詞）：動作或它的結果。", "makes a noun of a verb (the act or its result)", "röra 動 → rörelse 運動"),
        "nad" to SvAffix("…的行為、結果", "把動詞變成名詞（en-詞）。", "makes a noun of a verb", "bygga 建 → byggnad 建築"),
        "d" to SvAffix("…的狀態、結果", "-nad 加在 -na 結尾的動詞後面時只剩 -d：把動詞變成名詞（en-詞）。", "-nad after a verb in -na: makes a noun of the verb", "svullna 腫起來 → svullnad 腫塊；tystna 安靜下來 → tystnad 安靜"),
        "eri" to SvAffix("…店、…業、…行為", "把名詞或動詞變成名詞（ett-詞）：地方、行業或一種行為。", "-ery: a place, trade or activity", "baka 烘焙 → bageri 麵包店"),
        "era" to SvAffix("（動詞）", "把外來的詞變成動詞（重音在 e 上）。", "makes a verb (often of words from other languages)", "studie 研究 → studera 讀書"),
        "ering" to SvAffix("…的行為", "-era 動詞的名詞：那個動作。", "the noun of an -era verb", "reparera 修理 → reparering 修理"),
        "tion" to SvAffix("…的行為、結果", "外來的名詞後綴（en-詞），常和 -era 動詞成對。", "-tion (from Latin)", "informera 告知 → information 資訊"),
        "sion" to SvAffix("…的行為、結果", "外來的名詞後綴（en-詞）。", "-sion (from Latin)", "diskutera 討論 → diskussion 討論"),
        "itet" to SvAffix("…性", "外來的名詞後綴（en-詞）：性質。", "-ity (from Latin)", "aktiv 活躍的 → aktivitet 活動"),
        "ism" to SvAffix("…主義", "名詞後綴（en-詞）：思想、主義。", "-ism", "social 社會的 → socialism 社會主義"),
        "ist" to SvAffix("…者、…家", "名詞後綴（en-詞）：做這件事或信這個主義的人。", "-ist: a person", "gitarr 吉他 → gitarrist 吉他手"),
        "inna" to SvAffix("女…", "把指人的名詞變成女性的。", "-ess: a woman", "lärare 老師 → lärarinna 女老師"),
        "ska" to SvAffix("女…；…語", "表示女性，或語言、學問。", "a woman; a language", "sångare 歌手 → sångerska 女歌手"),
        "ör" to SvAffix("…者", "外來的名詞後綴（en-詞）：做這件事的人。", "-eur, -or: a person", "regissera 導演 → regissör 導演"),
        "vis" to SvAffix("以…方式、按…", "把名詞或形容詞變成副詞：用那種方式、一個一個地。", "-wise, -ly: makes an adverb", "steg 步 → stegvis 逐步地"),
        "ar" to SvAffix("…的人（複合詞裡）", "-are（做…的人）放在複合詞前面時寫成 -ar-。", "-are (the one who does it) as the first part of a compound", "arbetare 工人 → arbetarrörelse 勞工運動"),
    )

    val links: Map<String, SvAffix> = mapOf(
        "s" to SvAffix("（連接音）", "複合詞的兩個詞中間加的 -s-，本身沒有意思，只是把兩個詞接起來（前面的詞常已是複合詞，或以 -ing、-het、-tion 等結尾）。", "a linking -s- between the parts of a compound: no meaning of its own", "arbete + plats → arbetsplats 工作地點"),
        "e" to SvAffix("（連接音）", "複合詞的兩個詞中間加的 -e-，本身沒有意思。", "a linking -e-: no meaning of its own", "（較少見，多在舊詞裡）"),
        "a" to SvAffix("（連接音）", "複合詞的兩個詞中間加的 -a-，本身沒有意思（多是古老的用法）。", "a linking -a-: no meaning of its own", "gäst + bud → gästabud 宴會"),
        "u" to SvAffix("（連接音）", "複合詞的兩個詞中間加的 -u-，本身沒有意思（前面的詞原來以 -a 結尾）。", "a linking -u-: no meaning of its own", "gata + korsning → gatukorsning 十字路口"),
        "o" to SvAffix("（連接音）", "複合詞的兩個詞中間加的 -o-，本身沒有意思（前面的詞原來以 -a 結尾）。", "a linking -o-: no meaning of its own", "kvinna + rörelse → kvinnorörelse 婦女運動"),
        "es" to SvAffix("（連接音）", "複合詞的兩個詞中間加的 -es-，本身沒有意思。", "a linking -es-: no meaning of its own", "（很少見）"),
    )

    /** the endings: each with the kinds of word it goes on (v a verb, n a noun, a an adjective, d an adverb); the
     *  same ending means different things on different words (-t: har talat, ett stort hus, området) */
    val endingList: List<Triple<String, String, SvAffix>> = listOf(
        Triple("a", "v", SvAffix("（不定式）", "動詞的原形詞尾（第二、三、四類動詞）。變化時換成別的詞尾：-er（現在）、-de／-te（過去）、-t（完成）。", "the infinitive ending of a verb", "köp-a 買 → köper、köpte、har köpt")),
        Triple("a", "a", SvAffix("形容詞的複數或限定形", "修飾複數名詞，或用在 den／det／de 和所有格後面。", "the plural or definite form of an adjective", "stor 大 → stora bilar、den stora bilen")),
        Triple("a", "n", SvAffix("（en-詞的 -a）", "很多 en-詞以 -a 結尾，複數把 -a 換成 -or。", "the -a of many en-words (plural -or)", "flicka 女孩 → flickor")),
        Triple("r", "v", SvAffix("現在式", "原形以母音結尾的動詞（第一、三類）加 -r 是現在式。", "the present tense (of verbs ending in a vowel)", "tala 說 → talar；bo 住 → bor")),
        Triple("r", "n", SvAffix("複數", "以母音結尾的名詞，複數加 -r。", "the plural (of nouns ending in a vowel)", "sko 鞋 → skor；studie 研究 → studier")),
        Triple("er", "v", SvAffix("現在式", "第二類動詞：原形的 -a 換成 -er。", "the present tense (verbs like köpa)", "köpa 買 → köper；läsa 讀 → läser")),
        Triple("er", "n", SvAffix("複數（第三類）", "很多名詞（常是外來詞，或重音在最後）複數加 -er，有時母音也變。", "the plural (third declension)", "sak 事 → saker；museum 博物館 → museer；hand 手 → händer")),
        Triple("ar", "n", SvAffix("複數（第二類）", "很多 en-詞（單音節，或以 -e、-el、-en、-er 結尾）複數加 -ar。", "the plural (second declension)", "bil 車 → bilar；pojke 男孩 → pojkar")),
        Triple("ar", "v", SvAffix("現在式", "第一類動詞的現在式。", "the present tense (first group)", "tala 說 → talar")),
        Triple("or", "n", SvAffix("複數（第一類）", "以 -a 結尾的 en-詞：複數把 -a 換成 -or。", "the plural (first declension: -a → -or)", "flicka 女孩 → flickor；kvinna 女人 → kvinnor")),
        Triple("de", "v", SvAffix("過去式；過去分詞的複數", "第一類和以有聲音結尾的第二類動詞，過去式加 -de。同一個形式也是 -d 分詞的複數或限定形。", "the past tense; also the plural / definite past participle", "tala 說 → talade 說了；höra 聽 → hörde；de målade väggarna 漆過的牆")),
        Triple("te", "v", SvAffix("過去式", "詞幹以無聲子音（k、p、s、t）結尾的第二類動詞，過去式加 -te。", "the past tense (after k, p, s, t)", "köpa 買 → köpte；läsa 讀 → läste")),
        Triple("dde", "v", SvAffix("過去式", "以長母音結尾的動詞（第三類），過去式加 -dde。", "the past tense (verbs ending in a long vowel)", "bo 住 → bodde；tro 相信 → trodde")),
        Triple("e", "v", SvAffix("過去式（-de 的一部分）", "詞幹以 -d 結尾時，過去式 -de 只寫 -e。", "the past tense: -de written -e after a d", "vända 轉 → vände；använda 使用 → använde")),
        Triple("t", "v", SvAffix("完成式（supinum）；過去分詞的 ett-形", "和 har／hade 一起：已經…了。同一個形式也是修飾 ett-詞的過去分詞。", "the supine (har …t); also the past participle for ett-words", "tala 說 → har talat；köpa 買 → har köpt、ett köpt hus")),
        Triple("tt", "v", SvAffix("完成式（supinum）", "以長母音結尾的動詞，完成式加 -tt。", "the supine (verbs ending in a long vowel)", "bo 住 → har bott；gå 走 → har gått")),
        Triple("it", "v", SvAffix("完成式（supinum，強變化）", "強變化動詞（第四類）的完成式。", "the supine of strong verbs", "skriva 寫 → har skrivit；dricka 喝 → har druckit")),
        Triple("at", "v", SvAffix("完成式（supinum）", "第一類動詞的完成式（-a + -t）。", "the supine (first group)", "tala 說 → har talat")),
        Triple("d", "v", SvAffix("過去分詞（被…的）", "第一、二類動詞的過去分詞（修飾 en-詞，或用在 är／blir 後面）：被…的、已…的。", "the past participle (-ed)", "bevisa 證明 → bevisad 被證明的；höra 聽 → hörd")),
        Triple("ad", "v", SvAffix("過去分詞（被…的）", "第一類動詞的過去分詞：被…的、已…的。", "the past participle (first group)", "tala 說 → talad")),
        Triple("dd", "v", SvAffix("過去分詞（被…的）", "以長母音結尾的動詞的過去分詞。", "the past participle (verbs ending in a long vowel)", "bo 住 → bebodd 有人住的；klä 穿 → klädd")),
        Triple("ade", "v", SvAffix("過去式", "第一類動詞的過去式（-a + -de）。", "the past tense (first group)", "tala 說 → talade")),
        Triple("da", "v", SvAffix("過去分詞的複數或限定形", "-d 過去分詞修飾複數名詞，或用在 den／det／de 後面。", "the plural / definite past participle", "höra 聽 → hörda；bygga 蓋 → byggda hus")),
        Triple("ta", "v", SvAffix("過去分詞的複數或限定形", "-t 過去分詞修飾複數名詞，或用在 den／det／de 後面。", "the plural / definite past participle", "köpa 買 → köpta saker")),
        Triple("dda", "v", SvAffix("過去分詞的複數或限定形", "-dd 過去分詞的複數或限定形。", "the plural / definite past participle", "klä 穿 → klädda")),
        Triple("en", "v", SvAffix("過去分詞（強變化，en-形）", "強變化動詞（第四類）的過去分詞：被…的。", "the past participle of strong verbs", "skriva 寫 → skriven 寫好的；bjuda 邀請 → bjuden")),
        Triple("et", "v", SvAffix("過去分詞（強變化，ett-形）", "強變化動詞的過去分詞，修飾 ett-詞。", "the past participle of strong verbs, for ett-words", "skriva 寫 → ett skrivet brev")),
        Triple("na", "v", SvAffix("過去分詞（強變化）的複數", "強變化動詞的過去分詞修飾複數名詞，或用在 den／det／de 後面。", "the plural / definite past participle of strong verbs", "skriva 寫 → skrivna brev")),
        Triple("s", "v", SvAffix("被動式；相互、異態動詞", "動詞加 -s：被…（被動），或互相…；有些動詞本來就以 -s 結尾（hoppas 希望）。", "the passive (-s), or a verb that is always in -s", "tala 說 → talas 被說；träffa 碰見 → träffas 見面")),
        Triple("es", "v", SvAffix("被動式（現在）", "第二類動詞的現在式被動（較正式）。", "the passive present (verbs like köpa)", "köpa 買 → köpes 出售（被買）")),
        Triple("ts", "v", SvAffix("完成式的被動", "完成式（-t）加 -s：已經被…了。", "the supine of the passive (har …ts)", "tala 說 → har talats 已經被說過")),
        Triple("des", "v", SvAffix("過去式的被動", "過去式（-de）加 -s：被…了。", "the past passive", "tala 說 → talades 被說了")),
        Triple("tes", "v", SvAffix("過去式的被動", "過去式（-te）加 -s：被…了。", "the past passive", "köpa 買 → köptes 被買了")),
        Triple("its", "v", SvAffix("完成式的被動（強變化）", "強變化動詞的完成式（-it）加 -s。", "the supine of the passive, strong verbs", "skriva 寫 → har skrivits 已經被寫了")),
        Triple("ande", "v", SvAffix("現在分詞", "動詞的現在分詞：正在…的。", "the present participle (-ing)", "le 笑 → leende 微笑的")),
        Triple("en", "n", SvAffix("單數限定形（en-詞），或 ett-詞複數的限定形", "en-詞加 -en：那個…。以子音結尾的 ett-詞，複數的限定形也加 -en。", "the definite (the …) of en-words; the definite plural of ett-words", "bil 車 → bilen 那輛車；hus 房子 → husen 那些房子")),
        Triple("n", "n", SvAffix("限定形；ett-詞的複數", "以母音結尾的 en-詞加 -n 是限定形（那個…）；以母音結尾的 ett-詞加 -n 是複數。", "the definite of words ending in a vowel; the plural of ett-words ending in a vowel", "flicka 女孩 → flickan 那個女孩；äpple 蘋果 → äpplen 蘋果（複數）")),
        Triple("et", "n", SvAffix("單數限定形（ett-詞）", "以子音結尾的 ett-詞加 -et：那個…。", "the definite (the …) of ett-words", "hus 房子 → huset 那棟房子")),
        Triple("t", "n", SvAffix("單數限定形（ett-詞）", "以母音結尾的 ett-詞加 -t：那個…。", "the definite of ett-words ending in a vowel", "äpple 蘋果 → äpplet；område 地區 → området")),
        Triple("na", "n", SvAffix("複數的限定形", "加在複數後面：那些…。", "the definite plural (the …s)", "äpplen 蘋果 → äpplena；bilar 車 → bilarna")),
        Triple("arna", "n", SvAffix("複數的限定形", "複數 -ar 加限定的 -na：那些…。", "the definite plural (the …s)", "bil 車 → bilarna 那些車")),
        Triple("orna", "n", SvAffix("複數的限定形", "複數 -or 加限定的 -na：那些…。", "the definite plural (the …s)", "flicka 女孩 → flickorna")),
        Triple("erna", "n", SvAffix("複數的限定形", "複數 -er 加限定的 -na：那些…。", "the definite plural (the …s)", "sak 事 → sakerna")),
        Triple("rna", "n", SvAffix("複數的限定形", "複數 -r 加限定的 -na：那些…。", "the definite plural (the …s)", "sko 鞋 → skorna")),
        Triple("ena", "n", SvAffix("複數的限定形（ett-詞）", "以 -n 結尾的複數加 -a，或 ett-詞的複數限定形。", "the definite plural of ett-words", "äpple 蘋果 → äpplena；huvud 頭 → huvudena")),
        Triple("s", "n", SvAffix("所有格（…的）", "名詞或名字加 -s：「…的」。", "the genitive ('s)", "Anna → Annas bok 安娜的書；bilen → bilens motor")),
        Triple("ens", "n", SvAffix("限定形的所有格", "限定形 -en 加所有格 -s：那個…的。", "the definite genitive (the …'s)", "bil 車 → bilens 那輛車的")),
        Triple("ets", "n", SvAffix("限定形的所有格", "限定形 -et 加所有格 -s：那個…的。", "the definite genitive (the …'s)", "hus 房子 → husets 那棟房子的")),
        Triple("ns", "n", SvAffix("限定形的所有格", "限定形 -n 加所有格 -s：那個…的。", "the definite genitive (the …'s)", "flicka 女孩 → flickans 那個女孩的")),
        Triple("arnas", "n", SvAffix("複數限定形的所有格", "那些…的。", "the definite plural genitive (the …s')", "bil 車 → bilarnas 那些車的")),
        Triple("ornas", "n", SvAffix("複數限定形的所有格", "那些…的。", "the definite plural genitive (the …s')", "flicka 女孩 → flickornas")),
        Triple("ernas", "n", SvAffix("複數限定形的所有格", "那些…的。", "the definite plural genitive (the …s')", "sak 事 → sakernas")),
        Triple("e", "n", SvAffix("（詞尾 -e）", "很多 en-詞以 -e 結尾，複數常把 -e 換成 -ar。", "the -e of many en-words (plural -ar)", "pojke 男孩 → pojkar")),
        Triple("t", "ad", SvAffix("中性（ett-詞），或副詞", "形容詞修飾 ett-詞時加 -t；同一個形式也常當副詞用（…地）。", "the neuter (for ett-words); also the adverb (-ly)", "stor 大 → ett stort hus；snabb 快 → snabbt 很快地")),
        Triple("tt", "ad", SvAffix("中性（ett-詞），或副詞", "以長母音或 -d 結尾的形容詞，中性加 -tt。", "the neuter (adjectives ending in a long vowel or -d)", "ny 新 → nytt；glad 高興 → glatt")),
        Triple("e", "a", SvAffix("限定形（男性）；-ad 分詞的複數", "形容詞在 den 後面指男性時用 -e；以 -ad 結尾的分詞，複數或限定形也加 -e。", "the definite (masculine); the plural of participles in -ad", "den gamle mannen 那位老人；älskad 被愛的 → älskade")),
        Triple("are", "ad", SvAffix("更…（比較級）", "加在形容詞或副詞後面，變成比較級：「更…」。", "-er: the comparative (more …)", "sen 晚 → senare 更晚；snabb 快 → snabbare")),
        Triple("re", "ad", SvAffix("更…（比較級）", "少數形容詞的比較級只加 -re（母音常會變）。", "-er: the comparative of a few adjectives", "hög 高 → högre；stor 大 → större")),
        Triple("ast", "ad", SvAffix("最…（最高級）", "加在形容詞或副詞後面，變成最高級：「最…」。", "-est: the superlative (most …)", "sen 晚 → senast；snabb 快 → snabbast")),
        Triple("st", "ad", SvAffix("最…（最高級）", "少數形容詞的最高級只加 -st。", "-est: the superlative of a few adjectives", "hög 高 → högst；stor 大 → störst")),
        Triple("aste", "a", SvAffix("最…（最高級，限定形）", "最高級的限定形，用在 den／det／de 或所有格後面。", "-est, the definite form (den snabbaste)", "snabb 快 → den snabbaste")),
        Triple("ste", "a", SvAffix("最…（最高級，限定形）", "-st 最高級的限定形。", "-est, the definite form", "hög 高 → den högste")),
        Triple("en", "a", SvAffix("（形容詞的 -en）", "以 -en 結尾的形容詞，中性把 -en 換成 -et，複數換成 -na。", "the -en of adjectives like öppen", "öppen 開的 → öppet、öppna")),
        Triple("et", "a", SvAffix("中性（-en 形容詞）", "以 -en 結尾的形容詞，中性是 -et。", "the neuter of adjectives in -en", "öppen 開的 → öppet；liten 小 → litet")),
        Triple("na", "a", SvAffix("複數或限定形（-en 形容詞）", "以 -en 結尾的形容詞，複數或限定形是 -na。", "the plural / definite of adjectives in -en", "öppen 開的 → öppna")),
        Triple("s", "a", SvAffix("所有格（…的）", "形容詞當名詞用時加 -s：「…的」。", "the genitive", "de gamlas 老人們的")),
    )
    /** what a suffix makes of the word (n, v, a, d) */
    val suffixTo: Map<String, Char> = mapOf("het" to 'n', "ning" to 'n', "ing" to 'n', "are" to 'n', "ande" to 'a', "ende" to 'a', "lig" to 'a', "ig" to 'a', "isk" to 'a', "bar" to 'a', "sam" to 'a', "lös" to 'a', "fri" to 'a', "full" to 'a', "aktig" to 'a', "mässig" to 'a', "skap" to 'n', "dom" to 'n', "else" to 'n', "nad" to 'n', "d" to 'n', "eri" to 'n', "era" to 'v', "ering" to 'n', "tion" to 'n', "sion" to 'n', "itet" to 'n', "ism" to 'n', "ist" to 'n', "inna" to 'n', "ska" to 'n', "ör" to 'n', "vis" to 'd', "ar" to 'n')

    /** an ending's meaning on a word of the kinds `on` (empty: whichever comes first) */
    fun ending(t: String, on: Set<Char>): SvAffix? {
        val l = endingList.filter { it.first == t }
        return (l.firstOrNull { e -> e.second.any { it in on } } ?: l.firstOrNull())?.third
    }

    /** a suffix's meaning: as written, or with its last letter doubled before an ending (aktsamm|a) */
    fun suffix(t: String): SvAffix? = suffixes[t] ?: if (t.length > 2 && t[t.length - 1] == t[t.length - 2]) suffixes[t.dropLast(1)] else null

    fun of(m: SvMorpheme, on: Set<Char> = emptySet()): SvAffix? {
        val t = m.text.lowercase()
        return when (m.kind) {
            SvMorpheme.Kind.PREFIX -> prefixes[t]; SvMorpheme.Kind.SUFFIX -> suffix(t)
            SvMorpheme.Kind.LINK -> links[t]; SvMorpheme.Kind.ENDING -> ending(t, on)
            else -> null
        }
    }
}

/** 瑞典語: the kinds of word a word is (v a verb, n a noun, a an adjective, d an adverb) */
fun ZhDict.svWordKinds(w: String): Set<Char> {
    val es = svEntries(w)
    val own = es.filter { it.h.lowercase() == w }
    val out = HashSet<Char>()
    for (e in own.ifEmpty { es }) for (p in e.pos) when (p) {
        "動詞" -> out.add('v'); "名詞", "專有名詞" -> out.add('n'); "形容詞", "序數詞", "代名詞" -> out.add('a'); "副詞" -> out.add('d')
    }
    return out
}

/** the kinds of word that what comes before the i-th part is: its root's word's, or what its last suffix makes
 *  (läs|ning|en: a noun) */
fun ZhDict.svKinds(before: Int, ms: List<SvMorpheme>): Set<Char> {
    var k: Set<Char> = emptySet()
    for (m in ms.take(before)) when (m.kind) {
        SvMorpheme.Kind.SPACE, SvMorpheme.Kind.LINK -> k = emptySet()
        SvMorpheme.Kind.ROOT -> k = svWordKinds(m.word)
        SvMorpheme.Kind.SUFFIX -> { val t = m.text.lowercase(); (SvAffixes.suffixTo[t] ?: SvAffixes.suffixTo[t.dropLast(1)])?.let { k = setOf(it) } }
        else -> {}
    }
    return k
}

/** what a part of a word means and does, for the word it's on (an ending: -t on a verb, an adjective, a noun);
 *  hint: the kinds of word the whole is a form of, when that's known */
fun ZhDict.svAffix(m: SvMorpheme, ms: List<SvMorpheme>, hint: Set<Char> = emptySet()): SvAffix? {
    if (m.kind != SvMorpheme.Kind.ENDING) return SvAffixes.of(m)
    val i = ms.indexOfFirst { it.id == m.id }.let { if (it < 0) ms.size else it }
    var on = svKinds(i, ms)
    if (on.isEmpty()) on = hint else if (on.any { it in hint }) on = on.intersect(hint)
    return SvAffixes.of(m, on)
}

// MARK: words the dictionary doesn't have

/** one part of a compound: a word of the dictionary (entry), or a linking letter between two */
data class SvPart(val text: String, val entry: Int?, val link: Boolean)

/** a word class, for the rules: noun, verb, adjective, adverb; ANY: the dictionary doesn't say */
enum class SvCls(val label: String) {
    N("名詞"), V("動詞"), A("形容詞"), D("副詞"), ANY("");
    companion object {
        fun of(pos: List<String>): List<SvCls> {
            val out = ArrayList<SvCls>()
            for (p in pos) when (p) {
                "名詞", "專有名詞" -> out.add(N); "動詞" -> out.add(V); "形容詞", "序數詞" -> out.add(A); "副詞" -> out.add(D)
            }
            return out.ifEmpty { listOf(ANY) }
        }
    }
}

/** a suffix or ending the rules know: what it's added to, what the word is then, and what it does */
class SvRule(val text: String, val kind: SvMorpheme.Kind, val from: List<SvCls>, val to: SvCls, val zh: String, val en: String)

object SvRules {
    private val E = SvMorpheme.Kind.ENDING
    private val S = SvMorpheme.Kind.SUFFIX
    private fun r(t: String, k: SvMorpheme.Kind, f: List<SvCls>, to: SvCls, zh: String, en: String) = SvRule(t, k, f, to, zh, en)
    private val n = listOf(SvCls.N); private val v = listOf(SvCls.V); private val a = listOf(SvCls.A)
    val all: List<SvRule> = listOf(
        // nouns' endings
        r("arna", E, n, SvCls.N, "名詞複數的限定形（the …s）", "plural, definite (the …s)"),
        r("erna", E, n, SvCls.N, "名詞複數的限定形（the …s）", "plural, definite (the …s)"),
        r("orna", E, n, SvCls.N, "名詞複數的限定形（the …s）", "plural, definite (the …s)"),
        r("ar", E, n, SvCls.N, "名詞複數", "plural"),
        r("er", E, n, SvCls.N, "名詞複數", "plural"),
        r("or", E, n, SvCls.N, "名詞複數", "plural"),
        r("na", E, n, SvCls.N, "名詞複數的限定形", "plural, definite"),
        r("en", E, n, SvCls.N, "名詞單數的限定形（en-詞：the）", "singular, definite (en-word: the)"),
        r("et", E, n, SvCls.N, "名詞單數的限定形（ett-詞：the）", "singular, definite (ett-word: the)"),
        r("n", E, n, SvCls.N, "名詞的限定形（the）", "definite (the)"),
        r("t", E, n, SvCls.N, "名詞單數的限定形（ett-詞：the）", "singular, definite (ett-word: the)"),
        r("s", E, n, SvCls.N, "所有格（…的）", "genitive ('s)"),
        // adjectives' endings
        r("t", E, a, SvCls.A, "形容詞的中性（ett-詞）或副詞", "neuter (ett-word), or an adverb"),
        r("a", E, a, SvCls.A, "形容詞的複數或限定形", "plural or definite"),
        r("e", E, a, SvCls.A, "形容詞的限定形（男性）", "definite (masculine)"),
        r("are", E, listOf(SvCls.A, SvCls.D), SvCls.A, "比較級（更…）", "comparative (more …)"),
        r("ast", E, listOf(SvCls.A, SvCls.D), SvCls.A, "最高級（最…）", "superlative (most …)"),
        r("aste", E, a, SvCls.A, "最高級的限定形（最…的）", "superlative, definite"),
        // verbs' endings
        r("ar", E, v, SvCls.V, "動詞現在式", "present tense"),
        r("er", E, v, SvCls.V, "動詞現在式", "present tense"),
        r("r", E, v, SvCls.V, "動詞現在式", "present tense"),
        r("ade", E, v, SvCls.V, "動詞過去式", "past tense"),
        r("de", E, v, SvCls.V, "動詞過去式", "past tense"),
        r("te", E, v, SvCls.V, "動詞過去式", "past tense"),
        r("at", E, v, SvCls.V, "動詞完成式（har …at）", "supine (har …at)"),
        r("it", E, v, SvCls.V, "動詞完成式（har …it）", "supine (har …it)"),
        r("s", E, v, SvCls.V, "被動或相互（-s 動詞）", "passive or reciprocal (-s)"),
        r("ad", E, v, SvCls.A, "過去分詞（被…的）", "past participle"),
        r("en", E, v, SvCls.A, "過去分詞（被…的）", "past participle"),
        // suffixes that make another kind of word
        r("ande", S, v, SvCls.N, "把動詞變成名詞：那個動作（…的行為）", "makes a noun of a verb: the act"),
        r("ende", S, v, SvCls.N, "把動詞變成名詞：那個動作（…的行為）", "makes a noun of a verb: the act"),
        r("ning", S, v, SvCls.N, "把動詞變成名詞：動作或它的結果", "makes a noun of a verb: the act or its result"),
        r("ing", S, v, SvCls.N, "把動詞變成名詞：動作或它的結果", "makes a noun of a verb: the act or its result"),
        r("are", S, v, SvCls.N, "把動詞變成名詞：做這件事的人或工具", "makes a noun of a verb: one who does it"),
        r("else", S, v, SvCls.N, "把動詞變成名詞：動作或它的結果", "makes a noun of a verb"),
        r("nad", S, v, SvCls.N, "把動詞變成名詞：動作或它的結果", "makes a noun of a verb"),
        r("eri", S, listOf(SvCls.V, SvCls.N), SvCls.N, "名詞：地方、行業或一種行為", "a place, trade or activity"),
        r("bar", S, v, SvCls.A, "把動詞變成形容詞：可以被…的", "makes an adjective of a verb: can be done"),
        r("sam", S, listOf(SvCls.V, SvCls.N), SvCls.A, "變成形容詞：有…傾向的", "makes an adjective: tending to"),
        r("het", S, a, SvCls.N, "把形容詞變成名詞：…性、…度", "makes a noun of an adjective: -ness"),
        r("lig", S, listOf(SvCls.N, SvCls.V), SvCls.A, "變成形容詞：…的、像…的", "makes an adjective: -ly, -ful"),
        r("ig", S, n, SvCls.A, "把名詞變成形容詞：有…的", "makes an adjective of a noun: -y"),
        r("isk", S, n, SvCls.A, "把名詞變成形容詞：…的、…式的", "makes an adjective of a noun: -ic"),
        r("lös", S, n, SvCls.A, "把名詞變成形容詞：沒有…的", "makes an adjective of a noun: -less"),
        r("fri", S, n, SvCls.A, "把名詞變成形容詞：無…的", "makes an adjective of a noun: -free"),
        r("full", S, n, SvCls.A, "把名詞變成形容詞：充滿…的", "makes an adjective of a noun: -ful"),
        r("aktig", S, listOf(SvCls.N, SvCls.A), SvCls.A, "變成形容詞：像…的、有點…", "makes an adjective: -ish"),
        r("mässig", S, n, SvCls.A, "把名詞變成形容詞：依…的、…方面的", "makes an adjective of a noun: -wise"),
        r("skap", S, listOf(SvCls.N, SvCls.A), SvCls.N, "變成名詞：…關係、…身分", "makes a noun: -ship"),
        r("dom", S, listOf(SvCls.A, SvCls.N), SvCls.N, "變成名詞：…狀態、…時期", "makes a noun: -dom, -hood"),
        r("itet", S, a, SvCls.N, "把形容詞變成名詞：…性", "makes a noun of an adjective: -ity"),
        r("ism", S, listOf(SvCls.A, SvCls.N), SvCls.N, "變成名詞：…主義", "makes a noun: -ism"),
        r("ist", S, n, SvCls.N, "名詞：…者、…家", "a person: -ist"),
        r("inna", S, n, SvCls.N, "名詞：女…", "a woman: -ess"),
        r("vis", S, listOf(SvCls.N, SvCls.A), SvCls.D, "變成副詞：以…方式、按…", "makes an adverb: -wise"),
        r("era", S, n, SvCls.V, "把名詞變成動詞", "makes a verb of a noun"),
    )
}

/** one step of working a word out: the suffix or ending added, what it does, and what the word is then */
data class SvStep(val text: String, val kind: SvMorpheme.Kind, val zh: String, val en: String, val cls: SvCls)

/** a word worked out: its base (one dictionary word, or a compound of several), what was added to it, and its
 *  morphemes; cost: how much is guessed (the fewer the better); adj: letters added to or taken off a base */
data class SvEstimate(val ms: List<SvMorpheme>, val cls: SvCls, val parts: List<SvPart>, val steps: List<SvStep>, val cost: Int, val adj: Int = 0)

/** 瑞典語: 華語 meanings guessed from the English ones (marked ≈ in sv.json): shown or not (設定 → 瑞典語) */
object SvGuess {
    @Volatile var on = true
    /** 瑞典語的意思: 0 中文和英文, 1 只有中文 (English only when there's no Chinese), 2 只有英文 */
    @Volatile var show = 0
}

/** 瑞典語: the Chinese meanings (the guessed ones only when 設定 says), searched (shown or not) */
val ZhEntry.svZhAll: List<String> get() { if (isEnWord) return jp; val g = SvGuess.on; return jp.mapNotNull { if (it.startsWith("＋")) null else if (it.startsWith("≈")) (if (g) it.drop(1) else null) else it } }
/** 瑞典語: more Chinese words for the same meanings (guessed from the English): shown with 更多, and found when searching */
val ZhEntry.svZhMore: List<String> get() = if (isEnWord || !SvGuess.on) emptyList() else jp.mapNotNull { if (it.startsWith("＋")) it.drop(1) else null }
/** 瑞典語: the Chinese meanings shown (none: 設定 says English only) */
val ZhEntry.svZh: List<String> get() = if (isEnWord) (if (EngineSettings.enShowZh) enZhLines.map { it.second }.distinct() else emptyList()) else if (SvGuess.show == 2) emptyList() else svZhAll
/** (they're guessed from the English) */
val ZhEntry.svZhGuessed: Boolean get() = !isEnWord && SvGuess.show != 2 && SvGuess.on && (jp.firstOrNull()?.startsWith("≈") ?: false)
/** 瑞典語, 只有中文: the English meanings not shown (when there are Chinese ones to show instead). 英語: 設定 doesn't show
 *  英文 (and there's Chinese or Swedish to show instead) */
val ZhEntry.svHideEnglish: Boolean get() = if (isEnWord) !(EngineSettings.enShowEn || (!EngineSettings.enShowZh && !EngineSettings.enShowSv)) && (svZh.isNotEmpty() || enSv.isNotEmpty())
    else SvGuess.show == 1 && svZh.isNotEmpty()
/** a 英語 word */
val ZhEntry.isEnWord: Boolean get() = Lang.isEnKey(k)
/** 英語: the Swedish words shown (設定 → 英語 → 瑞典文) */
val ZhEntry.enSv: List<String> get() = if (isEnWord && EngineSettings.enShowSv) sw else emptyList()

/** 瑞典語: the words the last search found through the English of a 華語 word (their entries say so) */
class SvVia(val zh: String, val en: String) {
    companion object { @Volatile var found: Map<String, SvVia> = emptyMap() }
}

/** a word as written in a sentence: the punctuation before it, the word, the punctuation after it */
fun svSplitWord(s: String): Triple<String, String, String> {
    val lead = s.takeWhile { !it.isLetterOrDigit() }
    val rest = s.drop(lead.length)
    val tail = rest.reversed().takeWhile { !it.isLetterOrDigit() }.reversed()
    return Triple(lead, rest.dropLast(tail.length), tail)
}

// MARK: the dictionary's side

/** 瑞典語, when the dictionary is read: -are and -ast(e) on an adjective or adverb are its comparative and superlative
 *  (sen|are), not -are of a person (läs|are); splits that make two words better; o- that isn't "not"; -ning that's
 *  -ing on a verb in -n; verbs made of a short verb (omhänder|ta); a phrase without morphemes of its own gets its
 *  words'. (the entries' morphemes, `tw`, are changed) */
internal fun svFix(es: List<ZhEntry>, byPlain: Map<String, List<Int>>, partsToo: Boolean = true) {
    if (!partsToo) {
        for (e in es) if (e.h.contains(" ") && SvMorpheme.parse(e.tw).isEmpty()) svPhrase(e.h, es, byPlain)?.let { e.tw = it }
        return
    }
    fun idx(w: String) = byPlain[w.lowercase()] ?: emptyList()
    val orig = es.map { it.tw }
    fun describes(w: String) = idx(w).any { i -> es[i].pos.any { it == "形容詞" || it == "副詞" } }
    fun noun(e: ZhEntry) = e.pos.contains("名詞") || e.pos.contains("動詞")
    for (e in es) {
        if (e.h.contains(" ")) continue
        val ms = SvMorpheme.parse(e.tw).toMutableList()
        val low = e.h.lowercase()
        val last = ms.lastOrNull()
        if (last != null && last.kind == SvMorpheme.Kind.SUFFIX && last.text.lowercase() == "are" && ms.size >= 2 && !noun(e)) {
            val stem = ms.dropLast(1).joinToString("") { it.text }
            if (e.pos.any { it == "形容詞" || it == "副詞" } || describes(stem) || describes(ms[ms.size - 2].word)) {
                ms[ms.size - 1] = last.copy(kind = SvMorpheme.Kind.ENDING)
                e.tw = ms.map { it.code }
            }
        } else if (ms.isEmpty() && !noun(e)) {
            for (end in listOf("aste", "ast", "are")) {
                if (!(low.endsWith(end) && low.length > end.length + 1)) continue
                val stem = e.h.dropLast(end.length)
                if (describes(stem)) { e.tw = listOf(stem + ":r:" + stem.lowercase(), e.h.takeLast(end.length) + ":e"); break }
            }
        }
    }
    fun headword(w: String) = idx(w).any { es[it].h.lowercase() == w.lowercase() && !es[it].h.contains(" ") }
    // splits that make two words better: det|s|amma → det|samma, allt|ing → all|ting
    for (e in es) {
        val ms = SvMorpheme.parse(e.tw).toMutableList()
        if (ms.size < 2) continue
        var changed = false
        var j = 0
        while (j + 1 < ms.size) {
            if (ms[j].kind == SvMorpheme.Kind.LINK && ms[j].text.lowercase() == "s" && ms[j + 1].kind == SvMorpheme.Kind.ROOT && j > 0 &&
                headword("s" + ms[j + 1].text) && ms[j + 1].text.length >= 3) {
                val t = ms[j].text + ms[j + 1].text
                ms[j + 1] = ms[j + 1].copy(text = t, lemma = t.lowercase())
                ms.removeAt(j)
                changed = true
                continue
            }
            if (ms[j].kind == SvMorpheme.Kind.ROOT && ms[j + 1].kind == SvMorpheme.Kind.SUFFIX && ms[j].text.length >= 4 && j + 2 == ms.size) {
                val x = ms[j].text; val sfx = ms[j + 1].text
                val a = x.dropLast(1); val w2 = x.takeLast(1) + sfx
                if (a.length >= 3 && w2.length >= 4 && headword(a) && headword(w2)) {
                    ms[j] = ms[j].copy(text = a, lemma = a.lowercase())
                    ms[j + 1] = SvMorpheme(0, w2, SvMorpheme.Kind.ROOT, w2.lowercase())
                    changed = true
                }
            }
            j++
        }
        if (changed) e.tw = SvMorpheme.renumbered(ms).map { it.code }
    }
    // o- that isn't "not": only where the dictionary has the o-word both ways (ovan "above" and o|van)
    val negative = Regex("\\b(un|in|im|ir|il|non|dis|mis)\\w|\\bnot\\b|\\bwithout\\b|\\bno\\b|\\bbad|不|非|無|沒|未|失", RegexOption.IGNORE_CASE)
    fun negated(e: ZhEntry) = negative.containsMatchIn((listOf(e.en ?: "") + e.jp.filter { !it.startsWith("＋") }).joinToString(" "))
    fun bothWays(w: String): Boolean {
        val l = idx(w).map { es[it] }.filter { it.h.lowercase() == w.lowercase() }
        return l.any { !negated(it) } && l.any { negated(it) }
    }
    for (e in es) {
        val ms = SvMorpheme.parse(e.tw).toMutableList()
        if (ms.size < 2 || ms[0].kind != SvMorpheme.Kind.PREFIX || ms[0].text.lowercase() != "o" || ms[1].kind != SvMorpheme.Kind.ROOT) continue
        if (!bothWays("o" + ms[1].text) || negated(e)) continue
        val t = ms[0].text + ms[1].text
        ms[1] = ms[1].copy(text = t, lemma = t.lowercase())
        ms.removeAt(0)
        e.tw = SvMorpheme.renumbered(ms).map { it.code }
    }
    // -ning that's -ing on a verb ending in -n (var|ning → varn|ing: varna, not vara)
    fun verb(w: String) = idx(w).any { es[it].pos.contains("動詞") && es[it].h.lowercase() == w.lowercase() }
    for (e in es) {
        val ms = SvMorpheme.parse(e.tw).toMutableList()
        if (ms.size < 2) continue
        var changed = false
        for (j in 1 until ms.size) {
            if (ms[j].kind == SvMorpheme.Kind.SUFFIX && ms[j].text.lowercase() == "ning" && ms[j - 1].kind == SvMorpheme.Kind.ROOT) {
                val stem = ms[j - 1].text + "n"
                if (verb(stem + "a")) {
                    ms[j - 1] = ms[j - 1].copy(text = stem, lemma = (stem + "a").lowercase())
                    ms[j] = ms[j].copy(text = ms[j].text.drop(1))
                    changed = true
                }
            }
        }
        if (changed) e.tw = ms.map { it.code }
    }
    // verbs made of a short verb (omhänder|ta, an|ta, upp|dra): its forms say so (omhändertog)
    val short = listOf("ta" to "tog", "dra" to "drog", "ge" to "gav", "be" to "bad", "gå" to "gick", "se" to "såg",
        "få" to "fick", "stå" to "stod", "slå" to "slog", "dö" to "dog", "le" to "log")
    val prefixesLong = SvAffixes.prefixes.keys.sortedByDescending { it.length }
    for ((i, e) in es.withIndex()) {
        if (!e.pos.contains("動詞") || e.h.contains(" ")) continue
        val low = e.h.lowercase()
        val ms = SvMorpheme.parse(e.tw)
        if (!(ms.isEmpty() || ms.last().kind == SvMorpheme.Kind.ENDING)) continue
        for ((v, past) in short) {
            if (!(low.endsWith(v) && low.length > v.length + 1)) continue
            val front = e.h.dropLast(v.length)
            if (!e.eq.any { it.lowercase().replace("|", "") == front.lowercase() + past }) continue
            var pm = svWordMorphemes(front, es, idx(front), orig)
            if (pm.isEmpty()) {
                val fl = front.lowercase()
                val p = prefixesLong.firstOrNull { fl.startsWith(it) && fl.length - it.length >= 3 && idx(fl.drop(it.length)).isNotEmpty() }
                pm = if (p != null) listOf(SvMorpheme(0, front.take(p.length), SvMorpheme.Kind.PREFIX), SvMorpheme(0, front.drop(p.length), SvMorpheme.Kind.ROOT))
                else listOf(SvMorpheme(0, front, SvMorpheme.Kind.ROOT))
            }
            es[i].tw = (pm + SvMorpheme(0, e.h.takeLast(v.length), SvMorpheme.Kind.ROOT, v)).map { it.code }
            break
        }
    }
    for (e in es) if (e.h.contains(" ") && SvMorpheme.parse(e.tw).isEmpty()) svPhrase(e.h, es, byPlain)?.let { e.tw = it }
}

/** 瑞典語: a phrase without morphemes of its own (hitta på, skiljer sig): each word's, a space between them */
internal fun svPhrase(h: String, es: List<ZhEntry>, byPlain: Map<String, List<Int>>): List<String>? {
    val words = h.split(" ").filter { it.isNotEmpty() }
    if (words.size < 2) return null
    val out = ArrayList<SvMorpheme>()
    for ((i, w) in words.withIndex()) {
        if (i > 0) out.add(SvMorpheme(0, " ", SvMorpheme.Kind.SPACE))
        val ms = svWordMorphemes(w, es, byPlain[w.lowercase()] ?: emptyList())
        out.addAll(ms.ifEmpty { listOf(SvMorpheme(0, w, SvMorpheme.Kind.ROOT)) })
    }
    return out.map { it.code }
}

/** 瑞典語: a word as written (Hittade, bilarna, på): the morphemes of the entry it's the word or a form of (the form's
 *  ending added), in its own letters; [] when the dictionary doesn't have it. (tws: the morphemes to use, when they're
 *  being changed) */
internal fun svWordMorphemes(w: String, es: List<ZhEntry>, idx: List<Int>, tws: List<List<String>>? = null): List<SvMorpheme> {
    if (w.isEmpty() || idx.isEmpty()) return emptyList()
    val low = w.lowercase()
    val i = idx.firstOrNull { es[it].h.lowercase() == low && !es[it].h.contains(" ") } ?: idx.firstOrNull { !es[it].h.contains(" ") } ?: return emptyList()
    val e = es[i]
    val ms = SvMorpheme.parse(tws?.getOrNull(i) ?: e.tw)
    if (e.h.lowercase() == low) {
        if (ms.isEmpty()) return listOf(SvMorpheme(0, w, SvMorpheme.Kind.ROOT))
        if (ms.joinToString("") { it.text }.lowercase() == low) return SvMorpheme.forForm(w, e.h, ms)
        return listOf(SvMorpheme(0, w, SvMorpheme.Kind.ROOT))
    }
    return SvMorpheme.forForm(w, e.h, ms)
}

// MARK: ZhDict (瑞典語)

/** 瑞典語: the entries of a word (or one of its forms) */
fun ZhDict.svEntries(word: String): List<ZhEntry> = svIndices(word).map { entries[it] }

/** 瑞典語: the other words with the same morpheme (the same root, or the same prefix or suffix), common ones first */
fun ZhDict.svWords(m: SvMorpheme, except: String, limit: Int = 60): List<ZhEntry> {
    val out = ArrayList<ZhEntry>()
    val t = m.text.lowercase(); val w = m.word
    for (e in entries) {
        if (e.k == except) continue
        for (o in SvMorpheme.parse(e.tw)) {
            if (o.kind != m.kind) continue
            val same = if (m.kind == SvMorpheme.Kind.ROOT) (o.word == w || o.text.lowercase() == t) else o.text.lowercase() == t
            if (same) { out.add(e); break }
        }
        if (out.size >= limit) break
    }
    return out
}

/** 瑞典語: a word the dictionary has without its parts (jobbigt, Arvsfonden), its parts worked out by the rules
 *  ("text:kind" each; [] when there's nothing to work out); kept */
fun ZhDict.svWordSyl(w: String): List<String> {
    if (!isSv || isEn || svFinal || w.length < 5 || w.contains(" ")) return emptyList()
    svSylCache[w]?.let { return it }
    val est = svEstimate(w, skipSelf = true)
    val out = if (est != null && est.ms.size > 1) est.ms.map { it.code } else emptyList()
    if (svSylCache.size > 6000) svSylCache.clear()
    svSylCache[w] = out
    return out
}

/** 瑞典語: a word as written in a sentence, in its morphemes (Hittade → Hitt|ade; a compound the dictionary doesn't
 *  have: its parts', varning|s|område|t); [] when it can't be worked out */
fun ZhDict.svMorphemes(w: String): List<SvMorpheme> {
    // (英語: no morphemes)
    if (isEn) return emptyList()
    val r = svWordMorphemes(w, entries, svIndices(w))
    if (r.isNotEmpty()) return r
    svCache[w]?.let { return it }
    val est = svEstimate(w)
    val out = if (est != null) est.ms else svInflected(w)?.let { i -> SvMorpheme.forForm(w, entries[i].h, SvMorpheme.parse(entries[i].tw)) } ?: emptyList()
    if (svCache.size > 4000) svCache.clear()
    svCache[w] = out
    return out
}

/** 瑞典語: a sentence with each word in its morphemes' colours (hyphens: split, sam-tyck-lig-a); punctuation and
 *  words the dictionary doesn't have in `base` */
fun ZhDict.svSentence(text: String, hyphens: Boolean, base: Int?, colours: Boolean = EngineSettings.toneSystem != 0, dash: Int? = 0xB38E8E93.toInt()): Styled {
    // (英語: no morphemes, the sentence as it is)
    if (isEn) return styled(text, base)
    val b = StyledBuilder()
    for ((li, line) in text.split("\n").withIndex()) {
        if (li > 0) b.add("\n", base)
        for ((n, t) in line.split(" ").filter { it.isNotEmpty() }.withIndex()) {
            if (n > 0) b.add(" ", base)
            val (lead, core, tail) = svSplitWord(t)
            b.add(lead, base)
            val ms = if (core.isEmpty()) emptyList() else svMorphemes(core)
            if (ms.size > 1 && hyphens) for (seg in SvColors.hyphened(ms, base, colours, dash)) b.add(seg.t, seg.c)
            else if (ms.size > 1) for (seg in SvColors.styledOf(ms, base, colours)) b.add(seg.t, seg.c)
            else b.add(core, base)
            b.add(tail, base)
        }
    }
    return b.build()
}

/** 瑞典語: a word the dictionary doesn't have, split into words it has: each part before another is a word (varning) or
 *  a word without its last -a / -e (flick|vän ← flicka), a linking letter (s, e, a, u, o) may come between two, and the
 *  last part is a word or one of its forms (området). The fewest parts win, then the fewest linking letters, then the
 *  longest first part. null: no way to split it into two words or more */
fun ZhDict.svCompound(word: String, skipWhole: Boolean = false): List<SvPart>? {
    val orig = word.cps()
    val low = word.lowercase().cps()
    val n = low.size
    if (n < 6 || n > 40 || low.size != orig.size || low.contains(" ")) return null
    fun key(a: Int, b: Int) = low.subList(a, b).joinToString("")
    fun shown(a: Int, b: Int) = orig.subList(a, b).joinToString("")
    fun headword(s: String): Int? = svIndices(s).firstOrNull { entries[it].h.lowercase() == s && !entries[it].h.contains(" ") }
    // (a first part of two letters only from the words that make compounds: te|fat)
    fun front(s: String): Int? = if (s.length <= 2 && s !in SvAffixes.twoLetter) null else headword(s) ?: headword(s + "a") ?: headword(s + "e")
    // (a form of a shorter word first: områden → område + n)
    fun last(s: String): Int? {
        svIndices(s).firstOrNull { val h = entries[it].h.lowercase(); h.length < s.length && s.startsWith(h) && !h.contains(" ") }?.let { return it }
        return headword(s) ?: svIndices(s).firstOrNull { !entries[it].h.contains(" ") } ?: if (s.length >= 5) svFormOf(s) else null
    }
    fun words(c: List<SvPart>) = c.count { !it.link }
    fun links(c: List<SvPart>) = c.count { it.link }
    fun better(c: List<SvPart>, t: List<SvPart>?): Boolean {
        if (t == null) return true
        if (words(c) != words(t)) return words(c) < words(t)
        if (links(c) != links(t)) return links(c) < links(t)
        return c[0].text.length > t[0].text.length
    }
    val memo = HashMap<Int, List<SvPart>?>()
    fun best(i: Int): List<SvPart>? {
        if (memo.containsKey(i)) return memo[i]
        memo[i] = null
        var top: List<SvPart>? = null
        // (skipWhole: the word itself is in the dictionary without its parts, ingenting: not the answer)
        if (n - i >= 3 && !(skipWhole && i == 0)) last(key(i, n))?.let { top = listOf(SvPart(shown(i, n), it, false)) }
        if (n - i >= 6) {
            for (j in (n - 3) downTo (i + 3)) {
                val e = front(key(i, j)) ?: continue
                val head = SvPart(shown(i, j), e, false)
                best(j)?.let { r -> val c = listOf(head) + r; if (better(c, top)) top = c }
                if (j < n - 3 && low[j] in listOf("s", "e", "a", "u", "o", "-")) best(j + 1)?.let { r ->
                    val c = listOf(head, SvPart(shown(j, j + 1), null, true)) + r
                    if (better(c, top)) top = c
                }
            }
        }
        // (a first part of one or two letters, when nothing else fits: ny|måne, by|fest, ö|område; then one word)
        if (i == 0 && top == null) for (j in listOf(2, 1)) {
            val rest = if (low[j] == "-") j + 1 else j
            if (n - rest < 4 || !(if (rest > j) j == 2 else key(0, j) in SvAffixes.short)) continue
            val e = headword(key(0, j)) ?: continue
            val l = last(key(rest, n)) ?: continue
            top = listOf(SvPart(shown(0, j), e, false)) + (if (rest > j) listOf(SvPart("-", null, true)) else emptyList()) + listOf(SvPart(shown(rest, n), l, false))
            break
        }
        memo[i] = top
        return top
    }
    val r = best(0) ?: return null
    return if (words(r) >= 2) r else null
}

private class SvFrom(val end: String, val from: String, val pos: String)
private val svFrom = listOf(
    SvFrom("are", "a", "形容詞"), SvFrom("aste", "a", "形容詞"), SvFrom("ast", "a", "形容詞"), SvFrom("ade", "at", "動詞"), SvFrom("ada", "at", "動詞"), SvFrom("ad", "at", "動詞"),
    SvFrom("en", "it", "動詞"), SvFrom("et", "it", "動詞"), SvFrom("na", "it", "動詞"), SvFrom("ne", "it", "動詞"), SvFrom("da", "de", "動詞"), SvFrom("d", "de", "動詞"),
    SvFrom("ta", "te", "動詞"), SvFrom("t", "te", "動詞"), SvFrom("dda", "dde", "動詞"), SvFrom("dd", "dde", "動詞"), SvFrom("e", "a", "形容詞"), SvFrom("na", "", "名詞"),
    SvFrom("s", "", "名詞"), SvFrom("a", "", "名詞"))

/** 瑞典語: a form the dictionary doesn't give, from one it does (the same as the add-on's svFormOf): a participle from the
 *  verb's past tense or supine (tömd from tömde; skjuten from skjutit), more and most from the adjective's -a form
 *  (enklare from enkla), -e of a man (gamle), several of them (vampyrer|na), whose it is (guvernören|s) */
fun ZhDict.svFormOf(s0: String): Int? {
    val s = s0.lowercase()
    if (s.length < 4) return null
    for (r in svFrom) {
        if (!s.endsWith(r.end) || s.length - r.end.length < 2) continue
        val st = s.dropLast(r.end.length)
        val f = st + r.from
        svIndices(f).firstOrNull { i ->
            val h = entries[i].h.lowercase()
            val p = entries[i].pos
            if (h.contains(" ") || !(r.pos in p || (r.pos == "名詞" && "專有名詞" in p) || (r.pos == "形容詞" && "序數詞" in p))) false
            else if (r.pos == "名詞") when (r.end) {
                "na" -> h != st && (st.endsWith("or") || st.endsWith("ar") || st.endsWith("er"))
                "a" -> h != st && h + "n" == st
                else -> !st.endsWith("s")
            }
            else if (r.pos == "動詞") h != f
            else h != f || r.end == "e"
        }?.let { return it }
    }
    return null
}

/** 瑞典語: a form the dictionary doesn't list (bussarna, vännen): the word left when a usual ending is taken off */
fun ZhDict.svInflected(s0: String): Int? {
    val s = s0.lowercase()
    svFormOf(s)?.let { return it }
    fun headword(w: String): Int? = svIndices(w).firstOrNull { entries[it].h.lowercase() == w && !entries[it].h.contains(" ") }
    for (end in listOf("arnas", "ernas", "ornas", "arna", "erna", "orna", "ens", "ets", "en", "et", "na", "ar", "er", "or", "ade", "de", "te", "t", "n", "s")) {
        if (!s.endsWith(end) || s.length - end.length < 2) continue
        val st = s.dropLast(end.length)
        val tries = arrayListOf(st)
        if (st.length > 2 && st[st.length - 1] == st[st.length - 2]) tries.add(st.dropLast(1))
        if (end == "n") tries.add(st + "e")
        for (t in tries) headword(t)?.let { return it }
    }
    return null
}

/** 瑞典語: the entry a word as written is (the word, one of its forms, or a form the dictionary doesn't list) */
fun ZhDict.svKey(w: String): String? = svEntries(w).firstOrNull()?.k ?: svInflected(w)?.let { entries[it].k }

/** the morphemes of a compound's parts (each part's own, the last part's form ending after it) */
fun ZhDict.svCompoundMorphemes(parts: List<SvPart>): List<SvMorpheme> {
    val out = ArrayList<SvMorpheme>()
    for (p in parts) {
        if (p.link) { out.add(SvMorpheme(0, p.text, SvMorpheme.Kind.LINK)); continue }
        val i = p.entry ?: continue
        val e = entries[i]
        out.addAll(SvMorpheme.forForm(p.text, e.h, emptyList()).map { m -> if (m.kind == SvMorpheme.Kind.ROOT) m.copy(lemma = e.h) else m })
    }
    return SvMorpheme.renumbered(out)
}

/** a short meaning of an entry: its first Chinese one, else its first English one */
fun ZhDict.svGloss(e: ZhEntry): String = e.svZh.firstOrNull() ?: e.en?.split(";")?.firstOrNull()?.trim() ?: e.senses.firstOrNull()?.text ?: ""

/** 瑞典語: a word's morphemes: its own, or for a word the dictionary has without them (Arvsfonden), worked out */
fun ZhDict.svSyl(e: ZhEntry): List<String> {
    if (isEn) return e.tw
    if (!isSv || svFinal || SvMorpheme.parse(e.tw).size > 1 || e.h.contains(" ")) return e.tw
    return svWordSyl(e.h).ifEmpty { e.tw }
}

/** a word's short meaning: the first one of each entry it has (grund: 膚淺／基礎) */
fun ZhDict.svWordGloss(w: String): String? {
    val low = w.lowercase()
    var es = svEntries(low).filter { it.h.lowercase() == low }
    if (es.isEmpty()) es = svEntries(low).take(1)
    val gs = ArrayList<String>()
    for (e in es) { val g = svGloss(e); if (g.isNotEmpty() && g !in gs) gs.add(g) }
    return if (gs.isEmpty()) null else gs.take(2).joinToString("／")
}

/** a short meaning for a part: a root's word's, an affix's meaning */
fun ZhDict.svPartGloss(m: SvMorpheme, ms: List<SvMorpheme> = listOf(m)): String? = if (m.kind == SvMorpheme.Kind.ROOT) svWordGloss(m.word) else svAffix(m, ms)?.gloss

/** 瑞典語: a word the dictionary doesn't have, worked out from words it has and the rules: the base word (or a compound
 *  of words, or a prefix and a word), then the suffixes and endings each fitting the kind of word it's added to.
 *  null: no way to */
fun ZhDict.svEstimate(word: String, skipSelf: Boolean = false): SvEstimate? {
    val w = word.lowercase()
    if (w.length < 3 || w.length > 40 || w.length != word.length || w.contains(" ")) return null
    val memo = HashMap<String, List<SvEstimate>>()
    fun headwords(s: String) = svIndices(s).filter { !entries[it].h.contains(" ") }
    val prefixesLong = SvAffixes.prefixes.entries.sortedByDescending { it.key.length }
    fun core(s: String, prefixOK: Boolean = true): List<SvEstimate> {
        val out = ArrayList<SvEstimate>()
        for (i in (if (skipSelf && s == w) emptyList() else headwords(s))) {
            val e = entries[i]
            val ms = SvMorpheme.forForm(s, e.h, SvMorpheme.parse(e.tw))
            for (c in SvCls.of(e.pos)) out.add(SvEstimate(ms, c, listOf(SvPart(s, i, false)), emptyList(), if (c == SvCls.ANY) 1 else 0))
        }
        if (out.isNotEmpty()) return out
        svCompound(s, skipWhole = skipSelf && s == w)?.let { p ->
            val ms = svCompoundMorphemes(p)
            val cls = p.lastOrNull()?.entry?.let { SvCls.of(entries[it].pos) } ?: listOf(SvCls.ANY)
            val joins = p.count { !it.link } - 1
            return cls.map { c -> SvEstimate(ms, c, p, emptyList(), 3 * joins) }
        }
        if (prefixOK) for ((pre, a) in prefixesLong) {
            if (!(s.startsWith(pre) && s.length - pre.length >= 3)) continue
            for (r in core(s.drop(pre.length), false)) {
                out.add(r.copy(ms = SvMorpheme.renumbered(listOf(SvMorpheme(0, pre, SvMorpheme.Kind.PREFIX)) + r.ms),
                    steps = listOf(SvStep(pre, SvMorpheme.Kind.PREFIX, "前綴：" + a.zh, a.en, r.cls)) + r.steps, cost = r.cost + 2))
            }
            if (out.isNotEmpty()) break
        }
        return out
    }
    fun onto(base: String, b: String, ms: List<SvMorpheme>): List<SvMorpheme> {
        if (b == base) return ms
        val out = SvMorpheme.forForm(base, b, ms).toMutableList()
        val l = out.lastOrNull()
        if (out.size >= 2 && l != null && l.kind == SvMorpheme.Kind.ENDING && l.text.length == 1 && out[out.size - 2].kind == SvMorpheme.Kind.ROOT) {
            out[out.size - 2] = out[out.size - 2].copy(text = out[out.size - 2].text + l.text)
            out.removeAt(out.size - 1)
        }
        return out
    }
    fun better(x: SvEstimate, y: SvEstimate): Boolean {
        if (x.cost != y.cost) return x.cost < y.cost
        if (x.adj != y.adj) return x.adj < y.adj
        return x.ms.size < y.ms.size
    }
    fun analyze(s: String): List<SvEstimate> {
        memo[s]?.let { return it }
        memo[s] = emptyList()
        val best = HashMap<SvCls, SvEstimate>()
        fun keep(x: SvEstimate) { val o = best[x.cls]; if (o != null && !better(x, o)) return; best[x.cls] = x }
        for (x in core(s)) keep(x)
        for (rule in SvRules.all) {
            if (!(s.endsWith(rule.text) && s.length - rule.text.length >= 2)) continue
            val base = s.dropLast(rule.text.length)
            val cands = arrayListOf(base)
            if (SvCls.V in rule.from || SvCls.N in rule.from) cands.add(base + "a")
            if (SvCls.N in rule.from) cands.add(base + "e")
            if (SvCls.V in rule.from && (base.endsWith("g") || base.endsWith("d")) && base.length > 2) cands.add(base.dropLast(1))
            if (base.length > 3 && base[base.length - 1] == base[base.length - 2] && base.last() !in "aeiouyåäö") cands.add(base.dropLast(1))
            for (b in cands) for (r in analyze(b)) {
                if (!(r.cls in rule.from || r.cls == SvCls.ANY)) continue
                // (an ending that starts with the verb's -a: bevisa + ad is bevisa|d, kunna + at is kunna|t)
                val keepA = rule.kind == SvMorpheme.Kind.ENDING && b == base + "a" && rule.text.length >= 2 && rule.text.startsWith("a") && r.cls == SvCls.V
                val end = if (keepA) rule.text.drop(1) else rule.text
                keep(SvEstimate(SvMorpheme.mergeA(SvMorpheme.renumbered((if (keepA) r.ms else onto(base, b, r.ms)) + SvMorpheme(0, end, rule.kind))), rule.to, r.parts,
                    r.steps + SvStep(end, rule.kind, rule.zh, rule.en, rule.to), r.cost + 1 + (if (r.cls == SvCls.ANY) 1 else 0),
                    r.adj + (if (b == base) 0 else 1)))
            }
        }
        val out = best.values.sortedWith { x, y -> if (better(x, y)) -1 else if (better(y, x)) 1 else 0 }
        memo[s] = out
        return out
    }
    val top = analyze(w).firstOrNull() ?: return null
    if (top.steps.isEmpty() && top.parts.size <= 1) return null
    // (roots of a letter or two are letters, not words: brott isn't bro + t + t; but te|fat, el|ljus)
    if (!top.ms.all { it.kind != SvMorpheme.Kind.ROOT || it.text.length >= 3 || it.text.lowercase() in SvAffixes.twoLetter }) return null
    // (in the letters as written: Omhändertagandet)
    val orig = word.cps()
    var at = 0
    val ms = top.ms.map { m ->
        val n = m.text.cps().size
        val t = if (at + n <= orig.size) orig.subList(at, at + n).joinToString("") else m.text
        at += n
        m.copy(text = t)
    }
    return top.copy(ms = ms)
}
