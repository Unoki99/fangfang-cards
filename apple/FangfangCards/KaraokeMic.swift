import SwiftUI
import AVFoundation
import MultipeerConnectivity

// MARK: - 卡拉 OK: other iPhones and iPads as microphones
//
// The device showing karaoke (the host) can be found nearby (MultipeerConnectivity: Bluetooth or Wi-Fi directly,
// encrypted; its own service, ff-karaoke). Another device running the app joins it as a microphone: it records,
// and sends its voice in small packets (24 kHz, 16-bit, about 10 ms each, "unreliable": a late packet is dropped
// rather than waited for, so the voice stays close to the song). The host plays each microphone through its own
// player, with an echo, at the volume the singer chose on the microphone, mixed with the song. Several can sing at
// once. The host sends the song's lines and where the song is to the microphones, so the singers see the lyrics.
//
// A packet is one byte saying what it is, then its contents:
//   1 voice (Int16 samples) · 2 the microphone's settings (JSON: vol, echo, mute) · 3 the song (JSON: title, lines)
//   4 where the song is (JSON: line, frac) · 5 a song asked for (KaraokeQueueItem) · 6 the queue (KaraokeQueueState)
//   7 lyrics for a queued song (KaraokeLyricsMessage)

enum KaraokeMicPacket: UInt8 { case voice = 1, settings = 2, song = 3, place = 4, add = 5, queue = 6, lyrics = 7 }

/// a song's lyrics chosen for a queued song (on a microphone or on the karaoke device)
struct KaraokeLyrics: Codable, Equatable {
    var id: Int
    var title: String
    var artist: String
    var duration: Double?
    var plain: String?
    var synced: String?
    init(_ h: LyricHit) {
        id = h.id; title = h.trackName; artist = h.artistName; duration = h.duration
        plain = h.plainLyrics; synced = h.syncedLyrics
    }
    init(title: String, artist: String, plain: String) {
        id = -Int.random(in: 1_000_000_000...2_000_000_000); self.title = title; self.artist = artist; self.plain = plain
    }
    var hit: LyricHit { LyricHit(id: id, trackName: title, artistName: artist, duration: duration, plain: plain, synced: synced) }
}

/// (packet 7) lyrics for the queued song with this id
struct KaraokeLyricsMessage: Codable { var item: UUID; var lyrics: KaraokeLyrics }

/// 點歌: a song a microphone asked for (Apple Music or a YouTube video), waiting its turn on the karaoke device
struct KaraokeQueueItem: Codable, Identifiable, Equatable {
    var id = UUID()
    /// "am" (Apple Music) or "yt" (YouTube)
    var kind: String
    var title: String
    var artist: String
    /// who asked for it (the microphone's name)
    var by = ""
    var song: SongHit? = nil
    var video: String? = nil
    var art: String? = nil
    /// lyrics chosen for it (nil: looked up as usual when it plays)
    var lyrics: KaraokeLyrics? = nil
}

/// what the karaoke device tells the microphones: the song from the queue playing, and the ones after it
struct KaraokeQueueState: Codable, Equatable {
    var now: KaraokeQueueItem?
    var items: [KaraokeQueueItem]
}

enum KaraokeMicLink {
    static let service = "ff-karaoke"
    static let rate = 24_000.0
    static var voiceFormat: AVAudioFormat { AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)! }
    static var myName: String {
        let n = UserDefaults.standard.string(forKey: "coopName") ?? ""
        return String((n.isEmpty ? UIDevice.current.name : n).prefix(40))
    }
    static func packet(_ t: KaraokeMicPacket, _ d: Data) -> Data { var p = Data([t.rawValue]); p.append(d); return p }
    static func json(_ t: KaraokeMicPacket, _ o: [String: Any]) -> Data? {
        (try? JSONSerialization.data(withJSONObject: o)).map { packet(t, $0) }
    }
}

// MARK: the host's mixer: one player for each microphone, its echo, its volume

/// (not on the main thread: the voice packets come in on the connection's own thread)
final class KaraokeMicMixer: @unchecked Sendable {
    /// one microphone's way through: its player, made stereo at the speaker's rate, one echo, a little room
    private final class Slot {
        let player = AVAudioPlayerNode()
        let up = AVAudioMixerNode()
        let delay = AVAudioUnitDelay()
        let reverb = AVAudioUnitReverb()
        /// the microphone using it (nil: free)
        var id: String?
        var started = false
        /// (samples scheduled since it started, on the player's own clock)
        var scheduledEnd: AVAudioFramePosition = 0
        var volume: Float = 1
        var muted = false
    }
    private let engine = AVAudioEngine()
    private static let maxWaiting = AVAudioFramePosition(KaraokeMicLink.rate * 0.05)
    /// (as many as can sing at once; all made before the audio starts: adding to it while it played could stop it
    /// for everyone, which is what happened when a second microphone joined)
    private static let slotCount = 8
    private var slots: [Slot] = []
    private let lock = NSLock()
    private var running = false
    private var built = false
    private var observer: NSObjectProtocol?

    private func build() {
        guard !built else { return }
        built = true
        let f = KaraokeMicLink.voiceFormat
        let out = engine.outputNode.outputFormat(forBus: 0)
        let stereo = AVAudioFormat(standardFormatWithSampleRate: out.sampleRate > 0 ? out.sampleRate : 48_000, channels: 2)
        for _ in 0..<Self.slotCount {
            let m = Slot()
            for n in [m.player, m.up, m.delay, m.reverb] as [AVAudioNode] { engine.attach(n) }
            engine.connect(m.player, to: m.up, format: f)
            engine.connect(m.up, to: m.delay, format: stereo)
            engine.connect(m.delay, to: m.reverb, format: stereo)
            engine.connect(m.reverb, to: engine.mainMixerNode, format: stereo)
            // (one echo that doesn't come back again: with feedback it went round and round)
            m.delay.feedback = 0
            m.delay.delayTime = 0.11
            m.delay.lowPassCutoff = 5000
            m.reverb.loadFactoryPreset(.mediumRoom)
            Self.echo(m, 0.3)
            slots.append(m)
        }
        // (the speaker changed, a call…: iOS stops the audio; it's started again, and the players with it)
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.restart()
        }
    }

    private static func echo(_ m: Slot, _ e: Float) {
        let e = min(1, max(0, e))
        m.delay.wetDryMix = 30 * e
        m.reverb.wetDryMix = 4 + 22 * e
    }

    func start() {
        lock.lock(); defer { lock.unlock() }
        guard !running else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        // (the speaker's own buffer as short as it goes: about 5 ms instead of about 23)
        try? s.setPreferredIOBufferDuration(0.005)
        try? s.setActive(true)
        build()
        for m in slots { m.id = nil; m.started = false; m.scheduledEnd = 0 }
        do { try engine.start(); running = true } catch { running = false }
    }

    private func restart() {
        lock.lock()
        let was = running
        for m in slots { m.started = false; m.scheduledEnd = 0 }
        lock.unlock()
        guard was else { return }
        for m in slots { m.player.stop() }
        try? engine.start()
    }

    func stop() {
        lock.lock()
        running = false
        for m in slots { m.id = nil; m.started = false; m.scheduledEnd = 0 }
        lock.unlock()
        for m in slots { m.player.stop() }
        engine.stop()
    }

    /// (with the lock held) the microphone's slot; a free one for a new microphone
    private func slot(_ id: String) -> Slot? {
        if let m = slots.first(where: { $0.id == id }) { return m }
        guard let m = slots.first(where: { $0.id == nil }) else { return nil }
        m.id = id; m.started = false; m.scheduledEnd = 0; m.volume = 1; m.muted = false
        Self.echo(m, 0.3)
        return m
    }

    /// a microphone's voice: played as it comes; when too much is waiting (the connection caught up after a pause),
    /// the newest is dropped, so the voice stays close to the song. (No "finished" callbacks and no lock held while
    /// the player is called: those could wait on each other, and then every microphone went quiet.)
    func feed(_ id: String, _ data: Data) {
        let n = data.count / 2
        guard n > 0 else { return }
        lock.lock()
        guard running, engine.isRunning, let m = slot(id), !m.muted else { lock.unlock(); return }
        let gain = min(2, max(0, m.volume)) / 32768
        let first = !m.started
        lock.unlock()

        let player = m.player
        if first {
            player.play()
            lock.lock(); m.started = true; m.scheduledEnd = 0; lock.unlock()
        }
        // how much is still waiting: what was scheduled, less what the player has played
        let played = player.lastRenderTime.flatMap { player.playerTime(forNodeTime: $0) }?.sampleTime ?? 0
        lock.lock()
        if m.scheduledEnd < played { m.scheduledEnd = played }
        let waiting = m.scheduledEnd - played
        if waiting + AVAudioFramePosition(n) > Self.maxWaiting { lock.unlock(); return }
        m.scheduledEnd += AVAudioFramePosition(n)
        lock.unlock()

        guard let buf = AVAudioPCMBuffer(pcmFormat: KaraokeMicLink.voiceFormat, frameCapacity: AVAudioFrameCount(n)) else { return }
        buf.frameLength = AVAudioFrameCount(n)
        // (the singer's volume, up to 200%: a player's own volume stops at 100%, so the samples are made louder)
        let out = buf.floatChannelData![0]
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<n {
                let v = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                out[i] = max(-1, min(1, Float(v) * gain))
            }
        }
        player.scheduleBuffer(buf, completionHandler: nil)
    }

    /// the singer's settings from the microphone: volume (0…2), echo (0…1), muted
    func set(_ id: String, volume: Float, echo: Float, muted: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard running, let m = slot(id) else { return }
        m.volume = volume; m.muted = muted
        m.player.volume = muted ? 0 : 1
        Self.echo(m, echo)
    }

    func remove(_ id: String) {
        lock.lock()
        let m = slots.first(where: { $0.id == id })
        m?.id = nil; m?.started = false; m?.scheduledEnd = 0
        lock.unlock()
        m?.player.stop()
    }
}

// MARK: the host: found by the microphones, playing them, telling them the song

@MainActor
final class KaraokeMicHost: NSObject, ObservableObject {
    static let shared = KaraokeMicHost()
    /// the microphones connected: their id → name
    @Published private(set) var mics: [String: String] = [:]
    @Published private(set) var on = false

    private let me = MCPeerID(displayName: KaraokeMicLink.myName)
    private lazy var session: MCSession = {
        let s = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        return s
    }()
    private lazy var advertiser: MCNearbyServiceAdvertiser = {
        let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: nil, serviceType: KaraokeMicLink.service)
        a.delegate = self
        return a
    }()
    nonisolated let mixer = KaraokeMicMixer()
    /// 點歌: the songs asked for, in turn, and the one of them playing
    @Published private(set) var upcoming: [KaraokeQueueItem] = []
    @Published private(set) var playingItem: KaraokeQueueItem?
    /// (the YouTube video from the queue got near its end)
    private var nearEnd = false
    private var timer: Timer?
    private var lastSong = ""

    /// let microphones join (karaoke is open and 麥克風 is on)
    func start() {
        guard !on else { return }
        on = true
        mixer.start()
        advertiser.startAdvertisingPeer()
        // (where the song is, ten times a second; the song itself when it changes)
        let t = Timer(timeInterval: 0.1, repeats: true) { _ in Task { @MainActor in KaraokeMicHost.shared.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        guard on else { return }
        on = false
        timer?.invalidate(); timer = nil
        advertiser.stopAdvertisingPeer()
        session.disconnect()
        mixer.stop()
        mics = [:]
        lastSong = ""
        upcoming = []; playingItem = nil
    }

    // MARK: 點歌

    private var somethingPlaying: Bool {
        SongPlayer.shared.playing || YtPlayer.shared.playing || RadioPlayer.shared.state == .connecting
    }

    /// a song asked for: in the queue; nothing playing → it starts now
    func add(_ item: KaraokeQueueItem) {
        guard on else { return }
        upcoming.append(item)
        if !somethingPlaying && playingItem == nil { playNext() } else { sendQueue() }
    }

    /// the next song in the queue, now
    func playNext() {
        guard !upcoming.isEmpty else { playingItem = nil; sendQueue(); return }
        let i = upcoming.removeFirst()
        playingItem = i
        nearEnd = false
        if i.kind == "am", let s = i.song {
            if let l = i.lyrics { amLyrics[s.trackId] = l.hit }
            SongPlayer.shared.play(s)
        } else if let v = i.video {
            if let l = i.lyrics { YtPicks.set(video: v, title: i.title, l.hit, nameToo: false) }
            YtPlayer.shared.playVideo(v)
        }
        sendQueue()
    }

    /// (Apple Music songs from the queue with lyrics chosen for them: used instead of looking them up)
    private var amLyrics: [Int: LyricHit] = [:]
    func lyricsFor(song id: Int) -> LyricHit? { amLyrics[id] }

    /// lyrics chosen for a queued song (by a microphone or here); the one playing gets them now
    func setLyrics(_ item: UUID, _ l: KaraokeLyrics) {
        if let k = upcoming.firstIndex(where: { $0.id == item }) {
            upcoming[k].lyrics = l
        } else if var n = playingItem, n.id == item {
            n.lyrics = l
            playingItem = n
            if n.kind == "am", let s = n.song { amLyrics[s.trackId] = l.hit }
            if let v = n.video { YtPicks.set(video: v, title: n.title, l.hit, nameToo: false) }
            LyricsBridge.shared.put(l.hit)
        }
        sendQueue()
    }

    func remove(at o: IndexSet) { upcoming.remove(atOffsets: o); sendQueue() }
    func move(from o: IndexSet, to d: Int) { upcoming.move(fromOffsets: o, toOffset: d); sendQueue() }

    /// (an Apple Music song played to its end)
    func songEnded() {
        guard on, playingItem != nil || !upcoming.isEmpty else { return }
        playNext()
    }

    /// (YouTube's page, a few times a second) the queue's video played to its end, or the page went on to another
    /// video by itself after it
    func ytTick(id: String, t: Double, d: Double, paused: Bool) {
        guard on, let i = playingItem, i.kind == "yt", let v = i.video else { return }
        if id == v {
            if d > 1 && t >= d - 1.5 { nearEnd = true }
            if nearEnd && paused { playNext() }
        } else if nearEnd && !id.isEmpty {
            playNext()
        }
    }

    private func sendQueue(to peers: [MCPeerID]? = nil) {
        let to = peers ?? session.connectedPeers
        guard !to.isEmpty, let d = try? JSONEncoder().encode(KaraokeQueueState(now: playingItem, items: upcoming)) else { return }
        try? session.send(KaraokeMicLink.packet(.queue, d), toPeers: to, with: .reliable)
    }

    private func tick() {
        guard !session.connectedPeers.isEmpty else { return }
        let lb = LyricsBridge.shared
        let title = lb.song.map { $0.trackName + " · " + $0.artistName } ?? ""
        let key = title + "|" + String(lb.lineTexts.count) + "|" + (lb.lineTexts.first ?? "")
        if key != lastSong { lastSong = key; sendSong() }
        if let p = lb.placeAhead(0), let d = KaraokeMicLink.json(.place, ["line": p.line, "frac": p.frac]) {
            try? session.send(d, toPeers: session.connectedPeers, with: .unreliable)
        }
    }

    private func sendSong(to peers: [MCPeerID]? = nil) {
        let lb = LyricsBridge.shared
        let title = lb.song.map { $0.trackName } ?? ""
        guard let d = KaraokeMicLink.json(.song, ["title": title, "lines": lb.lineTexts]) else { return }
        let to = peers ?? session.connectedPeers
        if !to.isEmpty { try? session.send(d, toPeers: to, with: .reliable) }
    }

    nonisolated private static func id(_ p: MCPeerID) -> String { "mc\(p.hash)" }
}

extension KaraokeMicHost: MCSessionDelegate, MCNearbyServiceAdvertiserDelegate {
    nonisolated func session(_ s: MCSession, peer p: MCPeerID, didChange state: MCSessionState) {
        let id = Self.id(p), name = p.displayName
        if state == .notConnected { mixer.remove(id) }
        Task { @MainActor in
            if state == .connected { self.mics[id] = name; self.sendSong(to: [p]); self.sendQueue(to: [p]) }
            else if state == .notConnected { self.mics[id] = nil }
        }
    }
    nonisolated func session(_ s: MCSession, didReceive data: Data, fromPeer p: MCPeerID) {
        guard let k = data.first.flatMap(KaraokeMicPacket.init(rawValue:)) else { return }
        let id = Self.id(p), body = data.dropFirst()
        switch k {
        case .voice: mixer.feed(id, Data(body))
        case .settings:
            if let o = (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any] {
                mixer.set(id, volume: Float(o["vol"] as? Double ?? 1), echo: Float(o["echo"] as? Double ?? 0.3), muted: (o["mute"] as? Bool) ?? false)
            }
        case .add:
            if var item = try? JSONDecoder().decode(KaraokeQueueItem.self, from: Data(body)) {
                item.by = p.displayName
                Task { @MainActor in self.add(item) }
            }
        case .lyrics:
            if let m = try? JSONDecoder().decode(KaraokeLyricsMessage.self, from: Data(body)) {
                Task { @MainActor in self.setLyrics(m.item, m.lyrics) }
            }
        default: break
        }
    }
    nonisolated func session(_ s: MCSession, didReceive stream: InputStream, withName n: String, fromPeer p: MCPeerID) {}
    nonisolated func session(_ s: MCSession, didStartReceivingResourceWithName n: String, fromPeer p: MCPeerID, with progress: Foundation.Progress) {}
    nonisolated func session(_ s: MCSession, didFinishReceivingResourceWithName n: String, fromPeer p: MCPeerID, at u: URL?, withError e: Error?) {}

    nonisolated func advertiser(_ a: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer p: MCPeerID, withContext c: Data?,
                                invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let handler = invitationHandler
        Task { @MainActor in handler(self.on, self.session) }
    }
}

// MARK: the microphone: finds a host, records and sends the voice, shows the lyrics

@MainActor
final class KaraokeMicClient: NSObject, ObservableObject {
    /// the karaoke devices nearby
    @Published private(set) var hosts: [MCPeerID] = []
    /// the one joined (nil: none)
    @Published private(set) var joined: MCPeerID?
    @Published private(set) var connecting = false
    @Published private(set) var title = ""
    @Published private(set) var lines: [String] = []
    @Published private(set) var line = -1
    @Published var volume: Double = UserDefaults.standard.object(forKey: "micVolume") as? Double ?? 1 { didSet { UserDefaults.standard.set(volume, forKey: "micVolume"); sendSettings() } }
    @Published var echo: Double = UserDefaults.standard.object(forKey: "micEcho") as? Double ?? 0.3 { didSet { UserDefaults.standard.set(echo, forKey: "micEcho"); sendSettings() } }
    @Published var muted = false { didSet { sendSettings(); if recording { sender.set(session: session, to: joined, muted: muted) } } }
    /// how loud the voice is now (0…1), for the meter
    @Published private(set) var level: Float = 0
    @Published private(set) var noMic = false
    /// 點歌: the karaoke device's queue
    @Published private(set) var queue = KaraokeQueueState(now: nil, items: [])

    private let me = MCPeerID(displayName: KaraokeMicLink.myName)
    private lazy var session: MCSession = {
        let s = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        return s
    }()
    private lazy var browser: MCNearbyServiceBrowser = {
        let b = MCNearbyServiceBrowser(peer: me, serviceType: KaraokeMicLink.service)
        b.delegate = self
        return b
    }()
    private let engine = AVAudioEngine()
    private var sink: AVAudioSinkNode?
    private var recording = false
    nonisolated private let sender = KaraokeMicSender()

    func open() { browser.startBrowsingForPeers() }

    func close() {
        browser.stopBrowsingForPeers()
        stopRecording()
        session.disconnect()
        joined = nil; connecting = false
        hosts = []
    }

    func join(_ p: MCPeerID) {
        connecting = true
        browser.invitePeer(p, to: session, withContext: nil, timeout: 20)
    }

    func leave() {
        stopRecording()
        session.disconnect()
        joined = nil; connecting = false
        lines = []; title = ""; line = -1
        queue = KaraokeQueueState(now: nil, items: [])
    }

    /// 點歌: a song to the karaoke device's queue
    func add(_ item: KaraokeQueueItem) {
        guard let j = joined, let d = try? JSONEncoder().encode(item) else { return }
        try? session.send(KaraokeMicLink.packet(.add, d), toPeers: [j], with: .reliable)
    }

    /// lyrics for a queued song, to the karaoke device
    func setLyrics(_ item: UUID, _ l: KaraokeLyrics) {
        guard let j = joined, let d = try? JSONEncoder().encode(KaraokeLyricsMessage(item: item, lyrics: l)) else { return }
        try? session.send(KaraokeMicLink.packet(.lyrics, d), toPeers: [j], with: .reliable)
    }

    private func sendSettings() {
        guard let j = joined, let d = KaraokeMicLink.json(.settings, ["vol": volume, "echo": echo, "mute": muted]) else { return }
        try? session.send(d, toPeers: [j], with: .reliable)
    }

    // MARK: recording

    private func startRecording() {
        guard !recording else { return }
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                guard ok else { self.noMic = true; return }
                self.beginEngine()
            }
        }
    }

    /// the voice is taken in the audio's own small pieces (about 5 ms: a tap gives 100 ms or more at a time, which
    /// was most of the delay) and sent from its own thread, not through the main one
    private func beginEngine() {
        guard !recording else { return }
        let s = AVAudioSession.sharedInstance()
        // (the phone's own microphone: a Bluetooth headset's is slow and poor)
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
        try? s.setPreferredIOBufferDuration(0.005)
        try? s.setActive(true)
        // (the phone's bottom microphone, hearing mostly what's in front of it where the phone can: less of the
        // karaoke speaker, so the voice doesn't come round again)
        if let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            try? s.setPreferredInput(mic)
            let pointed = { (d: AVAudioSessionDataSourceDescription) in d.supportedPolarPatterns?.contains(.cardioid) ?? false }
            if let src = mic.dataSources?.first(where: { $0.orientation == .bottom && pointed($0) }) ?? mic.dataSources?.first(where: pointed) {
                try? src.setPreferredPolarPattern(.cardioid)
                try? mic.setPreferredDataSource(src)
            }
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { noMic = true; return }
        let sender = self.sender
        sender.start(rate: format.sampleRate) { [weak self] l in
            Task { @MainActor in self?.level = l }
        }
        let node = AVAudioSinkNode { _, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
            guard let first = buffers.first, let d = first.mData else { return noErr }
            let p = d.assumingMemoryBound(to: Float.self)
            sender.push(Array(UnsafeBufferPointer(start: p, count: Int(frames))))
            return noErr
        }
        engine.attach(node)
        engine.connect(input, to: node, format: format)
        sink = node
        do { try engine.start(); recording = true } catch {
            engine.detach(node); sink = nil; noMic = true
        }
        sender.set(session: session, to: joined, muted: muted)
    }

    private func stopRecording() {
        sender.set(session: nil, to: nil, muted: true)
        guard recording else { return }
        engine.stop()
        if let n = sink { engine.detach(n) }
        sink = nil
        recording = false
        level = 0
    }
}

/// the microphone's sending, on its own thread: the voice made 24 kHz, 16-bit, and sent as soon as there is 5 ms of it
final class KaraokeMicSender: @unchecked Sendable {
    private let queue = DispatchQueue(label: "ff.karaoke.mic", qos: .userInteractive)
    // (only on `queue`)
    private var session: MCSession?
    private var peer: MCPeerID?
    private var muted = false
    private var step = 2.0
    private var carry: [Float] = []
    private var pos = 0.0
    private var smooth: Float = 0
    private var pending: [Int16] = []
    // (the low hum cut; quiet sound let through only while singing)
    private var hpIn: Float = 0, hpOut: Float = 0
    private var env: Float = 0, gate: Float = 0
    private var peak: Float = 0
    private var lastLevel = DispatchTime.now()
    private var onLevel: ((Float) -> Void)?

    func start(rate: Double, level: @escaping (Float) -> Void) {
        queue.async {
            self.step = rate / KaraokeMicLink.rate
            self.carry = []; self.pos = 0; self.smooth = 0; self.pending = []
            self.hpIn = 0; self.hpOut = 0; self.env = 0; self.gate = 0
            self.onLevel = level
        }
    }

    func set(session: MCSession?, to peer: MCPeerID?, muted: Bool) {
        queue.async { self.session = session; self.peer = peer; self.muted = muted }
    }

    /// (from the audio thread: only copies, the work is done on `queue`)
    func push(_ samples: [Float]) { queue.async { self.take(samples) } }

    private func take(_ samples: [Float]) {
        var x = carry
        x.reserveCapacity(carry.count + samples.count)
        let filter = step > 1.2
        for v in samples {
            peak = max(peak, abs(v))
            // (a little smoothing before taking every other sample, so it doesn't sound harsh)
            if filter { smooth += 0.55 * (v - smooth); x.append(smooth) } else { x.append(v) }
        }
        var t = pos
        while t + 1 < Double(x.count) {
            let i = Int(t), f = Float(t - Double(i))
            var v = x[i] * (1 - f) + x[i + 1] * f
            // (below about 120 Hz: hum and the boom that starts a howl)
            hpOut = 0.9695 * (hpOut + v - hpIn); hpIn = v; v = hpOut
            // (a gate: the karaoke speaker heard faintly from across the room isn't sent back to it, which made the
            // sound go round; it opens at once when someone sings, and closes slowly)
            let a = abs(v)
            env = a > env ? a : env * 0.9995
            let target: Float = env > 0.035 ? 1 : (env < 0.018 ? 0 : gate)
            gate += (target - gate) * (target > gate ? 0.02 : 0.0006)
            v = max(-1, min(1, v * gate))
            pending.append(Int16(v * 32767))
            t += step
        }
        let keep = min(Int(t), x.count)
        carry = Array(x[keep...])
        pos = t - Double(keep)
        let now = DispatchTime.now()
        if now.uptimeNanoseconds - lastLevel.uptimeNanoseconds > 60_000_000 {
            onLevel?(muted ? 0 : min(1, peak)); peak = 0; lastLevel = now
        }
        guard pending.count >= 120 else { return }
        defer { pending.removeAll(keepingCapacity: true) }
        guard let s = session, let p = peer, !muted else { return }
        let d = pending.withUnsafeBufferPointer { b in Data(buffer: b) }
        try? s.send(KaraokeMicLink.packet(.voice, d), toPeers: [p], with: .unreliable)
    }
}

extension KaraokeMicClient: MCSessionDelegate, MCNearbyServiceBrowserDelegate {
    nonisolated func session(_ s: MCSession, peer p: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected:
                self.joined = p; self.connecting = false
                self.sendSettings()
                self.startRecording()
            case .notConnected:
                if self.joined == p || self.connecting { self.stopRecording(); self.joined = nil; self.connecting = false }
            default: break
            }
        }
    }
    nonisolated func session(_ s: MCSession, didReceive data: Data, fromPeer p: MCPeerID) {
        if data.first == KaraokeMicPacket.queue.rawValue {
            if let q = try? JSONDecoder().decode(KaraokeQueueState.self, from: Data(data.dropFirst())) {
                Task { @MainActor in self.queue = q }
            }
            return
        }
        guard let k = data.first.flatMap(KaraokeMicPacket.init(rawValue:)),
              let o = (try? JSONSerialization.jsonObject(with: Data(data.dropFirst()))) as? [String: Any] else { return }
        Task { @MainActor in
            switch k {
            case .song:
                self.title = o["title"] as? String ?? ""
                self.lines = o["lines"] as? [String] ?? []
            case .place:
                let l = o["line"] as? Int ?? -1
                if l != self.line { self.line = l }
            default: break
            }
        }
    }
    nonisolated func session(_ s: MCSession, didReceive stream: InputStream, withName n: String, fromPeer p: MCPeerID) {}
    nonisolated func session(_ s: MCSession, didStartReceivingResourceWithName n: String, fromPeer p: MCPeerID, with progress: Foundation.Progress) {}
    nonisolated func session(_ s: MCSession, didFinishReceivingResourceWithName n: String, fromPeer p: MCPeerID, at u: URL?, withError e: Error?) {}

    nonisolated func browser(_ b: MCNearbyServiceBrowser, foundPeer p: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in if !self.hosts.contains(p) { self.hosts.append(p) } }
    }
    nonisolated func browser(_ b: MCNearbyServiceBrowser, lostPeer p: MCPeerID) {
        Task { @MainActor in self.hosts.removeAll { $0 == p } }
    }
}

// MARK: - the pages

/// (karaoke → 麥克風) this device lets others sing into it, or is a microphone itself
struct KaraokeMicSheet: View {
    @ObservedObject private var host = KaraokeMicHost.shared
    @Environment(\.dismiss) private var dismiss
    @State private var asMic = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(tr("讓其他 iPhone、iPad 當麥克風"), isOn: Binding(get: { host.on }, set: { $0 ? host.start() : host.stop() }))
                    if host.on {
                        if host.mics.isEmpty {
                            HStack(spacing: 10) { ProgressView(); Text(tr("等麥克風連上…")).foregroundStyle(T.muted) }
                        }
                        ForEach(host.mics.sorted { $0.value < $1.value }, id: \.key) { _, name in
                            Label(name, systemImage: "mic.fill")
                        }
                    }
                }
                if host.on && (host.playingItem != nil || !host.upcoming.isEmpty) {
                    Section {
                        if let n = host.playingItem {
                            NavigationLink { KaraokeLyricsView(item: n) { host.setLyrics(n.id, $0) } } label: { KaraokeQueueRow(item: n, now: true) }
                        }
                        ForEach(host.upcoming) { i in
                            NavigationLink { KaraokeLyricsView(item: i) { host.setLyrics(i.id, $0) } } label: { KaraokeQueueRow(item: i) }
                        }
                            .onDelete { host.remove(at: $0) }
                            .onMove { host.move(from: $0, to: $1) }
                        if !host.upcoming.isEmpty {
                            Button { host.playNext() } label: { Label(tr("下一首"), systemImage: "forward.fill") }
                        }
                    } header: { Text(tr("點歌")) }
                }
                Section {
                    Button { asMic = true } label: { Label(tr("這台當麥克風"), systemImage: "mic.badge.plus") }
                }
            }
            .navigationTitle(tr("麥克風"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.prominentButton() } }
        }
        .presentationDetents([.medium, .large])
        .fullScreenCover(isPresented: $asMic) { KaraokeMicView() }
    }
}

/// a microphone: the karaoke devices nearby to join; joined, the song's lyrics, the voice's volume and echo
struct KaraokeMicView: View {
    @StateObject private var mic = KaraokeMicClient()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var adding = false

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button { mic.close(); dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40)
                }
                .softButton()
                .accessibilityLabel(tr("關閉"))
                Spacer()
                if mic.joined != nil {
                    // 點歌
                    Button { adding = true } label: {
                        Image(systemName: "text.badge.plus").font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40)
                            .overlay(alignment: .topTrailing) {
                                if !mic.queue.items.isEmpty {
                                    Text("\(mic.queue.items.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(T.btnInk)
                                        .padding(3).background(Circle().fill(T.greenInk)).offset(x: 6, y: -6)
                                }
                            }
                    }
                    .softButton().buttonBorderShape(.circle)
                    .accessibilityLabel(tr("點歌"))
                    Button { mic.leave() } label: { Text(tr("離開")).padding(.horizontal, 6).frame(height: 40) }.softButton()
                }
            }
            if let j = mic.joined {
                joined(j)
            } else {
                choose
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(T.bg.ignoresSafeArea())
        .sheet(isPresented: $adding) {
            KaraokeAddSongView(mic: mic)
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .onAppear { mic.open(); UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { mic.close(); UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// the karaoke devices nearby
    private var choose: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.mic").font(.system(size: 44)).foregroundStyle(T.muted).padding(.top, 30)
            if mic.hosts.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text(tr("找附近的卡拉 OK…")).foregroundStyle(T.muted) }
            }
            ForEach(mic.hosts, id: \.self) { h in
                Button { mic.join(h) } label: {
                    Label(h.displayName, systemImage: "music.mic").frame(maxWidth: 360, minHeight: 44)
                }
                .prominentButton()
                .disabled(mic.connecting)
            }
            if mic.connecting { ProgressView() }
            if mic.noMic { Text(tr("不能用麥克風：設定 → 方方詞卡 → 麥克風。")).ffFont(.footnote).foregroundStyle(T.rustInk) }
        }
    }

    private func joined(_ h: MCPeerID) -> some View {
        let big: CGFloat = hSize == .regular ? 40 : 28
        return VStack(spacing: 16) {
            Text(mic.title.isEmpty ? h.displayName : mic.title).ffFont(.subheadline, .semibold).foregroundStyle(T.muted).lineLimit(1)
            Spacer(minLength: 0)
            // the line being sung, and the next
            VStack(spacing: 14) {
                Text(lineText(mic.line)).font(.system(size: big, weight: .bold)).foregroundStyle(T.glyph)
                Text(lineText(nextLine(mic.line))).font(.system(size: big * 0.6, weight: .semibold)).foregroundStyle(T.muted)
            }
            .multilineTextAlignment(.center)
            .animation(.easeInOut(duration: 0.3), value: mic.line)
            Spacer(minLength: 0)
            // the voice: its level, mute, volume, echo
            VStack(spacing: 14) {
                Button { mic.muted.toggle() } label: {
                    Image(systemName: mic.muted ? "mic.slash.fill" : "mic.fill").font(.system(size: 30, weight: .semibold))
                        .frame(width: 76, height: 76)
                        .overlay(Circle().stroke(T.greenInk.opacity(mic.muted ? 0 : Double(min(1, mic.level * 2.5))), lineWidth: 4))
                }
                .prominentButton(mic.muted ? T.rustInk : T.btnEdge)
                .clipShape(Circle())
                slider(tr("音量"), "speaker.wave.2.fill", $mic.volume, 0...2)
                slider(tr("回音"), "dot.radiowaves.left.and.right", $mic.echo, 0...1)
            }
            .frame(maxWidth: 460)
        }
    }

    private func slider(_ name: String, _ icon: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(T.muted).frame(width: 26)
            Text(name).ffFont(.subheadline).foregroundStyle(T.glyph).frame(width: 44, alignment: .leading)
            Slider(value: v, in: r)
            Text("\(Int((v.wrappedValue * 100).rounded()))%").ffFont(.caption).monospacedDigit().foregroundStyle(T.muted).frame(width: 48, alignment: .trailing)
        }
    }

    private func lineText(_ i: Int) -> String { i >= 0 && i < mic.lines.count ? mic.lines[i] : " " }
    private func nextLine(_ i: Int) -> Int {
        var j = max(i, -1) + 1
        while j < mic.lines.count && mic.lines[j].trimmingCharacters(in: .whitespaces).isEmpty { j += 1 }
        return j
    }
}

// MARK: - 點歌

/// one song in the queue: its cover, name, singer and who asked for it
struct KaraokeQueueRow: View {
    let item: KaraokeQueueItem
    var now = false
    var body: some View {
        HStack(spacing: 12) {
            SongArt(url: item.art.flatMap(URL.init(string:)), size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).foregroundStyle(now ? T.btnInk : T.glyph).lineLimit(1)
                Text([item.artist, item.by].filter { !$0.isEmpty }.joined(separator: " · ")).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: item.kind == "yt" ? "play.rectangle.fill" : "music.note")
                .foregroundStyle(item.kind == "yt" ? Color(hex: 0xff6b6b) : Color(hex: 0xff8cc6))
            if now { Image(systemName: "speaker.wave.2.fill").foregroundStyle(T.btnInk) }
        }
    }
}

/// (on a microphone) 點歌: a song from Apple Music or a YouTube link to the karaoke device's queue; the queue on top
struct KaraokeAddSongView: View {
    @ObservedObject var mic: KaraokeMicClient
    @Environment(\.dismiss) private var dismiss
    @State private var source = 0
    @State private var query = ""
    @State private var hits: [SongHit] = []
    @State private var busy = false
    @State private var link = ""
    @State private var video: KaraokeQueueItem?
    @State private var sent: Set<String> = []
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                if mic.queue.now != nil || !mic.queue.items.isEmpty {
                    Section {
                        if let n = mic.queue.now { lyricsLink(n, now: true) }
                        ForEach(mic.queue.items) { lyricsLink($0) }
                    }
                }
                Section {
                    Picker("", selection: $source) {
                        Text("Apple Music").tag(0)
                        Text("YouTube").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    if source == 0 { amField } else { ytField }
                }
                if source == 0 {
                    ForEach(hits) { h in
                        HStack(spacing: 12) {
                            SongArt(url: h.art, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.trackName).foregroundStyle(T.glyph).lineLimit(1)
                                Text(h.artistName).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            addButton("am\(h.trackId)") {
                                mic.add(KaraokeQueueItem(kind: "am", title: h.trackName, artist: h.artistName, song: h, art: h.artworkUrl100))
                            }
                        }
                    }
                } else if let v = video {
                    HStack(spacing: 12) {
                        SongArt(url: v.art.flatMap(URL.init(string:)), size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.title).foregroundStyle(T.glyph).lineLimit(2)
                            if !v.artist.isEmpty { Text(v.artist).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1) }
                        }
                        Spacer(minLength: 4)
                        addButton("yt" + (v.video ?? "")) { mic.add(v) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("點歌"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { dismiss() }.prominentButton() } }
        }
    }

    /// a queued song: tap for its lyrics (to check them, or choose others)
    private func lyricsLink(_ i: KaraokeQueueItem, now: Bool = false) -> some View {
        NavigationLink {
            KaraokeLyricsView(item: i) { mic.setLyrics(i.id, $0) }
        } label: { KaraokeQueueRow(item: i, now: now) }
    }

    private var amField: some View {
        HStack {
            TextField(tr("歌名或歌手"), text: $query)
                .submitLabel(.search)
                .focused($focused)
                .onSubmit { search() }
            if busy { ProgressView() } else {
                Button { search() } label: { Image(systemName: "magnifyingglass").frame(width: 26, height: 26) }
                    .softButton().buttonBorderShape(.circle)
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var ytField: some View {
        HStack {
            TextField(tr("YouTube 連結"), text: $link)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .onSubmit { look(link) }
            if busy { ProgressView() }
            PasteButton(payloadType: String.self) { s in
                if let t = s.first { Task { @MainActor in link = t; look(t) } }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.circle)
        }
    }

    private func addButton(_ key: String, _ send: @escaping () -> Void) -> some View {
        Button {
            send(); sent.insert(key)
        } label: {
            Image(systemName: sent.contains(key) ? "checkmark" : "plus").font(.system(size: 15, weight: .bold)).frame(width: 28, height: 28)
        }
        .softButton().buttonBorderShape(.circle)
        .disabled(sent.contains(key))
        .accessibilityLabel(tr("點歌"))
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        busy = true; focused = false
        Task {
            hits = (try? await SongPlayer.shared.search(q)) ?? []
            busy = false
        }
    }

    /// a YouTube link: its video, with its name and picture (from YouTube's oEmbed)
    private func look(_ text: String) {
        guard let id = Self.videoId(text) else { video = nil; return }
        busy = true
        var item = KaraokeQueueItem(kind: "yt", title: id, artist: "", video: id, art: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")
        Task {
            if let u = URL(string: "https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=" + id),
               let (d, _) = try? await URLSession.shared.data(from: u),
               let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                item.title = o["title"] as? String ?? id
                item.artist = o["author_name"] as? String ?? ""
            }
            video = item
            busy = false
        }
    }

    /// the 11-character video id in a YouTube link (watch?v=, youtu.be/, shorts/, live/, embed/) or on its own
    static func videoId(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = { (s: Substring) -> Bool in s.count == 11 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } }
        if ok(Substring(t)) { return t }
        guard let c = URLComponents(string: t.hasPrefix("http") ? t : "https://" + t) else { return nil }
        if let v = c.queryItems?.first(where: { $0.name == "v" })?.value, ok(Substring(v)) { return v }
        let parts = c.path.split(separator: "/")
        if c.host?.contains("youtu.be") == true, let f = parts.first, ok(f) { return String(f) }
        if let i = parts.firstIndex(where: { ["shorts", "live", "embed", "v"].contains($0) }), i + 1 < parts.count, ok(parts[i + 1]) {
            return String(parts[i + 1])
        }
        return nil
    }
}

/// a queued song's lyrics: the ones chosen for it, else what LRCLIB has (as found when it plays). 找歌詞 to choose
/// others; 自己打 to paste or type them
struct KaraokeLyricsView: View {
    let item: KaraokeQueueItem
    let onPick: (KaraokeLyrics) -> Void
    @State private var shown: LyricHit?
    @State private var busy = true
    @State private var searching = false
    @State private var typing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.title).ffFont(.headline).foregroundStyle(T.glyph)
                if !item.artist.isEmpty { Text(item.artist).ffFont(.subheadline).foregroundStyle(T.muted) }
                if busy {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                } else if let h = shown, let t = h.text {
                    Text(t).ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled).padding(.top, 6)
                } else {
                    Text(tr("找不到歌詞")).foregroundStyle(T.muted).padding(.top, 20)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .appBackground()
        .navigationTitle(tr("歌詞"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { searching = true } label: { Image(systemName: "magnifyingglass") }
                    .accessibilityLabel(tr("找歌詞"))
                Button { typing = true } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel(tr("自己打歌詞"))
            }
        }
        .sheet(isPresented: $searching) {
            NavigationStack {
                KaraokeLyricsSearch(start: [item.artist, item.title].filter { !$0.isEmpty }.joined(separator: " ")) { h in
                    shown = h; onPick(KaraokeLyrics(h))
                }
            }
            .preferredColorScheme(AppTheme.scheme).tint(AppTint.accent)
        }
        .sheet(isPresented: $typing) {
            NavigationStack {
                KaraokeLyricsTyping(start: shown?.text ?? "") { text in
                    let l = KaraokeLyrics(title: item.title, artist: item.artist, plain: text)
                    shown = l.hit; onPick(l)
                }
            }
            .preferredColorScheme(AppTheme.scheme).tint(AppTint.accent)
        }
        .task { await load() }
    }

    private func load() async {
        if let l = item.lyrics { shown = l.hit; busy = false; return }
        var qs = [item.artist + " " + item.title, item.title]
        if item.kind == "yt" { qs = YtPlayer.queries(item.title, item.artist, false) }
        var hits: [LyricHit] = []
        for q in qs where !q.trimmingCharacters(in: .whitespaces).isEmpty {
            hits = await LyricsSource.find(q)
            if hits.contains(where: { $0.timedRows != nil }) { break }
        }
        let len = item.song?.seconds ?? 0
        shown = hits.min { a, b in Self.score(a, len) < Self.score(b, len) }
        busy = false
    }

    /// (lower is better: timed first, then the nearest length)
    static func score(_ h: LyricHit, _ len: Double) -> Double {
        let d = len > 0 ? abs((h.duration ?? 0) - len) : 0
        return (h.timedRows != nil ? 0 : 1000) + min(d, 999)
    }
}

/// 找歌詞 for a queued song: LRCLIB, by name; tap one to use it
struct KaraokeLyricsSearch: View {
    let start: String
    let onPick: (LyricHit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [LyricHit] = []
    @State private var busy = false
    @State private var open: LyricHit?

    var body: some View {
        List {
            HStack {
                TextField(tr("歌名或歌手"), text: $query).submitLabel(.search).onSubmit { run() }
                if busy { ProgressView() } else {
                    Button { run() } label: { Image(systemName: "magnifyingglass").frame(width: 26, height: 26) }
                        .softButton().buttonBorderShape(.circle)
                }
            }
            ForEach(hits) { h in
                Button { open = h } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.trackName).foregroundStyle(T.glyph).lineLimit(1)
                            Text(h.artistName).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if h.timedRows != nil { Image(systemName: "clock").foregroundStyle(T.btnInk) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("找歌詞"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("取消")) { dismiss() } } }
        .sheet(item: $open) { h in
            NavigationStack {
                ScrollView {
                    Text(h.text ?? "").ffFont(.body).foregroundStyle(T.glyph).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
                .appBackground()
                .navigationTitle(h.trackName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(tr("用這個")) { onPick(h); open = nil; dismiss() }.prominentButton()
                    }
                }
            }
            .preferredColorScheme(AppTheme.scheme).tint(AppTint.accent)
        }
        .onAppear { if query.isEmpty { query = start; run() } }
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        busy = true
        Task {
            hits = ((try? await LyricsSource.search(q)) ?? []).filter { !$0.instrumental && $0.text != nil }
            busy = false
        }
    }
}

/// 自己打歌詞 for a queued song: pasted or typed, one line a row
struct KaraokeLyricsTyping: View {
    let start: String
    let onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        TextEditor(text: $text)
            .scrollContentBackground(.hidden)
            .padding(12)
            .appBackground()
            .navigationTitle(tr("自己打歌詞"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(tr("取消")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("好")) {
                        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty { onDone(t) }
                        dismiss()
                    }
                    .prominentButton()
                }
            }
            .onAppear { text = start }
    }
}
