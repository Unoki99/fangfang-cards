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
//   4 where the song is (JSON: line, frac)

enum KaraokeMicPacket: UInt8 { case voice = 1, settings = 2, song = 3, place = 4 }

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
    private struct Mic {
        let player = AVAudioPlayerNode()
        /// (the voice made stereo at the output's rate, for the echo)
        let up = AVAudioMixerNode()
        let delay = AVAudioUnitDelay()
        let reverb = AVAudioUnitReverb()
        var queued = 0
        var started = false
        var volume: Float = 1
        var muted = false
    }
    private let engine = AVAudioEngine()
    private var mics: [String: Mic] = [:]
    private let lock = NSLock()
    private var running = false

    func start() {
        lock.lock(); defer { lock.unlock() }
        guard !running else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)
        engine.mainMixerNode.outputVolume = 1
        _ = engine.mainMixerNode
        do { try engine.start(); running = true } catch { running = false }
    }

    /// (the players are stopped after the lock is let go: stopping one calls its buffers' "finished" callbacks,
    /// which take the lock; holding it there froze the app)
    func stop() {
        lock.lock()
        let all = Array(mics.values)
        mics = [:]
        running = false
        lock.unlock()
        for m in all { m.player.stop() }
        engine.stop()
        for m in all { for n in [m.player, m.up, m.delay, m.reverb] as [AVAudioNode] { engine.detach(n) } }
    }

    /// a microphone's voice: played as it comes; when too much is waiting (the connection caught up after a pause),
    /// the newest is dropped, so the voice stays close to the song
    func feed(_ id: String, _ data: Data) {
        let n = data.count / 2
        guard n > 0, let buf = AVAudioPCMBuffer(pcmFormat: KaraokeMicLink.voiceFormat, frameCapacity: AVAudioFrameCount(n)) else { return }
        buf.frameLength = AVAudioFrameCount(n)
        lock.lock(); defer { lock.unlock() }
        if !running { return }
        if mics[id] == nil { add(id) }
        guard var m = mics[id], m.queued < 6, !m.muted else { return }
        // (the singer's volume, up to 200%: a player's own volume stops at 100%, so the samples are made louder)
        let gain = min(2, max(0, m.volume)) / 32768
        let out = buf.floatChannelData![0]
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<n {
                let v = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                out[i] = max(-1, min(1, Float(v) * gain))
            }
        }
        m.queued += 1
        let first = !m.started
        m.started = true
        mics[id] = m
        // (scheduled and started with the lock held, so a microphone being removed can't be started half-way; its
        // "finished" callback takes the lock later, on the audio's own thread)
        m.player.scheduleBuffer(buf) { [weak self] in
            guard let self else { return }
            self.lock.lock(); if var x = self.mics[id] { x.queued = max(0, x.queued - 1); self.mics[id] = x }; self.lock.unlock()
        }
        if first, engine.isRunning { m.player.play() }
    }

    /// (with the lock held)
    private func add(_ id: String) {
        let m = Mic()
        let f = KaraokeMicLink.voiceFormat
        let out = engine.mainMixerNode.outputFormat(forBus: 0)
        let stereo = AVAudioFormat(standardFormatWithSampleRate: out.sampleRate > 0 ? out.sampleRate : 48_000, channels: 2)
        for n in [m.player, m.up, m.delay, m.reverb] as [AVAudioNode] { engine.attach(n) }
        engine.connect(m.player, to: m.up, format: f)
        engine.connect(m.up, to: m.delay, format: stereo)
        engine.connect(m.delay, to: m.reverb, format: stereo)
        engine.connect(m.reverb, to: engine.mainMixerNode, format: stereo)
        m.delay.delayTime = 0.14
        m.delay.feedback = 30
        m.delay.lowPassCutoff = 6000
        m.delay.wetDryMix = 15
        m.reverb.loadFactoryPreset(.mediumHall)
        m.reverb.wetDryMix = 12
        mics[id] = m
    }

    /// the singer's settings from the microphone: volume (0…2), echo (0…1), muted
    func set(_ id: String, volume: Float, echo: Float, muted: Bool) {
        lock.lock(); defer { lock.unlock() }
        if mics[id] == nil, running { add(id) }
        guard var m = mics[id] else { return }
        m.volume = volume; m.muted = muted
        m.player.volume = muted ? 0 : 1
        let e = min(1, max(0, echo))
        m.delay.wetDryMix = 45 * e
        m.reverb.wetDryMix = 8 + 30 * e
        mics[id] = m
    }

    func remove(_ id: String) {
        lock.lock()
        let m = mics.removeValue(forKey: id)
        lock.unlock()
        guard let m else { return }
        m.player.stop()
        for n in [m.player, m.up, m.delay, m.reverb] as [AVAudioNode] { engine.detach(n) }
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
            if state == .connected { self.mics[id] = name; self.sendSong(to: [p]) }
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
    @Published var muted = false { didSet { sendSettings() } }
    /// how loud the voice is now (0…1), for the meter
    @Published private(set) var level: Float = 0
    @Published private(set) var noMic = false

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
    private var converter: AVAudioConverter?
    private var recording = false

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

    private func beginEngine() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers])
        try? s.setPreferredIOBufferDuration(0.005)
        try? s.setActive(true)
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0,
              let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: KaraokeMicLink.rate, channels: 1, interleaved: true),
              let conv = AVAudioConverter(from: inFormat, to: outFormat) else { noMic = true; return }
        converter = conv
        let ratio = KaraokeMicLink.rate / inFormat.sampleRate
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(inFormat.sampleRate * 0.01), format: inFormat) { [weak self] buf, _ in
            guard let self else { return }
            let cap = AVAudioFrameCount(Double(buf.frameLength) * ratio + 16)
            guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: cap) else { return }
            var given = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true; status.pointee = .haveData; return buf
            }
            guard out.frameLength > 0, let p = out.int16ChannelData?[0] else { return }
            let n = Int(out.frameLength)
            var peak: Int16 = 0
            for i in 0..<n { let v = p[i] == Int16.min ? Int16.max : abs(p[i]); if v > peak { peak = v } }
            let data = Data(bytes: p, count: n * 2)
            Task { @MainActor in self.sendVoice(data, level: Float(peak) / 32767) }
        }
        do { try engine.start(); recording = true } catch { input.removeTap(onBus: 0); noMic = true }
    }

    private func sendVoice(_ d: Data, level l: Float) {
        level = max(l, level * 0.85)
        guard let j = joined, !muted else { return }
        try? session.send(KaraokeMicLink.packet(.voice, d), toPeers: [j], with: .unreliable)
    }

    private func stopRecording() {
        guard recording else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        recording = false
        level = 0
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
