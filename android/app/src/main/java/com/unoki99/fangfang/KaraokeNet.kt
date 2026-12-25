package com.unoki99.fangfang

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.net.URLEncoder

// 卡拉 OK's microphones, the same as the iPhone / iPad app's (KaraokeMic.swift, KaraokeLan.swift): a phone or the
// computer version joins a karaoke device on the local Wi-Fi as a microphone, or is the karaoke device itself.
// The karaoke device announces itself (Bonjour / DNS-SD, _ffkaraoke._tcp, "am" = 1 when it plays Apple Music: only
// the Apple devices), a microphone connects to it over TCP, and every packet goes as its length (4 bytes, big-endian)
// and then the packet: one byte saying what it is, then its contents
//   1 voice (16-bit samples, 24 kHz) · 2 the microphone's settings (JSON: vol, echo, mute) · 3 the song (JSON: title,
//   lines, and its lyrics with their times as LRCLIB writes them: id, trackName, artistName, duration, plainLyrics,
//   syncedLyrics) · 4 where the song is (JSON: line, frac) · 5 a song asked for · 6 the queue · 7 lyrics for a queued
//   song · 8 the song's clock (JSON: pos, the seconds into it the lyrics are at; playing) · 9 a microphone's control
//   (JSON: op = next, toggle, remove (item))
//   16 hello (the microphone first: name) · 17 welcome (the answer: name, token, udp, am)
// The voice goes over UDP to the welcome's port (the token, 4 bytes, then the voice packet), never waited for.
// What the system does itself (finding each other, the speaker, the microphone, opening a video) is KaraokePlatform.

object KaraokeWire {
    const val TYPE = "_ffkaraoke._tcp"
    const val VOICE = 1; const val SETTINGS = 2; const val SONG = 3; const val PLACE = 4; const val ADD = 5
    const val QUEUE = 6; const val LYRICS = 7; const val CLOCK = 8; const val CONTROL = 9; const val HELLO = 16; const val WELCOME = 17
    const val RATE = 24000

    fun packet(t: Int, body: ByteArray): ByteArray = ByteArray(body.size + 1).also { it[0] = t.toByte(); System.arraycopy(body, 0, it, 1, body.size) }
    fun json(t: Int, o: Any?): ByteArray = packet(t, JWriter.any(o).toByteArray(Charsets.UTF_8))
    @Suppress("UNCHECKED_CAST")
    fun body(p: ByteArray): Map<String, Any?>? = try {
        JReader(String(p, 1, p.size - 1, Charsets.UTF_8)).any() as? Map<String, Any?>
    } catch (_: Exception) { null }

    fun write(out: OutputStream, p: ByteArray) {
        synchronized(out) {
            val n = p.size
            out.write(byteArrayOf((n ushr 24).toByte(), (n ushr 16).toByte(), (n ushr 8).toByte(), n.toByte()))
            out.write(p)
            out.flush()
        }
    }

    fun read(inp: DataInputStream): ByteArray {
        val n = inp.readInt()
        if (n < 1 || n > 8_000_000) throw java.io.IOException("bad packet")
        val b = ByteArray(n)
        inp.readFully(b)
        return b
    }

    /** this device's name for the others: 一起玩's name, else the device's */
    val myName: String get() = Prefs.coopName.value.trim().ifEmpty { KaraokePlatform.deviceName() }.take(40)
}

/** a karaoke device found on the local network */
data class KaraokeFound(val name: String, val host: InetAddress, val port: Int, val am: Boolean)

/** a song a microphone asked for (Apple Music: only an Apple karaoke device plays it; YouTube), waiting its turn */
data class KQItem(
    val id: String, val kind: String, val title: String, val artist: String, val by: String = "",
    val song: Map<String, Any?>? = null, val video: String? = null, val art: String? = null, val lyrics: Map<String, Any?>? = null,
) {
    fun map(): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("id", id); put("kind", kind); put("title", title); put("artist", artist); put("by", by)
        song?.let { put("song", it) }; video?.let { put("video", it) }; art?.let { put("art", it) }; lyrics?.let { put("lyrics", it) }
    }

    companion object {
        @Suppress("UNCHECKED_CAST")
        fun of(m: Map<String, Any?>?): KQItem? {
            m ?: return null
            val id = m["id"] as? String ?: return null
            return KQItem(id, m["kind"] as? String ?: "yt", m["title"] as? String ?: "", m["artist"] as? String ?: "", m["by"] as? String ?: "",
                m["song"] as? Map<String, Any?>, m["video"] as? String, m["art"] as? String, m["lyrics"] as? Map<String, Any?>)
        }
        fun newId(): String = java.util.UUID.randomUUID().toString().uppercase()
    }
}

/** lyrics for a queued song, as the karaoke device keeps them (LRCLIB's, or typed in) */
data class KLyrics(val id: Int, val title: String, val artist: String, val duration: Double?, val plain: String?, val synced: String?) {
    fun map(): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("id", id); put("title", title); put("artist", artist)
        duration?.let { put("duration", it) }; plain?.let { put("plain", it) }; synced?.let { put("synced", it) }
    }
    /** the text shown (the synced lyrics without their times when there's no plain text) */
    val text: String get() = plain?.takeIf { it.isNotBlank() }
        ?: synced.orEmpty().lines().joinToString("\n") { it.replace(Regex("^(\\[[0-9:.]+\\]\\s*)+"), "") }.trim()
    val timed: Boolean get() = !synced.isNullOrBlank()
    fun timedLyrics(): TimedLyrics = TimedLyrics(id, title, artist, duration ?: 0.0,
        if (!synced.isNullOrBlank()) LRC.lines(synced) else LRC.linesFromText(plain.orEmpty(), emptyList()))

    companion object {
        fun of(m: Map<String, Any?>?): KLyrics? {
            m ?: return null
            return KLyrics((m["id"] as? Number)?.toInt() ?: 0, m["title"] as? String ?: "", m["artist"] as? String ?: "",
                (m["duration"] as? Number)?.toDouble(), m["plain"] as? String, m["synced"] as? String)
        }
        fun typed(title: String, artist: String, text: String) =
            KLyrics(-(1_000_000_000 + (Math.random() * 999_999_999).toInt()), title, artist, null, text, null)

        /** LRCLIB's songs for this (the timed ones first) */
        @Suppress("UNCHECKED_CAST")
        suspend fun search(q: String): List<KLyrics> = withContext(Dispatchers.IO) {
            try {
                val c = URL("https://lrclib.net/api/search?q=" + URLEncoder.encode(q, "UTF-8")).openConnection() as HttpURLConnection
                c.connectTimeout = 10000; c.readTimeout = 10000
                c.setRequestProperty("User-Agent", "FangfangCards/1.0")
                if (c.responseCode != 200) { c.disconnect(); return@withContext emptyList() }
                val t = c.inputStream.bufferedReader().use { it.readText() }; c.disconnect()
                ((JReader(t).any() as? List<Any?>) ?: emptyList()).mapNotNull { o ->
                    val m = o as? Map<String, Any?> ?: return@mapNotNull null
                    if (m["instrumental"] == true) return@mapNotNull null
                    val x = KLyrics((m["id"] as? Number)?.toInt() ?: 0, m["trackName"] as? String ?: "", m["artistName"] as? String ?: "",
                        (m["duration"] as? Number)?.toDouble(), (m["plainLyrics"] as? String)?.takeIf { it.isNotBlank() },
                        (m["syncedLyrics"] as? String)?.takeIf { it.isNotBlank() })
                    if (x.text.isEmpty()) null else x
                }.sortedBy { if (it.timed) 0 else 1 }
            } catch (_: Exception) { emptyList() }
        }
    }
}

/** Apple Music's songs (the iTunes search), for a microphone joined to an Apple karaoke device: the song as the
 *  iPhone app keeps it (trackId, trackName, artistName, artworkUrl100…) */
object KaraokeAppleSearch {
    @Suppress("UNCHECKED_CAST")
    suspend fun search(q: String): List<Map<String, Any?>> = withContext(Dispatchers.IO) {
        fun get(country: String): List<Map<String, Any?>> = try {
            val u = "https://itunes.apple.com/search?media=music&entity=song&limit=40&country=$country&term=" + URLEncoder.encode(q, "UTF-8")
            val c = URL(u).openConnection() as HttpURLConnection
            c.connectTimeout = 10000; c.readTimeout = 10000
            if (c.responseCode != 200) { c.disconnect(); emptyList() } else {
                val t = c.inputStream.bufferedReader().use { it.readText() }; c.disconnect()
                (((JReader(t).any() as? Map<String, Any?>)?.get("results") as? List<Any?>) ?: emptyList()).mapNotNull { o ->
                    val m = o as? Map<String, Any?> ?: return@mapNotNull null
                    if (m["trackId"] == null || m["trackName"] == null) return@mapNotNull null
                    // (only what the iPhone app reads)
                    mapOf("trackId" to (m["trackId"] as Number).toLong(), "trackName" to m["trackName"], "artistName" to (m["artistName"] ?: ""),
                        "collectionName" to m["collectionName"], "artworkUrl100" to m["artworkUrl100"], "previewUrl" to m["previewUrl"],
                        "trackTimeMillis" to (m["trackTimeMillis"] as? Number)?.toLong()).filterValues { it != null }
                }
            }
        } catch (_: Exception) { emptyList() }
        val cc = java.util.Locale.getDefault().country.lowercase().ifEmpty { "us" }
        get(cc).ifEmpty { if (cc != "tw") get("tw") else emptyList() }
    }
}

/** 點歌 from a YouTube link: its video id (watch?v=, youtu.be/, shorts/, live/, embed/), or the id on its own */
object YouTubeIds {
    private val ok = Regex("^[A-Za-z0-9_-]{11}$")
    fun of(text: String): String? {
        val t = text.trim()
        if (ok.matches(t)) return t
        val u = try { java.net.URI(if (t.startsWith("http")) t else "https://$t") } catch (_: Exception) { return null }
        u.rawQuery?.split("&")?.firstOrNull { it.startsWith("v=") }?.removePrefix("v=")?.takeIf { ok.matches(it) }?.let { return it }
        val parts = (u.path ?: "").split("/").filter { it.isNotEmpty() }
        if (u.host?.contains("youtu.be") == true) parts.firstOrNull()?.takeIf { ok.matches(it) }?.let { return it }
        val i = parts.indexOfFirst { it in setOf("shorts", "live", "embed", "v") }
        if (i >= 0 && i + 1 < parts.size && ok.matches(parts[i + 1])) return parts[i + 1]
        return null
    }

    /** its name and channel (YouTube's oEmbed) */
    @Suppress("UNCHECKED_CAST")
    suspend fun info(id: String): Pair<String, String>? = withContext(Dispatchers.IO) {
        try {
            val c = URL("https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=$id").openConnection() as HttpURLConnection
            c.connectTimeout = 8000; c.readTimeout = 8000
            if (c.responseCode != 200) { c.disconnect(); return@withContext null }
            val m = JReader(c.inputStream.bufferedReader().use { it.readText() }).any() as? Map<String, Any?>
            c.disconnect()
            (m?.get("title") as? String ?: id) to (m?.get("author_name") as? String ?: "")
        } catch (_: Exception) { null }
    }
}

// MARK: - the karaoke device's mixer: each microphone's voice, its volume and one echo, into the speaker

class KaraokeMixer {
    private class Slot {
        // (24 kHz; the voice waiting, at most 50 ms of it)
        val ring = FloatArray(8192)
        var w = 0L
        var r = 0L
        var vol = 1f
        var echo = 0.3f
        var muted = false
        // (the echo: 110 ms, once, and a little room at 45 ms)
        val past = FloatArray(4096)
        var p = 0
    }
    private val slots = HashMap<String, Slot>()
    private val maxWaiting = KaraokeWire.RATE / 20
    private var last = 0f

    fun feed(id: String, pcm: ByteArray, off: Int, len: Int) {
        val n = len / 2
        if (n <= 0) return
        synchronized(this) {
            val s = slots.getOrPut(id) { Slot() }
            if (s.muted) return
            if (s.w - s.r + n > maxWaiting) return       // (late packets in a bunch: dropped, so the voice doesn't lag)
            for (i in 0 until n) {
                val lo = pcm[off + 2 * i].toInt() and 0xff
                val hi = pcm[off + 2 * i + 1].toInt()
                s.ring[((s.w + i) and 8191).toInt()] = ((hi shl 8) or lo).toShort() / 32768f
            }
            s.w += n
        }
    }

    fun set(id: String, vol: Float, echo: Float, muted: Boolean) {
        synchronized(this) { val s = slots.getOrPut(id) { Slot() }; s.vol = vol.coerceIn(0f, 2f); s.echo = echo.coerceIn(0f, 1f); s.muted = muted }
    }

    fun remove(id: String) { synchronized(this) { slots.remove(id) } }
    fun clear() { synchronized(this) { slots.clear() } }

    /** the next `frames` samples at 48 kHz (each microphone at 24 kHz, made twice as many) */
    fun render(out: ShortArray, frames: Int) {
        val half = frames / 2
        val mix = FloatArray(half)
        synchronized(this) {
            for (s in slots.values) {
                val have = (s.w - s.r).toInt()
                val g = if (s.muted) 0f else s.vol
                val wet = 0.30f * s.echo
                val room = 0.12f + 0.25f * s.echo
                for (i in 0 until half) {
                    val x = if (i < have) s.ring[((s.r + i) and 8191).toInt()] else 0f
                    val e1 = s.past[(s.p - 2640 + 4096 * 2) and 4095]
                    val e2 = s.past[(s.p - 1080 + 4096 * 2) and 4095]
                    s.past[s.p] = x; s.p = (s.p + 1) and 4095
                    mix[i] += g * (x + wet * e1 + room * 0.35f * e2)
                }
                s.r += minOf(have, half).toLong()
            }
        }
        var prev = last
        for (i in 0 until half) {
            val v = mix[i].coerceIn(-1f, 1f)
            out[2 * i] = (((prev + v) * 0.5f) * 32767).toInt().toShort()
            out[2 * i + 1] = (v * 32767).toInt().toShort()
            prev = v
        }
        last = prev
        for (i in 2 * half until frames) out[i] = out[maxOf(0, 2 * half - 1)]
    }
}

// MARK: - the karaoke device: the microphones that joined, the queue

object KaraokeHost {
    var on by mutableStateOf(false); private set
    /** the microphones connected: their id → name */
    val mics = mutableStateMapOf<String, String>()
    val upcoming = mutableStateListOf<KQItem>()
    var playing by mutableStateOf<KQItem?>(null); private set

    private class Client(val id: String, val sock: Socket) {
        var name = ""
        var token = 0
        val out: OutputStream = sock.getOutputStream()
        fun send(p: ByteArray) { try { KaraokeWire.write(out, p) } catch (_: Exception) {} }
    }
    private val clients = java.util.concurrent.ConcurrentHashMap<String, Client>()
    private val byToken = java.util.concurrent.ConcurrentHashMap<Int, String>()
    private var server: ServerSocket? = null
    private var udp: DatagramSocket? = null
    private var n = 0
    val mixer = KaraokeMixer()
    private val scope = MainScope()
    // (packets sent one after another, off the main thread)
    private val io = java.util.concurrent.Executors.newSingleThreadExecutor { r -> Thread(r, "karaoke-send").apply { isDaemon = true } }
    private var ticker: kotlinx.coroutines.Job? = null
    private var lastSong = ""
    private var nearEnd = false
    /** lyrics chosen for queued YouTube videos (video id → lyrics): used instead of looking them up */
    private val videoLyrics = HashMap<String, KLyrics>()
    fun lyricsFor(video: String): KLyrics? = videoLyrics[video]

    fun start() {
        if (on) return
        on = true
        mixer.clear()
        val s = try { ServerSocket(0) } catch (_: Exception) { null }
        val u = try { DatagramSocket(0) } catch (_: Exception) { null }
        server = s; udp = u
        if (s == null) { on = false; return }
        Thread({ acceptLoop(s) }, "karaoke-accept").apply { isDaemon = true; start() }
        if (u != null) Thread({ udpLoop(u) }, "karaoke-udp").apply { isDaemon = true; priority = Thread.MAX_PRIORITY; start() }
        KaraokePlatform.advertise(KaraokeWire.myName, s.localPort, false)
        KaraokePlatform.startOutput { buf, frames -> mixer.render(buf, frames) }
        ticker = scope.launch { while (isActive) { tick(); delay(100) } }
    }

    fun stop() {
        if (!on) return
        on = false
        ticker?.cancel(); ticker = null
        KaraokePlatform.stopAdvertising()
        KaraokePlatform.stopOutput()
        try { server?.close() } catch (_: Exception) {}
        try { udp?.close() } catch (_: Exception) {}
        server = null; udp = null
        for (c in clients.values) try { c.sock.close() } catch (_: Exception) {}
        clients.clear(); byToken.clear(); mics.clear()
        mixer.clear()
        upcoming.clear(); playing = null
        lastSong = ""
    }

    private fun acceptLoop(s: ServerSocket) {
        while (!s.isClosed) {
            val sock = try { s.accept() } catch (_: Exception) { break }
            sock.tcpNoDelay = true
            val c = synchronized(this) { n += 1; Client("lan$n", sock) }
            clients[c.id] = c
            Thread({ clientLoop(c) }, "karaoke-mic").apply { isDaemon = true; start() }
        }
    }

    private fun clientLoop(c: Client) {
        try {
            val inp = DataInputStream(BufferedInputStream(c.sock.getInputStream()))
            while (true) {
                val p = KaraokeWire.read(inp)
                got(c, p)
            }
        } catch (_: Exception) {
        } finally {
            clients.remove(c.id)
            if (c.token != 0) byToken.remove(c.token)
            mixer.remove(c.id)
            try { c.sock.close() } catch (_: Exception) {}
            scope.launch { mics.remove(c.id) }
        }
    }

    private fun got(c: Client, p: ByteArray) {
        val t = p[0].toInt() and 0xff
        if (t == KaraokeWire.HELLO) {
            if (c.name.isNotEmpty()) return
            c.name = (KaraokeWire.body(p)?.get("name") as? String).orEmpty().take(40).ifEmpty { "?" }
            c.token = (1..Int.MAX_VALUE).random()
            byToken[c.token] = c.id
            c.send(KaraokeWire.json(KaraokeWire.WELCOME, mapOf("name" to KaraokeWire.myName, "token" to c.token,
                "udp" to (udp?.localPort ?: 0), "am" to false, "v" to 1)))
            scope.launch { mics[c.id] = c.name; sendSong(listOf(c.id)); sendQueue(listOf(c.id)) }
            return
        }
        if (c.name.isEmpty()) return
        when (t) {
            KaraokeWire.VOICE -> mixer.feed(c.id, p, 1, p.size - 1)
            KaraokeWire.SETTINGS -> KaraokeWire.body(p)?.let { o ->
                mixer.set(c.id, (o["vol"] as? Number)?.toFloat() ?: 1f, (o["echo"] as? Number)?.toFloat() ?: 0.3f, o["mute"] == true)
            }
            KaraokeWire.ADD -> KQItem.of(KaraokeWire.body(p))?.let { i -> scope.launch { add(i.copy(by = c.name)) } }
            KaraokeWire.CONTROL -> KaraokeWire.body(p)?.let { o ->
                val item = o["item"] as? String
                scope.launch {
                    when (o["op"]) {
                        "next" -> playNext()
                        "toggle" -> KaraokeSong.toggle()
                        "remove" -> upcoming.firstOrNull { it.id == item }?.let { remove(it) }
                    }
                }
            }
            KaraokeWire.LYRICS -> KaraokeWire.body(p)?.let { o ->
                @Suppress("UNCHECKED_CAST")
                val l = KLyrics.of(o["lyrics"] as? Map<String, Any?>)
                val item = o["item"] as? String
                if (l != null && item != null) scope.launch { setLyrics(item, l) }
            }
        }
    }

    private fun udpLoop(u: DatagramSocket) {
        val buf = ByteArray(4096)
        val pk = DatagramPacket(buf, buf.size)
        while (!u.isClosed) {
            try { u.receive(pk) } catch (_: Exception) { break }
            if (pk.length <= 5) continue
            val token = ((buf[0].toInt() and 0xff) shl 24) or ((buf[1].toInt() and 0xff) shl 16) or ((buf[2].toInt() and 0xff) shl 8) or (buf[3].toInt() and 0xff)
            val id = byToken[token] ?: continue
            if (buf[4].toInt() == KaraokeWire.VOICE) mixer.feed(id, buf, 5, pk.length - 5)
        }
    }

    private fun send(ids: List<String>?, p: ByteArray) {
        val to = ids?.mapNotNull { clients[it] } ?: clients.values.toList()
        if (to.isEmpty()) return
        io.execute { for (c in to) if (c.name.isNotEmpty()) c.send(p) }
    }

    // MARK: 點歌

    /** a song asked for: in the queue; nothing from the queue playing → it starts now */
    fun add(i: KQItem) {
        if (!on) return
        upcoming.add(i)
        if (playing == null) playNext() else sendQueue()
    }

    /** the next song in the queue: opened (YouTube: in the browser, or the YouTube app) */
    fun playNext() {
        val i = upcoming.removeFirstOrNull()
        playing = i
        nearEnd = false
        if (i?.video != null) {
            KLyrics.of(i.lyrics)?.let { videoLyrics[i.video] = it }
            KaraokePlatform.openVideo(i.video)
        }
        sendQueue()
    }

    fun remove(i: KQItem) { upcoming.remove(i); sendQueue() }
    fun move(i: KQItem, by: Int) {
        val k = upcoming.indexOf(i); val to = (k + by).coerceIn(0, upcoming.size - 1)
        if (k < 0 || k == to) return
        upcoming.removeAt(k); upcoming.add(to, i); sendQueue()
    }

    fun setLyrics(item: String, l: KLyrics) {
        val k = upcoming.indexOfFirst { it.id == item }
        if (k >= 0) upcoming[k] = upcoming[k].copy(lyrics = l.map())
        else playing?.takeIf { it.id == item }?.let { n ->
            playing = n.copy(lyrics = l.map())
            n.video?.let { v -> videoLyrics[v] = l; KaraokeSong.lyricsChanged(v) }
        }
        sendQueue()
    }

    private fun sendQueue(ids: List<String>? = null) {
        send(ids, KaraokeWire.json(KaraokeWire.QUEUE, mapOf("now" to playing?.map(), "items" to upcoming.map { it.map() })))
    }

    private fun sendSong(ids: List<String>? = null) {
        send(ids, KaraokeWire.json(KaraokeWire.SONG, mapOf("title" to KaraokeSong.title(), "lines" to KaraokeSong.lines(), "lyrics" to KaraokeSong.lyrics())))
    }

    private fun tick() {
        // (the queue's video at its end, or the browser went on to another video after it: the next song)
        playing?.video?.let { v -> KaraokeSong.video()?.let { (id, t, d, paused) ->
            if (id == v) { if (d > 1 && t >= d - 1.5) nearEnd = true; if (nearEnd && paused) playNext() }
            else if (nearEnd && id.isNotEmpty()) playNext()
        } }
        if (clients.isEmpty()) return
        val lines = KaraokeSong.lines()
        val key = KaraokeSong.title() + "|" + lines.size + "|" + (lines.firstOrNull() ?: "")
        if (key != lastSong) { lastSong = key; sendSong() }
        KaraokeSong.place()?.let { (line, frac) -> send(null, KaraokeWire.json(KaraokeWire.PLACE, mapOf("line" to line, "frac" to frac))) }
        KaraokeSong.clock()?.let { (pos, playing) -> send(null, KaraokeWire.json(KaraokeWire.CLOCK, mapOf("pos" to pos, "playing" to playing))) }
    }
}

/** what the karaoke device is playing, for the microphones: the YouTube song in the browser (the computer version,
 *  with its lyrics), else nothing */
object KaraokeSong {
    fun title(): String = if (YtLink.live()) YtLink.song?.title.orEmpty() else ""
    fun lines(): List<String> = if (YtLink.live()) com.unoki99.fangfang.ui.YtLyricsState.lines.map { it.text } else emptyList()
    fun place(): Pair<Int, Double>? {
        if (!YtLink.live()) return null
        val st = com.unoki99.fangfang.ui.YtLyricsState
        val pos = YtLink.position() + st.offset + st.EARLY
        val i = st.lineAt(pos)
        if (i < 0) return null
        val a = st.lines[i].t ?: return i to 0.0
        val b = st.endOf(i)
        return i to (if (b > a && b < Double.MAX_VALUE) ((pos - a) / (b - a)).coerceIn(0.0, 1.0) else 0.0)
    }
    /** the song's lyrics with their times, for the microphones to show them as karaoke does */
    fun lyrics(): Map<String, Any?>? {
        if (!YtLink.live()) return null
        val st = com.unoki99.fangfang.ui.YtLyricsState
        val p = st.pick ?: return null
        val s = YtLink.song
        val timed = p.lines.any { it.t != null }
        val text = p.lines.joinToString("\n") { it.text }
        return mapOf("id" to p.id, "trackName" to (s?.title ?: p.track), "artistName" to (s?.artist ?: p.artist), "duration" to (s?.d ?: p.duration),
            "plainLyrics" to text, "syncedLyrics" to if (timed) (p.own?.lrc ?: LRC.make(p.lines, p.track, p.artist, p.duration)) else null)
            .filterValues { it != null }
    }
    /** where the lyrics are in the song (seconds, with 對時), and whether it's playing */
    fun clock(): Pair<Double, Boolean>? {
        if (!YtLink.live()) return null
        val s = YtLink.song ?: return null
        return (YtLink.position() + com.unoki99.fangfang.ui.YtLyricsState.offset) to s.playing
    }
    /** (a microphone's 播放 / 暫停) */
    fun toggle() { val s = YtLink.song ?: return; if (s.playing) YtLink.pause() else YtLink.play() }
    /** the browser's video: its id, where it is, how long, paused */
    fun video(): Quad? = YtLink.song?.takeIf { YtLink.live() }?.let { Quad(it.id, YtLink.position(), it.d, !it.playing) }
    data class Quad(val id: String, val t: Double, val d: Double, val paused: Boolean)
    /** lyrics chosen for the video playing: shown now */
    fun lyricsChanged(video: String) {
        if (YtLink.song?.id == video) KaraokeHost.lyricsFor(video)?.let { com.unoki99.fangfang.ui.YtLyricsState.useQueued(it.timedLyrics()) }
    }
}

// MARK: - a microphone: the karaoke devices found, joining one, the voice, the lyrics it sends

object KaraokeMic {
    val hosts = mutableStateListOf<KaraokeFound>()
    var joined by mutableStateOf<KaraokeFound?>(null); private set
    var connecting by mutableStateOf(false); private set
    var title by mutableStateOf(""); private set
    val lines = mutableStateListOf<String>()
    var line by mutableIntStateOf(-1); private set
    var level by mutableFloatStateOf(0f); private set
    var noMic by mutableStateOf(false)
    var queueNow by mutableStateOf<KQItem?>(null); private set
    val queue = mutableStateListOf<KQItem>()
    /** the karaoke device plays Apple Music (an iPhone / iPad) */
    var appleMusic by mutableStateOf(false); private set
    var muted by mutableStateOf(false); private set
    /** the karaoke device's song is playing (from its clock) */
    var hostPlaying by mutableStateOf(false); private set
    /** the karaoke device's song's lyrics, shown here as karaoke shows them (KaraokeLines) */
    var remoteLyrics by mutableStateOf<TimedLyrics?>(null); private set
    const val REMOTE = "ff-karaoke-remote"
    private var remoteDuration = 0.0

    private val scope = MainScope()
    private var sock: Socket? = null
    private var out: OutputStream? = null
    private var udp: DatagramSocket? = null
    private var udpTo: InetSocketAddress? = null
    private var token = 0
    @Volatile private var sending = false
    private val voice = VoicePrep()

    fun open() {
        KaraokePlatform.browse { found -> scope.launch { hosts.clear(); hosts.addAll(found.distinctBy { it.name }) } }
    }

    fun close() {
        KaraokePlatform.stopBrowsing()
        leave()
        hosts.clear()
    }

    /** (each join its own: an older one ending doesn't touch a newer one) */
    private var gen = 0

    fun join(h: KaraokeFound) {
        leave()
        connecting = true
        val g = ++gen
        Thread({
            try {
                val s = Socket()
                s.tcpNoDelay = true
                s.connect(InetSocketAddress(h.host, h.port), 8000)
                val o = s.getOutputStream()
                KaraokeWire.write(o, KaraokeWire.json(KaraokeWire.HELLO, mapOf("name" to KaraokeWire.myName, "v" to 1)))
                val inp = DataInputStream(BufferedInputStream(s.getInputStream()))
                s.soTimeout = 10000
                val w = KaraokeWire.read(inp)
                if ((w[0].toInt() and 0xff) != KaraokeWire.WELCOME) throw java.io.IOException("no welcome")
                s.soTimeout = 0
                val m = KaraokeWire.body(w)
                token = (m?.get("token") as? Number)?.toLong()?.toInt() ?: 0
                val port = (m?.get("udp") as? Number)?.toInt() ?: 0
                val am = m?.get("am") == true
                sock = s; out = o
                if (port > 0) { udp = DatagramSocket(); udpTo = InetSocketAddress(s.inetAddress, port) }
                scope.launch {
                    if (g != gen) return@launch
                    joined = h; connecting = false; appleMusic = am
                    sendSettings()
                    startVoice()
                }
                while (true) receive(KaraokeWire.read(inp))
            } catch (_: Exception) {
            } finally {
                scope.launch { if (g == gen) { stopVoice(); joined = null; connecting = false } }
            }
        }, "karaoke-join").apply { isDaemon = true; start() }
    }

    fun leave() {
        gen++
        stopVoice()
        try { sock?.close() } catch (_: Exception) {}
        try { udp?.close() } catch (_: Exception) {}
        sock = null; out = null; udp = null; udpTo = null; token = 0
        joined = null; connecting = false
        title = ""; lines.clear(); line = -1
        queueNow = null; queue.clear()
        remoteLyrics = null; hostPlaying = false
        if (YtLink.song?.id == REMOTE) YtLink.song = null
    }

    private val io = java.util.concurrent.Executors.newSingleThreadExecutor { r -> Thread(r, "karaoke-mic-send").apply { isDaemon = true } }
    private fun toHost(p: ByteArray) {
        val o = out ?: return
        io.execute { try { KaraokeWire.write(o, p) } catch (_: Exception) {} }
    }

    fun setVolume(v: Float) { Prefs.micVolume.value = v.coerceIn(0f, 2f); sendSettings() }
    fun setEcho(v: Float) { Prefs.micEcho.value = v.coerceIn(0f, 1f); sendSettings() }
    fun toggleMute() { muted = !muted; sending = !muted && joined != null; sendSettings() }

    private fun sendSettings() {
        toHost(KaraokeWire.json(KaraokeWire.SETTINGS, mapOf("vol" to Prefs.micVolume.value.toDouble(), "echo" to Prefs.micEcho.value.toDouble(), "mute" to muted)))
    }

    /** 點歌 */
    fun add(i: KQItem) = toHost(KaraokeWire.json(KaraokeWire.ADD, i.map()))
    /** the karaoke device: the next song in the queue now, 播放 / 暫停, a song out of the queue */
    fun next() = toHost(KaraokeWire.json(KaraokeWire.CONTROL, mapOf("op" to "next")))
    fun togglePlay() = toHost(KaraokeWire.json(KaraokeWire.CONTROL, mapOf("op" to "toggle")))
    fun removeQueued(i: KQItem) = toHost(KaraokeWire.json(KaraokeWire.CONTROL, mapOf("op" to "remove", "item" to i.id)))
    fun setLyrics(item: String, l: KLyrics) = toHost(KaraokeWire.json(KaraokeWire.LYRICS, mapOf("item" to item, "lyrics" to l.map())))

    @Suppress("UNCHECKED_CAST")
    private fun receive(p: ByteArray) {
        val t = p[0].toInt() and 0xff
        val o = KaraokeWire.body(p) ?: return
        scope.launch {
            when (t) {
                KaraokeWire.SONG -> {
                    title = o["title"] as? String ?: ""; lines.clear(); lines.addAll((o["lines"] as? List<Any?>)?.map { it as? String ?: "" } ?: emptyList())
                    val l = o["lyrics"] as? Map<String, Any?>
                    if (l == null) { remoteLyrics = null } else {
                        val synced = l["syncedLyrics"] as? String
                        val plain = l["plainLyrics"] as? String ?: ""
                        remoteDuration = (l["duration"] as? Number)?.toDouble() ?: 0.0
                        val r = TimedLyrics((l["id"] as? Number)?.toInt() ?: 0, l["trackName"] as? String ?: title, l["artistName"] as? String ?: "", remoteDuration,
                            if (!synced.isNullOrBlank()) LRC.lines(synced) else LRC.linesFromText(plain, emptyList()))
                        remoteLyrics = r
                        com.unoki99.fangfang.ui.YtLyricsState.useQueued(r)
                    }
                }
                KaraokeWire.CLOCK -> {
                    val pos = (o["pos"] as? Number)?.toDouble() ?: 0.0
                    hostPlaying = o["playing"] == true
                    // (the karaoke page follows the song as it follows YouTube's: a song "playing" here, at the karaoke device's place)
                    if (remoteLyrics != null) YtLink.song = YtSong(REMOTE, title, remoteLyrics?.artist ?: "", pos, remoteDuration, hostPlaying, 1.0, "", "", System.nanoTime())
                }
                KaraokeWire.PLACE -> { val l = (o["line"] as? Number)?.toInt() ?: -1; if (l != line) line = l }
                KaraokeWire.QUEUE -> {
                    queueNow = KQItem.of(o["now"] as? Map<String, Any?>)
                    queue.clear(); queue.addAll((o["items"] as? List<Any?>)?.mapNotNull { KQItem.of(it as? Map<String, Any?>) } ?: emptyList())
                }
            }
        }
    }

    // MARK: the voice

    private fun startVoice() {
        voice.reset()
        sending = !muted
        val ok = KaraokePlatform.startInput { pcm, n, rate -> take(pcm, n, rate) }
        noMic = !ok
    }

    private fun stopVoice() {
        sending = false
        KaraokePlatform.stopInput()
        level = 0f
    }

    private var lastLevel = 0L
    private val packet = ByteArray(5 + 2 * 4096)

    /** (the microphone's own thread) samples recorded → 24 kHz, cleaned, sent */
    private fun take(pcm: ShortArray, n: Int, rate: Int) {
        val got = voice.process(pcm, n, rate)
        val now = System.nanoTime()
        if (now - lastLevel > 60_000_000) { lastLevel = now; val l = voice.takePeak(); scope.launch { level = if (muted) 0f else l } }
        if (!sending || got.isEmpty()) return
        val count = minOf(got.size, 4096)
        val s = udp; val to = udpTo
        if (s != null && to != null) {
            packet[0] = (token ushr 24).toByte(); packet[1] = (token ushr 16).toByte(); packet[2] = (token ushr 8).toByte(); packet[3] = token.toByte()
            packet[4] = KaraokeWire.VOICE.toByte()
            for (i in 0 until count) { val v = got[i].toInt(); packet[5 + 2 * i] = v.toByte(); packet[6 + 2 * i] = (v shr 8).toByte() }
            try { s.send(DatagramPacket(packet, 5 + 2 * count, to)) } catch (_: Exception) {}
        } else {
            val b = ByteArray(1 + 2 * count); b[0] = KaraokeWire.VOICE.toByte()
            for (i in 0 until count) { val v = got[i].toInt(); b[1 + 2 * i] = v.toByte(); b[2 + 2 * i] = (v shr 8).toByte() }
            out?.let { o -> try { KaraokeWire.write(o, b) } catch (_: Exception) {} }
        }
    }
}

/** the microphone's voice made ready to send, the same as the iPhone's (KaraokeMicSender): 24 kHz, the low hum cut,
 *  and a gate, so the karaoke speaker heard faintly from across the room isn't sent back (the sound went round) */
class VoicePrep {
    private var carry = FloatArray(0)
    private var pos = 0.0
    private var smooth = 0f
    private var hpIn = 0f; private var hpOut = 0f
    private var env = 0f; private var gate = 0f
    @Volatile private var peak = 0f

    fun reset() { carry = FloatArray(0); pos = 0.0; smooth = 0f; hpIn = 0f; hpOut = 0f; env = 0f; gate = 0f; peak = 0f }
    fun takePeak(): Float { val p = minOf(1f, peak); peak = 0f; return p }

    fun process(pcm: ShortArray, n: Int, rate: Int): ShortArray {
        val step = rate.toDouble() / KaraokeWire.RATE
        val x = FloatArray(carry.size + n)
        System.arraycopy(carry, 0, x, 0, carry.size)
        val filter = step > 1.2
        var pk = peak
        for (i in 0 until n) {
            val v = pcm[i] / 32768f
            pk = maxOf(pk, kotlin.math.abs(v))
            x[carry.size + i] = if (filter) { smooth += 0.55f * (v - smooth); smooth } else v
        }
        peak = pk
        val out = ShortArray(((x.size - pos) / step).toInt() + 2)
        var k = 0
        var t = pos
        while (t + 1 < x.size && k < out.size) {
            val i = t.toInt(); val f = (t - i).toFloat()
            var v = x[i] * (1 - f) + x[i + 1] * f
            hpOut = 0.9695f * (hpOut + v - hpIn); hpIn = v; v = hpOut
            val a = kotlin.math.abs(v)
            env = if (a > env) a else env * 0.9995f
            val target = if (env > 0.035f) 1f else if (env < 0.018f) 0f else gate
            gate += (target - gate) * (if (target > gate) 0.02f else 0.0006f)
            out[k++] = ((v * gate).coerceIn(-1f, 1f) * 32767).toInt().toShort()
            t += step
        }
        val keep = minOf(t.toInt(), x.size)
        carry = x.copyOfRange(keep, x.size)
        pos = t - keep
        return out.copyOf(k)
    }
}
