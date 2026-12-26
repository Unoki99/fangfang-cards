import SwiftUI
import GameKit

// MARK: - Game Center: the third way to find the others (一起玩, 詞龍), besides 附近 and 網路
//
// Friends invited through Game Center (or Messages, from its own page) play in one live match: Apple finds and
// connects the players, no server of ours. Only iPhone, iPad and Mac.
// It needs the app signed with the Game Center entitlement, and the app set up in App Store Connect, so it's off in
// an ordinary build: "install.sh gamecenter on" turns it on (FF_GAMECENTER and FF_ENTITLEMENTS in the project).
// Off: nothing of it is shown and Game Center is never asked for.

@MainActor
final class GameCenter: NSObject, ObservableObject {
    static let shared = GameCenter()
    /// made with Game Center (Info.plist's FFGameCenter)
    static let on = (Bundle.main.object(forInfoDictionaryKey: "FFGameCenter") as? String) == "YES"

    @Published private(set) var signedIn = false
    @Published private(set) var error: String?
    /// Apple's sign-in page, kept until 登入 is pressed (not put over the app when it opens)
    private var signInPage: UIViewController?
    private var started = false
    private var listening = false
    /// an invitation accepted, until its game's page takes it
    private var pending: GKInvite?
    /// the game's page that has Game Center chosen
    weak var active: NearbyLink?

    /// when the app opens (an invitation that opened the app comes only after this)
    func start() {
        guard Self.on, !started else { return }
        started = true
        GKLocalPlayer.local.authenticateHandler = { page, err in
            DispatchQueue.main.async { MainActor.assumeIsolated { GameCenter.shared.answered(page, err) } }
        }
    }

    private func answered(_ page: UIViewController?, _ err: Error?) {
        signInPage = page
        signedIn = GKLocalPlayer.local.isAuthenticated
        if signedIn {
            error = nil
            if !listening { listening = true; GKLocalPlayer.local.register(self) }
        } else if page == nil, let err {
            error = err.localizedDescription
        }
    }

    func signIn() {
        start()
        if let p = signInPage { signInPage = nil; error = nil; Self.present(p) }
        // (Apple gives its page once; after 取消 it's signed in to in the phone's own settings)
        else if !signedIn { error = tr("請在 iPhone／iPad／Mac 的「設定」→ Game Center 登入。") }
    }

    /// the accepted invitation, if it's to this game
    func take(_ group: Int) -> GKInvite? {
        guard let i = pending, Self.group(i) == group else { return nil }
        pending = nil
        return i
    }

    private static func group(_ i: GKInvite) -> Int { i.playerGroup == DragonLink.gameGroup ? DragonLink.gameGroup : CoopLink.gameGroup }

    private func accepted(_ i: GKInvite) {
        pending = i
        let g = Self.group(i)
        if let l = active, l.group == g { l.openGameCenter(); return }
        // its game's page, over whatever is open (the app may only just be opening)
        UserDefaults.standard.set(NearbyLink.Via.gameCenter.rawValue, forKey: "coopVia")
        Task { @MainActor in
            for _ in 0..<200 where !Store.shared.loaded { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard Store.shared.loaded else { return }
            let page: AnyView = g == DragonLink.gameGroup ? AnyView(WordDragonView(together: true)) : AnyView(CoopView())
            let host = UIHostingController(rootView: page
                .fontDesign(AppTheme.current.fontDesign)
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
                .macTextSize())
            host.modalPresentationStyle = .fullScreen
            Self.present(host)
        }
    }

    /// over the page on top, once it has finished coming up or going away
    static func present(_ vc: UIViewController) {
        Task { @MainActor in
            for _ in 0..<50 {
                if let t = top(), !t.isBeingPresented, !t.isBeingDismissed, t.transitionCoordinator == nil {
                    t.present(vc, animated: true)
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else { return nil }
        // (the app's own window: 歌詞條 and YouTube have theirs above it)
        guard var t = (scene.windows.first { $0.windowLevel == .normal && !$0.isHidden } ?? scene.keyWindow)?.rootViewController else { return nil }
        while let p = t.presentedViewController { t = p }
        return t
    }
}

extension GameCenter: GKLocalPlayerListener {
    nonisolated func player(_ player: GKPlayer, didAccept invite: GKInvite) {
        DispatchQueue.main.async { MainActor.assumeIsolated { GameCenter.shared.accepted(invite) } }
    }
}

// MARK: the match

extension NearbyLink {
    /// Game Center chosen: the name others see, and an invitation to this game taken up
    func openGameCenter() {
        useGameCenter()
        GameCenter.shared.active = self
        guard let i = GameCenter.shared.take(group), let vc = GKMatchmakerViewController(invite: i) else { return }
        show(vc)
    }

    /// Apple's page for choosing friends (in a match already: more of them)
    func inviteFriends() {
        guard !GKLocalPlayer.local.isMultiplayerGamingRestricted else {
            error = tr("這個 Game Center 帳號不能玩多人遊戲（螢幕使用時間的限制）。"); return
        }
        error = nil
        let r = GKMatchRequest()
        r.minPlayers = 2
        r.maxPlayers = min(16, GKMatchRequest.maxPlayersAllowedForMatch(of: .peerToPeer))
        r.defaultNumberOfPlayers = 2
        r.playerGroup = group
        guard let vc = GKMatchmakerViewController(matchRequest: r) else { return }
        // (only the people invited, never strangers)
        vc.matchmakingMode = .inviteOnly
        if let m = liveMatch { vc.addPlayers(to: m) }
        show(vc)
    }

    private func show(_ vc: GKMatchmakerViewController) {
        vc.matchmakerDelegate = self
        // (over, not instead of, the game's page: a page that goes away leaves its game)
        vc.modalPresentationStyle = .overFullScreen
        GameCenter.present(vc)
    }

    // The same envelope as over the relay ({"n", "h", "d"}), in pieces a match can carry: 1 byte which piece, 1 byte
    // how many, then its part (a handwritten answer is bigger than one message may be). They arrive in order.
    private static let piece = 16_000

    func gameEnvelope(_ d: String, hello: Bool, to player: GKPlayer? = nil) {
        guard let m = liveMatch, let plain = try? JSONSerialization.data(withJSONObject: ["n": myName, "h": hello ? 1 : 0, "d": d] as [String: Any]) else { return }
        let to = player.map { [$0] } ?? m.players
        let count = (plain.count + Self.piece - 1) / Self.piece
        guard !to.isEmpty, count >= 1, count <= 255 else { return }
        for i in 0..<count {
            var p = Data([UInt8(i), UInt8(count)])
            p.append(plain.subdata(in: i * Self.piece ..< min(plain.count, (i + 1) * Self.piece)))
            try? m.send(p, to: to, dataMode: .reliable)
        }
    }

    private static func id(_ p: GKPlayer) -> String { "gk" + p.gamePlayerID }

    private func gamePiece(_ d: Data, _ player: GKPlayer) {
        guard d.count > 2 else { return }
        let head = [UInt8](d.prefix(2)), id = Self.id(player)
        if head[0] == 0 { pieces[id] = Data() }
        pieces[id]?.append(d.dropFirst(2))
        guard Int(head[0]) + 1 == Int(head[1]), let whole = pieces.removeValue(forKey: id),
              let e = (try? JSONSerialization.jsonObject(with: whole)) as? [String: Any],
              let name = e["n"] as? String, !name.isEmpty else { return }
        if players[id] != name {
            // (someone new: told who I am too, in case my first hello came before they were listening)
            if players[id] == nil { gameEnvelope("", hello: true, to: player) }
            players[id] = name
            joined(name)
        }
        if (e["h"] as? Int ?? 0) == 1 { return }
        if let s = e["d"] as? String { received(Data(s.utf8)) }
    }

    private func gameState(_ player: GKPlayer, _ state: GKPlayerConnectionState) {
        let id = Self.id(player)
        if state == .connected { gameEnvelope("", hello: true, to: player) }
        else if state == .disconnected {
            pieces[id] = nil
            if let n = players.removeValue(forKey: id) { left(n) }
        }
    }
}

extension NearbyLink: GKMatchmakerViewControllerDelegate, GKMatchDelegate {
    /// (in the order they came)
    nonisolated private func onMain(_ f: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { f() } }
    }

    nonisolated func matchmakerViewControllerWasCancelled(_ vc: GKMatchmakerViewController) {
        onMain { vc.dismiss(animated: true) }
    }
    nonisolated func matchmakerViewController(_ vc: GKMatchmakerViewController, didFailWithError e: Error) {
        onMain { vc.dismiss(animated: true); self.error = e.localizedDescription }
    }
    nonisolated func matchmakerViewController(_ vc: GKMatchmakerViewController, didFind m: GKMatch) {
        onMain {
            vc.dismiss(animated: true)
            guard self.via == .gameCenter, self.liveMatch !== m else { return }
            self.enter(m)
            m.delegate = self
            for p in m.players { self.gameEnvelope("", hello: true, to: p) }
        }
    }

    nonisolated func match(_ m: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        onMain { if self.liveMatch === m { self.gamePiece(data, player) } }
    }
    nonisolated func match(_ m: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        onMain { if self.liveMatch === m { self.gameState(player, state) } }
    }
    nonisolated func match(_ m: GKMatch, didFailWithError e: Error?) {
        onMain {
            guard self.liveMatch === m else { return }
            self.leaveMatch()
            self.error = e?.localizedDescription ?? tr("連線斷了。")
        }
    }
    /// (two players: a dropped connection is made again by itself)
    nonisolated func match(_ m: GKMatch, shouldReinviteDisconnectedPlayer player: GKPlayer) -> Bool { true }
}
