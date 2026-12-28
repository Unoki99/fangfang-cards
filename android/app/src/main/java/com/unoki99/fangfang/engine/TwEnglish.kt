package com.unoki99.fangfang.engine

// 台語 words' English: one for each of a word's meanings, from its 華語 definition (translated for this app, else worked
// out with CC-CEDICT); Wiktionary's for the words without one. The app comes with the English alone (assets
// install/tw_en.tsv, made by apple/tools/build_tw_english.py): a fingerprint and the English, none of the dictionary's
// words. The fingerprint is of the word, the meaning's number and its definition (0 and nothing: the whole word's,
// Wiktionary's), so the English finds its place once the dictionary is there. The dictionary's own data stays as it is.

object TwEnglish {
    /** reads the file (set by the app; null when it isn't there) */
    @Volatile var source: (() -> String?)? = null
    private class Table(val of: Map<String, List<String>>, val which: Map<String, List<Int>>, val from: Map<String, String>, val hokkien: Set<String>)
    @Volatile private var table: Table? = null
    private val none = Table(emptyMap(), emptyMap(), emptyMap(), emptySet())
    private val now: Table get() = table ?: none
    private val all: Map<String, List<String>> get() = now.of
    /** words with meanings Wiktionary marks as Hokkien's own (they come first among equals) */
    private val hokkien: Set<String> get() = now.hokkien

    private val number = Regex("^\\d+\\. *")
    private val space = Regex("\\s+")

    /** the dictionary was read: each English put in its place (away from the screen) */
    fun use(d: DictRaw) {
        val text = try { source?.invoke() } catch (_: Exception) { null } ?: return
        val by = HashMap<String, String>(48000); val src = HashMap<String, Char>(48000)
        var part = 'c'
        for (l in text.lineSequence()) {
            if (l.startsWith("#")) { if (l.startsWith("#=") && l.length > 2) part = l[2]; continue }
            val i = l.indexOf('\t')
            if (i > 0) { val x = l.substring(0, i); by[x] = l.substring(i + 1).trimEnd('\r'); src[x] = part }
        }
        val sha = java.security.MessageDigest.getInstance("SHA-1")
        val hex = "0123456789abcdef"
        fun print(k: String, n: Int, def: String): String {
            val h = sha.digest((k + "\t" + n + "\t" + def.replace(number, "").replace(space, "")).toByteArray(Charsets.UTF_8))
            val c = CharArray(12)
            for (i in 0 until 6) { val v = h[i].toInt() and 0xff; c[2 * i] = hex[v shr 4]; c[2 * i + 1] = hex[v and 15] }
            return String(c)
        }
        val of = HashMap<String, List<String>>(40000); val which = HashMap<String, List<Int>>()
        val from = HashMap<String, String>(); val hok = HashSet<String>()
        val keys = LinkedHashSet<String>(d.words.size * 2)
        for (w in d.words) if (w.size > 1) keys.add(w[0] + "\t" + w[1])
        keys.addAll(d.defs.m.keys)
        for (k in keys) {
            val ss = d.defs.m[k]?.let { d.defs.t.getOrNull(it) }?.split("\n")?.filter { it.isNotBlank() } ?: emptyList()
            val got = ArrayList<String>(); val ns = ArrayList<Int>(); val sb = StringBuilder()
            for ((i, t) in ss.withIndex()) {
                val x = print(k, i + 1, t)
                by[x]?.let { got.add(it); ns.add(i + 1); sb.append(src[x]) }
            }
            if (got.isNotEmpty()) {
                of[k] = got
                if (ns.size < ss.size) which[k] = ns
                from[k] = sb.toString()
                continue
            }
            var w = by[print(k, 0, "")] ?: continue
            if (w.startsWith("*")) { w = w.substring(1); hok.add(k) }
            of[k] = w.split("; ").filter { it.isNotEmpty() }
            if (ss.isNotEmpty()) which[k] = emptyList()
            from[k] = "w"
        }
        table = Table(of, which, from, hok)
    }

    /** the number of the dictionary's meaning each of them is (關掉 1, 剎車 3); null: one after another */
    fun numbers(key: String): List<Int>? = now.which[key]

    /** where this word's English is from: letters h (translated for this app), c (CC-CEDICT), w (Wiktionary) */
    fun from(key: String): String = now.from[key] ?: ""

    val available: Boolean get() = all.isNotEmpty()

    /** a word's English meanings, one each */
    fun meanings(key: String): List<String> = all[key] ?: emptyList()

    /** the words whose English has the word(s): a meaning that is just the word first ("eat", "to eat"), then meanings
     *  that start with it, then the rest; "to park" (a verb) before "park" (a noun) and the other way round; the closer
     *  the meaning is to the word, the higher ("quality" before "good quality" before a long description that has
     *  "quality" somewhere in it); among equals, Hokkien's own meanings first, then the shorter words */
    fun search(q0: String, limit: Int = 200): List<String> {
        val q = q0.enFold().trim()
        if (!(q.length >= 2 || q == "i" || q == "a") || q.any { it.code > 127 }) return emptyList()
        val t = all
        val wantVerb = q.startsWith("to ")
        val bare = if (wantVerb) q.drop(3) else q
        val inWord = Regex("[^a-z]" + Regex.escape(bare) + "[^a-z]")
        val notes = Regex("\\([^()]*\\)")
        val qWords = bare.split(" ").count { it.isNotEmpty() }
        class Hit(val tier: Int, val later: Int, val hok: Int, val len: Int, val k: String)
        val hits = ArrayList<Hit>()
        for ((k, ens) in t) {
            var best = 99; var bestPos = 1
            for ((pos, en) in ens.withIndex()) {
                val g0 = en.enFold()
                if (!g0.contains(bare)) continue
                var g = g0
                var noted = false
                while (true) { val m = notes.find(g) ?: break; g = g.removeRange(m.range); noted = true }
                // (several meanings in one: "to eat, to have a meal")
                for (part in g.split(",")) {
                    val p = part.trim()
                    val isVerb = p.startsWith("to ")
                    val v = if (isVerb) p.drop(3) else p
                    var tier = 9
                    if (v == bare) tier = 0
                    else if (v.startsWith("$bare ")) tier = 2
                    else if (inWord.containsMatchIn(" $v ")) tier = 4
                    if (tier < 9 && isVerb != wantVerb && (wantVerb || tier == 0)) tier += if (wantVerb) 2 else 1
                    if (tier < 9 && noted) tier += 1
                    if (tier >= 9) continue
                    // how much more the meaning says than the word (each word more: a little lower; a long
                    // description that only mentions it: at the end)
                    val extra = maxOf(0, v.split(" ").count { it.isNotEmpty() } - qWords)
                    tier = tier * 10 + minOf(extra, 9) + (if (extra > 4) 20 else 0)
                    val p0 = if (pos == 0) 0 else 1
                    if (tier < best || (tier == best && p0 < bestPos)) { best = tier; bestPos = p0 }
                }
            }
            if (best < 90) hits.add(Hit(best, bestPos, if (k in hokkien) 0 else 1, k.substringBefore('\t').codePointCount(0, k.substringBefore('\t').length), k))
        }
        hits.sortWith(compareBy({ it.tier }, { it.later }, { it.hok }, { it.len }, { it.k }))
        return hits.take(limit).map { it.k }
    }
}

/** English meanings found by a search: the ones with the searched word(s) first ("to park": "to park (a car)" before
 *  "to anchor (a vessel)"); the rest keep their order */
object EnglishMatch {
    fun first(list: List<String>, q0: String): List<String> {
        var q = q0.enFold().trim()
        if (q.startsWith("to ")) q = q.drop(3)
        if (q.isEmpty()) return list
        val pat = Regex("(^|[^a-z])" + Regex.escape(q) + "($|[^a-z])")
        val hit = list.filter { pat.containsMatchIn(it.enFold()) }
        return hit + list.filter { it !in hit }
    }

    fun unique(list: List<String>): List<String> {
        val seen = HashSet<String>()
        return list.filter { it.isNotEmpty() && seen.add(it.lowercase()) }
    }
}

/** English for searching: small letters, and the curly apostrophe a keyboard may type ("one’s") the same as the
 *  straight one in the dictionaries ("one's") */
fun String.enFold(): String = lowercase().replace('\u2019', '\'').replace('\u2018', '\'').replace('\u02BC', '\'')
