import org.jetbrains.compose.desktop.application.dsl.TargetFormat

// 方方詞卡 for Windows (Compose for Desktop). The screens, the dictionaries' code and the practice are the Android
// app's own files (../android/app/src/main/java), shared, not copied; only what's Android's own has a Windows version
// here (src/main/kotlin): the window, sound, the radio's player, the backup folder, the converters' runner (Node.js),
// and small stand-ins for the few Android classes the shared screens use (src/main/kotlin/shim: the clipboard, file
// pickers, the settings file, fonts).
plugins {
    kotlin("jvm") version "2.0.21"
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.21"
    id("org.jetbrains.compose") version "1.7.3"
}

val shared = "../android/app/src/main"

sourceSets {
    main {
        kotlin {
            srcDir("$shared/java")
            // (Android's own: each has its Windows version in src/main/kotlin, with the same name, or isn't needed on
            // Windows; only the Android folder's copies are left out)
            val androidOnly = setOf("MainActivity.kt", "LookupActivity.kt", "LockWord.kt", "Radio.kt", "Backup.kt",
                "BrowserLink.kt", "WidgetBridge.kt", "JsRunner.kt", "ZhSpeech.kt", "AppIcon.kt", "BgPhoto.kt", "KaraokePlatform.kt")
            exclude { e ->
                val path = e.file.path.replace('\\', '/')
                path.contains("/android/app/src/main/java/") && (e.name in androidOnly || path.contains("/fangfang/widget/"))
            }
        }
        resources {
            // the English of the app's text, the converters (install/*.js) and the fonts; not the dictionaries (they're
            // made on this computer by install-windows.bat and read from %LOCALAPPDATA%\FangfangCards\data)
            srcDir("$shared/assets")
            srcDir("$shared/res/font")
            include("ui_en.json", "help.json", "grammar_course.json", "grammar_ja.json", "grammar_sv.json", "listen_zh.json", "ultimate_zh.json", "install/**", "*.ttf", "icon.png", "icon-*.png")
        }
    }
}

dependencies {
    implementation(compose.desktop.currentOs)
    implementation(compose.material3)
    implementation(compose.materialIconsExtended)
    // (the main thread for the shared code's coroutines: Swing's, the same version as the core library; see below)
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-swing:1.9.0")
    // (Android has these built in)
    implementation("org.json:json:20240303")
    // (一起玩 and 詞龍 over the internet: the relay's WebSocket, the same as Android's)
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    // (.xz: 華語's 《重編國語辭典修訂本》 comes packed that way)
    implementation("org.tukaani:xz:1.10")
    // mp3 (the recordings, 鬥拍字, radio streams) through Java Sound
    implementation("com.googlecode.soundlibs:mp3spi:1.9.5.4")
    // AAC (radio stations that send AAC, or HLS with AAC in it)
    // (de.sfuhrm: the JAAD decoder as published on Maven Central; the same classes, net.sourceforge.jaad)
    implementation("de.sfuhrm:jaad:0.8.7")
    // (the Mac: 螢幕讀字's and 浮動歌詞's windows over full-screen games too, through the Objective-C runtime: MacFloat.kt)
    implementation("net.java.dev.jna:jna:5.14.0")
    // (卡拉 OK's microphones: finding each other on the Wi-Fi, Bonjour / DNS-SD, the same as the phones)
    implementation("org.jmdns:jmdns:3.5.9")
}

// (made with the Java install-windows.bat found, 17–23; the program runs on Java 17 or newer)
java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}
// every kotlinx-coroutines library at one version: a newer core (brought by Compose) with an older Swing part made
// "Module with the Main dispatcher is missing" when the program started
configurations.all {
    resolutionStrategy.eachDependency {
        if (requested.group == "org.jetbrains.kotlinx" && requested.name.startsWith("kotlinx-coroutines")) useVersion("1.9.0")
    }
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
}

compose.desktop {
    application {
        mainClass = "com.unoki99.fangfang.desktop.MainKt"
        jvmArgs += listOf("-Xss16m", "-Dfile.encoding=UTF-8", "-Dsun.stdout.encoding=UTF-8")
        // (MacFloat.kt: the Mac's window behind a Java window, reached through Java's own parts)
        jvmArgs += listOf("--add-opens=java.desktop/sun.awt=ALL-UNNAMED", "--add-opens=java.desktop/sun.lwawt=ALL-UNNAMED",
            "--add-opens=java.desktop/sun.lwawt.macosx=ALL-UNNAMED")
        nativeDistributions {
            targetFormats(TargetFormat.Msi, TargetFormat.Dmg)
            packageName = "FangfangCards"
            packageVersion = "1.0.0"
            description = "方方詞卡"
            vendor = "Unoki99"
            // (every part of Java: HTTPS, locales, sound)
            includeAllModules = true
            // the Mac: the same program as a Mac app (install-mac.sh builds it on the Mac and puts it in Applications).
            // fangfangcards:// links (the Firefox add-on's 傳到 App) open it, as on Windows
            macOS {
                iconFile.set(project.file("icon.icns"))
                bundleID = "com.unoki99.fangfangcards.desktop"
                appCategory = "public.app-category.education"
                infoPlist {
                    extraKeysRawXml = """
                        <key>CFBundleURLTypes</key>
                        <array><dict>
                            <key>CFBundleURLName</key><string>方方詞卡</string>
                            <key>CFBundleURLSchemes</key><array><string>fangfangcards</string></array>
                        </dict></array>
                        <key>NSHighResolutionCapable</key><true/>
                        <key>NSMicrophoneUsageDescription</key><string>卡拉 OK：把這台當麥克風。Karaoke: this computer as a microphone.</string>
                        <key>NSLocalNetworkUsageDescription</key><string>卡拉 OK：找同一個 Wi-Fi 上的麥克風和卡拉 OK。Karaoke: finds microphones and karaoke on the same Wi-Fi.</string>
                        <key>NSBonjourServices</key><array><string>_ffkaraoke._tcp</string></array>
                    """
                }
            }
            windows {
                iconFile.set(project.file("icon.ico"))
                menuGroup = "方方詞卡"
                shortcut = true
                perUserInstall = true
                upgradeUuid = "5b0b8f3e-8a4f-4c39-9a3e-3f2a9c1d7e41"
            }
        }
    }
}
