package com.unoki99.fangfang.engine

// 瑞典語 practice: what a word can be asked about, worked out from the dictionary (as SvDrill.swift; no views here)
//
// Swedish has no characters or readings to choose between; what's hard is the word itself and its spelling, en or
// ett, its forms (läsa, läser, läste, läst), the word that fits in a sentence, and long words made of short ones
// (kyl|skåp). Everything asked is made from the entry: its forms, its sentences and its morphemes.

/** what the questions need of an entry. parts: (text, kind: r root, p prefix, s suffix, l linking letter, e ending) */
class SvItem(val k: String, val h: String, val pos: List<String>, val forms: List<String>, val zh: List<String>, val en: List<String>,
             val syn: List<String>, val parts: List<Pair<String, String>>, val rank: Int = 0) {
    val isNoun get() = "名詞" in pos
    val isVerb get() = pos == listOf("動詞")
    val isAdj get() = pos == listOf("形容詞")
}

class SvVerb(val now: String, val past: String, val supine: String)
/** en or ett, the word with its ending (bilen), several (bilar; null when it isn't sure), all of them (when given) */
class SvNoun(val article: String, val def: String, val plural: String?, val defPlural: String?)
class SvAdj(val ett: String, val many: String, val more: String?, val most: String?)

object SvForms {
    private const val VOWELS = "aeiouyåäöé"
    /** (their forms are listed together with another verb's, or not all) */
    private val known = mapOf(
        "vara" to SvVerb("är", "var", "varit"), "bry" to SvVerb("bryr", "brydde", "brytt"), "finnas" to SvVerb("finns", "fanns", "funnits"),
        "växa" to SvVerb("växer", "växte", "vuxit"), "stödja" to SvVerb("stöder", "stödde", "stött"), "sluta" to SvVerb("slutar", "slutade", "slutat"),
        "må" to SvVerb("mår", "mådde", "mått"), "säga" to SvVerb("säger", "sa", "sagt"), "lägga" to SvVerb("lägger", "la", "lagt"))
    private val skip = setOf("ska", "skola", "torde", "bör", "böra", "måste", "svära")

    /** another way to write a form that's as right */
    fun same(a: String, b: String): Boolean =
        a == b || listOf("sa" to "sade", "la" to "lade").any { (it.first == a && it.second == b) || (it.second == a && it.first == b) }

    private fun clean(i: SvItem): List<String>? {
        val m = i.forms.map { it.replace("|", "") }
        return if (i.h.contains(" ") || m.any { it.contains(" ") || it.contains(".") || it.contains("!") }) null else m
    }

    /** 動詞: now, before, and after har (läser, läste, läst) */
    fun verb(i: SvItem): SvVerb? {
        if (!i.isVerb) return null
        known[i.h]?.let { return it }
        if (i.h in skip) return null
        val m = clean(i) ?: return null
        val h = i.h
        if (h.endsWith("s")) {
            if (m.size !in 2..3 || !m[0].endsWith("s") || !m[1].endsWith("ts") || !m.last().endsWith("s")) return null
            return SvVerb(if (m.size == 3) m[2] else h, m[0], m[1])
        }
        val r = when {
            m.size == 3 -> m[2]
            m.size == 4 -> { if (!h.startsWith(m[2]) && m[2] + "a" != h) return null; m[3] }
            m.size == 5 && m[3].endsWith("a") -> m[4]          // (ta: tog, tagit, tag, taga, tar)
            else -> return null
        }
        if (!m[1].endsWith("t") || m[1] == m[0] || m[0] == r || m[0].endsWith("er") || r == h) return null
        if (!r.endsWith("r") && r !in listOf("kan", "vill", "vet") && r != h.dropLast(1)) return null
        return SvVerb(r, m[0], m[1])
    }

    fun noun(i: SvItem): SvNoun? {
        if (!i.isNoun) return null
        val m = clean(i) ?: return null
        val f = m.firstOrNull() ?: return null
        if (m.size > 3) return null
        val h = i.h
        val same = f.zip(h).takeWhile { it.first == it.second }.size
        if (f == h || same < minOf(3, h.length - 2) || same < h.length - 3) return null
        val en = if (f.endsWith("n")) true else if (f.endsWith("t")) false else return null
        // (numren for nummer: a definite plural first, or a form of a word that's another gender too)
        if (en && m.drop(1).any { it.endsWith("t") && !it.endsWith("tt") }) return null
        var pl: String? = null; var all: String? = null
        if (m.size >= 2) {
            val x = m[1]
            if (m.size == 3 && (m[2].endsWith("na") || m[2].endsWith("en"))) { pl = x; all = m[2] }
            else if (m.size == 3) pl = null                                       // (bok: bokar, böcker)
            else if (vowelLast(h) && !en && x == h + "n") pl = x                  // (äpple: äpplen)
            else if (x.endsWith("na") || x.endsWith("en")) { pl = h; all = x }    // (hus: hus, husen; lärare: lärarna)
            else pl = x
        }
        return SvNoun(if (en) "en" else "ett", f, pl, all)
    }

    /** 形容詞: with ett, with several (stort, stora), and more, most (större, störst) when they're irregular */
    fun adjective(i: SvItem): SvAdj? {
        if (!i.isAdj) return null
        val m = clean(i) ?: return null
        if (i.h in m) return null
        if (i.h == "liten") return SvAdj("litet", "små", "mindre", "minst")
        if (i.h == "bra") return SvAdj("bra", "bra", "bättre", "bäst")
        // (one that ends in -t already is the same with ett: svart)
        if (m.size == 1 && i.h.endsWith("t") && m[0].endsWith("a")) return SvAdj(i.h, m[0], null, null)
        if ((m.size != 2 && m.size != 4) || !m[0].endsWith("t") || !(m[1].endsWith("a") || m[1].endsWith("de"))) return null
        if (m.size == 4) return if (m[3].endsWith("st")) SvAdj(m[0], m[1], m[2], m[3]) else null
        return SvAdj(m[0], m[1], null, null)
    }

    private fun vowelLast(s: String) = s.isNotEmpty() && s.last() in VOWELS

    /** the forms in one order for the class (so another word can be put in the same form); the first is the word */
    fun slots(i: SvItem): List<String?> {
        verb(i)?.let { return listOf(i.h, it.now, it.past, it.supine) }
        noun(i)?.let { return listOf(i.h, it.def, it.plural, it.defPlural) }
        adjective(i)?.let { return listOf(i.h, it.ett, it.many, it.more, it.most) }
        return listOf(i.h)
    }

    /** the forms as they're learned: en bil · bilen · bilar */
    fun line(i: SvItem): List<String> {
        verb(i)?.let { return listOf(i.h, it.now, it.past, it.supine) }
        noun(i)?.let { return listOfNotNull(it.article + " " + i.h, it.def, it.plural) }
        adjective(i)?.let { return listOfNotNull(i.h, it.ett, it.many, it.more, it.most) }
        return emptyList()
    }
}

/** a form to give: the little phrase that calls for it ("i går ＿＿"), what the form is, and the answer.
 *  kind: 0 now, 1 past, 2 supine; 3 definite, 4 plural; 5 ett, 6 many, 7 more, 8 most */
class SvFormAsk(val kind: Int, val before: String, val after: String, val answer: String)

object SvDrill {
    // MARK: forms

    fun formAsks(i: SvItem): List<SvFormAsk> {
        SvForms.verb(i)?.let { v -> return listOf(SvFormAsk(0, "nu", "", v.now), SvFormAsk(1, "i går", "", v.past), SvFormAsk(2, "har", "", v.supine)) }
        SvForms.noun(i)?.let { n -> return listOfNotNull(SvFormAsk(3, "var är", "?", n.def), n.plural?.let { SvFormAsk(4, "två", "", it) }) }
        SvForms.adjective(i)?.let { a ->
            return listOfNotNull(SvFormAsk(5, "ett", "hus", a.ett), SvFormAsk(6, "två", "hus", a.many),
                a.more?.let { SvFormAsk(7, "", "än", it) }, a.most?.let { SvFormAsk(8, "", "av alla", it) })
        }
        return emptyList()
    }

    /** the wrong choices: the word's other forms first, then what a learner would guess (gådde, bilet) */
    fun wrongForms(i: SvItem, a: SvFormAsk, count: Int = 3): List<String> {
        val real = ((listOf(i.h) + i.forms).map { it.lowercase() } + SvForms.slots(i).filterNotNull()).toSet()
        val out = ArrayList<String>()
        fun add(w: String?) { if (!w.isNullOrEmpty() && !SvForms.same(w, a.answer) && w !in out) out.add(w) }
        fun guess(w: String) { if (w !in real) add(w) }
        val h = i.h
        val stem = if (h.endsWith("a")) h.dropLast(1) else h
        val v = SvForms.verb(i); val n = SvForms.noun(i); val j = SvForms.adjective(i)
        if (v != null) {
            if (!h.endsWith("s")) when (a.kind) {
                1 -> { guess(if (h.endsWith("a")) h + "de" else h + "dde"); guess(stem + "te") }
                2 -> { guess(if (h.endsWith("a")) h + "t" else h + "tt"); guess(stem + "it") }
                else -> { guess(if (h.endsWith("a")) stem + "er" else h + "er"); guess(h + "r") }
            }
            for (w in listOf(v.past, v.supine, v.now, h)) add(w)
        } else if (n != null) {
            val vowel = h.isNotEmpty() && h.last() in "aeiouyåäöé"
            if (a.kind == 3) guess(if (n.article == "en") h + (if (vowel) "t" else "et") else h + (if (vowel) "n" else "en"))
            else {
                val st = if (h.endsWith("a") || h.endsWith("e")) h.dropLast(1) else h
                for (e in listOf("ar", "er", "or").shuffled()) guess(st + e)
            }
            add(n.def); add(n.plural); add(h); add(n.defPlural)
        } else if (j != null) {
            // (dåligare and godare are said too)
            if (h != "dålig" && h != "god") { if (a.kind == 7) guess(h + "are"); if (a.kind == 8) guess(h + "ast") }
            if (a.kind == 5 || a.kind == 6) { guess(h + "a"); guess(h + "t"); guess(h + "e") }
            add(j.ett); add(j.many); add(h); add(j.more); add(j.most)
        }
        return out.take(count)
    }

    // MARK: sentences

    class Token(val lead: String, val core: String, val tail: String) { val whole get() = lead + core + tail }
    fun tokens(s: String): List<Token> = s.split(' ', '\u00a0').filter { it.isNotEmpty() }.map { w ->
        val lead = w.takeWhile { !it.isLetterOrDigit() }
        val rest = w.drop(lead.length)
        val tail = rest.takeLastWhile { !it.isLetterOrDigit() }
        Token(lead, rest.dropLast(tail.length), tail)
    }
    /** a sentence that can be asked: not one with a note in it ("(i) tio dagar", "inte bara ... utan också") */
    fun plain(s: String): Boolean = s.none { it in "()[]/\"”“…=+*<>|" } && !s.contains("..") && !s.contains("--")

    class Gap(val at: Int, val slot: Int, val form: String)
    /** a sentence with the word (in any of its forms) taken out: which of its words, and which form it is */
    fun gap(i: SvItem, s: String): Gap? {
        if (!plain(s) || i.h.contains(" ")) return null
        val ts = tokens(s)
        if (ts.size !in 3..14) return null
        val slots = SvForms.slots(i)
        var hit: Gap? = null
        for ((n, t) in ts.withIndex()) {
            val j = slots.indexOfFirst { f -> f != null && SvForms.same(f.lowercase(), t.core.lowercase()) }
            if (j < 0) continue
            if (hit != null) return null          // (twice in it: one left would give the other away)
            hit = Gap(n, j, t.core)
        }
        return hit
    }

    /** a sentence cut into its words for putting back in order, the first one's capital taken off */
    fun order(s: String): Pair<List<String>, String>? {
        if (!plain(s)) return null
        val ts = tokens(s)
        if (ts.size !in 4..9 || ts.any { it.core.isEmpty() } || ts.map { it.core.lowercase() }.toSet().size < 4) return null
        val w = ts.mapIndexed { n, t -> t.core + if (n < ts.size - 1) t.tail else "" }.toMutableList()
        if (w[0].first().isUpperCase()) w[0] = w[0].take(1).lowercase() + w[0].drop(1)
        return w to ts.last().tail
    }

    // MARK: long words from short ones

    /** kylskåp → kyl, skåp; arbetslöshet → arbet, s, lös, het. null: not made of two words */
    fun pieces(i: SvItem): List<String>? {
        val p = i.parts
        // (only plain ones: every word in it three letters or more, no prefix)
        if (p.size !in 2..6 || p.count { it.second == "r" } < 2 || p.any { it.second == "p" || (it.second == "r" && it.first.length < 3) } ||
            p.joinToString("") { it.first }.lowercase() != i.h.lowercase()) return null
        // (an ending isn't a piece of its own: skol|flick|a → skol, flicka)
        val out = ArrayList<String>()
        for (x in p) if (x.second == "e" && out.isNotEmpty()) out[out.size - 1] = out.last() + x.first else out.add(x.first)
        return out.takeIf { it.size >= 2 }
    }

    // MARK: what's typed

    enum class Typed { RIGHT, ACCENTS, NEAR, WRONG }
    fun fold(s: String): String = s.trim().lowercase().split(' ').filter { it.isNotEmpty() }.joinToString(" ")
    private fun bare(s: String) = s.map { when (it) { 'å', 'ä' -> 'a'; 'ö' -> 'o'; 'é' -> 'e'; else -> it } }.joinToString("")
    fun judge(typed: String, answer: String): Typed {
        val a = fold(typed); val b = fold(answer)
        if (SvForms.same(a, b)) return Typed.RIGHT
        if (bare(a) == bare(b)) return Typed.ACCENTS
        val d = distance(a, b)
        // (two letters changed places is one slip)
        if (d == 2 && a.length == b.length && a.toList().sorted() == b.toList().sorted()) return Typed.NEAR
        return if (b.length >= 4 && d <= (if (b.length >= 9) 2 else 1)) Typed.NEAR else Typed.WRONG
    }

    fun distance(a: String, b: String): Int {
        if (a.isEmpty()) return b.length
        if (b.isEmpty()) return a.length
        var prev = IntArray(b.length + 1) { it }; var cur = IntArray(b.length + 1)
        for (i in 1..a.length) {
            cur[0] = i
            for (j in 1..b.length) cur[j] = minOf(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + if (a[i - 1] == b[j - 1]) 0 else 1)
            val t = prev; prev = cur; cur = t
        }
        return prev[b.length]
    }

    /** the word's letters as dots, the first one shown when asked: k • • • • • • */
    fun dots(w: String, first: Boolean): String = w.mapIndexed { n, c -> if (c == ' ') "  " else if (first && n == 0) "$c" else "•" }.joinToString(" ")

    // MARK: the wrong choices

    /** two words that mean the same would both be right */
    fun alikeInMeaning(a: SvItem, b: SvItem): Boolean {
        if (b.h in a.syn || a.h in b.syn) return true
        fun bits(l: List<String>): Set<String> {
            val out = HashSet<String>()
            for (s in l) for (t in s.lowercase().split('、', '，', ',', ';', '；', '（', '）', '(', ')', '／', '/', '≈', '＋', '[', ']')) {
                var u = t.trim()
                for (p in listOf("to ", "a ", "an ", "the ")) if (u.startsWith(p)) u = u.drop(p.length)
                if (u.endsWith("的") && u.length > 1) u = u.dropLast(1)
                if (u.isNotEmpty()) out.add(u)
            }
            return out
        }
        return bits(a.zh).any { it in bits(b.zh) } || bits(a.en).any { it in bits(b.en) }
    }

    /** how alike two words look, for hearing one and choosing its spelling: 0 the same; less is closer */
    fun lookAlike(a: String, b: String): Int {
        var d = distance(a, b) * 2
        if (a.firstOrNull() == b.firstOrNull()) d--
        if (a.lastOrNull() == b.lastOrNull()) d--
        return maxOf(d, 0)
    }
}
