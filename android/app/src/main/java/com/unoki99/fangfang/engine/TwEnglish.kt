package com.unoki99.fangfang.engine

// 台語 words' English: one for each of a word's meanings, from its 華語 definition (translated for this app, else worked
// out with CC-CEDICT); Wiktionary's for the words without one. The app comes with the English alone (assets
// install/tw_en.tsv, made by apple/tools/build_tw_english.py): a fingerprint and the English, none of the dictionary's
// words. The fingerprint is of the word, the meaning's number and its definition (0 and nothing: the whole word's,
// Wiktionary's), so the English finds its place once the dictionary is there. The dictionary's own data stays as it is.

object TwEnglish {
    /** reads the file (set by the app; null when it isn't there) */
    @Volatile var source: (() -> String?)? = null
    private class Table(val of: Map<String, List<String>>, val which: Map<String, List<Int>>, val from: Map<String, String>)
    @Volatile private var table: Table? = null
    private val none = Table(emptyMap(), emptyMap(), emptyMap())
    private val now: Table get() = table ?: none
    private val all: Map<String, List<String>> get() = now.of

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
        val from = HashMap<String, String>()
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
            if (w.startsWith("*")) w = w.substring(1)      // (a meaning Wiktionary marks as Hokkien's own)
            of[k] = w.split("; ").filter { it.isNotEmpty() }
            if (ss.isNotEmpty()) which[k] = emptyList()
            from[k] = "w"
        }
        table = Table(of, which, from)
    }

    /** the number of the dictionary's meaning each of them is (關掉 1, 剎車 3); null: one after another */
    fun numbers(key: String): List<Int>? = now.which[key]

    /** where this word's English is from: letters h (translated for this app), c (CC-CEDICT), w (Wiktionary) */
    fun from(key: String): String = now.from[key] ?: ""

    val available: Boolean get() = all.isNotEmpty()

    /** a word's English meanings, one each */
    fun meanings(key: String): List<String> = all[key] ?: emptyList()

    /** every word's English in small letters, for the search (EnglishRank.kt) */
    private var foldedOf: Pair<Table, List<Pair<String, List<String>>>>? = null
    val folded: List<Pair<String, List<String>>> @Synchronized get() {
        val t = now
        foldedOf?.let { if (it.first === t) return it.second }
        return t.of.map { (k, v) -> k to v.map { it.enFold() } }.also { foldedOf = t to it }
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
