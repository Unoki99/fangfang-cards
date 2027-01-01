package com.unoki99.fangfang.engine

class PlaceRow(val han: String, val codes: String, val places: List<Int>)
class PlaceGroup(val zh: String, val rows: List<PlaceRow>)

class LookupResult {
    var exact: List<String> = emptyList()
    /** only your own words found, nothing of the dictionary's (Gemini is asked too) */
    var onlyOwn = false
    var taigi: List<String> = emptyList()       // words for a 台語 spelling
    var contains: List<String> = emptyList()    // 台語 words that contain the 漢字
    var pattern: List<String> = emptyList()     // 台語 words matching a * / ? pattern
    var patternZh: List<String> = emptyList()   // 台語 words for 華語 words matching it
    var isPattern = false
    var gloss: List<String> = emptyList()
    /** 華語 近義詞 of it (幫忙 → 幫助): the 台語 words for them, and the words whose 華語 meaning is one of them */
    var synonyms: List<String> = emptyList()
    var synWords: List<String> = emptyList()
    var defs: List<String> = emptyList()
    var places: List<PlaceGroup> = emptyList()
    var tones: List<String> = emptyList()
    var toneNote: String? = null
    var sentences: List<SentenceHit> = emptyList()
    var sentenceWords: List<String> = emptyList()
    /** several words searched at once (陰謀論 → 陰謀, 論; or 陰謀 論): each word and what it finds */
    var parts: List<String> = emptyList()
    var partResults: List<LookupResult> = emptyList()
    /** 結合鑲嵌: the expression (not a word of the dictionary) taken apart, its parts above */
    var interleave: Interleave.Split? = null
    /** words whose English (Wiktionary) has the word: added after the rest, which stay as they are */
    var english: List<String> = emptyList()
    val empty: Boolean
        get() = english.isEmpty() && parts.isEmpty() && tones.isEmpty() && taigi.isEmpty() && contains.isEmpty() && pattern.isEmpty() && patternZh.isEmpty() &&
            exact.isEmpty() && gloss.isEmpty() && synonyms.isEmpty() && defs.isEmpty() && places.isEmpty()
}

/** 華語's 近義詞 (教育部《重編國語辭典修訂本》): 幫忙 → 幫助、協助. The 台語 search uses them: a 台語 word may be explained
 *  with another 華語 word of the same meaning than the one searched. Both ways: the word's own 近義詞, and the words
 *  that have it as theirs. (The 華語 dictionary only while the app keeps it: it can let it go to save memory.) */
object ZhSynonyms {
    @Volatile private var ref: java.lang.ref.WeakReference<ZhDict>? = null
    private var rev: Pair<Int, Map<String, List<String>>>? = null
    fun use(d: ZhDict) { if (d.lang == 1) { ref = java.lang.ref.WeakReference(d) } }
    /** the 華語 dictionary, while the app keeps it */
    val dict: ZhDict? get() = ref?.get()
    @Synchronized fun of(q: String): List<String> {
        val d = ref?.get() ?: return emptyList()
        if (d.lang != 1) return emptyList()
        val out = ArrayList<String>()
        for (i in d.byHan[q] ?: emptyList<Int>()) for (s in d.entries[i].syn) if (s != q && s !in out) out.add(s)
        if (rev?.first != System.identityHashCode(d)) {
            val m = HashMap<String, MutableList<String>>()
            for (e in d.entries) for (s in e.syn) { val l = m.getOrPut(s) { ArrayList() }; if (e.h !in l) l.add(e.h) }
            rev = Pair(System.identityHashCode(d), m)
        }
        for (h in rev?.second?.get(q) ?: emptyList()) if (h != q && h !in out) out.add(h)
        return out.take(12)
    }
}

/** 設定 → 詞典 → 搜尋結果的順序: 標準, or up to three things to sort by, the first one first */
object SearchOrder {
    val all = listOf("freq" to "常用的詞先", "exact" to "和查的詞一模一樣的先", "place" to "方言的講法先（選的腔口）",
        "short" to "字少的先", "level" to "HSK／TOCFL 等級低的先")
    /** those that mean something for a language: word lists are only 華語's, 腔口 only 台語's */
    fun usable(id: String, lang: Int): Boolean = when (id) { "level" -> lang == 1; "place" -> lang == 0; else -> true }
    /** lang: the language's; english: a list in the order of how common its words are already, better than by that alone */
    fun <T> sort(xs: List<T>, lang: Int, english: Boolean = false, metric: (String, T) -> Double): List<T> {
        val keys = EngineSettings.searchOrder.filter { usable(it, lang) && !(english && it == "freq") }
        if (keys.isEmpty() || xs.size < 2) return xs
        return xs.withIndex().sortedWith { a, b ->
            for (k in keys) { val x = metric(k, a.value); val y = metric(k, b.value); if (x != y) return@sortedWith x.compareTo(y) }
            a.index.compareTo(b.index)
        }.map { it.value }
    }
    private fun <T> by(xs: List<T>, v: (T) -> Double): List<T> = if (xs.size < 2) xs else xs.map { it to v(it) }.sortedBy { it.second }.map { it.first }
    /** the core order of the words found by their meaning, then 方言詞 (words only some places say) below the others; with
     *  a 腔口 on, that place's own ones first */
    fun core(d: Dict, r: LookupResult, q: String, place: Int) {
        fun c(l: List<String>) = by(l) { core(d, it, q) }
        r.exact = c(r.exact); r.gloss = c(r.gloss); r.synonyms = c(r.synonyms); r.defs = c(r.defs)
        fun dl(l: List<String>) = by(l) { k -> val ps = d.raw.loc?.get(k); if (ps == null) 0.0 else if (place >= 0 && place in ps) -1.0 else 1.0 }
        r.exact = dl(r.exact); r.taigi = dl(r.taigi); r.contains = dl(r.contains); r.gloss = dl(r.gloss)
        r.synonyms = dl(r.synonyms); r.english = dl(r.english); r.tones = dl(r.tones); r.defs = dl(r.defs)
    }

    private val splitter = Regex("[、，,；;。：:]")
    /** (smaller first) Two groups:
     *  1. the word written exactly as searched, and words whose meaning *is* the search word (食 = 吃。, 媠 = 漂亮的。):
     *     by how common they are (the exact word with a head start, so a rare literary 說 sueh doesn't beat 講)
     *  2. the rest, found inside a meaning: how common, plus a penalty for the meaning's length, more when the search
     *     word is only part of a longer phrase (第一人稱單數) than when it's one of a short list (很、非常) or a short
     *     word (吃喝), and a little for each later meaning */
    private fun core(d: Dict, k: String, q: String): Double {
        val r = EnglishRank.rarity(d, k)
        if (Dict.hanOf(k) == q) return 100 + r - 2
        fun trim(x: String): String { val t = x.trim { it in "「」『』 " }; return if (t.length > 1 && (t.last() == '的' || t.last() == '地')) t.dropLast(1) else t }
        var best: Double? = null
        for ((i, sense) in d.senses(k).withIndex()) {
            val text = sense.text.substringBefore("\n")
            if (!text.contains(q)) continue
            val body = trim(text.trimEnd('。'))
            val parts = body.split(splitter).map { trim(it) }.filter { it.isNotEmpty() }
            val score = if (body == q || parts == listOf(q)) 100 + r + 0.6 * i else {
                val item = parts.filter { it.contains(q) }.minByOrNull { it.length } ?: body
                var pen = if (item == q) 0.0 else if (item.length <= q.length + 1) 1.5 else 6.0
                if (!(parts.size <= 4 && parts.all { it.length <= 4 })) pen += 1
                200 + r + 0.15 * text.length + pen + 0.6 * i
            }
            if (best == null || score < best) best = score
        }
        return best ?: (200 + r + 9)
    }

    /** 台語: a word's value for one of them (smaller first) */
    fun metric(d: Dict, k: String, key: String, q: String, place: Int): Double {
        val han = Dict.hanOf(key)
        return when (k) {
            // (the 台語 deck's order, how common a word is; else its characters')
            "freq" -> EnglishRank.rarity(d, key)
            "exact" -> if (han == q || (d.gl[key] ?: emptyList()).any { it.t == q }) 0.0 else 1.0
            "place" -> if (place < 0) (if (d.raw.loc?.get(key) != null) 0.0 else 1.0) else d.raw.loc?.get(key)?.let { if (place in it) 0.0 else 2.0 } ?: (if (d.isStated(key, place)) 0.5 else 1.0)
            "short" -> han.codePointCount(0, han.length).toDouble()
            else -> 0.0
        }
    }
}

object Lookup {
    private val rankCmp = { d: Dict -> compareBy<String>({ Dict.hanOf(it).cpCount }, { -d.score(Dict.hanOf(it), Dict.codesOf(it)) }) }

    /** * = one or more characters, ? = exactly one */
    fun wildcard(d: Dict, q: String): LookupResult {
        val r = LookupResult()
        r.isPattern = true
        val pat = StringBuilder("^")
        for (ch in q.cps()) {
            when (ch) {
                "*", "＊" -> pat.append(".+")
                "?", "？" -> pat.append(".")
                else -> pat.append(Regex.escape(ch))
            }
        }
        pat.append("$")
        val re = try { Regex(pat.toString()) } catch (_: Exception) { return r }
        val keys = ArrayList<String>()
        for ((h, cs) in d.hanMap.entries.toList()) {
            if (!re.matches(h)) continue
            for (c in cs.toList()) { val k = h + "\t" + c; if (d.baseKeys.contains(k) || d.isUser(k)) keys.add(k) }
        }
        r.pattern = d.withLocal(keys.sortedWith(rankCmp(d)).take(300))
        val seen = r.pattern.toSet()
        val zh = HashSet<String>()
        for ((t, ks) in d.termIndex) if (re.matches(t)) zh.addAll(ks.filter { !seen.contains(it) })
        r.patternZh = zh.sortedWith(rankCmp(d)).take(100)
        return r
    }

    private val sepRe = Regex("[ \\-‑　]+")

    /** words for a 台語 spelling: 皓羅, 台羅, 白話字 (with or without tones) or 方音 */
    fun taigi(d: Dict, q: String, prefs: KeyValue): List<String> {
        val keys = ArrayList<String>(); val seen = HashSet<String>()
        fun add(h: String, codes: List<String>) {
            val k = d.keyOf(Opt(h, codes)) ?: return
            if (d.raw.defs.m[k] == null && !d.baseKeys.contains(k) && !d.isUser(k)) return
            if (seen.add(k)) keys.add(k)
        }
        if (q.codePoints().anyMatch { ConvertEngine.isZy(it) }) {
            val res = ConvertEngine(d, prefs).convert(q)
            for (it in res.items) if (it.isWord) for (o in it.opts) { if (o.han != null && o.codes != null) add(o.han, o.codes) }
        } else {
            val toks = Dict.nfc(q).split(sepRe).filter { it.isNotEmpty() }
            val lists = ArrayList<List<String>>()
            for (t in toks) {
                val c = LinkedHashSet<String>()
                d.latRev[t.lowercase()]?.let { c.addAll(it) }
                ConvertEngine.romKey(t)?.let { rk -> d.tlRev[rk]?.let { c.addAll(it) }; d.pojRev[rk]?.let { c.addAll(it) } }
                val toned = Dict.nfd(t).codePoints().anyMatch { (it in 0x300..0x36F && it != 0x358) || it in '1'.code..'9'.code }
                if (!toned) d.plainRev[Dict.plainKey(t)]?.let { c.addAll(it) }
                if (c.isEmpty()) return emptyList()
                lists.add(c.toList())
            }
            fun combos(ls: List<List<String>>): List<List<String>> {
                var acc: List<List<String>> = listOf(emptyList())
                for (l in ls) {
                    val next = ArrayList<List<String>>()
                    outer@ for (a in acc) for (x in l) { next.add(a + x); if (next.size >= 400) break@outer }
                    acc = next
                }
                return acc
            }
            for (cs in combos(lists)) for (h in d.codeMap[cs.joinToString(" ")]?.toList() ?: emptyList()) add(h, cs)
            if (keys.isEmpty() && lists.size > 1) {
                var i = 0
                while (i < lists.size) {
                    var step = 1
                    for (L in (lists.size - i) downTo 1) {
                        var hit = false
                        for (cs in combos(lists.subList(i, i + L))) {
                            for (h in d.codeMap[cs.joinToString(" ")]?.toList() ?: emptyList()) { add(h, cs); hit = true }
                        }
                        if (hit) { step = L; break }
                    }
                    i += step
                }
                return keys
            }
        }
        return keys.sortedByDescending { d.score(Dict.hanOf(it), Dict.codesOf(it)) }.take(120)
    }

    private val toneRe = Regex("^[1-9](?:[-\\s]?[1-9]){0,7}$")

    /** the search, its lists in the order chosen in 設定 → 詞典 → 搜尋結果的順序 (標準: as they come) */
    /** your own words (自訂) whose word or meaning has the search: listed first, so a word you added always shows */
    /** (light: only the words themselves, for a word of a longer search) */
    fun run(d: Dict, q1: String, place: Int, prefs: KeyValue, split: Boolean = true, light: Boolean = false): LookupResult {
        val q0 = Segmenter.tidy(q1)
        val r = runSorted(d, q0, place, prefs, split, light)
        // (是嗎？: no word like that, so the ? was a question mark)
        if (r.isPattern && r.empty && Segmenter.endsAsking(q0)) {
            val b = Segmenter.bare(q0)
            if (b.isNotEmpty() && !Segmenter.isPattern(b)) return run(d, b, place, prefs, split, light)
        }
        val q = q0
        if (q.isEmpty() || r.isPattern || Regex("^[0-9\\s-]+$").matches(q)) return r
        val low = q.lowercase()
        val info = d.userInfo
        val own = d.userKeys.filter { k -> Dict.hanOf(k).contains(q) || (info[k]?.firstOrNull()?.lowercase()?.contains(low) == true) }.sorted()
        // (one found already stays in its place; the others go first among the words found)
        val shown = (r.exact + r.taigi + r.contains + r.gloss + r.synonyms + r.defs + r.english + r.tones).toSet()
        val rest = own.filter { it !in shown }
        if (rest.isNotEmpty()) r.exact = rest + r.exact
        val all = r.exact + r.taigi + r.contains + r.gloss + r.synonyms + r.defs + r.english + r.tones
        r.onlyOwn = all.isNotEmpty() && r.parts.isEmpty() && all.all { d.isUser(it) }
        return r
    }

    private fun runSorted(d: Dict, q0: String, place: Int, prefs: KeyValue, split: Boolean = true, light: Boolean = false): LookupResult {
        val r = run0(d, q0, place, prefs, split, light)
        val q = q0.trim()
        SearchOrder.core(d, r, q, place)
        if (EngineSettings.searchOrder.isEmpty()) return r
        val m: (String, String) -> Double = { k, key -> SearchOrder.metric(d, k, key, q, place) }
        r.exact = SearchOrder.sort(r.exact, 0, metric = m); r.taigi = SearchOrder.sort(r.taigi, 0, metric = m); r.contains = SearchOrder.sort(r.contains, 0, metric = m)
        r.gloss = SearchOrder.sort(r.gloss, 0, metric = m); r.synonyms = SearchOrder.sort(r.synonyms, 0, metric = m); r.synWords = SearchOrder.sort(r.synWords, 0, metric = m)
        r.defs = SearchOrder.sort(r.defs, 0, metric = m); r.english = SearchOrder.sort(r.english, 0, true, m); r.tones = SearchOrder.sort(r.tones, 0, metric = m)
        return r
    }

    /** 各地講法: each comparison (詞彙比較: a 華語 meaning) with the words the places say for it (the first six) */
    private fun placeGroups(hits: List<CmpEntry>): List<PlaceGroup> {
        val places = ArrayList<PlaceGroup>()
        for (e in hits.take(6)) {
            val order = ArrayList<String>(); val by = HashMap<String, MutableList<Int>>()
            for (row in e.rows) {
                val k = row.han + "\t" + row.codes
                if (by[k] == null) order.add(k)
                by.getOrPut(k) { ArrayList() }.add(row.place)
            }
            places.add(PlaceGroup(e.zh, order.map { PlaceRow(Dict.hanOf(it), Dict.codesOf(it), by[it]!!) }))
        }
        return places
    }

    private fun run0(d: Dict, q0: String, place: Int, prefs: KeyValue, split: Boolean = true, light: Boolean = false): LookupResult {
        val q = q0.trim()
        val r = LookupResult()
        if (q.isEmpty()) return r
        if (Segmenter.isPattern(q)) return wildcard(d, q)
        if (toneRe.matches(q)) {
            val ts = q.filter { it.isDigit() }.map { it - '0' }
            r.tones = toneSearch(d, ts, place)
            if (r.tones.isEmpty() && ts.contains(6)) {
                r.toneNote = if (place < 0) "通行讀音沒有第 6 聲。先在上方選一個有第 6 聲的腔口（例如鹿港），再查一次。"
                else "這個腔口找不到這個聲調組合的詞。第 6 聲只有部分腔口有（例如鹿港）。"
            }
            return r
        }
        val known: (String) -> Boolean = { d.termIndex.containsKey(it) || d.hanMap.containsKey(it) }
        if (q.codePoints().anyMatch { ConvertEngine.isZy(it) || ConvertEngine.isLatinLetter(it) }) {
            // (漢字 and letters together: each word on its own)
            if (split) Segmenter.parts(q, isWord = known)?.let { ps ->
                r.parts = ps
                r.partResults = ps.map { run(d, it, place, prefs, false, true) }
                return r
            }
            r.taigi = d.withLocal(taigi(d, Segmenter.words(q).joinToString(" "), prefs))
            if (light) return r
            addSentences(d, r, r.taigi)
            // 各地講法 (詞彙比較) by a spelling too: the comparisons the words found are in (the first few words)
            val want = r.taigi.take(12)
            val wantKeys = want.toHashSet(); val wantHan = want.map { Dict.hanOf(it) }.toHashSet()
            val inCmp = d.raw.cmp.filter { e -> e.rows.any { (it.han + "\t" + it.codes) in wantKeys } } +
                d.raw.cmp.filter { e -> e.rows.none { (it.han + "\t" + it.codes) in wantKeys } && e.rows.any { it.han in wantHan } }
            r.places = placeGroups(inCmp.distinct())
            // (letters: maybe English too; a section of its own, after the 台語 results)
            if (q.codePoints().noneMatch { ConvertEngine.isZy(it) }) {
                val seen = r.taigi.toHashSet()
                r.english = EnglishRank.taigi(d, q).filter { it !in seen }
            }
            return r
        }
        val seen = HashSet<String>()
        val exact = ArrayList<String>()
        for (k in d.termIndex[q] ?: emptyList<String>()) if (seen.add(k)) exact.add(k)
        for (c in d.hanMap[q]?.toList() ?: emptyList()) {
            val k = q + "\t" + c
            val kk = if (d.baseKeys.contains(k)) k else (d.keyOf(Opt(q, c.split(' '))) ?: k)
            if (seen.add(kk)) exact.add(kk)
        }
        r.exact = exact
        if (light) { r.exact = d.withLocal(r.exact); return r }
        if (q.codePoints().allMatch { ConvertEngine.isHan(it) }) {
            val c = ArrayList<String>()
            for ((h, cs) in d.hanMap.entries.toList()) {
                if (h == q || !h.contains(q)) continue
                for (code in cs.toList()) { val k = h + "\t" + code; if ((d.baseKeys.contains(k) || d.isUser(k)) && !seen.contains(k)) c.add(k) }
            }
            r.contains = c.sortedWith(rankCmp(d)).take(80)
            seen.addAll(r.contains)
        }
        fun rank(k: String) = d.score(Dict.hanOf(k), Dict.codesOf(k)) - 0.15 * Dict.hanOf(k).cpCount
        val g = ArrayList<String>()
        for ((k, arr) in d.gl) if (!seen.contains(k) && arr.any { it.t != q && it.t.contains(q) }) g.add(k)
        r.gloss = g.sortedByDescending { rank(it) }.take(60)
        seen.addAll(r.gloss)
        // 華語 近義詞 (幫忙 → 幫助、協助): a 台語 word may be explained with another 華語 word of the same meaning
        if (q.codePoints().allMatch { ConvertEngine.isHan(it) }) {
            val syns = ZhSynonyms.of(q)
            if (syns.isNotEmpty()) {
                val set = syns.toHashSet()
                val sk = ArrayList<String>(); val used = ArrayList<String>()
                for (s in syns) for (k in d.termIndex[s] ?: emptyList<String>()) if (seen.add(k)) { sk.add(k); if (s !in used) used.add(s) }
                val sg = ArrayList<Pair<String, String>>()
                for ((k, arr) in d.gl) if (!seen.contains(k)) arr.firstOrNull { it.t in set }?.let { sg.add(k to it.t) }
                for ((k, t) in sg.sortedByDescending { rank(it.first) }.take(60)) { seen.add(k); sk.add(k); if (t !in used) used.add(t) }
                r.synonyms = sk
                r.synWords = syns.filter { it in used }
            }
        }
        val m = ArrayList<String>()
        for ((k, i) in d.raw.defs.m) if (!seen.contains(k) && d.raw.defs.t[i].contains(q)) m.add(k)
        r.defs = m.sortedByDescending { rank(it) }.take(60)
        var hits = d.raw.cmp.filter { it.zh == q }
        if (hits.size < 6) hits = hits + d.raw.cmp.filter { it.zh != q && it.zh.contains(q) }.take(6 - hits.size)
        r.places = placeGroups(hits)
        // (each 方言詞 right after the usual word it points to: 臭柿仔 → 柑仔得 金門)
        r.exact = d.withLocal(r.exact)
        val shown = r.exact.toHashSet()
        r.contains = d.withLocal(r.contains).filter { it !in shown }
        val inContains = r.contains.toHashSet()
        r.gloss = d.withLocal(r.gloss).filter { it !in shown && it !in inContains }
        val inGloss = r.gloss.toHashSet()
        r.synonyms = d.withLocal(r.synonyms).filter { it !in shown && it !in inContains && it !in inGloss }
        addSentences(d, r, r.exact)
        // not one word: the words it's made of, each searched on its own
        // (結合鑲嵌 the dictionary doesn't have: 憑心藉筆 → 憑藉 + 心 + 筆, before the words one after another)
        val woven = if (split && r.exact.isEmpty() && !d.hanMap.containsKey(q)) Interleave.split(q) { d.hanMap.containsKey(it) } else null
        if (split && r.exact.isEmpty()) (woven?.parts ?: Segmenter.parts(q, isWord = known))?.let { ps ->
            r.parts = ps
            r.interleave = woven
            r.partResults = ps.map { run(d, it, place, prefs, false, true) }
        }
        return r
    }

    /** words whose syllables have these tones, in the chosen place's readings */
    fun toneSearch(d: Dict, tones: List<Int>, place: Int = -1): List<String> {
        val out = ArrayList<Pair<String, Double>>()
        for (w in d.raw.words) {
            if (w.size != 2) continue
            val cs = (if (place >= 0) d.codesFor(w[0] + "\t" + w[1], place) else w[1]).split(' ').filter { it.isNotEmpty() }
            if (cs.size != tones.size || w[0].cpCount != tones.size) continue
            var ok = true
            for (i in cs.indices) { val l = cs[i].lastOrNull(); if (l == null || l - '0' != tones[i]) { ok = false; break } }
            if (ok) out.add(Pair(w[0] + "\t" + w[1], d.score(w[0], w[1])))
        }
        return out.sortedByDescending { it.second }.take(1000).map { it.first }
    }

    fun addSentences(d: Dict, r: LookupResult, keys: List<String>) {
        val ks = ArrayList<String>()
        for (k in keys) if (!ks.contains(k)) ks.add(k)
        val top = ks.take(6)
        r.sentences = d.sentences(top)
        val hs = ArrayList<String>()
        for (k in top) if (r.sentences.any { it.word == k }) { val h = Dict.hanOf(k); if (!hs.contains(h)) hs.add(h) }
        r.sentenceWords = hs
    }

    /** 各地讀音: only words that are exactly what was typed */
    fun exact(d: Dict, q0: String, prefs: KeyValue): List<String> {
        val q = q0.trim()
        if (q.isEmpty()) return emptyList()
        val out = ArrayList<String>()
        fun add(k: String?) { if (k != null && !out.contains(k) && (d.raw.defs.m[k] != null || d.baseKeys.contains(k))) out.add(k) }
        if (q.codePoints().allMatch { ConvertEngine.isHan(it) }) {
            for (c in d.hanMap[q]?.toList() ?: emptyList()) add(d.keyOf(Opt(q, c.split(' '))))
            return out
        }
        val typed = q.split(sepRe).filter { it.isNotEmpty() }.size
        val zy = q.codePoints().anyMatch { ConvertEngine.isZy(it) }
        for (k in taigi(d, q, prefs)) if (zy || Dict.codesOf(k).split(' ').size == typed) add(k)
        if (zy) {
            val res = ConvertEngine(d, prefs).convert(q)
            if (res.items.count { it.isWord } != 1) return emptyList()
        }
        return out
    }
}

/** words the dictionary says come from Japanese (源自日語「…」, 借自日語…), the more common first, with the Japanese word */
fun Dict.japaneseWords(): List<Pair<String, String>> {
    val re = Regex("(?:源自|借自|來自|譯自|出自)日語|日語原作|日語外來語")
    val src = Regex("日語(?:原作)?「([^」]+)」")
    val out = ArrayList<Triple<String, String, Double>>()
    for ((k, i) in raw.defs.m) {
        val t = raw.defs.t[i]
        if (!re.containsMatchIn(t)) continue
        out.add(Triple(k, src.find(t)?.groupValues?.get(1) ?: "", score(Dict.hanOf(k), Dict.codesOf(k))))
    }
    return out.sortedByDescending { it.third }.map { it.first to it.second }
}
