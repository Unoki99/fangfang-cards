package com.unoki99.fangfang.engine

// Searching several words at once: 陰謀論 (not a word) → 陰謀 + 論, or typed with spaces: 陰謀 論; a whole sentence too.
object Segmenter {
    /** how many words of a search are listed */
    private const val most = 80
    /** (not the hyphen: 羅馬字 has it; not ' either: xi'an) */
    private val marks = "，。、！？；：,.!?;:…⋯—–～~·・•「」『』（）()《》〈〉【】〔〕[]{}\"“”‘|｜／/\\".toSet()
    private fun hasMark(c: Char) = c in marks || c.isWhitespace()
    private fun asks(c: Char) = c == '?' || c == '？'

    /** * = one or more characters, ? = exactly one. A ? with other punctuation or a space in the search, or at the end
     *  of five characters or more, is a question mark */
    fun isPattern(q: String): Boolean {
        if (q.any { it == '*' || it == '＊' }) return true
        val n = q.count { asks(it) }
        if (n == 0) return false
        if (q.any { hasMark(it) && !asks(it) }) return false
        return !(n == 1 && endsAsking(q) && q.cpCount > 5)
    }
    fun endsAsking(q: String) = q.isNotEmpty() && asks(q.last())

    /** a search without the punctuation around it (你好！ → 你好) */
    fun bare(q0: String): String = q0.trim { hasMark(it) }
    /** (a pattern stays as it is; only punctuation: too) */
    fun tidy(q0: String): String {
        val q = q0.trim()
        if (isPattern(q)) return q
        return bare(q).ifEmpty { q }
    }

    /** written in letters: its words, without punctuation (Vad heter du? → Vad, heter, du) */
    fun words(q: String): List<String> {
        val out = ArrayList<String>(); val s = StringBuilder()
        for (c in q.replace('’', '\'')) if (hasMark(c)) { if (s.isNotEmpty()) { out.add(s.toString()); s.clear() } } else s.append(c)
        if (s.isNotEmpty()) out.add(s.toString())
        return out
    }

    /** the words a search is made of, or null when it's one search:
     *  - 漢字 typed with spaces or punctuation between them (羅馬字 with spaces is one word: tsiah png)
     *  - 漢字 that aren't a word, split into the longest words from the left (isWord says what's a word), or by cut
     *    (華語: ZhSegment's words)
     *  - words in letters among the 漢字, each on its own */
    fun parts(q0: String, maxLen: Int = 8, cut: ((String) -> List<String>)? = null, isWord: (String) -> Boolean): List<String>? {
        val q = bare(q0)
        fun han(c: String) = ConvertEngine.isHan(c.codePointAt(0))
        val all = q.cps()
        if (all.none { han(it) } || isWord(q)) return null
        class Run(val han: Boolean, val text: StringBuilder)
        val runs = ArrayList<Run>(); var open = false
        for (c in all) {
            if (c.length == 1 && hasMark(c[0])) { open = false; continue }
            val h = han(c); val last = runs.lastOrNull()
            if (open && last != null && last.han == h) last.text.append(c) else runs.add(Run(h, StringBuilder(c)))
            open = true
        }
        val out = LinkedHashSet<String>()
        fun add(w: String) { if (w.isNotEmpty()) out.add(w) }
        for (r in runs) {
            val text = r.text.toString(); val cs = text.cps()
            if (!r.han || cs.size < 2 || isWord(text)) { add(if (r.han) text else text.trim('-', '‑', '\'')); continue }
            if (cut != null) { cut(text).forEach { add(it) }; continue }
            var i = 0
            while (i < cs.size) {
                var step = 1
                for (l in minOf(maxLen, cs.size - i) downTo 2) if (isWord(cs.subList(i, i + l).joinToString(""))) { step = l; break }
                add(cs.subList(i, i + step).joinToString(""))
                i += step
            }
        }
        return if (out.size > 1 || (runs.size > 1 && out.isNotEmpty())) out.take(most) else null
    }
}
