package com.unoki99.fangfang

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * 使用者: several people on one device, each with their own progress, notes and settings (the same as the iPhone /
 * iPad app's Profiles). No accounts: a user is a name and one of the app's eight colours, shown on the circle at the
 * top left of every page. There's always one: the app asks for the first before anything else (the data already on
 * the device becomes that user's).
 *
 * The user using the app has their files where the app has always kept them and their settings in the app's
 * settings; switching user puts those away into Profiles/<id>/ (the settings as settings.json) and brings the other
 * user's back. 備份與同步: the first user ("main") keeps the old file names (方方詞卡-<device>.json), the others have
 * their own (方方詞卡@<id>-<device>.json); the users themselves are in 方方詞卡-使用者.json in the same folder.
 */
object Profiles {
    class User(val id: String, val name: String, val color: Int, val at: Double, val gone: Boolean = false) {
        fun json(): JSONObject = JSONObject().put("id", id).put("name", name).put("color", color).put("at", at).also { if (gone) it.put("gone", true) }
        companion object {
            fun of(o: JSONObject) = User(o.optString("id"), o.optString("name"), o.optInt("color"), o.optDouble("at", 0.0), o.optBoolean("gone", false))
        }
    }

    const val MAIN = "main"
    const val SHARED_FILE = "方方詞卡-使用者.json"
    private const val LIST_KEY = "profilesList"
    private const val CURRENT_KEY = "profileCurrent"

    /** the app's eight colours (the highlighters'): yellow, green, blue, pink, orange, red, purple, teal */
    val colours = listOf(0xFFFEDF65, 0xFF6FDB7E, 0xFF6DA8FC, 0xFFFE8BC5, 0xFFFBA74C, 0xFFFD6969, 0xFFC29AFE, 0xFF4ED7C3).map { Color(it) }
    val colourNames = listOf("黃", "綠", "藍", "粉紅", "橘", "紅", "紫", "青綠")
    fun colour(i: Int) = colours[i.coerceIn(0, colours.size - 1)]

    var list by mutableStateOf<List<User>>(emptyList()); private set
    var currentId by mutableStateOf(""); private set
    /** changes on every switch: every page is made again */
    var version by mutableIntStateOf(0); private set

    val visible: List<User> get() = list.filter { !it.gone }
    val current: User? get() = visible.firstOrNull { it.id == currentId }
    /** no user yet: the app asks for one before anything else */
    val needsFirst: Boolean get() = current == null

    /** the backup files' names start with this (the first user's are the old names) */
    fun prefix(id: String = currentId) = if (id.isEmpty() || id == MAIN) "方方詞卡-" else "方方詞卡@$id-"

    fun init() {
        list = parse(Prefs.sp.getString(LIST_KEY, "") ?: "")
        currentId = Prefs.sp.getString(CURRENT_KEY, "") ?: ""
    }

    private fun parse(s: String): List<User> = try {
        val a = JSONArray(s); (0 until a.length()).mapNotNull { a.optJSONObject(it)?.let(User::of) }.filter { it.id.isNotEmpty() }
    } catch (_: Exception) { emptyList() }

    private fun write() {
        val a = JSONArray(); for (u in list) a.put(u.json())
        Prefs.sp.edit().putString(LIST_KEY, a.toString()).putString(CURRENT_KEY, currentId).apply()
    }

    private val now: Double get() = System.currentTimeMillis() / 1000.0
    private fun sync() { try { Backup.syncNow() } catch (_: Exception) {} }

    /** a new user, used from now on. The first one takes the data already on the device. */
    fun create(name: String, color: Int) {
        val n = name.trim()
        if (currentId.isEmpty()) {
            if (visible.any { it.id == MAIN }) currentId = MAIN
            else {
                list = list.filter { it.id != MAIN } + User(MAIN, n, color, now)
                currentId = MAIN
                write(); version++
                sync()
                return
            }
        }
        var id: String
        do { id = java.util.UUID.randomUUID().toString().replace("-", "").take(6) } while (list.any { it.id == id })
        list = list + User(id, n, color, now)
        write()
        switchTo(id)
    }

    /** the first start on this device, with users known from the backup folder: one of them chosen */
    fun choose(id: String) {
        if (currentId.isEmpty()) {
            currentId = MAIN
            if (id == MAIN) { write(); version++; sync(); return }
        }
        switchTo(id)
    }

    /** a user that came with words from the browser add-on, not known here yet */
    fun adopt(id: String, name: String, color: Int) {
        if (id.isEmpty() || visible.any { it.id == id }) return
        list = list.filter { it.id != id } + User(id, name.ifEmpty { id }, color, now)
        write()
    }

    fun update(id: String, name: String, color: Int) {
        val u = list.firstOrNull { it.id == id } ?: return
        list = list.map { if (it.id == id) User(id, name.trim().ifEmpty { u.name }, color, now) else it }
        write()
        sync()
    }

    /** another user's everything taken away (not the one using the app) */
    fun delete(id: String) {
        if (id == currentId) return
        val u = list.firstOrNull { it.id == id } ?: return
        list = list.map { if (it.id == id) User(id, u.name, u.color, now, gone = true) else it }
        stash(id).deleteRecursively()
        write()
        sync()
    }

    // MARK: switching

    private val files: List<File> get() = listOf("progress.json", "notes.json", "notesDeleted.json", "grammarPoints.json",
        "grammarPointsDeleted.json", "videoWords.json").map { File(Store.app.filesDir, it) }
    private fun stash(id: String) = File(File(Store.app.filesDir, "Profiles"), id)
    /** settings not set with a Pref, that are a user's too */
    private val rawKeys = listOf("browserPending", com.unoki99.fangfang.ui.LookupHistory.KEY)

    fun switchTo(id: String) {
        if (id == currentId || (visible.none { it.id == id } && id != MAIN)) return
        Store.saveNow()
        // 1. the user leaving: their files and settings put away
        if (currentId.isNotEmpty()) {
            val out = stash(currentId).apply { mkdirs() }
            for (f in files) {
                val to = File(out, f.name)
                to.delete()
                if (f.exists() && !f.renameTo(to)) { f.copyTo(to, true); f.delete() }
            }
            val s = JSONObject()
            for (p in Prefs.userPrefs()) s.put(p.prefKey, p.value)
            for (k in rawKeys) Prefs.sp.getString(k, null)?.let { s.put(k, it) }
            File(out, "settings.json").writeText(s.toString())
        }
        // 2. the user coming: theirs brought back (a new user: nothing, the app as when first installed)
        val from = stash(id)
        for (f in files) {
            f.delete()
            val src = File(from, f.name)
            if (src.exists() && !src.renameTo(f)) { src.copyTo(f, true); src.delete() }
        }
        val s = try { JSONObject(File(from, "settings.json").readText()) } catch (_: Exception) { JSONObject() }
        for (p in Prefs.userPrefs()) if (s.has(p.prefKey)) p.put(s.opt(p.prefKey)) else p.reset()
        val e = Prefs.sp.edit()
        for (k in rawKeys) if (s.has(k)) e.putString(k, s.optString(k)) else e.remove(k)
        e.apply()
        File(from, "settings.json").delete()
        currentId = id
        write()
        // 3. everything read again
        com.unoki99.fangfang.ui.Notes.reload()
        com.unoki99.fangfang.ui.NoteVersions.reload()
        com.unoki99.fangfang.ui.GrammarPoints.reload()
        com.unoki99.fangfang.ui.VideoWords.reload()
        com.unoki99.fangfang.ui.LookupHistory.reload()
        Store.reloadForProfile()
        version++
        sync()
    }

    // MARK: every device's users (備份與同步)

    fun parseShared(text: String?): List<User> = try {
        val o = JSONObject(text ?: "")
        if (o.optString("app") != "fangfang-profiles") emptyList() else parse(o.optJSONArray("users")?.toString() ?: "[]")
    } catch (_: Exception) { emptyList() }

    fun sharedText(): String {
        val a = JSONArray(); for (u in list) a.put(u.json())
        return JSONObject().put("app", "fangfang-profiles").put("users", a).toString(1)
    }

    /** the folder's users merged in (each as it was changed last) */
    fun merge(theirs: List<User>) {
        var l = list
        var changed = false
        for (p in theirs) {
            val mine = l.firstOrNull { it.id == p.id }
            if (mine == null) { l = l + p; changed = true }
            else if (p.at > mine.at && !(p.gone && p.id == currentId)) { l = l.map { if (it.id == p.id) p else it }; changed = true }
        }
        if (changed) { list = l; write() }
    }
}
