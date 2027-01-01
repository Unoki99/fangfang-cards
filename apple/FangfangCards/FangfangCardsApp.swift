import SwiftUI
import UserNotifications
import UIKit
import CoreText
import AVFoundation

@main
struct FangfangCardsApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    /// (卷軸 亮 or 暗: everything drawn again when it changes)
    @AppStorage(AppTheme.scrollModeKey) private var scrollMode = 0
    /// 按鈕與標示的顏色 (drawn again when they change)
    @AppStorage(CustomColors.key) private var customColors = ""

    init() {
        // (打開的速度: counted from here; what happens when, and the main thread watched)
        _ = DictOpenInfo.launched
        DictOpenInfo.mark("App 開始")
        DictOpenInfo.watchMain()
        // (當機紀錄: what happened last time, and this time's steps)
        CrashLog.shared.start()
        // (電台鬧鐘: its notification, tapped while the app was closed, starts the radio)
        UNUserNotificationCenter.current().delegate = RadioAlarmDelegate.shared
        // "--" stays two hyphens everywhere you type (台語 writes the light tone with it), not "—"
        RawDashes.install()
        // 日語 is read in kana until rōmaji is chosen
        UserDefaults.standard.register(defaults: [Lang.jaRomKey: 1])
        // 皓羅 font (DejaVu Sans subset) so tone marks sit right
        if let url = Bundle.main.url(forResource: "Haolo", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        // play audio even when the phone is on silent
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    }

    var body: some Scene {
        WindowGroup {
            // the theme's colours are read while drawing: set it first, then draw everything again
            let _ = (scrollMode, AppTheme.sync(theme))
            let _ = CustomColors.sync(customColors)
            RootView()
                .id(theme + customColors + "\(scrollMode)")
                // (above the .id: 設定 stays open when the theme, the language or 介面語言 changes)
                .modifier(SettingsSheet())
                .modifier(RadioSheetModifier())
                // (打開的時候: only the icon with its tone marks lighting up, until the app is ready)
                .modifier(LaunchCover())
                .fontDesign((AppTheme(rawValue: theme) ?? .night).fontDesign)
                .onAppear {
                    DictOpenInfo.mark("第一個畫面")
                    MacWindow.setUp()
                    // 歌詞條: the song's line being sung, in its own window over everything (games too)
                    DispatchQueue.main.async { LyricsOverlay.install(store) }
                    // (開發者模式 on: its button over every page)
                    DispatchQueue.main.async { DevOverlay.sync() }
                    // (問號: its button over every page, unless it's turned off in 設定)
                    DispatchQueue.main.async { HelpOverlay.sync() }
                    // (a dictionary made by an older version of the app: made again, with what's new)
                    DictInstaller.shared.updateOutdated()
                }
                .environmentObject(store)
                .preferredColorScheme(AppTheme.scheme)
                .tint(AppTint.accent)
                .macTextSize()
                // Safari 查詞's 傳到 App: the words chosen there
                .onOpenURL { url in
                    CrashLog.shared.note("打開連結 " + (url.host ?? "") + "（" + String(url.absoluteString.count) + " 字）")
                    // (動態島的歌詞: a word tapped opens it in 詞典; the island itself opens the app)
                    if url.host == "word" {
                        if let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value, !q.isEmpty {
                            Router.shared.lookUp(q)
                        }
                        return
                    }
                    if url.host == "lyrics" { return }
                    _ = SafariImport.handle(url, store)
                }
                .onChange(of: store.loaded) { SafariImport.apply(store) }
                // (a word of the other language: once its dictionary is open)
                .onChange(of: store.cards.count) { SafariImport.apply(store) }
        }
        .commands { TextSizeCommands() }
        .onChange(of: scenePhase) { _, phase in
            CrashLog.shared.phase(phase)
            // pull changes from the other device when the app opens, back up when it closes
            if phase == .active { store.syncSoon(); SafariImport.apply(store) }
            else if phase == .background { store.saveNow(); store.syncSoon() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var router = Router.shared
    @AppStorage("place") private var place = -1
    @AppStorage("rom") private var rom = 0
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(ToneColors.marksKey) private var toneMarks = false
    @AppStorage(HongimTone1.key) private var hongimTone1 = true
    @AppStorage(HongimTone1.spaceKey) private var hongimTone1Space = false
    @AppStorage(HongimTone1.allKey) private var hongimAll = false
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage("pickedLanguage") private var pickedLanguage = false
    /// 使用者: there's always one; switching makes every page again
    @ObservedObject private var profiles = Profiles.shared
    @AppStorage(UILang.key) private var uiLang = 0
    /// (someone who used the app before this question was added: not asked)
    private var alreadyUsed: Bool {
        UserDefaults.standard.object(forKey: Lang.key) != nil || store.seenCount > 0
    }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            NavigationStack { NewDeckView() }
                .tabItem { Label(tr("新詞"), systemImage: "rectangle.stack") }.tag(0)
            NavigationStack { UnknownView().rootPage(tr("不熟")) }
                .tabItem { Label(tr("不熟"), systemImage: "questionmark.circle") }.tag(1)
            EntryBoxStack { DictionaryView().rootPage(tr("詞典")) }
                .tabItem { Label(tr("詞典"), systemImage: "character.book.closed") }.tag(4)
            NavigationStack { KnownView().rootPage(tr("認識")) }
                .tabItem { Label(tr("認識"), systemImage: "checkmark.circle") }.tag(2)
            NavigationStack { ConverterView().rootPage(tr("轉換")) }
                .tabItem { Label(tr("轉換"), systemImage: "arrow.left.arrow.right") }.tag(3)
        }
    }

    /// the very first start: which language to learn comes first (the app opens in it; later: the one used last)
    private var needsWelcome: Bool { !pickedLanguage && !alreadyUsed }

    var body: some View {
        Group {
            if store.loaded && profiles.needsFirst {
                // (who's using the app comes first of all)
                ProfileFirstView()
            } else if store.loaded && needsWelcome {
                // (the app's pages aren't made until then: nothing of 台語 is shown or offered first)
                LanguageWelcome { l in
                    store.setLanguage(l)
                    pickedLanguage = true
                }
            } else if store.loaded {
                if #available(iOS 18.0, *) {
                    // iPad and Mac: the tabs can become a sidebar
                    TabView(selection: $router.tab) {
                        // order: 新詞 不熟 詞典 認識 轉換 (the values stay the same for Shortcuts)
                        Tab(tr("新詞"), systemImage: "rectangle.stack", value: 0) { NavigationStack { NewDeckView() } }
                        Tab(tr("不熟"), systemImage: "questionmark.circle", value: 1) { NavigationStack { UnknownView().rootPage(tr("不熟")) } }
                        Tab(tr("詞典"), systemImage: "character.book.closed", value: 4) { EntryBoxStack { DictionaryView().rootPage(tr("詞典")) } }
                        Tab(tr("認識"), systemImage: "checkmark.circle", value: 2) { NavigationStack { KnownView().rootPage(tr("認識")) } }
                        Tab(tr("轉換"), systemImage: "arrow.left.arrow.right", value: 3) { NavigationStack { ConverterView().rootPage(tr("轉換")) } }
                    }
                    .tabViewStyle(.sidebarAdaptable)
                    .id("\(store.lang)\(uiLang)\(profiles.version)")          // 台語 ⇄ 華語 (or 介面語言, or 使用者): every page starts again
                } else {
                    tabs.id("\(store.lang)\(uiLang)\(profiles.version)")
                }
            } else {
                VStack(spacing: 14) {
                    ProgressView()
                    Text(store.loadError ?? trs("載入字典…")).foregroundStyle(T.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .appBackground()
                .task {
                    store.load()
                    // 詞典的字體 = 楷體: Apple's downloaded font is made usable again (it's kept, but asked for each time)
                    if DictFont.chosen == 1 { Kaiti.prepare { _ in } }
                }
            }
        }
        .overlay {
            // the language shown has no dictionary yet (台語's words, or 華語 / 粵語 / 客語 / 日語): install it here
            if store.loaded && !needsWelcome && !profiles.needsFirst && !store.switching
                && ((store.lang == 0 && store.taigiMissing) || (store.lang != 0 && store.missingDict)) {
                ZStack {
                    T.bg.opacity(0.85).ignoresSafeArea(edges: .bottom)
                    MissingDictView(lang: store.lang)
                }
                // (below the top bar: its language menu stays, to switch to another language)
                .padding(.top, 64)
            }
        }
        .overlay {
            // loading the 華語 dictionary (the first time 華語 is chosen)
            // (a small note at the bottom, not in the way: the app can be used meanwhile)
            if store.switching || (store.loaded && store.isZh && store.zh == nil && !store.missingDict) {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(tr("載入\(trs(Lang.names[max(Lang.current, 1)]))詞典…")).ffFont(.footnote).foregroundStyle(T.glyph)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(T.fn.opacity(0.95)))
                    .overlay(Capsule().stroke(T.fnEdge, lineWidth: 1))
                    .padding(.bottom, 96)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .alert(tr("粵語的語音"), isPresented: Binding(get: { store.speechHint != nil }, set: { if !$0 { store.speechHint = nil } })) {
            Button(tr("好")) { store.speechHint = nil }
        } message: { Text(store.speechHint ?? "") }
        .alert(tr("\(trs(Lang.names[max(Lang.current, 1)]))詞典"), isPresented: Binding(get: { store.zhError != nil }, set: { if !$0 { store.clearZhError() } })) {
            Button(tr("好")) { store.clearZhError() }
        } message: { Text(store.zhError ?? "") }
        // a place chosen anywhere: load the dictionary (guessed readings, example sentences)
        .onChange(of: place) { if place >= 0 { store.loadDict() } }
        // (方音 needs the dictionary's local readings)
        .onChange(of: rom) { if rom == 3 { store.loadDict() } }
        // 聲調顏色 needs the dictionary (word classes, readings in sentences)
        .onChange(of: toneSys) { if toneSys != 0 { store.loadDict() } }
    }
}

/// ⚙︎ in the top bar of every tab opens 設定 (the tab bar has room for five tabs)
struct SettingsButton: View {
    var body: some View {
        HStack(spacing: 10) {
            // 電台: listen while practising
            RadioButton()
            Button { Router.shared.settingsOpen = true } label: { Image(systemName: "gearshape").foregroundStyle(T.glyph) }.tip("設定")
                .accessibilityLabel(tr("設定"))
        }
    }
}

/// 設定, opened by ⚙︎. It's shown from the app itself, not from the page the ⚙︎ is on: changing the language,
/// 介面語言 or the theme draws every page again, and a sheet of one of those pages would close with it.
struct SettingsSheet: ViewModifier {
    @ObservedObject private var router = Router.shared
    @AppStorage(UILang.key) private var uiLang = 0
    @AppStorage(AppTheme.key) private var theme = AppTheme.night.rawValue
    /// (卷軸 亮 or 暗: everything drawn again when it changes)
    @AppStorage(AppTheme.scrollModeKey) private var scrollMode = 0
    /// 按鈕與標示的顏色 (drawn again when they change)
    @AppStorage(CustomColors.key) private var customColors = ""
    func body(content: Content) -> some View {
        let _ = CustomColors.sync(customColors)
        return content
        .sheet(isPresented: $router.profileOpen) {
            ProfileView().environmentObject(Store.shared).preferredColorScheme(AppTheme.scheme).tint(AppTint.accent)
                .macSheetSize()
        }
        .sheet(isPresented: $router.settingsOpen) {
            NavigationStack {
                SettingsView()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("完成")) { router.settingsOpen = false }.barTip("完成") } }
            }
            .environmentObject(Store.shared)
            .macTextSize()
            .fontDesign((AppTheme(rawValue: theme) ?? .night).fontDesign)
            .preferredColorScheme(AppTheme.scheme)
            .tint(AppTint.accent)
            .macSheetSize()
        }
    }
}

extension View {
    /// the iPhone / iPad app on a Mac: a sheet as big as a page (the Mac's default sheet was a small box in the middle
    /// of a big window: 我的進度's tiles in one narrow column, 設定 cramped)
    @ViewBuilder func macSheetSize() -> some View {
        if #available(iOS 18.0, *) {
            if ProcessInfo.processInfo.isiOSAppOnMac { self.presentationSizing(.page) } else { self }
        } else { self }
    }
}

extension View {
    func settingsButton() -> some View {
        toolbar {
            // (使用者: their circle at the top left wherever ⚙︎ is)
            ToolbarItem(placement: .topBarLeading) { ProfileButton() }
            ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
        }
    }

    /// a page opened inside a tab (語法點, a note…): the spelling / language / tone colours menu and ⚙︎ at the
    /// right, as on the tab's own page (they're the app's core: always to hand)
    func pageTools() -> some View {
        toolbar {
            // (使用者: their circle at the top left, beside the back button)
            ToolbarItem(placement: .topBarLeading) { ProfileButton() }
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 10) {
                    CompactReadingMenu()
                    SettingsButton()
                }
                .fixedSize()
            }
        }
    }

    /// a main page (tab): its name isn't shown (the tab bar shows it; it's still the back button's label).
    /// At the right, always in this order: the page's own buttons, spelling / 腔口 / 調, ⚙︎ last.
    func rootPage(_ title: String) -> some View { modifier(RootPageBar(title: title, extra: EmptyView())) }
    func rootPage<E: View>(_ title: String, @ViewBuilder extra: () -> E) -> some View {
        modifier(RootPageBar(title: title, extra: extra()))
    }
}

struct RootPageBar<Extra: View>: ViewModifier {
    let title: String
    let extra: Extra
    @Environment(\.horizontalSizeClass) private var hsc
    /// an iPad (not the Mac, where the window's toolbar has room)
    private var onPad: Bool {
        #if targetEnvironment(macCatalyst)
        return false
        #else
        return UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }
    /// the iPhone / iPad app running on a Mac (Apple silicon): the window's toolbar drops items that don't fit,
    /// so ⚙︎ gets an item of its own, the first one kept
    private var iPadAppOnMac: Bool { ProcessInfo.processInfo.isiOSAppOnMac }
    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("") }
                if iPadAppOnMac {
                    // (each its own item: in one item with 新詞's group menu, the Mac made the two one menu, and
                    // 我的進度 opened the group menu instead)
                    ToolbarItem(placement: .topBarLeading) { ProfileButton() }
                    if Extra.self != EmptyView.self { ToolbarItem(placement: .topBarLeading) { extra } }
                    ToolbarItem(placement: .primaryAction) { SettingsButton() }
                    ToolbarItem(placement: .topBarTrailing) { CompactReadingMenu().fixedSize() }
                } else if hsc == .compact || onPad {
                    // a narrow top bar (iPhone held upright), or an iPad (its tabs float in the middle of the top
                    // bar): the page's own button (新詞's group) on the left, the spelling, language and tone colours
                    // in one menu on the right; 我的進度 first on the left
                    // (each its own item, the circle first: in one item with 新詞's group menu, the iPad showed only the
                    // menu)
                    ToolbarItem(placement: .topBarLeading) { ProfileButton() }
                    if Extra.self != EmptyView.self { ToolbarItem(placement: .topBarLeading) { extra } }
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 10) {
                            CompactReadingMenu()
                            SettingsButton()
                        }
                        .fixedSize()
                    }
                } else {
                    ToolbarItem(placement: .topBarLeading) { ProfileButton() }
                    // one item, at its full width: as separate items, the ones that didn't fit were dropped
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 10) {
                            extra
                            RomButton()
                            SettingsButton()
                        }
                        .fixedSize()
                    }
                }
            }
    }
}

/// Mac: a sensible starting and minimum window size
enum MacWindow {
    /// Mac: every window uses the chosen text size (設定 → 文字大小)
    @MainActor static func applyTextSize(_ level: Int) {
        #if targetEnvironment(macCatalyst)
        let size = UIContentSizeCategory(TextSize.levels[TextSize.clamp(level)])
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.traitOverrides.preferredContentSizeCategory = size
        }
        #endif
    }

    @MainActor static func setUp() {
        #if targetEnvironment(macCatalyst)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 620)
            scene.sizeRestrictions?.maximumSize = CGSize(width: 10000, height: 10000)
            scene.title = "方方詞卡"
        }
        #endif
    }
}

enum AppTint {
    /// light green on iPhone/iPad; on the Mac the system fills active buttons with the accent colour,
    /// so it's the darker green there (light text stays readable)
    #if targetEnvironment(macCatalyst)
    static var accent: Color { T.btnEdge }
    #else
    static var accent: Color { T.btnInk }
    #endif
}

/// the very first time the app opens: 台語, 華語 or 粵語 (can be changed any time in 設定 → 語言)
struct LanguageWelcome: View {
    let pick: (Int) -> Void
    /// the app's own language (介面語言), chosen here too
    @AppStorage(UILang.key) private var uiLang = 0
    /// 0: the app's language, the meanings and the spellings; 1: which language to learn first
    @State private var step = 0
    @AppStorage(ZhMeaning.key) private var zhEnglish = false
    @AppStorage(ZhMeaning.twKey) private var twEnglish = false
    @AppStorage(ZhMeaning.hakKey) private var hakEnglish = false
    @AppStorage("rom") private var twRom = 0
    @AppStorage("zhRom") private var zhRom = 0
    @AppStorage(Lang.yueRomKey) private var yueRom = 0
    @AppStorage(Lang.hakRomKey) private var hakRom = 0
    @AppStorage(Lang.jaRomKey) private var jaRom = 1
    @AppStorage(Lang.svRomKey) private var svRom = 0
    @AppStorage(Lang.enRomKey) private var enRom = 0
    @AppStorage(Simp.key) private var simplified = false
    @AppStorage("place") private var twPlace = -1
    @AppStorage("zhPlace") private var zhPlace = 0
    @AppStorage(Lang.hakPlaceKey) private var hakPlace = 0
    @AppStorage(ToneColors.key) private var toneSys = 0
    @AppStorage(HongimTone1.key) private var hongimTone1 = true
    @AppStorage(HongimTone1.spaceKey) private var hongimTone1Space = false
    @AppStorage(HongimTone1.allKey) private var hongimAll = false
    @AppStorage(HongimTone1.lightKeepKey) private var hongimLightKeep = true
    /// the language chosen, its dictionary being downloaded and made (nothing is in the app until then)
    @State private var installing: Int?
    @ObservedObject private var installer = DictInstaller.shared

    var body: some View {
        if let l = installing { install(l) } else if step < Self.setupSteps { setup } else { languages }
    }

    /// the language's dictionary is there already: straight on; otherwise it's downloaded and made first
    private func choose(_ l: Int) {
        guard let p = DictPack.of(lang: l), let main = p.outputs.first, !DataFiles.has(main) else { pick(l); return }
        installing = l
        if case .working = installer.state(p) { return }
        installer.install(p)
    }

    /// downloading and making the dictionary of the language chosen
    private func install(_ l: Int) -> some View {
        let p = DictPack.of(lang: l)
        let c = T.langColors(l)
        return VStack(spacing: 22) {
            Spacer(minLength: 0)
            Text(["台", "華", "粵", "客", "日", "瑞", "英"][min(max(l, 0), 6)]).scaledFont(54, weight: .bold).foregroundStyle(c.ink)
                .frame(width: 96, height: 96)
                .background(Circle().fill(c.edge.opacity(0.35)))
            Text(tr("安裝\(trs(Lang.names[l]))詞典")).ffFont(.title2, .bold).foregroundStyle(T.glyph)
            if let p {
                Text(trs(p.from) + "\n" + trs(p.download)).ffFont(.footnote).foregroundStyle(T.muted)
                    .multilineTextAlignment(.center).frame(maxWidth: 460)
                switch installer.state(p) {
                case .working(let f, let t):
                    ProgressView(value: f).tint(c.edge).frame(maxWidth: 320)
                    Text(t).ffFont(.footnote).foregroundStyle(T.muted)
                    Text(tr("需要網路，約一兩分鐘")).ffFont(.caption).foregroundStyle(T.muted)
                        .multilineTextAlignment(.center)
                case .failed(let m):
                    Text(m).ffFont(.footnote).foregroundStyle(ToneColors.red).multilineTextAlignment(.center).frame(maxWidth: 460)
                    Button { installer.install(p) } label: { Text(tr("再試一次")).ffFont(.headline).frame(maxWidth: 260, minHeight: 30) }.tip("再試一次")
                        .prominentButton(c.edge)
                case .idle:
                    if DataFiles.has(p.outputs.first ?? "") {
                        ProgressView().onAppear { pick(l) }
                    } else {
                        Button { installer.install(p) } label: { Text(tr("下載並安裝")).ffFont(.headline).frame(maxWidth: 260, minHeight: 30) }.tip("下載並安裝")
                            .prominentButton(c.edge)
                    }
                }
            }
            FitRow(spacing: 18) {
                Button { installing = nil } label: { Label(tr("其他語言"), systemImage: "chevron.left") }.tip("其他語言")
                Button { pick(l) } label: { Text(tr("略過")) }.tip("略過")
            }
            .ffFont(.subheadline).foregroundStyle(T.muted)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appBackground()
        .interactiveDismissDisabled()
        // made: into the app, in that language
        .onChange(of: installer.version) { if let p, DataFiles.has(p.outputs.first ?? "") { pick(l) } }
    }

    private func meaningsEnglish(_ en: Bool) { zhEnglish = en; twEnglish = en; hakEnglish = en }

    /// the steps before choosing the language: 0 the app's language and 正體 / 簡體; 1 the meanings and each
    /// language's spelling; 2 each language's 腔口 / reading; 3 tone colours and 方音
    private static let setupSteps = 4

    private var setup: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    if step > 0 {
                        Button { withAnimation(.snappy) { step -= 1 } } label: { Label(tr("上一步"), systemImage: "chevron.left") }.tip("上一步")
                            .foregroundStyle(T.muted)
                    }
                    Spacer()
                    Text("\(step + 1)／\(Self.setupSteps + 1)").ffFont(.caption).foregroundStyle(T.muted)
                }
                .frame(maxWidth: 520)
                Text(tr("方方詞卡")).ffFont(.largeTitle, .bold).foregroundStyle(T.glyph)
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case 0: stepLanguage
                    case 1: stepSpelling
                    case 2: stepPlaces
                    default: stepTones
                    }
                }
                .padding(18)
                .frame(maxWidth: 520, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 22).fill(T.fn.opacity(0.8)))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(T.fnEdge, lineWidth: 1.5))
                Button { withAnimation(.snappy) { step += 1 } } label: {
                    Text(tr("下一步")).ffFont(.headline).frame(maxWidth: 260, minHeight: 30)
                }.tip("下一步")
                .prominentButton(T.blueEdge)
                Text(tr("之後可在設定更改")).ffFont(.caption).foregroundStyle(T.muted)
            }
            .id("\(uiLang)\(step)")
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .appBackground()
        // (English chosen as the app's language: the meanings in English too, unless changed later)
        .onAppear { if uiLang == 1 { meaningsEnglish(true) } }
        .onChange(of: uiLang) { meaningsEnglish(uiLang == 1) }
        .interactiveDismissDisabled()
    }

    private func heading(_ t: String, _ note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).ffFont(.headline).foregroundStyle(T.glyph)
            if let note { Text(note).ffFont(.caption).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder private var stepLanguage: some View {
        heading(tr("介面語言"), tr("按鈕與選單"))
        Picker("", selection: $uiLang) {
            Text(verbatim: "正體中文").tag(0)
            Text(verbatim: "简体中文").tag(2)
            Text(verbatim: "English").tag(1)
        }.tip("介面語言")
        .fitSegments()
        heading(tr("字形"), tr("華語、粵語、日語的漢字"))
        Picker("", selection: $simplified) {
            Text(tr("正體字")).tag(false)
            Text(tr("簡體字")).tag(true)
        }.tip("字形")
        .fitSegments()
    }

    @ViewBuilder private var stepSpelling: some View {
        heading(tr("解釋語言"), tr("優先顯示的解釋"))
        Picker("", selection: Binding(get: { zhEnglish }, set: { zhEnglish = $0; twEnglish = $0; hakEnglish = $0 })) {
            Text(tr("華語")).tag(false)
            Text(tr("英文")).tag(true)
        }.tip("解釋")
        .fitSegments()
        heading(tr("拼寫"), tr("各語言的標音方式"))
        spelling(0, $twRom, ["皓羅", "台羅", "白話字", "方音"])
        spelling(1, $zhRom, ["拼音", "注音"])
        spelling(2, $yueRom, ["粵拼", "耶魯"])
        spelling(3, $hakRom, ["拼音", "注音"])
        spelling(4, $jaRom, ["羅馬字", "假名"])
        spelling(5, $svRom, ["詞素", "不顯示"])
        spelling(6, $enRom, ["英式＋美式", "美式", "英式", "不顯示"])
    }

    @ViewBuilder private var stepPlaces: some View {
        heading(tr("讀音地區"), tr("「通行」為教育部辭典讀音"))
        HStack(spacing: 10) {
            Text(trs("台語")).ffFont(.subheadline, .bold).foregroundStyle(T.twInk).frame(width: UILang.english ? 86 : 64, alignment: .leading)
            Picker(trs("台語"), selection: $twPlace) {
                Text(tr("通行")).tag(-1)
                ForEach(Array(PLACE_NAMES.enumerated()), id: \.offset) { i, p in Text(trs(p)).tag(i) }
            }.tip("台語")
            Spacer(minLength: 0)
        }
        spelling(1, $zhPlace, Lang.zhPlaceNames)
        HStack(spacing: 10) {
            Text(trs("客語")).ffFont(.subheadline, .bold).foregroundStyle(T.hakInk).frame(width: UILang.english ? 86 : 64, alignment: .leading)
            Picker(trs("客語"), selection: $hakPlace) {
                ForEach(Array(Lang.hakAccents.enumerated()), id: \.offset) { i, p in Text(trs(p)).tag(i) }
            }.tip("客語")
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var stepTones: some View {
        heading(tr("聲調顏色"), tr("依聲調上色"))
        Picker("", selection: $toneSys) {
            Text(tr("關")).tag(0)
            Text(tr("七聲")).tag(7)
            Text(tr("五聲")).tag(5)
        }.tip("聲調顏色")
        .fitSegments()
        heading(tr("方音"))
        Toggle(tr("標示第一聲（ˉ）"), isOn: $hongimTone1).tip("標示第一聲（ˉ）")
        Toggle(tr("第一聲留空格"), isOn: $hongimTone1Space).tip("第一聲留空格").disabled(hongimTone1)
        Toggle(tr("音節間空一格"), isOn: $hongimAll).tip("音節間空一格")
        Toggle(tr("輕聲保留調號"), isOn: $hongimLightKeep).tip("輕聲保留調號")
        // (what it looks like: 食飯, 一寡)
        let sample = HongimTone1.apply("ㄐㄧㄚㆷ˙ㄅㆭ˫") + "　" + HongimTone1.apply("ㄐㄧㆵ˙") + (hongimAll ? " " : "") + HongimTone1.light("ㄍㄨㄚˋ")
        Text(tr("例：") + sample).ffFont(.title3).foregroundStyle(T.purpleInk)
    }

    private func spelling(_ l: Int, _ v: Binding<Int>, _ names: [String]) -> some View {
        let ink = [T.twInk, T.blueInk, T.oliveInk, T.hakInk, T.jaInk, T.svInk, T.enInk][min(max(l, 0), 6)]
        return HStack(spacing: 10) {
            Text(trs(Lang.names[l])).ffFont(.subheadline, .bold).foregroundStyle(ink).frame(width: UILang.english ? 86 : 64, alignment: .leading)
            Picker(trs(Lang.names[l]), selection: v) {
                ForEach(names.indices, id: \.self) { Text(trs(names[$0])).tag($0) }
            }.tip("拼寫")
            .fitSegments()
        }
    }

    private var languages: some View {
        ScrollView {
        VStack(spacing: 24) {
            HStack {
                Button { withAnimation(.snappy) { step = Self.setupSteps - 1 } } label: { Label(tr("上一步"), systemImage: "chevron.left") }.tip("上一步")
                    .foregroundStyle(T.muted)
                Spacer()
            }
            .frame(maxWidth: 520)
            VStack(spacing: 10) {
                Text(tr("方方詞卡")).ffFont(.largeTitle, .bold).foregroundStyle(T.glyph)
                Text(tr("選擇學習語言")).ffFont(.title3).foregroundStyle(T.muted)
            }
            .id(uiLang)
            VStack(spacing: 16) {
                choice(0, title: "台語", sub: "Taiwanese", note: tr("教育部《臺灣台語常用詞辭典》的詞，皓羅、台羅、白話字或方音"))
                choice(1, title: "華語", sub: "Mandarin", note: tr("《兩岸常用詞典》的詞，HSK／TOCFL，拼音或注音"))
                choice(2, title: "粵語", sub: "Cantonese", note: tr("CC-Canto、CC-CEDICT 和 rime-cantonese 的詞，粵拼或耶魯拼音"))
                choice(3, title: "客語", sub: "Hakka", note: tr("教育部《臺灣客語辭典》的詞，六個腔，拼音或注音"))
                choice(4, title: "日語", sub: "Japanese", note: tr("JMdict 和 KANJIDIC2 的詞和漢字，假名或羅馬字"))
                choice(5, title: "瑞典語", sub: "Svenska", note: tr("Folkets lexikon 的詞，中文和英文解釋，每個詞分成詞素（詞根、前綴、後綴）用顏色標出來"))
                choice(6, title: "英語", sub: "English", note: tr("ECDICT 的詞，英文、中文或瑞典文解釋，英式和美式 IPA，詞頻、Collins 星級和考試詞表"))
            }
            .id(uiLang)
            .frame(maxWidth: 520)
            Text(tr("將下載該語言的詞典")).id(uiLang)
                .multilineTextAlignment(.center)
                .ffFont(.footnote).foregroundStyle(T.muted)
                .frame(maxWidth: 520)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        }
        .appBackground()
        .interactiveDismissDisabled()
    }

    private func choice(_ l: Int, title: String, sub: String, note: String) -> some View {
        let fill = [T.twFill, T.blue, T.olive, T.hakFill, T.jaFill, T.svFill, T.enFill][l], edge = [T.twEdge, T.blueEdge, T.oliveEdge, T.hakEdge, T.jaEdge, T.svEdge, T.enEdge][l], ink = [T.twInk, T.blueInk, T.oliveInk, T.hakInk, T.jaInk, T.svInk, T.enInk][l]
        return Button { choose(l) } label: {
            HStack(spacing: 18) {
                Text(["台", "華", "粵", "客", "日", "瑞", "英"][l]).scaledFont(44, weight: .bold).foregroundStyle(ink)
                    .frame(width: 70, height: 70)
                    .background(Circle().fill(edge.opacity(0.35)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(title).ffFont(.title2, .bold).foregroundStyle(ink)
                        Text(sub).ffFont(.subheadline).foregroundStyle(ink.opacity(0.8))
                    }
                    Text(note).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(ink.opacity(0.7))
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 22).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(edge, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }.tip("#學這個語言")
        .buttonStyle(SwellButtonStyle())
    }
}

/// iOS turns "--" into "—" as you type. Every text field and text view in the app has that turned off when it
/// appears (SwiftUI's fields are these underneath), so "--" is written as it's typed.
enum RawDashes {
    private static var done = false
    /// (the iPad app on a Mac: macOS's grey word suggestions while typing are off in the app. While one shows, macOS
    /// takes the events in a loop of its own, and scrolling just then ended the app, inside UIKit)
    static let onMac = ProcessInfo.processInfo.isiOSAppOnMac || ProcessInfo.processInfo.isMacCatalystApp
    static func install() {
        guard !done else { return }
        done = true
        if onMac { UserDefaults.standard.set(false, forKey: "NSAutomaticInlinePredictionEnabled") }
        swap(UITextField.self, #selector(UITextField.ff_rawDashesMoved))
        swap(UITextView.self, #selector(UITextView.ff_rawDashesMoved))
    }
    /// (the class's didMoveToWindow runs ours too: added to the class itself, so UIView's own isn't touched)
    private static func swap(_ cls: AnyClass, _ mine: Selector) {
        let sel = #selector(UIView.didMoveToWindow)
        guard let orig = class_getInstanceMethod(cls, sel), let new = class_getInstanceMethod(cls, mine) else { return }
        if class_addMethod(cls, sel, method_getImplementation(new), method_getTypeEncoding(new)) {
            class_replaceMethod(cls, mine, method_getImplementation(orig), method_getTypeEncoding(orig))
        } else {
            method_exchangeImplementations(orig, new)
        }
    }
}

extension UITextField {
    @objc func ff_rawDashesMoved() {
        ff_rawDashesMoved()     // (swapped: the original didMoveToWindow)
        if smartDashesType != .no { smartDashesType = .no }
        if RawDashes.onMac && inlinePredictionType != .no { inlinePredictionType = .no }
    }
}

extension UITextView {
    @objc func ff_rawDashesMoved() {
        ff_rawDashesMoved()
        if smartDashesType != .no { smartDashesType = .no }
        if RawDashes.onMac && inlinePredictionType != .no { inlinePredictionType = .no }
    }
}
