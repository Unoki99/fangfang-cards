package com.unoki99.fangfang

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build

// (Android) 卡拉 OK's microphones, what the system does (KaraokeNet.kt has the rest): finding each other on the
// Wi-Fi (NsdManager), the speaker (AudioTrack), the microphone (AudioRecord), a queued video opened in YouTube.
// The Windows / Mac program has its own (windows/…/platform/KaraokePlatform.kt).

object KaraokePlatform {
    private val ctx: Context get() = Store.app
    private val nsd: NsdManager? get() = ctx.getSystemService(Context.NSD_SERVICE) as? NsdManager

    fun deviceName(): String {
        val n = try { android.provider.Settings.Global.getString(ctx.contentResolver, "device_name") } catch (_: Exception) { null }
        return n?.takeIf { it.isNotBlank() } ?: (Build.MODEL ?: "Android")
    }

    // MARK: finding each other

    private var reg: NsdManager.RegistrationListener? = null

    fun advertise(name: String, port: Int, am: Boolean) {
        stopAdvertising()
        val info = NsdServiceInfo().apply {
            serviceName = name; serviceType = KaraokeWire.TYPE; this.port = port
            setAttribute("am", if (am) "1" else "0"); setAttribute("v", "1")
        }
        val l = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(i: NsdServiceInfo) {}
            override fun onRegistrationFailed(i: NsdServiceInfo, e: Int) {}
            override fun onServiceUnregistered(i: NsdServiceInfo) {}
            override fun onUnregistrationFailed(i: NsdServiceInfo, e: Int) {}
        }
        reg = l
        try { nsd?.registerService(info, NsdManager.PROTOCOL_DNS_SD, l) } catch (_: Exception) { reg = null }
    }

    fun stopAdvertising() {
        reg?.let { try { nsd?.unregisterService(it) } catch (_: Exception) {} }
        reg = null
    }

    private var disc: NsdManager.DiscoveryListener? = null
    private var lock: WifiManager.MulticastLock? = null
    private val found = LinkedHashMap<String, KaraokeFound>()
    private val waiting = ArrayDeque<NsdServiceInfo>()
    private var resolving = false
    private var report: ((List<KaraokeFound>) -> Unit)? = null

    fun browse(onFound: (List<KaraokeFound>) -> Unit) {
        stopBrowsing()
        report = onFound
        lock = try {
            (ctx.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager)?.createMulticastLock("fangfang-karaoke")?.apply { setReferenceCounted(false); acquire() }
        } catch (_: Exception) { null }
        val l = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(t: String) {}
            override fun onDiscoveryStopped(t: String) {}
            override fun onStartDiscoveryFailed(t: String, e: Int) {}
            override fun onStopDiscoveryFailed(t: String, e: Int) {}
            override fun onServiceFound(i: NsdServiceInfo) { synchronized(this@KaraokePlatform) { waiting.addLast(i) }; next() }
            override fun onServiceLost(i: NsdServiceInfo) {
                synchronized(this@KaraokePlatform) { found.remove(i.serviceName) }
                tell()
            }
        }
        disc = l
        try { nsd?.discoverServices(KaraokeWire.TYPE, NsdManager.PROTOCOL_DNS_SD, l) } catch (_: Exception) { disc = null }
    }

    /** (one at a time: Android resolves one service at once) */
    @Suppress("DEPRECATION")
    private fun next() {
        val i = synchronized(this) {
            if (resolving) return
            val x = waiting.removeFirstOrNull() ?: return
            resolving = true; x
        }
        try {
            nsd?.resolveService(i, object : NsdManager.ResolveListener {
                override fun onResolveFailed(s: NsdServiceInfo, e: Int) { synchronized(this@KaraokePlatform) { resolving = false }; next() }
                override fun onServiceResolved(s: NsdServiceInfo) {
                    val host = s.host
                    if (host != null) {
                        val am = s.attributes["am"]?.let { String(it) } == "1"
                        synchronized(this@KaraokePlatform) { found[s.serviceName] = KaraokeFound(s.serviceName, host, s.port, am) }
                        tell()
                    }
                    synchronized(this@KaraokePlatform) { resolving = false }
                    next()
                }
            })
        } catch (_: Exception) { synchronized(this) { resolving = false } }
    }

    private fun tell() { val l = synchronized(this) { found.values.toList() }; report?.invoke(l) }

    fun stopBrowsing() {
        disc?.let { try { nsd?.stopServiceDiscovery(it) } catch (_: Exception) {} }
        disc = null
        try { lock?.release() } catch (_: Exception) {}
        lock = null
        synchronized(this) { found.clear(); waiting.clear(); resolving = false }
        report = null
    }

    // MARK: the speaker (the karaoke device): 48 kHz, small pieces

    @Volatile private var playing = false
    private var outThread: Thread? = null

    fun startOutput(render: (ShortArray, Int) -> Unit) {
        stopOutput()
        playing = true
        outThread = Thread({
            val rate = 48000
            val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val track = try {
                AudioTrack.Builder()
                    .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                    .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                    .setBufferSizeInBytes(maxOf(min, 480 * 2 * 4))
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .apply { if (Build.VERSION.SDK_INT >= 26) setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY) }
                    .build()
            } catch (_: Exception) { null } ?: return@Thread
            val buf = ShortArray(240)
            track.play()
            while (playing) {
                render(buf, buf.size)
                track.write(buf, 0, buf.size)
            }
            try { track.stop(); track.release() } catch (_: Exception) {}
        }, "karaoke-out").apply { priority = Thread.MAX_PRIORITY; isDaemon = true; start() }
    }

    fun stopOutput() {
        playing = false
        outThread = null
    }

    // MARK: the microphone (a microphone device): 48 kHz, small pieces

    @Volatile private var recording = false

    /** false: no permission to use the microphone, or it couldn't be opened */
    fun startInput(onSamples: (ShortArray, Int, Int) -> Unit): Boolean {
        stopInput()
        if (ctx.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return false
        val rate = 48000
        val min = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val rec = try {
            // (VOICE_RECOGNITION: no automatic loudness or noise cutting, which would pump the voice up and down)
            AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(min, 960 * 2 * 2))
        } catch (_: Exception) { null } ?: return false
        if (rec.state != AudioRecord.STATE_INITIALIZED) { rec.release(); return false }
        recording = true
        Thread({
            val buf = ShortArray(240)
            try { rec.startRecording() } catch (_: Exception) { recording = false }
            while (recording) {
                val n = rec.read(buf, 0, buf.size)
                if (n > 0) onSamples(buf, n, rate)
            }
            try { rec.stop(); rec.release() } catch (_: Exception) {}
        }, "karaoke-in").apply { priority = Thread.MAX_PRIORITY; isDaemon = true; start() }
        return true
    }

    fun stopInput() { recording = false }

    // MARK: 點歌

    /** a queued YouTube video: in the YouTube app (or the browser) */
    fun openVideo(id: String) {
        try {
            ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.youtube.com/watch?v=$id")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {}
    }
}
