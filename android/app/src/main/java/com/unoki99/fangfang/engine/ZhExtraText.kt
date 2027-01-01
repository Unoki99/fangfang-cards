package com.unoki99.fangfang.engine

// English for 華語 words the dictionary made on the device has none for, and 華語 words' Swedish: the app's own files, the same
// as the iPhone / iPad's (ZhEnglishMore.swift, ZhSwedish.swift). Both CC BY-SA 4.0, as CC-CEDICT is.

/** assets install/zh_en.txt: "漢字<tab>注音<tab>c or a<tab>English". c: CC-CEDICT's, for words it writes another way or only
 *  points from (複習 → 復習); a: written (by AI) for this app, not from a dictionary */
object ZhEnglishMore {
    private class Table(val en: Map<String, String>, val own: Set<String>)
    private val all: Table by lazy {
        val t = HashMap<String, String>(12_000); val own = HashSet<String>()
        EngineFiles.text("zh_en.txt")?.lineSequence()?.forEach { l ->
            if (l.startsWith("#")) return@forEach
            val f = l.trimEnd('\r').split('\t')
            if (f.size == 4) { val k = f[0] + "\t" + f[1]; t[k] = f[3]; if (f[2] == "a") own.add(k) }
        }
        Table(t, own)
    }
    /** put on the words that have none */
    fun fill(out: List<ZhEntry>) {
        val t = all.en
        if (t.isNotEmpty()) for (e in out) if (e.en.isNullOrEmpty()) t[e.k]?.let { e.en = it }
    }
    /** written for the app, not CC-CEDICT's */
    fun own(e: ZhEntry): Boolean = e.k in all.own && e.en == all.en[e.k]
}

/** assets install/zh_sv.txt: Swedish for CC-CEDICT's English, written for this app ("漢字<tab>注音<tab>Swedish") */
object ZhSwedish {
    private val written: Map<String, String> by lazy {
        val t = HashMap<String, String>(32_000)
        EngineFiles.text("zh_sv.txt")?.lineSequence()?.forEach { l ->
            val i = l.lastIndexOf('\t')
            if (!l.startsWith("#") && i > 0) t[l.substring(0, i)] = l.substring(i + 1).trimEnd('\r')
        }
        t
    }
    /** made by the AI on this device (ZhMeaning.make), for words not written yet */
    @Volatile var made: Map<String, String> = emptyMap()
    fun meanings(k: String): List<String> = (written[k] ?: made[k])?.split("; ")?.map { it.trim() }?.filter { it.isNotEmpty() } ?: emptyList()
    fun guessed(k: String): Boolean = k !in written && k in made
}
