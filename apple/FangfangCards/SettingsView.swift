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
            Topic(id: 5, title: tr("備份與同步"), icon: "arrow.triangle.2.circlepath", summary: store.backupFolderName ?? trs("還沒設定")),
            Topic(id: 8, title: tr("詞典資料"), icon: "arrow.down.circle", summary: tr("安裝、移除詞典")),
            Topic(id: 6, title: tr("匯出與匯入"), icon: "square.and.arrow.up", summary: tr("CSV・備份檔・Anki・Safari 查詞")),
            Topic(id: 7, title: tr("用法及資料來源"), icon: "info.circle", summary: tr("每個部分能做什麼・資料、授權")),
        ]
    }

    var body: some View {
        let _ = uiLangNow
        let _ = customColors
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(topics) { t in
                    NavigationLink { page(t.id).environmentObject(store) } label: { tile(t) }
                        .buttonStyle(.fangPlain)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        .navigationTitle(tr("設定"))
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
        default: AboutSettings()
        }
    }

    /// with tone colours on, each topic is one of the tone colours (a little surprise)
    private func tint(_ id: Int) -> Color? {
        guard toneSys != 0 else { return nil }
        // (詞典資料 yellow, 匯出與匯入 pink, 用法及資料來源 grey; the others the tone colours in turn)
        switch id {
        case 8: return Color(hex: 0xffe066)
        case 6: return Color(hex: 0xff8cc6)
        case 7: return Color(hex: 0xa3a3a8)
        default: break
        }
        return ToneColors.color([1, 2, 3, 4, 5, 6, 7, 8][id % 8], 7)
    }

    private func tile(_ t: Topic) -> some View {
        let c = tint(t.id)
        return VStack(alignment: .leading, spacing: 8) {
            Image(systemName: t.icon)
                .ffFont(.title3, .semibold)
                .foregroundStyle(c ?? T.oliveInk)
            Text(t.title).ffFont(.headline).foregroundStyle(c ?? T.glyph)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(t.summary).ffFont(.caption).foregroundStyle(T.muted)
                .lineLimit(2).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(c.map { $0.opacity(0.16) } ?? T.fn.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(c.map { $0.opacity(0.7) } ?? T.fnEdge, lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 18))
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
                }
                // a preview in the font chosen
                Text(tr("方方詞卡・漢字 かな Abc"))
                    .font(DictFont.font(22) ?? .system(size: 22))
                    .id("\(dictFont)\(fontReady)")
            } header: {
                Text(tr("字體"))
            } footer: {
                Text(tr("整個 App 的漢字和假名用系統字體或手寫練習的字體；英文和拼音不變。楷體第一次要從 Apple 下載（要網路）。"))
            }
            .onChange(of: dictFont) {
                // (Apple's 楷體 is downloaded the first time; the others are in the app)
                if dictFont == 1 { fontReady = false; Kaiti.prepare { _ in fontReady = true } }
            }
            Section {
                Picker(tr("主題"), selection: $theme) {
                    ForEach(AppTheme.allCases, id: \.self) { Text($0.name).tag($0.rawValue) }
                }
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
                    }
                    .pickerStyle(.segmented)
                }
                Toggle(tr("主題動畫"), isOn: $themeMotion)
                Toggle(tr("省電動畫"), isOn: $motionSaver).disabled(!themeMotion)
                // (with a trackpad or mouse: what can be pressed swells a little and lights up under the pointer)
                Toggle(tr("按得到的地方會發亮"), isOn: $hoverGlow)
                // every button colour and colour-coded box, each shown as it looks
                NavigationLink { ButtonColorsPage().environmentObject(store) } label: {
                    HStack {
                        Text(tr("按鈕與標示的顏色"))
                        Spacer()
                        let _ = customColors
                        HStack(spacing: 3) {
                            ForEach([T.twEdge, T.zhEdge, T.greenEdge, T.rustEdge, T.oliveEdge, T.ownEdge], id: \.self) { c in
                                Circle().fill(c).frame(width: 7, height: 7)
                            }
                        }
                    }
                }
            } footer: {
                Text(tr("關掉的話，主題的背景（螢火蟲、星星、雪）和藥水條都不會動，比較省電。省電動畫：雪和花瓣少一半，一秒只畫 12 次（開低耗電模式的時候也會自動這樣）。被別的頁面蓋住的背景不會動。按得到的地方會發亮：用觸控板或滑鼠的時候，游標下按得到的東西會變大一點、亮起來。"))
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
                                        .foregroundStyle(on ? T.glyph : T.muted).lineLimit(1)
                                }
                                .frame(width: 74)
                            }
                            .buttonStyle(.fangPlain)
                            .accessibilityLabel(trs(icon.1))
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 8).padding(.horizontal, 4)
                }
            } header: {
                Text(tr("App 圖示"))
            } footer: {
                Text(tr("主畫面上的圖示。換的時候 iOS 會自己說一聲。"))
            }
            // 背景照片
            Section {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(BgPhoto.exists ? tr("換一張照片") : tr("選一張照片"), systemImage: "photo")
                }
                if BgPhoto.exists {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("照片顯示多少：\(Int((photoAmount * 100).rounded()))%"))
                        Slider(value: $photoAmount, in: 0.05...1, step: 0.05)
                    }
                    Button(tr("拿掉照片"), role: .destructive) { BgPhoto.remove(); photoVersion += 1 }
                }
            } header: {
                Text(tr("背景照片"))
            } footer: {
                Text(tr("相簿裡的一張照片當整個 App 的背景，蓋在主題上面。顯示得少一點，字比較好讀。"))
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
                    Toggle(tr("詞素顏色"), isOn: Binding(get: { toneSys != 0 }, set: { toneSys = $0 ? (toneSys == 0 ? 7 : toneSys) : 0 }))
                    if toneSys != 0 { Toggle(tr("顏色光暈"), isOn: $toneGlow) }
                    NavigationLink { ToneColorPicker(set: 5).environmentObject(store) } label: {
                        HStack {
                            Text(tr("選瑞典語的顏色"))
                            Spacer()
                            HStack(spacing: 3) {
                                ForEach(0..<SvColors.keys.count, id: \.self) { i in Circle().fill(SvColors.color(i)).frame(width: 7, height: 7) }
                            }
                        }
                    }
                } header: {
                    Text(tr("詞素顏色"))
                } footer: {
                    Text(tr("瑞典語：詞根黃（複合詞的第二個詞根橘）、前綴青、後綴粉紅、連接音灰、詞尾紫。"))
                }
            } else if store.isJa {
                Section {
                    Toggle(tr("文字顏色"), isOn: Binding(get: { toneSys != 0 }, set: { toneSys = $0 ? (toneSys == 0 ? 7 : toneSys) : 0 }))
                    if toneSys != 0 { Toggle(tr("顏色光暈"), isOn: $toneGlow) }
                    NavigationLink { ToneColorPicker(set: 4).environmentObject(store) } label: {
                        HStack {
                            Text(tr("選日語的顏色"))
                            Spacer()
                            HStack(spacing: 3) {
                                ForEach(0..<JaColors.keys.count, id: \.self) { i in Circle().fill(JaColors.color(i)).frame(width: 7, height: 7) }
                            }
                        }
                    }
                } header: {
                    Text(tr("文字顏色"))
                } footer: {
                    Text(tr("日語：漢字黃、平假名綠、片假名藍、助詞紅、語尾（助動詞）紫。"))
                }
            } else {
            Section {
                if store.lang == 0 {
                    Picker(tr("聲調顏色"), selection: $toneSys) {
                        Text(tr("關")).tag(0)
                        Text(tr("七聲")).tag(7)
                        Text(tr("五聲")).tag(5)
                    }
                    .pickerStyle(.segmented)
                } else {
                    // (七聲 / 五聲 are 台語's: the other languages only turn the colours on and off; 客語 on is 七聲's,
                    // its 入聲 in colours of their own)
                    Toggle(tr("聲調顏色"), isOn: Binding(get: { toneSys != 0 }, set: { toneSys = $0 ? 7 : 0 }))
                }
                if toneSys != 0 {
                    Toggle(tr("聲調光暈"), isOn: $toneGlow)
                    if store.lang == 0 { Toggle(tr("聲調符號照變調寫"), isOn: $toneMarks) }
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
                }
            } header: {
                Text(tr("聲調顏色"))
            } footer: {
                Text(tr("原本的顏色：華語一聲紅、二聲綠、三聲藍、四聲紫、輕聲灰。在「選聲調顏色」可以換台語和華語每個聲調的顏色。"))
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
                        Text(tr("拖的時候這裡先變大；放開以後整個 App 才跟著變。")).ffFont(.footnote).foregroundStyle(T.muted)
                    }
                } header: {
                    Text(tr("文字大小"))
                } footer: {
                    Text(tr("鍵盤：⌘+、⌘−、⌘0"))
                }
                .id("textSize")
            }
            Section {
                Toggle(tr("指到的字放大"), isOn: $swellOn)
            } header: {
                Text(tr("詞放大"))
            } footer: {
                Text(tr("按住或游標移到可以點的詞上面，詞會放大一點。關掉就不放大。"))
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
                        Text(UILang.english ? ["TW", "ZH", "YUE", "HAK", "JA", "SV", "EN"][i] : ["台", "華", "粵", "客", "日", "瑞", "英"][i]).tag(i)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(tr("要學的語言"))
            } footer: {
                Text(trs(Lang.names[min(max(store.lang, 0), Lang.count - 1)]))
            }
            // the app's own language (buttons, menus, explanations); the dictionaries stay as they are
            Section {
                Picker(tr("介面語言"), selection: $uiLang) {
                    Text(tr("中文")).tag(0)
                    Text("English").tag(1)
                }
                .pickerStyle(.segmented)
            } header: {
                Text(tr("介面語言"))
            } footer: {
                Text(tr("按鈕、選單和說明的語言。詞典的內容（意思、例句）不會變。"))
            }
            Section(tr("台語")) {
                Picker(tr("拼寫"), selection: $rom) {
                    ForEach(0..<ROM_NAMES.count, id: \.self) { Text(trs(ROM_NAMES[$0])).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(tr("腔口"), selection: $place) {
                    Text(tr("通行")).tag(-1)
                    ForEach(Array(PLACE_NAMES.enumerated()), id: \.offset) { i, p in Text(trs(p)).tag(i) }
                }
                .onChange(of: place) { if place >= 0 { store.loadDict() } }
                Toggle(tr("方音標第一聲（ˉ）"), isOn: $hongimTone1)
                    .onChange(of: hongimTone1) { store.objectWillChange.send() }
                // (only when the mark is left out: a space in its place)
                Toggle(tr("第一聲的地方空一格"), isOn: $hongimTone1Space)
                    .disabled(hongimTone1)
                    .onChange(of: hongimTone1Space) { store.objectWillChange.send() }
                // (the 方音 line under the romanization everywhere: off for those who don't read it)
                Toggle(tr("顯示方音"), isOn: $showHongim)
                // (ㄉㄧㄠˋ ㄧˉ: never two spaces with the one above)
                Toggle(tr("方音每個音節中間空一格"), isOn: $hongimAll)
                    .onChange(of: hongimAll) { store.objectWillChange.send() }
                // (˙ㄐㄧㆵ̇˙ㄍㄨㄚˋ or ˙ㄐㄧㆵ˙ㄍㄨㄚ)
                Toggle(tr("方音輕聲保留原本的調號"), isOn: $hongimLightKeep)
                    .onChange(of: hongimLightKeep) { store.objectWillChange.send() }
            }
            Section {
                Picker(tr("字形"), selection: $simplified) {
                    Text(tr("正體字")).tag(false)
                    Text(tr("簡體字")).tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: simplified) { store.simplifiedChanged() }
            } header: {
                Text(tr("字形"))
            } footer: {
                Text(tr("華語和粵語的卡片、詞典和例句用哪一種字寫。台語一直用正體字；手寫練習也是正體字。"))
            }
            Section(tr("華語")) {
                Picker(tr("拼寫"), selection: $zhRomSaved) {
                    Text(trs("拼音")).tag(0)
                    Text(trs("注音")).tag(1)
                }
                .pickerStyle(.segmented)
                .onChange(of: zhRomSaved) { if store.lang == 1 { store.zhRom = zhRomSaved } }
                Picker(tr("讀音"), selection: $store.zhPlace) {
                    ForEach(0..<Lang.zhPlaceNames.count, id: \.self) { Text(trs(Lang.zhPlaceNames[$0])).tag($0) }
                }
                .pickerStyle(.segmented)
                if store.zhPlace == 2 {
                    Text(ZhDict.sichuanFile.isEmpty
                         ? tr("還沒有四川話的讀音資料：在 Mac 上重新執行一次安裝（會從維基詞典整理），之前先把 kaikki.org 的中文檔案放在「下載」裡會比較快。現在顯示普通話的讀音。")
                         : tr("成都話的讀音（維基詞典），用四川話拼音，聲調標在母音上，照聲調的聲音：1 陰平 ā 高平（紅）、2 陽平 a̱ 低降（青綠）、3 上聲 à 高降（紫）、4 去聲 ǎ 低降升（藍）。搜尋的時候聲調可以打數字（ngai4）。讀音的來源：沒有框是維基詞典的；粉紅色的框是照每個字在其他詞裡的讀音推算的；黃色的框是照普通話和四川話一般的語音對應預測的（比較常錯）；橘色的框是沒辦法推的詞，顯示普通話的標準讀音。詞典也查得到四川話自己的詞（標「四川話」，從維基詞典的方言對照表），查華語的詞會列出四川話的講法。發音和聲調練習還是普通話的。"))
                        .ffFont(.footnote).foregroundStyle(T.muted)
                }
                Picker(tr("詞表"), selection: $store.zhList) {
                    ForEach(0..<Lang.listNames.count, id: \.self) { Text(Lang.listNames[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker(tr("拼寫"), selection: $yueRomSaved) {
                    Text(trs("粵拼")).tag(0)
                    Text(trs("耶魯")).tag(1)
                }
                .pickerStyle(.segmented)
                .onChange(of: yueRomSaved) { if store.lang == 2 { store.zhRom = yueRomSaved } }
            } header: {
                Text(tr("粵語"))
            } footer: {
                Text(tr("粵拼（香港語言學學會）或耶魯拼音。詞是照常用的程度分組，每組 500 個。"))
            }
            Section {
                Picker(tr("拼寫"), selection: $hakRomSaved) {
                    Text(trs("拼音")).tag(0)
                    Text(trs("注音")).tag(1)
                }
                .pickerStyle(.segmented)
                .onChange(of: hakRomSaved) { if store.lang == 3 { store.zhRom = hakRomSaved } }
                Picker(tr("腔"), selection: $store.hakAccent) {
                    ForEach(0..<Lang.hakAccents.count, id: \.self) { Text(trs(Lang.hakAccents[$0])).tag($0) }
                }
            } header: {
                Text(tr("客語"))
            } footer: {
                Text(tr("臺灣客家語拼音（聲調記號照各腔），或客語注音。換腔的時候詞典會重新讀一次。詞是照在辭典例句裡出現的次數分組，每組 500 個。"))
            }
            Section {
                Picker(tr("拼寫"), selection: $jaRomSaved) {
                    Text(trs("假名")).tag(1)
                    Text(trs("羅馬字")).tag(0)
                }
                .pickerStyle(.segmented)
                .onChange(of: jaRomSaved) { if store.lang == 4 { store.zhRom = jaRomSaved } }
            } header: {
                Text(tr("日語"))
            } footer: {
                Text(tr("讀音用假名或羅馬字（平文式）。詞是 JMdict 標成常用的詞，照常用的程度分組，每組 500 個；漢字卡照報紙裡出現的次數排。"))
            }
            Section {
                Picker(tr("詞下面"), selection: $svRomSaved) {
                    Text(trs("詞素")).tag(0)
                    Text(trs("不顯示")).tag(1)
                }
                .pickerStyle(.segmented)
                .onChange(of: svRomSaved) { if store.lang == 5 { store.zhRom = svRomSaved } }
                // 瑞典語的意思: Chinese, English or both
                Picker(tr("意思"), selection: $svMeanings) {
                    Text(tr("中文和英文")).tag(0)
                    Text(tr("中文")).tag(1)
                    Text(tr("英文")).tag(2)
                }
                .pickerStyle(.segmented)
                Toggle(tr("沒有中文解釋的詞：由英文推測中文"), isOn: $svGuess)
            } header: {
                Text(tr("瑞典語"))
            } footer: {
                Text(tr("詞下面用連字號分開詞素（be-tal-a），每個部分一種顏色。詞是照字幕裡出現的次數分組，每組 500 個（FrequencyWords）。由英文推測的中文是照 CC-CEDICT 裡英文解釋相同的華語詞，標「由英文推測」，不一定準（要重新安裝一次瑞典語詞典才有）。"))
            }
            Section {
                Picker(tr("讀音"), selection: $enRomSaved) {
                    Text(trs("英式＋美式")).tag(0)
                    Text(trs("美式")).tag(1)
                    Text(trs("英式")).tag(2)
                    Text(trs("不顯示")).tag(3)
                }
                .pickerStyle(.segmented)
                .onChange(of: enRomSaved) { if store.lang == 6 { store.zhRom = enRomSaved } }
                // 英語的解釋: any of English, Chinese and Swedish (at least one)
                Toggle(tr("英文解釋"), isOn: $enShowEn).disabled(enShowEn && !enShowZh && !enShowSv)
                Toggle(tr("中文解釋"), isOn: $enShowZh).disabled(enShowZh && !enShowEn && !enShowSv)
                Toggle(tr("瑞典文"), isOn: $enShowSv).disabled(enShowSv && !enShowEn && !enShowZh)
                if store.isEn {
                    Picker(tr("詞表"), selection: $store.zhList) {
                        ForEach(0..<Lang.listNames.count, id: \.self) { Text(trs(Lang.listNames[$0])).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            } header: {
                Text(tr("英語"))
            } footer: {
                Text(tr("讀音用 IPA：英式的來自 ECDICT，美式的來自 CMUdict。解釋可以顯示英文、中文（ECDICT，轉成正體字）和瑞典文（Folkets lexikon 反查），至少選一種；卡片和詞典都照這裡。詞表：常用度（照美國當代英語語料庫的詞頻，每組 500 個）、Collins 星級（五星最常用）或考試詞表（中考、高考、CET-4、CET-6、考研、TOEFL／IELTS、GRE，照最早出現的那一個）。"))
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
                Toggle(tr("卡片先隱藏意思"), isOn: $hideMeaning)
                Toggle(tr("卡片先隱藏讀音"), isOn: $hideReading)
                Stepper(tr("連續答對 \(goal) 次算學會"), value: $goal, in: 1...6)
                Stepper(tr("每次練習 \(sessionSize) 個詞"), value: $sessionSize, in: 5...40, step: 5)
                Toggle(tr("寫字題"), isOn: $practiceWrite)
            } footer: {
                Text(tr("開始練習和本週學習裡，看意思和讀音把整個詞寫出來，寫完自己對答案。"))
            }
            MainMeaningSection()
            Section {
                PenSettings()
                NavigationLink { InkColorPicker() } label: {
                    HStack {
                        Text(tr("筆的顏色"))
                        Spacer()
                        Text(rainbow ? trs("彩虹") : (inkColor == 0 ? trs("墨色") : trs("自己選的"))).foregroundStyle(T.muted)
                        InkSwatch(size: 18)
                    }
                }
                Picker(tr("字體"), selection: $handFont) {
                    ForEach(Kaiti.styles.indices, id: \.self) { Text(trs(Kaiti.styles[$0].name)).tag($0) }
                }
            } header: {
                Text(tr("手寫練習"))
            } footer: {
                Text(tr("筆：簽字筆怎麼按都一樣粗；原子筆、鋼筆用 Apple Pencil 按得越用力越粗（鋼筆變最多）；鉛筆、麥克筆、蠟筆、水彩像真的筆。粗細：筆的粗細。筆跡延遲：筆寫過去以後，等一下字才出現（0 = 馬上出現）。這些在手寫練習右上角的筆也可以改。筆的顏色：墨色（深色的墨水）、彩虹（每一筆換一個顏色，比較容易看出筆順）或自己選一個顏色（手寫練習右上角的顏色也可以改）。字體：上面的字和描字用的字，楷體（Apple 的，第一次要下載）、文楷（霞鶩文楷）或芫荽（照臺灣教育部的寫法）"))
            }
            Section {
                Button(tr("全部重來"), role: .destructive) { confirmReset = true }
            } footer: {
                Text(tr("所有的「熟悉」和「不熟」都清掉，從頭開始。"))
            }
            CoopSettingsSection()
        }
        .confirmationDialog(tr("所有的「熟悉」和「不熟」都會清掉，從頭開始。"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(tr("全部重來"), role: .destructive) { store.resetAll() }
        }
    }
}

// MARK: 詞典

private struct DictionarySettings: View {
    @AppStorage("wordGap") private var wordGap = true
    @AppStorage(SenseCopy.tplKey) private var copyTpl = SenseCopy.presets[0].tpl
    @AppStorage(SenseCopy.exKey) private var copyEx = SenseCopy.presets[0].ex
    @AppStorage(SenseCopy.sepKey) private var copySep = SenseCopy.presets[0].sep
    @AppStorage(SenseCopy.zhTplKey) private var zhCopyTpl = SenseCopy.zhPresets[0].tpl
    @AppStorage(SenseCopy.zhExKey) private var zhCopyEx = SenseCopy.zhPresets[0].ex
    @AppStorage(SenseCopy.zhSepKey) private var zhCopySep = SenseCopy.zhPresets[0].sep
    @AppStorage(ZhMeaning.key) private var zhEnglish = false

    var body: some View {
        SettingsPage(title: tr("詞典")) {
            Section {
                Toggle(tr("例句的詞分開一點"), isOn: $wordGap)
                let _ = copyTpl + copyEx + zhCopyTpl + zhCopyEx + "\(copySep)\(zhCopySep)"
                NavigationLink { SenseCopySettings(zh: false) } label: {
                    LabeledContent(trs("複製意思的格式（台語）"), value: SenseCopy.styleName(zh: false))
                }
                NavigationLink { SenseCopySettings(zh: true) } label: {
                    LabeledContent(trs("複製意思的格式（華語）"), value: SenseCopy.styleName(zh: true))
                }
            } footer: {
                Text(tr("台語和華語各有自己的複製格式。華語可以加英文解釋：{英文} 或 {英文列表}。"))
            }
            MainMeaningSection()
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
            Picker(tr("搜尋結果的順序"), selection: Binding(get: { list.isEmpty ? 0 : 1 }, set: { set($0 == 0 ? [] : saved.split(separator: ",").map(String.init)) })) {
                Text(tr("標準")).tag(0)
                Text(tr("自己排")).tag(1)
            }
            .pickerStyle(.segmented)
            if !list.isEmpty {
                ForEach(Array(list.enumerated()), id: \.element) { i, id in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").ffFont(.subheadline, .bold).monospacedDigit().foregroundStyle(T.btnInk)
                            .frame(width: 26, height: 26).background(Circle().fill(T.btn))
                        Text(trs(SearchOrder.all.first { $0.id == id }?.name ?? id))
                        Spacer()
                        if i > 0 {
                            Button { var l = list; l.swapAt(i, i - 1); set(l) } label: { Image(systemName: "arrow.up") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(tr("往上"))
                        }
                        Button { var l = list; l.remove(at: i); set(l.isEmpty ? [] : l); if l.isEmpty { order = "" } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).foregroundStyle(T.muted)
                            .accessibilityLabel(tr("拿掉"))
                    }
                }
                if list.count < 3 {
                    Menu {
                        ForEach(SearchOrder.all.filter { a in !list.contains(a.id) }, id: \.id) { a in
                            Button(trs(a.name)) { set(list + [a.id]) }
                        }
                    } label: { Label(tr("加一個"), systemImage: "plus.circle") }
                }
            }
        } header: {
            Text(tr("搜尋結果的順序"))
        } footer: {
            Text(tr("標準：照方方原本的順序。自己排：最多選三個，第一個最重要，一樣的時候再看第二個、第三個。例如查「非常」的時候，「常用的詞先」會把比較常用的詞排在前面，「方言的講法先」會先列你選的腔口（在上面的腔口選單選）的方言詞和讀音。「HSK／TOCFL 等級低的先」只用在華語。"))
        }
    }
}

// MARK: 聲音

private struct SoundSettings: View {
    @AppStorage("autoPlay") private var autoPlay = false
    @AppStorage("volume") private var volume = 0.8
    @AppStorage("audioBase") private var audioBase = Audio.defaultBase
    @State private var message: String?
    @ObservedObject private var radio = RadioPlayer.shared

    var body: some View {
        SettingsPage(title: tr("聲音")) {
            Section {
                Toggle(tr("新卡片自動播放發音"), isOn: $autoPlay)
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
                Button(tr("清除已下載的音檔")) { Player.shared.clearCache(); message = "已清除。" }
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
                    Toggle(tr("跟其他裝置同步"), isOn: $syncDevices)
                    Button(tr("立即備份")) { store.syncSoon { message = $0 } }
                    Button(tr("換資料夾")) { picking = true }
                    Button(tr("停止自動備份"), role: .destructive) { store.clearBackupFolder() }
                } else {
                    Button(tr("選擇備份資料夾…")) { picking = true }
                }
            } footer: {
                Text(tr("建議用 iCloud Drive。每台裝置選同一個資料夾，進度就會同步。"))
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
                Button(tr("匯出「不熟」CSV")) { share(Data(store.csv(store.unknownCards).utf8), "方方-不熟.csv") }
                Button(tr("匯出「熟悉」CSV")) { share(Data(store.csv(store.knownCards).utf8), "方方-熟悉.csv") }
            } footer: {
                Text(tr("跟方方網站的收藏格式一樣（分號分隔）。"))
            }
            // Safari 查詞: the words you know, to it (and how to turn it on)
            SafariLookupSection()
            Section {
                Button(tr("匯出到 Anki（不熟＋熟悉）")) {
                    let r = UserDefaults.standard.integer(forKey: "rom"), pl = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
                    share(Data(store.ankiTSV(store.unknownCards + store.knownCards, rom: r, place: pl).utf8), "方方-Anki-\(Lang.names[store.lang]).txt")
                }
            } header: {
                Text(tr("Anki"))
            } footer: {
                Text(tr("在 Anki 選「檔案 → 匯入」，選這個檔案：正面是詞，背面是讀音、意思和一個例句（你自己存的句子優先）。會放進「方方詞卡::語言」牌組，標籤是「不熟」或「熟悉」。現在的語言的詞，拼寫和腔口照目前的設定。"))
            }
            Section {
                Button(tr("備份檔分享／另存")) { share(store.backupData(), "方方詞卡備份.json") }
                Button(tr("匯入備份／方方收藏")) { importing = true }
            } footer: {
                Text(tr("方方網站或擴充功能的收藏會加到「不熟」。"))
            }
        }
        .sheet(item: $shareItem) { ShareSheet(url: $0.url) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: url) else { message = trs("讀不到這個檔案。"); return }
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
                        Text(tr("資料很多的時候要等一下，請不要關掉 App。")).ffFont(.caption).foregroundStyle(T.muted)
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
                }
                .buttonStyle(.fangPlain)
                UsageTiles()
                Text(tr("以下是每個語言的資料從哪裡來、用什麼授權。")).ffFont(.footnote).foregroundStyle(T.muted)
                    .padding(.top, 6)
                InfoGrid(title: tr("資料來源・台語"), icon: "t.circle", tint: T.muted) {
                    credit(tr("詞條、讀音、釋義、例句、音檔"), "教育部《臺灣台語常用詞辭典》（CC BY-ND 3.0 臺灣）。釋義、例句原文照錄，音檔未經修改；讀音依規則轉成皓羅、方音、白話字。")
                    credit(tr("推算的內容"), "辭典沒寫的腔口讀音是依規則推算的，用紅色和「推測」標示。")
                    credit(tr("音節編碼"), "YuRen-tw《rime-taigi-tps》（經作者同意使用）")
                    if let c = TaigiSpeechInfo.credit { credit(tr("轉換的朗讀"), c) }
                    credit(tr("皓羅、自補詞條"), "Unoki99")
                    credit(tr("皓羅字型"), "DejaVu Sans")
                    credit(tr("手寫練習的字體"), "文楷：霞鶩文楷 TC（LXGW）；芫荽：Iansui（The Iansui Project Authors）。都是 SIL Open Font License 1.1。楷體：Apple 的華文楷體。")
                    credit(tr("詞頻"), "教育部辭典例句、Rime《八股文》（LGPL-3.0）")
                    credit(tr("英文解釋"), "維基詞典（Wiktionary，經 kaikki.org wiktextract 整理，CC BY-SA 4.0）：漢字一樣、閩南語讀音也一樣的詞。另外存，不改辭典的內容。")
                }
                InfoGrid(title: tr("資料來源・華語"), icon: "h.circle", tint: T.muted) {
                    credit(tr("詞條、注音、釋義、例句"), "中華文化總會《兩岸常用詞典》（CC BY-NC-ND），g0v 萌典整理。拼音依注音轉寫，例句讀音依詞推算。")
                    credit(tr("漢字卡的字義"), "教育部《重編國語辭典修訂本》（創用CC 姓名標示-禁止改作 3.0 臺灣），g0v 萌典整理。解釋和用例照錄，引用的古書省略。")
                    credit(tr("漢字等級"), "HSK 3.0 漢字表、TOCFL（TBCL）漢字表")
                    credit(tr("英文解釋"), "CC-CEDICT（CC BY-SA 4.0）")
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
        .navigationTitle(tr("用法及資料來源"))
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
                Label(tr("把認識的詞傳到 Safari 查詞"), systemImage: "arrow.up.forward.app")
            }
            // (when Safari 查詞 isn't allowed on example.com: copy, then 貼上 on its settings page)
            Button {
                if let p = SafariKnownSync.payload(store) { UIPasteboard.general.string = p.text; copiedKnown = p.known + p.unknown }
            } label: {
                Label(copiedKnown > 0 ? tr("複製了 \(copiedKnown) 個詞：到 Safari 查詞的「所有設定 → 認識的詞」按「貼上」") : tr("複製認識的詞（貼到 Safari 查詞的設定頁）"),
                      systemImage: copiedKnown > 0 ? "checkmark" : "doc.on.doc")
            }
            Text(tr("在 Safari 用 Apple Pencil 停在一個中文字上面（不要碰到螢幕），就會跳出那個詞的華語和台語解釋。沒有懸停功能的 iPad 可以用手指選取一個詞，觸控板的游標也可以。卡片右上角的「設定」可以選拼寫、腔口、聲調顏色和要顯示的語言。按「加到不熟」或「收藏」選好詞以後，按「傳到 App」就會打開方方詞卡把詞加進來。"))
                .ffFont(.footnote).foregroundStyle(T.muted)
            if SafariImport.waitingCount > 0 {
                Text(tr("有 \(SafariImport.waitingCount) 個從 Safari 傳來的詞在等：切到它們的語言（華語或台語）就會加進不熟。"))
                    .ffFont(.footnote).foregroundStyle(T.oliveInk)
            }
        } header: {
            Text(tr("Safari 查詞"))
        } footer: {
Text(tr("開啟：設定 → App → Safari → 延伸功能 → 方方詞卡 查詞，打開並允許「所有網站」。查詞的資料在安裝的時候放進延伸功能裡，所以重新執行安裝以後才會有新的詞。「把認識的詞傳到 Safari 查詞」會在 Safari 打開 example.com，詞放在網址的 # 後面，不會傳到網路上；之後影片字幕裡沒學過的詞會有底線，面板上會顯示你懂多少。學了新詞以後可以再傳一次。"))
        }
    }
}


/// 設定 → 主要解釋: for each language that has both, the 華語 meaning or the English one on the cards, in practice and
/// in the lists (粵語's meanings are English already). Opening a word shows both.
struct MainMeaningSection: View {
    @AppStorage(ZhMeaning.twKey) private var tw = false
    @AppStorage(ZhMeaning.key) private var zh = false
    @AppStorage(ZhMeaning.hakKey) private var hak = false
    var body: some View {
        Section {
            row(trs("台語"), $tw)
            row(trs("華語"), $zh)
            row(trs("客語"), $hak)
        } header: {
            Text(tr("主要解釋"))
        } footer: {
            Text(tr("卡片、練習和查詞列表上先顯示哪一種解釋。點進一個詞以後兩種都看得到。台語的英文解釋來自維基詞典，不是每個詞都有；沒有的話顯示華語的。"))
        }
    }
    private func row(_ name: String, _ v: Binding<Bool>) -> some View {
        Picker(name, selection: v) {
            Text(tr("華語")).tag(false)
            Text(tr("英文")).tag(true)
        }
    }
}
