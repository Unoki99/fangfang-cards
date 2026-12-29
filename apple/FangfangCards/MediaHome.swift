import SwiftUI
import MediaPlayer

// 電台與音樂: the main page, in tiles. What is playing on top; then where music comes from, the lyrics, karaoke and
// its microphones; then the radio stations, each a tile. The longer lists (Apple Music's, the radio's settings) are a
// tap away.

struct MediaHome: View {
    @ObservedObject private var radio = RadioPlayer.shared
    @ObservedObject private var songs = SongPlayer.shared
    @ObservedObject private var yt = YtPlayer.shared
    @ObservedObject private var lyrics = LyricsBridge.shared
    @ObservedObject private var micHost = KaraokeMicHost.shared
    @State private var karaoke = false
    @State private var asMic = false
    @State private var micSheet = false
    @State private var finding = false
    @State private var adding = false

    private var order: [Int] {
        let l = Lang.current
        return [l] + (0..<Lang.count).filter { $0 != l }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                nowCard
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { mainTiles }
                stations
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(tr("電台與音樂"))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $karaoke) {
            KaraokeView()
                .environmentObject(Store.shared)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .fullScreenCover(isPresented: $asMic) {
            KaraokeMicView()
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .sheet(isPresented: $micSheet) {
            KaraokeMicSheet()
                .macSheetSize()
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
        }
        .sheet(isPresented: $finding) { NavigationStack { RadioSearchView() }.preferredColorScheme(AppTheme.scheme).tint(AppTint.accent) }
        .sheet(isPresented: $adding) { NavigationStack { RadioAddView() }.preferredColorScheme(AppTheme.scheme).tint(AppTint.accent) }
    }

    // MARK: what is playing

    @ViewBuilder private var nowCard: some View {
        if let s = radio.current, radio.state != .idle {
            card {
                HStack(spacing: 12) {
                    RadioIcon(url: s.favicon)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.name).ffFont(.headline).foregroundStyle(T.glyph).lineLimit(1)
                        Group {
                            switch radio.state {
                            case .connecting: Text(tr("連線中…"))
                            case .playing: Text(radio.nowPlaying ?? trs(Lang.names[s.lang]))
                            case .failed(let m): Text(m)
                            case .idle: EmptyView()
                            }
                        }
                        .ffFont(.subheadline).foregroundStyle(T.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if radio.state == .playing { SaveSongButton(size: 22) }
                    // what the station sends (to see whether it says the song)
                    NavigationLink { RadioMetaLog() } label: { Image(systemName: "info").frame(width: 30, height: 30) }.tip("電台資訊")
                        .softButton().buttonBorderShape(.circle)
                        .accessibilityLabel(tr("電台資訊"))
                    Button { radio.toggle(s) } label: {
                        Image(systemName: radio.isOn ? "stop.fill" : "play.fill").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
                    }.tip("停止播放")
                    .prominentButton()
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(radio.isOn ? tr("停止播放") : tr("播放"))
                }
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").foregroundStyle(T.muted)
                    Slider(value: $radio.volume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(T.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tr("電台音量"))
            }
        } else if let s = songs.song {
            card {
                HStack(spacing: 12) {
                    // (the song: tapped, the Apple Music page with the 歌單 and 找歌)
                    NavigationLink { MusicView().appBackground().navigationTitle("Apple Music").navigationBarTitleDisplayMode(.inline) } label: {
                        HStack(spacing: 12) {
                            SongArt(url: s.art, size: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.trackName).ffFont(.headline).foregroundStyle(T.glyph).lineLimit(1)
                                Text(s.artistName).ffFont(.subheadline).foregroundStyle(T.muted).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }.tip("Apple Music")
                    .buttonStyle(.fangPlain)
                    Button { songs.previous() } label: { Image(systemName: "backward.fill").frame(width: 36, height: 36) }.tip("上一首")
                        .softButton().buttonBorderShape(.circle)
                        .accessibilityLabel(tr("上一首"))
                    Button { songs.togglePause() } label: {
                        Image(systemName: songs.playing ? "pause.fill" : "play.fill").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
                    }.tip("暫停")
                    .prominentButton()
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(songs.playing ? tr("暫停") : tr("播放"))
                    Button { songs.next() } label: { Image(systemName: "forward.fill").frame(width: 36, height: 36) }.tip("下一首")
                        .softButton().buttonBorderShape(.circle)
                        .disabled(!songs.hasNext)
                        .accessibilityLabel(tr("下一首"))
                }
                SongProgress()
                SystemVolumeRow()
            }
        } else if yt.open, let n = yt.now, !n.title.isEmpty {
            card {
                HStack(spacing: 12) {
                    // (the video: tapped, the YouTube window big again)
                    Button { yt.show() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.rectangle.fill").font(.system(size: 26)).foregroundStyle(Color(hex: 0xff6b6b)).frame(width: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.title).ffFont(.headline).foregroundStyle(T.glyph).lineLimit(1)
                                if !n.artist.isEmpty { Text(n.artist).ffFont(.subheadline).foregroundStyle(T.muted).lineLimit(1) }
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }.tip("YouTube")
                    .buttonStyle(.fangPlain)
                    Button { yt.togglePause() } label: {
                        Image(systemName: yt.playing ? "pause.fill" : "play.fill").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
                    }.tip("暫停")
                    .prominentButton()
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(yt.playing ? tr("暫停") : tr("播放"))
                }
                SystemVolumeRow()
            }
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { c() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.fn))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.fnEdge, lineWidth: 2))
    }

    // MARK: the main tiles

    @ViewBuilder private var mainTiles: some View {
        Button { yt.show() } label: { MediaTile(icon: "play.rectangle.fill", title: "YouTube", tint: Color(hex: 0xff6b6b)) }.tip("YouTube")
            .mediaTile()
        NavigationLink { MusicView().appBackground().navigationTitle("Apple Music").navigationBarTitleDisplayMode(.inline) } label: {
            MediaTile(icon: "music.note", title: "Apple Music", tint: Color(hex: 0xff8cc6))
        }.tip("Apple Music")
        .mediaTile()
        Button { lyrics.pageOpen = true } label: {
            MediaTile(icon: "music.note.list", title: trs("歌詞"), sub: lyrics.song?.trackName, tint: T.btnInk)
        }.tip("歌詞")
        .mediaTile()
        Button { karaoke = true } label: { MediaTile(icon: "music.mic", title: trs("卡拉 OK"), tint: T.btnInk) }.tip("卡拉 OK")
            .mediaTile()
        // 麥克風: this device takes the others' voices (on / off), or is one of them
        Button { micSheet = true } label: {
            MediaTile(icon: micHost.on ? "music.mic.circle.fill" : "music.mic.circle", title: trs("收麥克風"),
                      sub: micHost.on ? tr("\(String(micHost.mics.count)) 支麥克風") + (micHost.upcoming.isEmpty ? "" : " · " + tr("\(micHost.upcoming.count) 首")) : nil, tint: micHost.on ? T.greenInk : T.btnInk)
        }.tip("收麥克風")
        .mediaTile(on: micHost.on)
        Button { asMic = true } label: { MediaTile(icon: "mic.fill", title: trs("當麥克風"), tint: T.btnInk) }.tip("當麥克風")
            .mediaTile()
        NavigationLink { SavedSongsView() } label: { MediaTile(icon: "bookmark", title: trs("我的歌"), tint: T.btnInk) }.tip("我的歌")
            .mediaTile()
        NavigationLink { RadioSettingsPage() } label: {
            MediaTile(icon: "moon.zzz", title: trs("定時"), sub: radio.sleepAt.map { tr("睡眠 \($0.formatted(date: .omitted, time: .shortened))") }, tint: T.btnInk)
        }.tip("定時")
        .mediaTile(on: radio.sleepAt != nil || radio.alarmOn)
    }

    // MARK: the radio stations

    private var stations: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(tr("電台")).ffFont(.title3, .bold).foregroundStyle(T.glyph)
                Spacer()
                Button { finding = true } label: { Image(systemName: "magnifyingglass").frame(width: 34, height: 34) }.tip("找電台")
                    .softButton().buttonBorderShape(.circle)
                    .accessibilityLabel(tr("找電台"))
                Menu {
                    Button { adding = true } label: { Label(tr("輸入網址"), systemImage: "link") }
                    Button { radio.restoreStarters() } label: { Label(tr("加回預設電台"), systemImage: "arrow.counterclockwise") }
                } label: { Image(systemName: "ellipsis").frame(width: 34, height: 34) }.tip("更多")
                .softButton().buttonBorderShape(.circle)
                .accessibilityLabel(tr("更多"))
            }
            let langs = order.filter { l in radio.stations.contains { $0.lang == l } }
            ForEach(langs, id: \.self) { l in
                VStack(alignment: .leading, spacing: 8) {
                    if langs.count > 1 { Text(trs(Lang.names[l])).ffFont(.subheadline, .semibold).foregroundStyle(T.muted) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                        ForEach(radio.stations.filter { $0.lang == l }) { s in stationTile(s) }
                    }
                }
            }
        }
    }

    private func stationTile(_ s: RadioStation) -> some View {
        let on = radio.current?.id == s.id && radio.isOn
        return Button { radio.toggle(s) } label: {
            VStack(spacing: 6) {
                ZStack {
                    RadioIcon(url: s.favicon)
                    if on && radio.state == .connecting { ProgressView() }
                }
                Text(s.name).ffFont(.caption, .semibold).foregroundStyle(on ? T.btnInk : T.glyph)
                    .lineLimit(2).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .top)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
        }.tip("#電台")
        .mediaTile(on: on)
        .contextMenu {
            Button(role: .destructive) { radio.remove(s) } label: { Label(tr("刪除"), systemImage: "trash") }
        }
        .accessibilityLabel(s.name)
    }
}

/// one tile: an icon over its name (and what it is doing, when there is something)
struct MediaTile: View {
    let icon: String
    let title: String
    var sub: String? = nil
    var tint: Color = T.btnInk
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 26, weight: .semibold)).foregroundStyle(tint).frame(height: 32)
            Text(title).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph).buttonName()
            if let sub { Text(sub).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, minHeight: 78)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// a tile's button: Liquid Glass, tinted when on
private struct MediaTileStyle: ViewModifier {
    var on = false
    func body(content: Content) -> some View {
        if on {
            content.prominentButton(T.greenInk.opacity(0.55)).buttonBorderShape(.roundedRectangle(radius: 20))
        } else {
            content.softButton().buttonBorderShape(.roundedRectangle(radius: 20))
        }
    }
}

extension View {
    func mediaTile(on: Bool = false) -> some View { modifier(MediaTileStyle(on: on)) }
}

/// the device's own volume, for Apple Music and YouTube: iOS gives neither a volume of its own (Apple Music plays in
/// the system's player; a page can't set a video's on iPhone and iPad). Not on a Mac, where iOS's slider does nothing
struct SystemVolumeRow: View {
    var body: some View {
        if !ProcessInfo.processInfo.isiOSAppOnMac {
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(T.muted)
                SystemVolumeSlider().frame(height: 32)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(T.muted)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tr("音量"))
        }
    }
}

private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return v
    }
    func updateUIView(_ v: MPVolumeView, context: Context) { v.tintColor = UIColor(T.btnEdge) }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MPVolumeView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: 32)
    }
}

/// 定時 and the radio's volume
struct RadioSettingsPage: View {
    @ObservedObject private var radio = RadioPlayer.shared
    var body: some View {
        Form {
            Section(tr("音量")) {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").foregroundStyle(T.muted)
                    Slider(value: $radio.volume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(T.muted)
                    Text("\(Int((radio.volume * 100).rounded()))%").monospacedDigit().foregroundStyle(T.muted).frame(minWidth: 44, alignment: .trailing)
                }
            }
            RadioTimersSection()
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle(tr("定時"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
