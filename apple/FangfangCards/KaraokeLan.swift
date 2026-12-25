import Foundation
import Network

// MARK: - 卡拉 OK over the local Wi-Fi: Android phones and the computer version join too
//
// Apple devices also find each other directly (MultipeerConnectivity, KaraokeMic.swift). Everything else joins over the
// local network, the same way on every system: the karaoke device announces itself with Bonjour (_ffkaraoke._tcp, its
// name; "am" = 1 when it plays Apple Music), a microphone connects to it over TCP, and the packets are the same ones as
// over Multipeer (KaraokeMicPacket), each sent as its length (4 bytes, big-endian) and then the packet.
//   the microphone first: 16 hello (JSON: name, v)
//   the karaoke device's answer: 17 welcome (JSON: name, token, udp, am)
// The voice goes over UDP to the welcome's port, as fast as it can and never waited for: the token (4 bytes), then
// the voice packet (1, then 16-bit samples, 24 kHz). (Over TCP too, if UDP can't be used.)

enum KaraokeLanWire {
    static let type = "_ffkaraoke._tcp"
    static let hello: UInt8 = 16
    static let welcome: UInt8 = 17

    static func frame(_ d: Data) -> Data {
        var n = UInt32(d.count).bigEndian
        var f = Data(bytes: &n, count: 4)
        f.append(d)
        return f
    }

    static func json(_ t: UInt8, _ o: [String: Any]) -> Data {
        var p = Data([t])
        p.append((try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8))
        return p
    }

    static func tcpParameters() -> NWParameters {
        let p = NWParameters.tcp
        if let o = p.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options { o.noDelay = true }
        return p
    }
}

/// one TCP connection, its packets read out of the stream (on the queue it was started on)
final class KaraokeLanPeer: @unchecked Sendable {
    let conn: NWConnection
    let id: String
    var token: UInt32 = 0
    var name = ""
    var onPacket: ((Data) -> Void)?
    var onClose: (() -> Void)?
    private var buf = Data()
    private var closed = false

    init(_ conn: NWConnection, id: String) { self.conn = conn; self.id = id }

    func start(_ q: DispatchQueue) {
        conn.stateUpdateHandler = { [weak self] s in
            switch s {
            case .failed, .cancelled: self?.finish()
            default: break
            }
        }
        conn.start(queue: q)
        read()
    }

    private func read() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] d, _, done, err in
            guard let self else { return }
            if let d, !d.isEmpty { self.buf.append(d); self.parse() }
            if done || err != nil { self.finish(); return }
            if !self.closed { self.read() }
        }
    }

    private func parse() {
        while buf.count >= 4 {
            let s = buf.startIndex
            let n = Int(buf[s]) << 24 | Int(buf[s + 1]) << 16 | Int(buf[s + 2]) << 8 | Int(buf[s + 3])
            if n > 8_000_000 { conn.cancel(); return }
            guard buf.count >= 4 + n else { return }
            let p = buf.subdata(in: (s + 4)..<(s + 4 + n))
            buf.removeSubrange(s..<(s + 4 + n))
            buf = Data(buf)
            onPacket?(p)
        }
    }

    func send(_ packet: Data) {
        conn.send(content: KaraokeLanWire.frame(packet), completion: .contentProcessed { _ in })
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        let c = onClose
        onClose = nil
        c?()
        conn.cancel()
    }

    func cancel() { onClose = nil; closed = true; conn.cancel() }
}

/// the karaoke device's side: announced on the local network, the microphones that join it
final class KaraokeLanHost: @unchecked Sendable {
    private let q = DispatchQueue(label: "ff.karaoke.lan.host", qos: .userInteractive)
    // (only on q)
    private var tcp: NWListener?
    private var udp: NWListener?
    private var peers: [String: KaraokeLanPeer] = [:]
    private var byToken: [UInt32: String] = [:]
    private var udpPort: UInt16 = 0
    private var n = 0
    private var hostName = ""
    private var appleMusic = false

    private let lock = NSLock()
    private var joinedCount = 0
    var hasClients: Bool { lock.lock(); defer { lock.unlock() }; return joinedCount > 0 }

    /// (called on the host's queue) a microphone joined: its id and name
    var onJoin: ((String, String) -> Void)?
    var onLeave: ((String) -> Void)?
    /// a packet from a microphone (not its voice): its id, name, the packet
    var onPacket: ((String, String, Data) -> Void)?
    /// a microphone's voice (16-bit samples)
    var onVoice: ((String, Data) -> Void)?

    func start(name: String, appleMusic: Bool) {
        q.async {
            guard self.tcp == nil else { return }
            self.hostName = name
            self.appleMusic = appleMusic
            if let u = try? NWListener(using: .udp, on: .any) {
                u.newConnectionHandler = { [weak self] c in self?.udpConnection(c) }
                u.stateUpdateHandler = { [weak self, weak u] s in
                    if case .ready = s, let p = u?.port { self?.udpPort = p.rawValue }
                }
                u.start(queue: self.q)
                self.udp = u
            }
            guard let t = try? NWListener(using: KaraokeLanWire.tcpParameters(), on: .any) else { return }
            var txt = NWTXTRecord()
            txt["am"] = appleMusic ? "1" : "0"
            txt["v"] = "1"
            t.service = NWListener.Service(name: name, type: KaraokeLanWire.type, domain: nil, txtRecord: txt)
            t.newConnectionHandler = { [weak self] c in self?.accept(c) }
            t.start(queue: self.q)
            self.tcp = t
        }
    }

    func stop() {
        q.async {
            self.tcp?.cancel(); self.tcp = nil
            self.udp?.cancel(); self.udp = nil
            for p in self.peers.values { p.cancel() }
            self.peers = [:]; self.byToken = [:]
            self.lock.lock(); self.joinedCount = 0; self.lock.unlock()
        }
    }

    /// a packet to these microphones (nil: all of them)
    func send(_ ids: [String]?, _ packet: Data) {
        q.async {
            let to = ids.map { $0.compactMap { self.peers[$0] } } ?? Array(self.peers.values)
            for p in to where !p.name.isEmpty { p.send(packet) }
        }
    }

    private func accept(_ c: NWConnection) {
        n += 1
        let p = KaraokeLanPeer(c, id: "lan\(n)")
        p.token = UInt32.random(in: 1...UInt32.max)
        p.onPacket = { [weak self, weak p] d in
            guard let self, let p else { return }
            self.got(p, d)
        }
        p.onClose = { [weak self, weak p] in
            guard let self, let p else { return }
            self.peers[p.id] = nil
            self.byToken[p.token] = nil
            if !p.name.isEmpty {
                self.lock.lock(); self.joinedCount = max(0, self.joinedCount - 1); self.lock.unlock()
                self.onLeave?(p.id)
            }
        }
        peers[p.id] = p
        p.start(q)
    }

    private func got(_ p: KaraokeLanPeer, _ d: Data) {
        guard let t = d.first else { return }
        if t == KaraokeLanWire.hello {
            guard p.name.isEmpty else { return }
            let o = (try? JSONSerialization.jsonObject(with: Data(d.dropFirst()))) as? [String: Any]
            let name = String(((o?["name"] as? String) ?? "").prefix(40))
            p.name = name.isEmpty ? "?" : name
            byToken[p.token] = p.id
            lock.lock(); joinedCount += 1; lock.unlock()
            p.send(KaraokeLanWire.json(KaraokeLanWire.welcome,
                                       ["name": hostName, "token": Int(p.token), "udp": Int(udpPort), "am": appleMusic, "v": 1]))
            onJoin?(p.id, p.name)
            return
        }
        guard !p.name.isEmpty else { return }
        if t == KaraokeMicPacket.voice.rawValue { onVoice?(p.id, Data(d.dropFirst())); return }
        onPacket?(p.id, p.name, d)
    }

    private func udpConnection(_ c: NWConnection) {
        c.start(queue: q)
        receive(c)
    }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self] d, _, _, err in
            guard let self else { return }
            if let d, d.count > 5 {
                let s = d.startIndex
                let token = UInt32(d[s]) << 24 | UInt32(d[s + 1]) << 16 | UInt32(d[s + 2]) << 8 | UInt32(d[s + 3])
                if let id = self.byToken[token], d[s + 4] == KaraokeMicPacket.voice.rawValue {
                    self.onVoice?(id, d.subdata(in: (s + 5)..<d.endIndex))
                }
            }
            if err == nil { self.receive(c) } else { c.cancel() }
        }
    }
}

/// a karaoke device found on the local network
struct KaraokeLanHostInfo: Hashable {
    let name: String
    let endpoint: NWEndpoint
    let am: Bool
}

/// a microphone's side: the karaoke devices on the local network, joining one
final class KaraokeLanClient: @unchecked Sendable {
    private let q = DispatchQueue(label: "ff.karaoke.lan.mic", qos: .userInteractive)
    // (only on q)
    private var browser: NWBrowser?
    private var peer: KaraokeLanPeer?
    private var udp: NWConnection?
    private var token: UInt32 = 0
    private var welcomed = false

    /// (on the client's queue) the karaoke devices found
    var onHosts: (([KaraokeLanHostInfo]) -> Void)?
    /// joined (true), or the connection ended / couldn't be made (false)
    var onJoined: ((Bool) -> Void)?
    var onPacket: ((Data) -> Void)?

    func browse() {
        q.async {
            guard self.browser == nil else { return }
            let b = NWBrowser(for: .bonjourWithTXTRecord(type: KaraokeLanWire.type, domain: nil), using: .tcp)
            b.browseResultsChangedHandler = { [weak self] results, _ in
                let hosts = results.compactMap { r -> KaraokeLanHostInfo? in
                    guard case let .service(name, _, _, _) = r.endpoint else { return nil }
                    var am = false
                    if case let .bonjour(txt) = r.metadata { am = txt["am"] == "1" }
                    return KaraokeLanHostInfo(name: name, endpoint: r.endpoint, am: am)
                }
                self?.onHosts?(hosts)
            }
            b.start(queue: self.q)
            self.browser = b
        }
    }

    func stopBrowsing() {
        q.async { self.browser?.cancel(); self.browser = nil }
    }

    func connect(_ e: NWEndpoint, name: String) {
        q.async {
            self.drop()
            let c = NWConnection(to: e, using: KaraokeLanWire.tcpParameters())
            let p = KaraokeLanPeer(c, id: "host")
            p.onPacket = { [weak self] d in self?.got(d) }
            p.onClose = { [weak self] in self?.ended() }
            self.peer = p
            p.start(self.q)
            p.send(KaraokeLanWire.json(KaraokeLanWire.hello, ["name": name, "v": 1]))
            // (no answer in 10 seconds: it didn't work)
            self.q.asyncAfter(deadline: .now() + 10) { [weak self, weak p] in
                guard let self, let p, self.peer === p, !self.welcomed else { return }
                self.ended()
            }
        }
    }

    func leave() { q.async { self.drop() } }

    func send(_ packet: Data) { q.async { self.peer?.send(packet) } }

    /// the voice: over UDP (over the TCP connection if there's no UDP)
    func sendVoice(_ samples: Data) {
        q.async {
            guard self.welcomed else { return }
            if let u = self.udp {
                var t = self.token.bigEndian
                var d = Data(bytes: &t, count: 4)
                d.append(KaraokeMicPacket.voice.rawValue)
                d.append(samples)
                u.send(content: d, completion: .idempotent)
            } else {
                self.peer?.send(KaraokeMicLink.packet(.voice, samples))
            }
        }
    }

    private func got(_ d: Data) {
        if d.first == KaraokeLanWire.welcome {
            let o = (try? JSONSerialization.jsonObject(with: Data(d.dropFirst()))) as? [String: Any]
            token = UInt32(truncatingIfNeeded: (o?["token"] as? Int) ?? 0)
            let port = UInt16(truncatingIfNeeded: (o?["udp"] as? Int) ?? 0)
            if port > 0, let ep = peer?.conn.currentPath?.remoteEndpoint, case let .hostPort(h, _) = ep,
               let pt = NWEndpoint.Port(rawValue: port) {
                let u = NWConnection(host: h, port: pt, using: .udp)
                u.start(queue: q)
                udp = u
            }
            welcomed = true
            onJoined?(true)
            return
        }
        onPacket?(d)
    }

    private func drop() {
        peer?.cancel(); peer = nil
        udp?.cancel(); udp = nil
        welcomed = false
        token = 0
    }

    private func ended() {
        let was = peer != nil
        drop()
        if was { onJoined?(false) }
    }
}
