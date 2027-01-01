import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

// MARK: - 設定: a grid of topics; each opens its own page

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    @AppStorage(CustomColors.key) private var customColors = ""
    /// (the pages here are written again in the other language right away)
    @AppStorage(UILang.key) private var uiLangNow = 0
    @AppStorage(DevNotes.key) private var devMode = false
    @AppStorage("goal") private var goal = 3
    @AppStorage("sessionSize") private var sessionSize = 10
    @AppStorage("autoPlay") private var autoPlay = false
    @AppStorage("volume") private var volume = 0.8
    @AppStorage(InputCodes.onKey) private var imeOn = false
    @AppStorage("wordGap") private var wordGap = true
    @AppStorage(SenseCopy.tplKey) private var copyTpl = SenseCopy.presets[0].tpl
    @AppStorage(SenseCopy.exKey) private var copyEx = SenseCopy.presets[0].ex
    @AppStorage(SenseCopy.sepKey) private var copySep = SenseCopy.presets[0].sep
    @AppStorage(SenseCopy.zhTplKey) private var zhCopyTpl = SenseCopy.zhPresets[0].tpl
    @AppStorage(SenseCopy.zhExKey) private var zhCopyEx = SenseCopy.zhPresets[0].ex
    @AppStorage(SenseCopy.zhSepKey) private var zhCopySep = SenseCopy.zhPresets[0].sep

    private struct Topic: Identifiable {
        let id: Int
        let title: String
        let icon: String
        let summary: String
    }

    private var topics: [Topic] {
        let themeName = (AppTheme(rawValue: theme) ?? .night).name
        let tones = toneSys == 0 ? trs("聲調顏色關") : (store.lang != 0 ? trs("聲調顏色開") : (toneSys == 7 ? trs("七聲") : trs("五聲")))
        let lang: String = store.isEn
            ? trs("英語") + "・" + trs(Lang.romNames[min(max(store.zhRom, 0), 3)]) + "・" + trs(Lang.listNames[min(max(store.zhList, 0), 2)])
            : store.isSv
            ? trs("瑞典語") + "・" + trs(Lang.romNames[min(max(store.zhRom, 0), 1)])
            : store.isJa
            ? trs("日語") + "・" + trs(Lang.romNames[min(max(store.zhRom, 0), 1)])
            : store.isYue
            ? trs("粵語") + "・" + trs(Lang.romNames[min(max(store.zhRom, 0), 1)])
            : store.isHak
            ? trs("客語") + "・" + trs(Lang.romNames[min(max(store.zhRom, 0), 1)]) + "・" + trs(Lang.hakAccents[min(max(store.hakAccent, 0), Lang.hakAccents.count - 1)])
            : store.isZh
            ? trs("華語") + "・" + trs(Lang.romNames[min(max(store.zhRom, 0), 1)]) + "・" + trs(Lang.zhPlaceNames[min(max(store.zhPlace, 0), Lang.zhPlaceNames.count - 1)]) + "・" + Lang.listNames[min(max(store.zhList, 0), 1)]
            : trs("台語") + "・" + trs(ROM_NAMES[TwRom.lat(rom)]) + "・" + (place >= 0 && place < PLACE_NAMES.count ? trs(String(PLACE_NAMES[place].prefix(2))) : trs("通行"))
        let _ = copyTpl + copyEx + zhCopyTpl + zhCopyEx + "\(copySep)\(zhCopySep)"   // redraw when a layout changes
        let copyStyle = SenseCopy.styleName(zh: store.isZh)
        return [
            Topic(id: 0, title: tr("顏色與外觀"), icon: "paintpalette", summary: tr("\(themeName)・\(tones)")),
            Topic(id: 1, title: tr("語言與讀音"), icon: "character.bubble", summary: lang),
            Topic(id: 2, title: tr("卡片與練習"), icon: "rectangle.stack", summary: tr("答對 \(goal) 次・每次 \(sessionSize) 個")),
            Topic(id: 3, title: tr("詞典"), icon: "character.book.closed", summary: tr("複製：\(copyStyle)・拆碼\(imeOn ? trs("開") : trs("關"))")),
            Topic(id: 4, title: tr("聲音"), icon: "speaker.wave.2", summary: tr("自動播放\(autoPlay ? trs("開") : trs("關"))・音量 \(Int((volume * 100).rounded()))%")),
            Topic(id: 5, title: tr("備份與同步"), icon: "arrow.triangle.2.circlepath", summary: store.backupFolderName ?? trs("未設定")),
            Topic(id: 8, title: tr("詞典資料"), icon: "arrow.down.circle", summary: tr("安裝、移除詞典")),
            Topic(id: 6, title: tr("匯出與匯入"), icon: "square.and.arrow.up", summary: tr("CSV・備份檔・Anki・Safari 查詞")),
            Topic(id: 7, title: tr("說明與資料來源"), icon: "info.circle", summary: tr("用法・授權")),
            Topic(id: 9, title: tr("開發者模式"), icon: "hammer", summary: devMode ? trs("開") : trs("關")),
        ]
    }

    var body: some View {
        let _ = uiLangNow
        let _ = customColors
        ScrollView {
            // (the page's title is written here, with the ?'s switch beside it)
            SettingsTitle().padding(.horizontal, 20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(topics) { t in
                    NavigationLink { page(t.id).environmentObject(store) } label: { tile(t) }.tip(t.title)
                        .modifier(SettingsTileGlass(tint: tint(t.id)))
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        // (for the way back from a topic; not shown in the bar, it's on the page)
        .navigationTitle(tr("設定"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
    }

    @ViewBuilder private func page(_ id: Int) -> some View {
        switch id {
        case 0: LookSettings()
        case 1: LanguageSettings()
        case 2: PracticeSettings()
        case 3: DictionarySettings()
        case 4: SoundSettings()
        case 5: BackupSettings()
        case 6: ExportSettings()
        case 8: DictDataSettings()
        case 9: DevSettings()
        default: AboutSettings()
        }
    }

    /// with tone colours on, each topic is one of the tone colours (a little surprise)
    private func tint(_ id: Int) -> Color? {
        guard toneSys != 0 else { return nil }
        // (詞典資料 yellow, 匯出與匯入 pink, 用法及資料來源 grey, 開發者模式 a darker grey; the others the tone colours in turn)
        switch id {
        case 8: return Color(hex: 0xffe066)
        case 6: return Color(hex: 0xff8cc6)
        case 7: return Color(hex: 0xa3a3a8)
        case 9: return Color(hex: 0x6e6e73)
        default: break
        }
        return ToneColors.color([1, 2, 3, 4, 5, 6, 7, 8][id % 8], 7)
    }

    /// a topic: its icon shining in a little circle, the name, what it's set to (Liquid Glass; with tone colours
    /// on, the glass and the icon in the topic's colour)
    private func tile(_ t: Topic) -> some View {
        let c = tint(t.id)
        let ink = c ?? T.btnInk
        return VStack(alignment: .leading, spacing: 8) {
            Image(systemName: t.icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(ink.opacity(0.18)))
                .overlay(Circle().stroke(ink.opacity(0.45), lineWidth: 1))
                .shadow(color: ink.opacity(0.55), radius: 8)
            Text(t.title).ffFont(.headline).foregroundStyle(c ?? T.glyph)
                .buttonName(0.7, center: false)
            Text(t.summary).ffFont(.caption).foregroundStyle(T.muted)
                .lineLimit(UILang.english ? 3 : 2).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .padding(6)
        .contentShape(Rectangle())
    }
}

/// 設定's topics: Liquid Glass, tinted with the topic's colour when tone colours are on
private struct SettingsTileGlass: ViewModifier {
    let tint: Color?
    func body(content: Content) -> some View {
        if let tint {
            content.prominentButton(tint.opacity(0.32)).buttonBorderShape(.roundedRectangle(radius: 22))
        } else {
            content.softButton().buttonBorderShape(.roundedRectangle(radius: 22))
        }
    }
}

/// every topic page looks the same: a Form on the app's background
struct SettingsPage<Content: View>: View {
    let title: String
    /// a row kept on the screen when `trigger` changes (文字大小: the page is laid out again at the new size, and
    /// the list would otherwise go back to its top)
    var keep: String? = nil
    var trigger: Int = 0
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollViewReader { proxy in
            Form { content() }
                .scrollContentBackground(.hidden)
                .appBackground()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .onChange(of: trigger) {
                    guard let keep else { return }
                    // (once the new size is laid out, and again when the rows have settled)
                    for delay in [0.05, 0.3] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            var t = Transaction(); t.disablesAnimations = true
                            withTransaction(t) { proxy.scrollTo(keep, anchor: .center) }
                        }
                    }
                }
        }
    }
}

// MARK: 顏色與外觀

private struct LookSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    @State private var iconNow = UIApplication.shared.alternateIconName
    /// the home screen icons: the usual dark one (nil), the light one, and one for each theme: the icon's name, its
    /// name here, the small picture shown
    private static let icons: [(String?, String, String)] = [
        (nil, "方方之夜", "IconPreviewNight"), ("AppIconLight", "亮", "IconPreviewLight"),
        ("AppIconWitch", "女巫小屋", "IconPreviewWitch"), ("AppIconSpace", "星空", "IconPreviewSpace"),
        ("AppIconGoblin", "苔蘚小窩", "IconPreviewGoblin"), ("AppIconWinter", "雪夜", "IconPreviewWinter"),
        ("AppIconSakura", "夜櫻", "IconPreviewSakura"), ("AppIconMomiji", "紅葉狩", "IconPreviewMomiji"),
    ]
    /// the home screen icon changed (iOS says so itself)
    private func setIcon(_ name: String?) {
        guard UIApplication.shared.supportsAlternateIcons, name != iconNow else { return }
        Task { @MainActor in
            do { try await UIApplication.shared.setAlternateIconName(name); iconNow = name } catch {}
        }
    }
    /// 背景照片: one from the photo album behind everything, and how much of it shows
    @State private var photoItem: PhotosPickerItem?
    @AppStorage(BgPhoto.amountKey) private var photoAmount = 0.5
    @AppStorage(BgPhoto.versionKey) private var photoVersion = 0
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @AppStorage(ToneColors.glowKey) private var toneGlow = ToneColors.glowStandard
    @AppStorage(ToneColors.versionKey) private var colorVersion = 0
    private let glassOn = false   // the Liquid Glass look was taken out
    @AppStorage(SwellTest.key) private var swellOn = SwellTest.standard
    @AppStorage(TextSize.key) private var textSize = TextSize.standard
    /// 文字大小 while the slider is held (applied when it's let go)
    @State private var textSizeDraft: Double?
    @AppStorage(ThemeMotion.key) private var themeMotion = true
    @AppStorage(ThemeMotion.saverKey) private var motionSaver = false
    @AppStorage(HoverGlow.key) private var hoverGlow = false
    @AppStorage(CustomColors.key) private var customColors = ""
    @AppStorage(DictFont.key) private var dictFont = 0
    @AppStorage(AppTheme.scrollModeKey) private var scrollMode = 0
    @State private var fontReady = true

    var body: some View {
        SettingsPage(title: tr("顏色與外觀"), keep: "textSize", trigger: textSize) {
            // 字體: the app's 漢字 and kana in the system font or a handwriting font
            Section {
                Picker(tr("字體"), selection: $dictFont) {
                    ForEach(Array(DictFont.names.enumerated()), id: \.offset) { i, n in Text(trs(n)).tag(i) }
                }.tip("字體")
                // a preview in the font chosen
                Text(tr("方方詞卡・漢字 かな Abc"))
                    .font(DictFont.font(22) ?? .system(size: 22))
                    .id("\(dictFont)\(fontReady)")
            } header: {
                Text(tr("字體"))
            }
            .onChange(of: dictFont) {
                // (Apple's 楷體 is downloaded the first time; the others are in the app)
                if dictFont == 1 { fontReady = false; Kaiti.prepare { _ in fontReady = true } }
            }
            Section {
                Picker(tr("主題"), selection: $theme) {
                    ForEach(AppTheme.allCases, id: \.self) { Text($0.name).tag($0.rawValue) }
                }.tip("主題")
                .pickerStyle(.menu)
                .onChange(of: theme) { _, t in
                    // (卷軸 the first time: its writing in 文楷, if the font hasn't been chosen; 字體 above changes it)
                    if t == AppTheme.scroll.rawValue, dictFont == 0, !UserDefaults.standard.bool(forKey: "scrollFontSet") {
                        UserDefaults.standard.set(true, forKey: "scrollFontSet")
                        dictFont = 2
                    }
                }
                // 卷軸: 亮 (paper) or 暗 (ink stone)
                if theme == AppTheme.scroll.rawValue {
                    Picker(tr("卷軸的顏色"), selection: $scrollMode) {
                        Text(tr("亮")).tag(0)
                        Text(tr("暗")).tag(1)
                    }.tip("卷軸的顏色")
                    .fitSegments()
                }
                Toggle(tr("主題動畫"), isOn: $themeMotion).tip("主題動畫")
                Toggle(tr("省電動畫"), isOn: $motionSaver).tip("省電動畫").disabled(!themeMotion)
                // (with a trackpad or mouse: what can be pressed swells a little and lights up under the pointer)
                Toggle(tr("指標光暈"), isOn: $hoverGlow).tip("指標光暈")
                // every button colour and colour-coded box, each shown as it looks
                NavigationLink { ButtonColorsPage().environmentObject(store) } label: {
                    HStack {
                        Text(tr("按鈕與標籤顏色"))
                        Spacer()
                        let _ = customColors
                        HStack(spacing: 3) {
                            ForEach([T.twEdge, T.zhEdge, T.greenEdge, T.rustEdge, T.oliveEdge, T.ownEdge], id: \.self) { c in
                                Circle().fill(c).frame(width: 7, height: 7)
                            }
                        }
                    }
                }.tip("按鈕與標籤顏色")
            }
            // App 圖示: the icons themselves to pick from
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Self.icons, id: \.2) { icon in
                            let on = icon.0 == iconNow
                            Button { setIcon(icon.0) } label: {
                                VStack(spacing: 6) {
                                    Image(icon.2).resizable().interpolation(.high)
                                        .frame(width: 62, height: 62)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(on ? T.btnEdge : .clear, lineWidth: 3).padding(-4))
                                        .shadow(color: on ? T.btnEdge.opacity(0.6) : .clear, radius: 8)
                                    Text(trs(icon.1)).ffFont(.caption2, on ? .semibold : .regular)
                                        .foregroundStyle(on ? T.glyph : T.muted).buttonName()
                                }
                                .frame(width: 74)
                            }.tip("App 圖示")
                            .buttonStyle(.fangPlain)
                            .accessibilityLabel(trs(icon.1))
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 8).padding(.horizontal, 4)
                }
            } header: {
                Text(tr("App 圖示"))
            }
            // 背景照片
            Section {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(BgPhoto.exists ? tr("更換照片") : tr("選擇照片"), systemImage: "photo")
                }.tip("更換照片")
                if BgPhoto.exists {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("照片透明度：\(Int((photoAmount * 100).rounded()))%"))
                        Slider(value: $photoAmount, in: 0.05...1, step: 0.05)
                    }
                    Button(tr("移除照片"), role: .destructive) { BgPhoto.remove(); photoVersion += 1 }.tip("移除照片")
                }
            } header: {
                Text(tr("背景照片"))
            }
            .onChange(of: photoItem) {
                guard let item = photoItem else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), BgPhoto.save(data) {
                        await MainActor.run { photoVersion += 1; photoItem = nil }
                    }
                }
            }
            // 日語: no tones; kanji, hiragana, katakana, particles and endings each in a colour (英語: no colours)
            if store.isEn {
            } else if store.isSv {
                Section {
                    Toggle(tr("詞素顏色"), isOn: Binding(get: { toneSys != 0 }, set: { toneSys = $0 ? (toneSys == 0 ? 7 : toneSys) : 0 })).tip("詞素顏色")
                    if toneSys != 0 { Toggle(tr("顏色光暈"), isOn: $toneGlow).tip("顏色光暈") }
                    NavigationLink { ToneColorPicker(set: 5).environmentObject(store) } label: {
                        HStack {
                            Text(tr("瑞典語顏色"))
                            Spacer()
                            HStack(spacing: 3) {
                                ForEach(0..<SvColors.keys.count, id: \.self) { i in Circle().fill(SvColors.color(i)).frame(width: 7, height: 7) }
                            }
                        }
                    }.tip("瑞典語顏色")
                } header: {
                    Text(tr("詞素顏色"))
                }
            } else if store.isJa {
                Section {
                    Toggle(tr("文字顏色"), isOn: Binding(get: { toneSys != 0 }, set: { toneSys = $0 ? (toneSys == 0 ? 7 : toneSys) : 0 })).tip("文字顏色")
                    if toneSys != 0 { Toggle(tr("顏色光暈"), isOn: $toneGlow).tip("顏色光暈") }
                    NavigationLink { ToneColorPicker(set: 4).environmentObject(store) } label: {
                        HStack {
                            Text(tr("日語顏色"))
                            Spacer()
                            HStack(spacing: 3) {
                                ForEach(0..<JaColors.keys.count, id: \.self) { i in Circle().fill(JaColors.color(i)).frame(width: 7, height: 7) }
                            }
                        }
                    }.tip("日語顏色")
                } header: {
                    Text(tr("文字顏色"))
                }
            } else {
            Section {
                if store.lang == 0 {
                    Picker(tr("聲調顏色"), selection: $toneSys) {
                        Text(tr("關")).tag(0)
                        Text(tr("七聲")).tag(7)
                        Text(tr("五聲")).tag(5)
                    }.tip("聲調顏色")
                    .fitSegments()
                } else {
                    // (七聲 / 五聲 are 台語's: the other languages only turn the colours on and off; 客語 on is 七聲's,
                    // its 入聲 in colours of their own)
                    Toggle(tr("聲調顏色"), isOn: Binding(get: { toneSys != 0 }, set: { toneSys = $0 ? 7 : 0 })).tip("聲調顏色")
                }
                if toneSys != 0 {
                    Toggle(tr("聲調光暈"), isOn: $toneGlow).tip("聲調光暈")
                    if store.lang == 0 { Toggle(tr("調號標變調"), isOn: $toneMarks).tip("調號標變調") }
                }
                NavigationLink { ToneColorPicker().environmentObject(store) } label: {
                    HStack {
                        Text(tr("選聲調顏色"))
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach(ToneColors.twTones, id: \.self) { t in
                                Circle().fill(Color(hex: ToneColors.hex(zh: false, t))).frame(width: 7, height: 7)
                            }
                        }
                    }
                }.tip("選聲調顏色")
            } header: {
                Text(tr("聲調顏色"))
            }
            }
            if TextSize.onThisDevice {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "textformat.size.smaller").foregroundStyle(T.muted)
                        // (the size changes when you let go of the slider, not at every step while it moves)
                        Slider(value: Binding(get: { textSizeDraft ?? Double(TextSize.clamp(textSize)) },
                                              set: { textSizeDraft = $0 }),
                               in: 0...Double(TextSize.levels.count - 1), step: 1,
                               onEditingChanged: { editing in
                                   if !editing, let d = textSizeDraft {
                                       textSize = TextSize.clamp(Int(d.rounded()))
                                       textSizeDraft = nil
                                   }
                               })
                        Image(systemName: "textformat.size.larger").foregroundStyle(T.muted)
                        Text(TextSize.names[TextSize.clamp(textSizeDraft.map { Int($0.rounded()) } ?? textSize)]).foregroundStyle(T.muted).monospacedDigit()
                    }
                    // (a sample that grows while the slider moves; the whole app follows when it's let go)
                    let lv = TextSize.clamp(textSizeDraft.map { Int($0.rounded()) } ?? textSize)
                    let pct = (Double(TextSize.names[lv].dropLast()) ?? 100) / 100
                    HStack(spacing: 14) {
                        Text("字")
                            .font(.system(size: 22 * pct, weight: .semibold))
                            .foregroundStyle(T.glyph)
                            .frame(width: 96, height: 96)
                            .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.fnEdge, lineWidth: 1))
                            .animation(.snappy, value: lv)
                        Text(tr("放開後套用")).ffFont(.footnote).foregroundStyle(T.muted)
                    }
                } header: {
                    Text(tr("文字大小"))
                }
                .id("textSize")
            }
            Section {
                Toggle(tr("放大指到的字"), isOn: $swellOn).tip("放大指到的字")
            } header: {
                Text(tr("詞放大"))
            }
        }
    }
}

// MARK: 語言與讀音

private struct LanguageSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1

    @AppStorage(UILang.key) private var uiLang = 0
    // each of 華語 and 粵語 has its own spelling (the one shown now is also store.zhRom, so the pages redraw)
    @AppStorage("zhRom") private var zhRomSaved = 0
    @AppStorage(Lang.yueRomKey) private var yueRomSaved = 0
    @AppStorage(Lang.hakRomKey) private var hakRomSaved = 0
    @AppStorage(Lang.jaRomKey) private var jaRomSaved = 1
    @AppStorage(Lang.svRomKey) private var svRomSaved = 0
    @AppStorage(SvGuess.key) private var svGuess = true
    @AppStorage(SvGuess.showKey) private var svMeanings = 0
    @AppStorage(Lang.enRomKey) private var enRomSaved = 0
    @AppStorage(Lang.enShowEnKey) private var enShowEn = true
    @AppStorage(Lang.enShowZhKey) private var enShowZh = true
    @AppStorage(Lang.enShowSvKey) private var enShowSv = false
    @AppStorage(Simp.key) private var simplified = false
    @AppStorage(HongimTone1.key) private var hongimTone1 = true
    @AppStorage(HongimTone1.spaceKey) private var hongimTone1Space = false
    @AppStorage(HongimTone1.allKey) private var hongimAll = false
    @AppStorage(HongimTone1.lightKeepKey) private var hongimLightKeep = true
    @AppStorage(HongimLine.showKey) private var showHongim = true

    var body: some View {
        SettingsPage(title: tr("語言與讀音")) {
            Section {
                Picker(tr("語言"), selection: Binding(get: { store.lang }, set: { store.setLanguage($0) })) {
                    // (short: six don't fit side by side; English: TW ZH YUE HAK JA SV)
                    ForEach(0..<Lang.count, id: \.self) { i in
                        Text(UILang.english ? ["TW", "ZH", "YUE", "HAK", "JA", "SV", "EN"][i] : UILang.zh(["台", "華", "粵", "客", "日", "瑞", "英"][i])).tag(i)
                    }
                }.tip("語言")
                .fitSegments()
            } header: {
                Text(tr("要學的語言"))
            } footer: {
                Text(trs(Lang.names[min(max(store.lang, 0), Lang.count - 1)]))
            }
            // the app's own language (buttons, menus, explanations); the dictionaries stay as they are
            Section {
                Picker(tr("介面語言"), selection: $uiLang) {
                    Text(verbatim: "正體中文").tag(0)
                    Text(verbatim: "简体中文").tag(2)
                    Text(verbatim: "English").tag(1)
                }.tip("介面語言")
                .fitSegments()
            } header: {
                Text(tr("介面語言"))
            }
            Section(tr("台語")) {
                Picker(tr("拼寫"), selection: $rom) {
                    ForEach(0..<ROM_NAMES.count, id: \.self) { Text(trs(ROM_NAMES[$0])).tag($0) }
                }.tip("拼寫")
                .fitSegments()
                Picker(tr("腔口"), selection: $place) {
                    Text(tr("通行")).tag(-1)
                    ForEach(Array(PLACE_NAMES.enumerated()), id: \.offset) { i, p in Text(trs(p)).tag(i) }
                }.tip("腔口")
                .onChange(of: place) { if place >= 0 { store.loadDict() } }
                // (the words' meanings shown first: 華語 or English)
                MainMeaningPicker(key: ZhMeaning.twKey)
                // 方音: its settings on a page of their own
                NavigationLink { HongimSettings().environmentObject(store) } label: {
                    HStack {
                        Text(tr("方音"))
                        Spacer()
                        Text(showHongim ? tr("顯示") : tr("不顯示")).foregroundStyle(T.muted)
                    }
                }.tip("方音")
            }
            Section {
                Picker(tr("字形"), selection: $simplified) {
                    Text(tr("正體字")).tag(false)
                    Text(tr("簡體字")).tag(true)
                }.tip("字形")
                .fitSegments()
                .onChange(of: simplified) { store.simplifiedChanged() }
            } header: {
                Text(tr("字形"))
            }
            Section(tr("華語")) {
                Picker(tr("拼寫"), selection: $zhRomSaved) {
                    Text(trs("拼音")).tag(0)
                    Text(trs("注音")).tag(1)
                }.tip("拼寫")
                .fitSegments()
                .onChange(of: zhRomSaved) { if store.lang == 1 { store.zhRom = zhRomSaved } }
                Picker(tr("讀音"), selection: $store.zhPlace) {
                    ForEach(0..<Lang.zhPlaceNames.count, id: \.self) { Text(trs(Lang.zhPlaceNames[$0])).tag($0) }
                }.tip("讀音")
                .fitSegments()
                if store.zhPlace == 2 {
                    HelpNote(ZhDict.sichuanFile.isEmpty
                         ? tr("還沒有四川話的讀音資料：在 Mac 上重新執行一次安裝（會從維基詞典整理），之前先把 kaikki.org 的中文檔案放在「下載」裡會比較快。現在顯示普通話的讀音。")
                         : tr("成都話的讀音（維基詞典），用四川話拼音，聲調標在母音上，照聲調的聲音：1 陰平 ā 高平（紅）、2 陽平 a̱ 低降（青綠）、3 上聲 à 高降（紫）、4 去聲 ǎ 低降升（藍）。搜尋的時候聲調可以打數字（ngai4）。讀音的來源：沒有框是維基詞典的；粉紅色的框是照每個字在其他詞裡的讀音推算的；黃色的框是照普通話和四川話一般的語音對應預測的（比較常錯）；橘色的框是沒辦法推的詞，顯示普通話的標準讀音。詞典也查得到四川話自己的詞（標「四川話」，從維基詞典的方言對照表），查華語的詞會列出四川話的講法。發音和聲調練習還是普通話的。"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                }
                Picker(tr("詞表"), selection: $store.zhList) {
                    ForEach(0..<Lang.listNames.count, id: \.self) { Text(trs(Lang.listNames[$0])).tag($0) }
                }.tip("詞表")
                .fitSegments()
                ZhMeaningPicker()
            }
            Section {
                Picker(tr("拼寫"), selection: $yueRomSaved) {
                    Text(trs("粵拼")).tag(0)
                    Text(trs("耶魯")).tag(1)
                }.tip("拼寫")
                .fitSegments()
                .onChange(of: yueRomSaved) { if store.lang == 2 { store.zhRom = yueRomSaved } }
            } header: {
                Text(tr("粵語"))
            }
            Section {
                Picker(tr("拼寫"), selection: $hakRomSaved) {
                    Text(trs("拼音")).tag(0)
                    Text(trs("注音")).tag(1)
                }.tip("拼寫")
                .fitSegments()
                .onChange(of: hakRomSaved) { if store.lang == 3 { store.zhRom = hakRomSaved } }
                Picker(tr("腔"), selection: $store.hakAccent) {
                    ForEach(0..<Lang.hakAccents.count, id: \.self) { Text(trs(Lang.hakAccents[$0])).tag($0) }
                }.tip("腔")
                MainMeaningPicker(key: ZhMeaning.hakKey)
            } header: {
                Text(tr("客語"))
            }
            Section {
                Picker(tr("拼寫"), selection: $jaRomSaved) {
                    Text(trs("假名")).tag(1)
                    Text(trs("羅馬字")).tag(0)
                }.tip("拼寫")
                .fitSegments()
                .onChange(of: jaRomSaved) { if store.lang == 4 { store.zhRom = jaRomSaved } }
            } header: {
                Text(tr("日語"))
            }
            Section {
                Picker(tr("詞下面"), selection: $svRomSaved) {
                    Text(trs("詞素")).tag(0)
                    Text(trs("不顯示")).tag(1)
                }.tip("詞下面")
                .fitSegments()
                .onChange(of: svRomSaved) { if store.lang == 5 { store.zhRom = svRomSaved } }
                // 瑞典語的意思: Chinese, English or both
                Picker(tr("意思"), selection: $svMeanings) {
                    Text(tr("中文和英文", en: "Both")).tag(0)
                    Text(tr("中文")).tag(1)
                    Text(tr("英文")).tag(2)
                }.tip("意思")
                .fitSegments()
                Toggle(tr("顯示推測的中文"), isOn: $svGuess).tip("顯示推測的中文")
            } header: {
                Text(tr("瑞典語"))
            }
            Section {
                Picker(tr("讀音"), selection: $enRomSaved) {
                    Text(trs("英式＋美式")).tag(0)
                    Text(trs("美式")).tag(1)
                    Text(trs("英式")).tag(2)
                    Text(trs("不顯示")).tag(3)
                }.tip("讀音")
                .fitSegments()
                .onChange(of: enRomSaved) { if store.lang == 6 { store.zhRom = enRomSaved } }
                // 英語的解釋: any of English, Chinese and Swedish (at least one)
                Toggle(tr("英文解釋"), isOn: $enShowEn).tip("英文解釋").disabled(enShowEn && !enShowZh && !enShowSv)
                Toggle(tr("中文解釋"), isOn: $enShowZh).tip("中文解釋").disabled(enShowZh && !enShowEn && !enShowSv)
                Toggle(tr("瑞典文"), isOn: $enShowSv).tip("瑞典文").disabled(enShowSv && !enShowEn && !enShowZh)
                if store.isEn {
                    Picker(tr("詞表"), selection: $store.zhList) {
                        ForEach(0..<Lang.listNames.count, id: \.self) { Text(trs(Lang.listNames[$0])).tag($0) }
                    }.tip("詞表")
                    .fitSegments()
                }
            } header: {
                Text(tr("英語"))
            }
            .onChange(of: enShowEn) { if store.isEn { store.simplifiedChanged() } }
            .onChange(of: enShowZh) { if store.isEn { store.simplifiedChanged() } }
            .onChange(of: enShowSv) { if store.isEn { store.simplifiedChanged() } }
        }
    }
}

// MARK: 卡片與練習

private struct PracticeSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("hideMeaning") private var hideMeaning = false
    @AppStorage(CardLook.hideReadingKey) private var hideReading = false
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(HandInk.rainbowKey) private var rainbow = false
    @AppStorage(HandInk.colorKey) private var inkColor = 0
    @AppStorage(Kaiti.styleKey) private var handFont = 0
    @AppStorage("goal") private var goal = 3
    @AppStorage("sessionSize") private var sessionSize = 10
    @AppStorage(WordWrite.key) private var practiceWrite = true
    @State private var confirmReset = false

    var body: some View {
        SettingsPage(title: tr("卡片與練習")) {
            Section {
                Toggle(tr("隱藏意思"), isOn: $hideMeaning).tip("隱藏意思")
                Toggle(tr("隱藏讀音"), isOn: $hideReading).tip("隱藏讀音")
                Stepper(tr("學會門檻：\(goal) 次"), value: $goal, in: 1...6).tip("學會門檻：{0} 次")
                Stepper(tr("每次題數：\(sessionSize)"), value: $sessionSize, in: 5...40, step: 5).tip("每次題數：{0}")
                Toggle(tr("寫字題"), isOn: $practiceWrite).tip("寫字題")
            }
            Section {
                PenSettings()
                NavigationLink { InkColorPicker() } label: {
                    HStack {
                        Text(tr("筆的顏色"))
                        Spacer()
                        Text(rainbow ? trs("彩虹") : (inkColor == 0 ? trs("墨色") : trs("自選"))).foregroundStyle(T.muted)
                        InkSwatch(size: 18)
                    }
                }.tip("筆的顏色")
                Picker(tr("字體"), selection: $handFont) {
                    ForEach(Kaiti.styles.indices, id: \.self) { Text(trs(Kaiti.styles[$0].name)).tag($0) }
                }.tip("字體")
            } header: {
                Text(tr("手寫練習"))
            }
            Section {
                Button(tr("全部重來"), role: .destructive) { confirmReset = true }.tip("全部重來")
            }
            CoopSettingsSection()
        }
        .confirmationDialog(tr("將清除所有認識與不熟的紀錄"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(tr("全部重來"), role: .destructive) { store.resetAll() }
        }
    }
}

// MARK: 詞典

private struct DictionarySettings: View {
    @AppStorage(EntryBoxLook.key) private var boxes = false
    @AppStorage("wordGap") private var wordGap = true
    @AppStorage(SenseCopy.tplKey) private var copyTpl = SenseCopy.presets[0].tpl
    @AppStorage(SenseCopy.exKey) private var copyEx = SenseCopy.presets[0].ex
    @AppStorage(SenseCopy.sepKey) private var copySep = SenseCopy.presets[0].sep
    @AppStorage(SenseCopy.zhTplKey) private var zhCopyTpl = SenseCopy.zhPresets[0].tpl
    @AppStorage(SenseCopy.zhExKey) private var zhCopyEx = SenseCopy.zhPresets[0].ex
    @AppStorage(SenseCopy.zhSepKey) private var zhCopySep = SenseCopy.zhPresets[0].sep
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(CourseMarks.key) private var courseMarks = true

    var body: some View {
        SettingsPage(title: tr("詞典")) {
            Section {
                Toggle(tr("雙欄顯示"), isOn: $boxes).tip("雙欄顯示")
                Toggle(tr("例句分詞間距"), isOn: $wordGap).tip("例句分詞間距")
                Toggle(tr("標出不熟的語法"), isOn: $courseMarks).tip("標出不熟的語法")
                let _ = copyTpl + copyEx + zhCopyTpl + zhCopyEx + "\(copySep)\(zhCopySep)"
                NavigationLink { SenseCopySettings(zh: false) } label: {
                    LabeledContent(trs("複製格式（台語）"), value: SenseCopy.styleName(zh: false))
                }.tip("複製格式（台語）")
                NavigationLink { SenseCopySettings(zh: true) } label: {
                    LabeledContent(trs("複製格式（華語）"), value: SenseCopy.styleName(zh: true))
                }.tip("複製格式（華語）")
            }
            SearchOrderSection()
            GeminiSettingsSection()
            InputCodesSettings()
        }
    }
}

/// 搜尋結果的順序: 標準, or 自己排 with up to three things in order (the first one counts first)
private struct SearchOrderSection: View {
    @AppStorage(SearchOrder.key) private var order = ""
    @AppStorage("searchOrderSaved") private var saved = "freq,exact"

    private var list: [String] { order.split(separator: ",").map(String.init).filter { !$0.isEmpty } }
    private func set(_ l: [String]) { order = l.joined(separator: ","); if !l.isEmpty { saved = order } }

    var body: some View {
        Section {
            Picker(tr("搜尋結果排序"), selection: Binding(get: { list.isEmpty ? 0 : 1 }, set: { set($0 == 0 ? [] : saved.split(separator: ",").map(String.init)) })) {
                Text(tr("標準")).tag(0)
                Text(tr("自己排")).tag(1)
            }.tip("搜尋結果排序")
            .fitSegments()
            if !list.isEmpty {
                ForEach(Array(list.enumerated()), id: \.element) { i, id in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").ffFont(.subheadline, .bold).monospacedDigit().foregroundStyle(T.btnInk)
                            .frame(width: 26, height: 26).background(Circle().fill(T.btn))
                        Text(trs(SearchOrder.all.first { $0.id == id }?.name ?? id))
                        Spacer()
                        if i > 0 {
                            Button { var l = list; l.swapAt(i, i - 1); set(l) } label: { Image(systemName: "arrow.up") }.tip("往上")
                                .buttonStyle(.borderless)
                                .accessibilityLabel(tr("往上"))
                        }
                        Button { var l = list; l.remove(at: i); set(l.isEmpty ? [] : l); if l.isEmpty { order = "" } } label: { Image(systemName: "minus.circle") }.tip("拿掉")
                            .buttonStyle(.borderless).foregroundStyle(T.muted)
                            .accessibilityLabel(tr("拿掉"))
                    }
                }
                if list.count < 3 {
                    Menu {
                        ForEach(SearchOrder.all.filter { a in !list.contains(a.id) }, id: \.id) { a in
                            Button(trs(a.name)) { set(list + [a.id]) }
                        }
                    } label: { Label(tr("加一個"), systemImage: "plus.circle") }.tip("加一個")
                }
            }
        } header: {
            Text(tr("搜尋結果排序"))
        }
    }
}

// MARK: 聲音

private struct SoundSettings: View {
    @AppStorage("autoPlay") private var autoPlay = false
    @AppStorage("autoPlayTimes") private var autoPlayTimes = 1
    @AppStorage("volume") private var volume = 0.8
    @AppStorage("audioBase") private var audioBase = Audio.defaultBase
    @State private var message: String?
    @ObservedObject private var radio = RadioPlayer.shared

    var body: some View {
        SettingsPage(title: tr("聲音")) {
            Section {
                Toggle(tr("自動播放"), isOn: $autoPlay).tip("自動播放")
                if autoPlay {
                    Stepper(tr("播放 \(autoPlayTimes) 次"), value: $autoPlayTimes, in: 1...5).tip("播放 {0} 次")
                }
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(T.muted)
                    Slider(value: $volume, in: 0...1, step: 0.05)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(T.muted)
                }
            } header: {
                Text(tr("詞的發音"))
            }
            // 電台 音量 (the same as in the 電台 page)
            Section {
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(T.muted)
                    Slider(value: $radio.volume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(T.muted)
                    Text("\(Int((radio.volume * 100).rounded()))%").monospacedDigit().foregroundStyle(T.muted).frame(minWidth: 44, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tr("電台音量"))
            } header: {
                Text(tr("電台"))
            }
            // 動態島的歌詞 (iPhone)
            if UIDevice.current.userInterfaceIdiom == .phone { LyricsIslandSettingsSection() }
            // 歌詞通知 (every device)
            LyricsNotifySettingsSection()
            Section {
                TextField(tr("音檔來源"), text: $audioBase)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .clearButton($audioBase)
                    .ffFont(.footnote)
                Button(tr("清除音檔快取")) { Player.shared.clearCache(); message = "已清除。" }.tip("清除音檔快取")
            } header: {
                Text(tr("台語音檔"))
            }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(tr("好")) { message = nil }
        }
    }
}

// MARK: 備份與同步

private struct BackupSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("syncDevices") private var syncDevices = true
    @State private var picking = false
    @State private var message: String?

    var body: some View {
        SettingsPage(title: tr("備份與同步")) {
            Section {
                if let name = store.backupFolderName {
                    LabeledContent(trs("資料夾"), value: name)
                    if let d = store.lastBackup {
                        LabeledContent(trs("上次備份"), value: d.formatted(date: .abbreviated, time: .shortened))
                    }
                    Toggle(tr("裝置同步"), isOn: $syncDevices).tip("裝置同步")
                    Button(tr("立即備份")) { store.syncSoon { message = $0 } }.tip("立即備份")
                    Button(tr("更換資料夾")) { picking = true }.tip("更換資料夾")
                    Button(tr("停止自動備份"), role: .destructive) { store.clearBackupFolder() }.tip("停止自動備份")
                } else {
                    Button(tr("選擇備份資料夾…")) { picking = true }.tip("選擇備份資料夾…")
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [UTType.folder]) { result in
            if case .success(let url) = result { message = store.setBackupFolder(url) }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(tr("好")) { message = nil }
        }
    }
}

// MARK: 匯出與匯入

private struct ExportSettings: View {
    @EnvironmentObject var store: Store
    @State private var shareItem: ShareItem?
    @State private var importing = false
    @State private var message: String?
    /// importing a backup: how far it is (nil = not importing)
    @State private var importProgress: Double?

    var body: some View {
        SettingsPage(title: tr("匯出與匯入")) {
            Section {
                Button(tr("不熟（CSV）")) { share(Data(store.csv(store.newlyUnknownCards).utf8), "方方-不熟.csv") }.tip("不熟（CSV）")
                Button(tr("熟悉（CSV）")) { share(Data(store.csv(store.familiarCards).utf8), "方方-熟悉.csv") }.tip("熟悉（CSV）")
                Button(tr("認識（CSV）")) { share(Data(store.csv(store.activeCards).utf8), "方方-認識.csv") }.tip("認識（CSV）")
            }
            // Safari 查詞: the words you know, to it (and how to turn it on)
            SafariLookupSection()
            Section {
                Button(tr("匯出到 Anki")) {
                    let r = UserDefaults.standard.integer(forKey: "rom"), pl = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
                    share(Data(store.ankiTSV(store.unknownCards + store.activeCards, rom: r, place: pl).utf8), "方方-Anki-\(Lang.names[store.lang]).txt")
                }.tip("匯出到 Anki")
            } header: {
                Text(tr("Anki"))
            }
            Section {
                Button(tr("匯出備份檔")) { share(store.backupData(), "方方詞卡備份.json") }.tip("匯出備份檔")
                Button(tr("匯入備份檔")) { importing = true }.tip("匯入備份檔")
            }
        }
        .sheet(item: $shareItem) { ShareSheet(url: $0.url) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: url) else { message = trs("無法讀取檔案"); return }
            importProgress = 0
            Task {
                let m = await store.importBackup(d) { v in importProgress = v }
                // let the potion fill up before it goes
                try? await Task.sleep(nanoseconds: 450_000_000)
                importProgress = nil
                message = m
            }
        }
        .overlay {
            if let v = importProgress {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 12) {
                        Text(tr("匯入備份中…")).ffFont(.headline).foregroundStyle(T.glyph)
                        PotionBar(value: v, height: 28, showMarks: false, label: trs("匯入進度"))
                        Text("\(Int((v * 100).rounded()))%").latFont(15).monospacedDigit().foregroundStyle(T.muted)
                        Text(tr("處理中，請勿關閉 App")).ffFont(.caption).foregroundStyle(T.muted)
                    }
                    .padding(22)
                    .frame(maxWidth: 360)
                    .background(RoundedRectangle(cornerRadius: 22).fill(T.fn))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(T.fnEdge, lineWidth: 1.5))
                    .padding(30)
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: importProgress == nil)
        .interactiveDismissDisabled(importProgress != nil)
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(tr("好")) { message = nil }
        }
    }

    private func share(_ data: Data, _ name: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            shareItem = ShareItem(url: url)
        } catch {
            message = trs("匯出失敗。")
        }
    }
}

// MARK: 用法及資料來源

/// what each part of the app can do (用法, Usage.swift), then where the data comes from: tiles in a grid, like the
/// add-on's settings page
private struct AboutSettings: View {
    /// the app's version, the same as in iOS's Settings: 1.97 (434)
    private static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                NavigationLink { CrashLogView() } label: {
                    HStack {
                        Label(tr("當機紀錄"), systemImage: "exclamationmark.triangle").ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                        Spacer()
                        if !CrashLog.shared.entries.isEmpty {
                            Text("\(CrashLog.shared.entries.count)").ffFont(.caption).foregroundStyle(T.muted)
                        }
                        Image(systemName: "chevron.right").ffFont(.caption).foregroundStyle(T.muted)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1.5))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
                }.tip("當機紀錄")
                .buttonStyle(.fangPlain)
                HStack {
                    Label(tr("版本"), systemImage: "number").ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                    Spacer()
                    Text(Self.version).latFont(15).monospacedDigit().foregroundStyle(T.muted).textSelection(.enabled)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1.5))
                UsageTiles()
                Text(tr("各語言的資料來源與授權")).ffFont(.footnote).foregroundStyle(T.muted)
                    .padding(.top, 6)
                InfoGrid(title: tr("資料來源・台語"), icon: "t.circle", tint: T.muted) {
                    credit(tr("詞條、讀音、釋義、例句、音檔"), "教育部《臺灣台語常用詞辭典》（CC BY-ND 3.0 臺灣）。釋義、例句原文照錄，音檔未經修改；讀音依規則轉成皓羅、方音、白話字。")
                    credit(tr("推算的內容"), "辭典沒寫的腔口讀音是依規則推算的，用紅色和「推測」標示。")
                    credit(tr("音節編碼"), "YuRen-tw《rime-taigi-tps》（經作者同意使用）")
                    if let c = TaigiSpeechInfo.credit { credit(tr("轉換的朗讀"), c) }
                    credit(tr("皓羅、自補詞條"), "Unoki99")
                    credit(tr("皓羅字型"), "DejaVu Sans")
                    credit(tr("手寫練習的字體"), "文楷：霞鶩文楷 TC（LXGW）；芫荽：Iansui（The Iansui Project Authors）；粉圓：jf open 粉圓（justfont）。都是 SIL Open Font License 1.1。楷體：Apple 的華文楷體。")
                    credit(tr("詞頻"), "教育部辭典例句、Rime《八股文》（LGPL-3.0）")
                    credit(tr("英文解釋"), "照每個解釋的華語翻譯：一部分是方方詞卡用 AI（Claude）翻譯的，其他用 CC-CEDICT（CC BY-SA 4.0）推測；沒有華語解釋的詞用維基詞典（Wiktionary，經 kaikki.org wiktextract 整理，CC BY-SA 4.0）。每個詞最下面寫著是哪一種。另外存，不改辭典的內容。")
                }
                InfoGrid(title: tr("資料來源・華語"), icon: "h.circle", tint: T.muted) {
                    credit(tr("詞條、注音、釋義、例句"), "中華文化總會《兩岸常用詞典》（CC BY-NC-ND），g0v 萌典整理。拼音依注音轉寫，例句讀音依詞推算。")
                    credit(tr("漢字卡的字義"), "教育部《重編國語辭典修訂本》（創用CC 姓名標示-禁止改作 3.0 臺灣），g0v 萌典整理。解釋和用例照錄，引用的古書省略。")
                    credit(tr("漢字等級"), "HSK 3.0 漢字表、TOCFL（TBCL）漢字表")
                    credit(tr("英文解釋"), "CC-CEDICT（CC BY-SA 4.0）；它沒有的常用詞由方方詞卡用 AI 寫（CC BY-SA 4.0）")
                    credit(tr("瑞典文解釋"), "翻譯自 CC-CEDICT 的英文解釋（AI 翻譯），以 CC BY-SA 4.0 授權")
                    credit(tr("詞表"), "HSK 3.0（ivankra/hsk30，MIT）、TOCFL 華語八千詞（ivankra/tocfl）")
                    credit(tr("部首組合"), "字的組成：cjkvi-ids（CHISE IDS，GPLv2）")
                    credit(tr("四川話讀音"), "維基詞典（Wiktionary，經 kaikki.org wiktextract 整理，CC BY-SA 4.0）：成都話的四川話拼音，漢字一樣、普通話讀音也一樣的詞。另外存，不改辭典的內容。")
                    credit(tr("發音"), "裝置內建的語音")
                }
                InfoGrid(title: tr("資料來源・練習"), icon: "figure.run", tint: T.muted) {
                    credit(tr("複習的間隔"), "照 SM-2 的方法自己寫的：Algorithm SM-2, (C) Copyright SuperMemo World, 1991. www.supermemo.com")
                }
                InfoGrid(title: tr("資料來源・粵語"), icon: "y.circle", tint: T.muted) {
                    credit(tr("詞條、粵拼、英文解釋"), "CC-Canto（Pleco，CC BY-SA 3.0）、CC-CEDICT（CC BY-SA 4.0）")
                    credit(tr("意思、例句、華語對照、錄音"), "維基詞典（Wiktionary，經 kaikki.org wiktextract 整理，CC BY-SA 4.0）；錄音來自 Wikimedia Commons")
                    credit(tr("讀音、詞頻"), "rime-cantonese（CC BY 4.0／ODbL）")
                    credit(tr("漢字卡的字義"), "開放詞典《開放粵語字典》（kfcd/yyzd，CC BY 3.0）")
                    credit(tr("發音"), "有錄音的詞用錄音，其他用裝置內建的語音")
                }
                InfoGrid(title: tr("資料來源・客語"), icon: "k.circle", tint: T.muted) {
                    credit(tr("詞條、六腔讀音、意思、例句"), "教育部《臺灣客語辭典》（創用CC 姓名標示-禁止改作 3.0 臺灣）。資料在自己的電腦上下載、整理，不另外散布。")
                    credit(tr("英文解釋"), "CC-CEDICT（CC BY-SA 4.0）：華語寫法相同的詞的英文解釋，客語的意思可能不完全一樣")
                    credit(tr("注音"), "照臺灣客家語拼音方案由拼音轉寫")
                }
                InfoGrid(title: tr("資料來源・電台與音樂"), icon: "radio", tint: T.muted) {
                    credit(tr("電台目錄"), "Radio Browser（radio-browser.info，公眾領域）。App 只在播放、搜尋時查詢電台的網址；廣播內容屬於各電台。")
                    credit(tr("歌詞"), "LRCLIB（lrclib.net）。App 只在聽歌時查詢並顯示歌詞，不收錄也不散布；歌詞的著作權屬於原作者。")
                    credit(tr("歌和試聽"), "Apple 的音樂目錄（iTunes Search API）：歌名、歌手、封面和 30 秒試聽。整首歌用裝置上的 Apple Music 播放（要自己的訂閱）。")
                    credit(tr("自己的歌詞"), "只存在自己的裝置上（LRC 格式）。")
                }
                InfoGrid(title: tr("資料來源・其他"), icon: "ellipsis.circle", tint: T.muted) {
                    credit(tr("輸入法拆碼"), "倉頡、五筆：Rime 碼表（LGPL-3.0）")
                }
                Text(tr("本 App 與教育部無關，不是官方產品。")).ffFont(.footnote).foregroundStyle(T.muted)
            }
            .padding()
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("說明與資料來源"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func credit(_ what: String, _ who: String) -> some View {
        InfoTile(title: what, text: trs(who), tint: T.muted)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: Safari 查詞

/// Safari 查詞: how to turn it on and use it (its own settings are in the card, under 設定)
private struct SafariLookupSection: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @State private var copiedKnown = 0
    var body: some View {
        Section {
            // the words you know, to Safari 查詞 (it marks the new ones in subtitles and shows 懂 %)
            Button {
                if let p = SafariKnownSync.payload(store) { openURL(p.url) }
            } label: {
                Label(tr("傳送認識的詞到 Safari"), systemImage: "arrow.up.forward.app")
            }.tip("傳送認識的詞到 Safari")
            // (when Safari 查詞 isn't allowed on example.com: copy, then 貼上 on its settings page)
            Button {
                if let p = SafariKnownSync.payload(store) { UIPasteboard.general.string = p.text; copiedKnown = p.known + p.unknown }
            } label: {
                Label(copiedKnown > 0 ? tr("已複製 \(copiedKnown) 個詞") : tr("複製認識的詞"),
                      systemImage: copiedKnown > 0 ? "checkmark" : "doc.on.doc")
            }.tip("已複製 {0} 個詞")
            HelpNote(tr("在 Safari 用 Apple Pencil 停在一個中文字上面（不要碰到螢幕），就會跳出那個詞的華語和台語解釋。沒有懸停功能的 iPad 可以用手指選取一個詞，觸控板的游標也可以。卡片右上角的「設定」可以選拼寫、腔口、聲調顏色和要顯示的語言。按「加入不熟」或「收藏」選好詞以後，按「傳到 App」就會打開方方詞卡把詞加進來。"))
                .ffFont(.footnote).foregroundStyle(T.muted)
            if SafariImport.waitingCount > 0 {
                Text(tr("\(SafariImport.waitingCount) 個詞待加入（請切換語言）"))
                    .ffFont(.footnote).foregroundStyle(T.oliveInk)
            }
        } header: {
            Text(tr("Safari 查詞"))
        } footer: {
HelpNote(tr("開啟：設定 → App → Safari → 延伸功能 → 方方詞卡 查詞，打開並允許「所有網站」。查詞的資料在安裝的時候放進延伸功能裡，所以重新執行安裝以後才會有新的詞。「傳送認識的詞到 Safari」會在 Safari 打開 example.com，詞放在網址的 # 後面，不會傳到網路上；之後影片字幕裡沒學過的詞會有底線，面板上會顯示你懂多少。學了新詞以後可以再傳一次。"))
        }
    }
}


/// 設定 → 語言與讀音, in a language's own part: its words' meanings shown first on the cards, in practice and in the
/// lists, in 華語 or English (opening a word shows both)
struct MainMeaningPicker: View {
    let key: String
    @AppStorage private var english: Bool
    init(key: String) {
        self.key = key
        _english = AppStorage(wrappedValue: false, key)
    }
    var body: some View {
        Picker(tr("解釋"), selection: $english) {
            Text(tr("華語")).tag(false)
            Text(tr("英文")).tag(true)
        }.tip("解釋")
    }
}

/// 華語: which two languages its meanings are shown in, and which comes first on the cards, in practice and in lists
struct ZhMeaningPicker: View {
    @EnvironmentObject var store: Store
    @AppStorage(ZhMeaning.pairKey) private var pair = 0
    @AppStorage(ZhMeaning.key) private var second = false
    var body: some View {
        Picker(tr("解釋"), selection: $pair) {
            ForEach([0, 1, 2], id: \.self) { p in Text(ZhMeaning.names(p).0 + "・" + ZhMeaning.names(p).1).tag(p) }
        }.tip("解釋語言")
        .onChange(of: pair) { second = false; store.objectWillChange.send() }
        Picker(tr("優先顯示"), selection: $second) {
            Text(ZhMeaning.names(pair).0).tag(false)
            Text(ZhMeaning.names(pair).1).tag(true)
        }.tip("優先顯示")
        .onChange(of: second) { store.objectWillChange.send() }
    }
}

/// 設定 → 語言與讀音 → 台語 → 方音: how 方音 is written, on a page of its own
private struct HongimSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage(HongimTone1.key) private var hongimTone1 = true
    @AppStorage(HongimTone1.spaceKey) private var hongimTone1Space = false
    @AppStorage(HongimTone1.allKey) private var hongimAll = false
    @AppStorage(HongimTone1.lightKeepKey) private var hongimLightKeep = true
    @AppStorage(HongimLine.showKey) private var showHongim = true

    var body: some View {
        SettingsPage(title: tr("方音")) {
            Section {
                // (the 方音 line under the romanization everywhere: off for those who don't read it)
                Toggle(tr("顯示方音"), isOn: $showHongim).tip("顯示方音")
            }
            Section {
                Toggle(tr("標示第一聲（ˉ）"), isOn: $hongimTone1).tip("標示第一聲（ˉ）")
                    .onChange(of: hongimTone1) { store.objectWillChange.send() }
                // (only when the mark is left out: a space in its place)
                Toggle(tr("第一聲留空格"), isOn: $hongimTone1Space).tip("第一聲留空格")
                    .disabled(hongimTone1)
                    .onChange(of: hongimTone1Space) { store.objectWillChange.send() }
                // (ㄉㄧㄠˋ ㄧˉ: never two spaces with the one above)
                Toggle(tr("音節間空一格"), isOn: $hongimAll).tip("音節間空一格")
                    .onChange(of: hongimAll) { store.objectWillChange.send() }
                // (˙ㄐㄧㆵ̇˙ㄍㄨㄚˋ or ˙ㄐㄧㆵ˙ㄍㄨㄚ)
                Toggle(tr("輕聲保留調號"), isOn: $hongimLightKeep).tip("輕聲保留調號")
                    .onChange(of: hongimLightKeep) { store.objectWillChange.send() }
            }
            .disabled(!showHongim)
        }
    }
}
