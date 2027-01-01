package com.unoki99.fangfang

import android.content.Context
import android.net.Uri
import com.unoki99.fangfang.engine.*
import java.io.File

// (Windows) the browser add-on (Firefox on this computer): its 傳到 App opens fangfangcards://safari?… , which
// Windows hands to this program (install-windows.bat tells Windows to); the words come in here. The same as the
// Android app's BrowserLink.kt.

object BrowserImport {
    private const val KEY = "browserPending"
    private fun prefs() = Store.app.getSharedPreferences("fangfang", Context.MODE_PRIVATE)

    @Suppress("UNCHECKED_CAST")
    private fun pending(): MutableList<List<String>> {
        val s = prefs().getString(KEY, "") ?: ""
        if (s.isEmpty()) return ArrayList()
        return try { ((JReader(s).any() as? List<Any?>) ?: emptyList()).mapNotNull { (it as? List<Any?>)?.map { x -> x as? String ?: "" } }.toMutableList() }
        catch (_: Exception) { ArrayList() }
    }
    private fun keep(l: List<List<String>>) { prefs().edit().putString(KEY, if (l.isEmpty()) "" else JWriter.any(l)).apply() }
    val waitingCount: Int get() = pending().size

    private fun unpack(s: String): String? = try {
        String(java.util.Base64.getUrlDecoder().decode(s.trim().trimEnd('=')), Charsets.UTF_8)
    } catch (_: Exception) { null }

    /** a fangfangcards://safari link's words: taken over (how many) */
    @Suppress("UNCHECKED_CAST")
    fun handle(uri: Uri): Int {
        if (uri.scheme != "fangfangcards") return 0
        // (我的進度: the minutes watched with the subtitle panel, by day; and each video's 懂 %,
        // {"yt:abc123": [its name, address, %, when in seconds]}), as on the iPhone / iPad
        if (Store.loaded) {
            uri.getQueryParameter("w")?.let { unpack(it) }?.let { try { JReader(it).any() as? Map<String, Any?> } catch (_: Exception) { null } }
                ?.forEach { (day, m) -> (m as? Number)?.toDouble()?.let { Store.addListening(it, 1, day) } }
            // (成就: the same minutes by language, {"2026-12-30|sv": minutes})
            uri.getQueryParameter("wl")?.let { unpack(it) }?.let { try { JReader(it).any() as? Map<String, Any?> } catch (_: Exception) { null } }
                ?.forEach { (k, m) ->
                    val p = k.split("|"); val l = Store.langCodes.indexOf(p.getOrElse(1) { "" })
                    if (p.size == 2 && l >= 0) (m as? Number)?.toDouble()?.let { Store.addHeard(it, 1, l, p[0]) }
                }
            // (from add-on 2.9: each day's whole time by language, {"id": the browser, "2026-12-30|sv": minutes})
            uri.getQueryParameter("wt")?.let { unpack(it) }?.let { try { JReader(it).any() as? Map<String, Any?> } catch (_: Exception) { null } }
                ?.let { o ->
                    val browser = (o["id"]?.toString() ?: "0").take(8)
                    for ((k, m) in o) if (k != "id") { val p = k.split("|"); if (p.size == 2) (m as? Number)?.toDouble()?.let { Store.addWatched(p[0], browser, p[1], it) } }
                }
            uri.getQueryParameter("vk")?.let { unpack(it) }?.let { try { JReader(it).any() as? Map<String, Any?> } catch (_: Exception) { null } }
                ?.forEach { (id, v) ->
                    val l = v as? List<Any?> ?: return@forEach
                    if (l.size >= 4) Store.noteSeen(id, l[0] as? String ?: "", l[1] as? String ?: "",
                        (l[2] as? Number)?.toDouble() ?: 0.0, (l[3] as? Number)?.toDouble() ?: 0.0, l.getOrNull(4) as? String ?: "")
                }
        }
        // (each video's words you didn't know: kept apart, see VideoWords)
        uri.getQueryParameter("vw")?.let { unpack(it) }?.let { try { JReader(it).any() as? Map<String, Any?> } catch (_: Exception) { null } }
            ?.let { com.unoki99.fangfang.ui.VideoWords.addSent(it, Store.progress.seen) }
        val ops = uri.getQueryParameter("ops")?.let { unpack(it) }?.let { try { JReader(it).any() as? List<Any?> } catch (_: Exception) { null } }
            ?.mapNotNull { (it as? List<Any?>)?.map { x -> x as? String ?: "" } } ?: return 0
        val groups = uri.getQueryParameter("gr")?.let { unpack(it) }?.let { try { JReader(it).any() as? Map<String, Any?> } catch (_: Exception) { null } }
            ?.mapValues { (it.value as? List<Any?>)?.map { x -> x as? String ?: "" } ?: emptyList() } ?: emptyMap()
        val p = pending(); p.addAll(ops.filter { it.size >= 2 })
        if (!Store.loaded) {
            // (not ready yet: the words wait; their groups are made now)
            keep(p)
            for (op in ops) if (op.size >= 4 && op[1] != "k" && op[3].isNotEmpty()) {
                val g = groups[op[3]] ?: emptyList()
                Store.addToGroup(op[3], g.firstOrNull() ?: op[3], g.getOrNull(1) ?: "", op[0])
            }
            return ops.size
        }
        // (everything in one go: see Store.applyBrowser)
        keep(Store.applyBrowser(ops, groups, p))
        Store.saveNow()
        return ops.size
    }

    /** words marked in the app the way the add-on's are (認識 "k" / 不熟 "u"): put in now, or when their language is open */
    fun queue(ops: List<List<String>>) {
        val ks = ops.map { it[0] }.toSet()
        val p = pending().filter { !(it.isNotEmpty() && it[0] in ks && (it.size < 2 || it[1] == "k" || it[1] == "u")) }.toMutableList()
        p.addAll(ops)
        if (!Store.loaded) { keep(p); return }
        keep(Store.applyBrowser(emptyList(), emptyMap(), p))
        Store.saveNow()
    }

    /** the words waiting: put in where the app can (the rest keep waiting) */
    fun apply() {
        if (!Store.loaded) return
        val p = pending()
        if (p.isEmpty()) return
        keep(Store.applyBrowser(emptyList(), emptyMap(), p))
        Store.saveNow()
    }
}

/** the words you know (認識) and don't (不熟), by language, to the browser add-on: it opens example.com with them after
 *  a "#" (which never leaves the computer); the add-on, on that page, keeps them. The same as the Android app's. */
object BrowserKnown {
    class Payload(val url: String, val known: Int, val unknown: Int, val text: String)

    fun payload(): Payload? {
        val names = listOf("tw", "zh", "yue", "hak", "ja", "sv", "eng")
        val known = HashMap<String, MutableSet<String>>(); val unknown = HashMap<String, MutableSet<String>>(); val familiar = HashMap<String, MutableSet<String>>()
        for ((k, st) in Store.progressStatus()) {
            if (st !in 1..3) continue
            val head = Lang.charOf(k) ?: k.substringBefore("\t")
            if (head.isEmpty()) continue
            val l = names[Lang.kind(k).coerceIn(0, names.size - 1)]
            (if (WordMark.knows(st)) known else unknown).getOrPut(l) { HashSet() }.add(head)
            if (st == WordMark.FAMILIAR) familiar.getOrPut(l) { HashSet() }.add(head)
        }
        val json = JWriter.any(mapOf("v" to 1, "k" to known.mapValues { it.value.toList() }, "u" to unknown.mapValues { it.value.toList() }, "m" to familiar.mapValues { it.value.toList() }, "f" to emptyList<Any>()))
        val d = java.util.zip.Deflater(java.util.zip.Deflater.BEST_COMPRESSION, true)
        d.setInput(json.toByteArray(Charsets.UTF_8)); d.finish()
        val out = java.io.ByteArrayOutputStream(); val buf = ByteArray(1 shl 16)
        while (!d.finished()) { val n = d.deflate(buf); out.write(buf, 0, n) }
        d.end()
        val b = java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(out.toByteArray())
        return Payload("https://example.com/#fangfang-known=$b", known.values.sumOf { it.size }, unknown.values.sumOf { it.size }, "fangfang-known:$b")
    }

    /** opens the page in Firefox (where the add-on is), or the usual browser when Firefox isn't there */
    fun open(ctx: Context, url: String) {
        if (com.unoki99.fangfang.desktop.Os.mac) {
            // (a Mac: in Firefox when it's there, else the usual browser)
            try {
                if (File("/Applications/Firefox.app").isDirectory || File(System.getProperty("user.home"), "Applications/Firefox.app").isDirectory) {
                    ProcessBuilder("open", "-a", "Firefox", url).start(); return
                }
            } catch (_: Exception) {}
            try { java.awt.Desktop.getDesktop().browse(java.net.URI(url)) } catch (_: Exception) {}
            return
        }
        val firefox = listOfNotNull(System.getenv("ProgramFiles"), System.getenv("ProgramFiles(x86)"), System.getenv("LOCALAPPDATA")?.let { "$it\\Programs" })
            .map { File(it, "Mozilla Firefox\\firefox.exe") }.firstOrNull { it.isFile }
        try {
            if (firefox != null) { ProcessBuilder(firefox.path, url).start(); return }
        } catch (_: Exception) {}
        try { java.awt.Desktop.getDesktop().browse(java.net.URI(url)) } catch (_: Exception) {}
    }
}
