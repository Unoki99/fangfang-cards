package com.unoki99.fangfang

import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface
import javax.jmdns.JmDNS
import javax.jmdns.ServiceEvent
import javax.jmdns.ServiceInfo
import javax.jmdns.ServiceListener
import javax.sound.sampled.AudioFormat
import javax.sound.sampled.AudioSystem
import javax.sound.sampled.SourceDataLine
import javax.sound.sampled.TargetDataLine

// (Windows / the Mac) 卡拉 OK's microphones, what the system does (KaraokeNet.kt has the rest): finding each other on
// the Wi-Fi (JmDNS: Bonjour / DNS-SD, the same as the phones), the speaker and the microphone (Java Sound), a queued
// video opened in the browser (Firefox, where the add-on follows it).

object KaraokePlatform {
    fun deviceName(): String =
        System.getenv("COMPUTERNAME")?.takeIf { it.isNotBlank() }
            ?: try { InetAddress.getLocalHost().hostName.substringBefore('.') } catch (_: Exception) { null }
            ?: "方方詞卡"

    private const val TYPE = KaraokeWire.TYPE + ".local."

    /** (the computer's address on the local network: the first one that isn't its own loopback) */
    private fun localAddress(): InetAddress? = try {
        NetworkInterface.getNetworkInterfaces().toList()
            .filter { it.isUp && !it.isLoopback && !it.isVirtual }
            .flatMap { it.inetAddresses.toList() }
            .firstOrNull { it is Inet4Address && it.isSiteLocalAddress }
            ?: InetAddress.getLocalHost()
    } catch (_: Exception) { null }

    private var jm: JmDNS? = null
    private fun dns(): JmDNS? = jm ?: try { JmDNS.create(localAddress()).also { jm = it } } catch (_: Exception) { null }

    // MARK: finding each other

    private var mine: ServiceInfo? = null

    fun advertise(name: String, port: Int, am: Boolean) {
        stopAdvertising()
        Thread({
            val info = ServiceInfo.create(TYPE, name, port, 0, 0, mapOf("am" to if (am) "1" else "0", "v" to "1"))
            try { dns()?.registerService(info); mine = info } catch (_: Exception) {}
        }, "karaoke-dns").apply { isDaemon = true; start() }
    }

    fun stopAdvertising() {
        val m = mine ?: return
        mine = null
        Thread({ try { jm?.unregisterService(m) } catch (_: Exception) {} }, "karaoke-dns").apply { isDaemon = true; start() }
    }

    private var listener: ServiceListener? = null
    private val found = LinkedHashMap<String, KaraokeFound>()

    fun browse(onFound: (List<KaraokeFound>) -> Unit) {
        stopBrowsing()
        val l = object : ServiceListener {
            override fun serviceAdded(e: ServiceEvent) { try { e.dns.requestServiceInfo(e.type, e.name, 3000) } catch (_: Exception) {} }
            override fun serviceRemoved(e: ServiceEvent) {
                val list = synchronized(found) { found.remove(e.name); found.values.toList() }
                onFound(list)
            }
            override fun serviceResolved(e: ServiceEvent) {
                val i = e.info ?: return
                // (this computer's own, when it's the karaoke device too)
                if (i == mine) return
                val host = i.inet4Addresses.firstOrNull() ?: i.inetAddresses.firstOrNull() ?: return
                val list = synchronized(found) {
                    found[i.name] = KaraokeFound(i.name, host, i.port, i.getPropertyString("am") == "1")
                    found.values.toList()
                }
                onFound(list)
            }
        }
        listener = l
        Thread({ try { dns()?.addServiceListener(TYPE, l) } catch (_: Exception) {} }, "karaoke-dns").apply { isDaemon = true; start() }
    }

    fun stopBrowsing() {
        listener?.let { l -> try { jm?.removeServiceListener(TYPE, l) } catch (_: Exception) {} }
        listener = null
        synchronized(found) { found.clear() }
    }

    // MARK: the speaker and the microphone: 48 kHz, 16-bit, one channel, small pieces

    private val format = AudioFormat(48000f, 16, 1, true, false)
    @Volatile private var playing = false

    fun startOutput(render: (ShortArray, Int) -> Unit) {
        stopOutput()
        playing = true
        Thread({
            val line = try { (AudioSystem.getLine(javax.sound.sampled.DataLine.Info(SourceDataLine::class.java, format)) as SourceDataLine).apply { open(format, 480 * 2 * 4); start() } }
                catch (_: Exception) { null } ?: return@Thread
            val buf = ShortArray(240)
            val bytes = ByteArray(480)
            while (playing) {
                render(buf, buf.size)
                for (i in buf.indices) { val v = buf[i].toInt(); bytes[2 * i] = v.toByte(); bytes[2 * i + 1] = (v shr 8).toByte() }
                line.write(bytes, 0, bytes.size)
            }
            try { line.stop(); line.close() } catch (_: Exception) {}
        }, "karaoke-out").apply { priority = Thread.MAX_PRIORITY; isDaemon = true; start() }
    }

    fun stopOutput() { playing = false }

    @Volatile private var recording = false

    /** false: the microphone couldn't be opened */
    fun startInput(onSamples: (ShortArray, Int, Int) -> Unit): Boolean {
        stopInput()
        val line = try { (AudioSystem.getLine(javax.sound.sampled.DataLine.Info(TargetDataLine::class.java, format)) as TargetDataLine).apply { open(format, 480 * 2 * 2) } }
            catch (_: Exception) { null } ?: return false
        recording = true
        Thread({
            val bytes = ByteArray(480)
            val buf = ShortArray(240)
            try { line.start() } catch (_: Exception) { recording = false }
            while (recording) {
                val n = line.read(bytes, 0, bytes.size)
                if (n <= 0) continue
                val k = n / 2
                for (i in 0 until k) buf[i] = ((bytes[2 * i + 1].toInt() shl 8) or (bytes[2 * i].toInt() and 0xff)).toShort()
                onSamples(buf, k, 48000)
            }
            try { line.stop(); line.close() } catch (_: Exception) {}
        }, "karaoke-in").apply { priority = Thread.MAX_PRIORITY; isDaemon = true; start() }
        return true
    }

    fun stopInput() { recording = false }

    // MARK: 點歌

    /** a queued YouTube video: in the browser (Firefox when it's there, so the add-on follows it) */
    fun openVideo(id: String) {
        try { BrowserKnown.open(Store.app, "https://www.youtube.com/watch?v=$id") } catch (_: Exception) {}
    }
}
