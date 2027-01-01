package com.unoki99.fangfang.desktop

import androidx.compose.foundation.background
import androidx.compose.foundation.window.WindowDraggableArea
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.isBackPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.Configuration
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.loadImageBitmap
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.MenuBar
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.unoki99.fangfang.*
import com.unoki99.fangfang.ui.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import java.awt.event.WindowAdapter
import java.awt.event.WindowEvent
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

// 方方詞卡 for Windows and the Mac: the window, with the same screens as the Android app (App(), AppRoot.kt). Esc (or the mouse's
// back button) is Android's back. Started again with a link (fangfangcards://… from the Firefox add-on's 傳到 App), it
// hands the link to the one already open (Links.kt).

/** a short message at the bottom of the window (the words a link brought) */
object Note {
    var text by mutableStateOf<String?>(null)
}

fun main(args: Array<String>) {
    // (the computer version: 瑞典語 and 四川話 too)
    com.unoki99.fangfang.engine.EngineSettings.desktop = true
    FreezeWatch.start()
    // a crash is written down, and shown the next time the program opens (so it can be sent to be fixed)
    val crashFile = File(DesktopContext.filesDir, "last-crash.txt")
    Thread.setDefaultUncaughtExceptionHandler { t, e ->
        try {
            val sw = StringWriter(); e.printStackTrace(PrintWriter(sw))
            crashFile.writeText("${e.javaClass.simpleName}: ${e.message}\n(${t.name})\n" + sw.toString().lines().take(25).joinToString("\n"))
        } catch (_: Throwable) {}
        e.printStackTrace()
    }
    // (already open: the link goes to it, and this one ends)
    if (!Links.firstOne(args)) return

    Prefs.init(DesktopContext)
    // (螢幕讀字: its button in 查詞)
    com.unoki99.fangfang.ui.DesktopHooks.screenRead = { ScreenRead.toggle() }
    // (a mouse: words swell under the pointer, and the lyrics open word by word)
    com.unoki99.fangfang.ui.PointerUI.mouse = true
    // (Windows: its own sizes and plain buttons; Desk.kt)
    Desk.on = !Os.mac
    Store.init(DesktopContext)
    Radio.init(DesktopContext)
    // (YouTube 歌詞: the browser add-on's song, heard on this computer only)
    YtServer.start()
    if (crashFile.exists()) {
        val t = try { crashFile.readText().take(1500) } catch (_: Exception) { "" }
        crashFile.delete()
        if (t.isNotBlank()) Store.zhError = "上次當掉了：\n$t"
    }
    Links.pending.addAll(args.filter { it.startsWith("fangfangcards:") })
    if (Os.mac) {
        // (a Mac hands a fangfangcards:// link to the app that's open, instead of starting it with the link)
        try {
            java.awt.Desktop.getDesktop().setOpenURIHandler { e ->
                javax.swing.SwingUtilities.invokeLater { Links.pending.add(e.uri.toString()); Links.version++ }
            }
        } catch (_: Exception) {}
        // (⌘Q: saved and backed up first, as closing the window does)
        try {
            java.awt.Desktop.getDesktop().setQuitHandler { _, r ->
                Quitting.prepare()
                r.performQuit()
            }
        } catch (_: Exception) {}
    }

    // the window's icon: the usual dark one or the light one (設定 → 顏色與外觀 → App 圖示)
    fun loadIcon(name: String) = try { Thread.currentThread().contextClassLoader.getResourceAsStream(name)?.use { BitmapPainter(loadImageBitmap(it)) } } catch (_: Exception) { null }
    val darkIcon = loadIcon("icon.png")
    // (each theme's too: picked in 設定, the window's (and the Dock's) changes at once)
    val icons = HashMap<Int, BitmapPainter?>()
    com.unoki99.fangfang.AppIcon.set(com.unoki99.fangfang.Prefs.appIcon.value)

    application {
        val iconAt = com.unoki99.fangfang.Prefs.appIcon.value
        val icon = icons.getOrPut(iconAt) { loadIcon(com.unoki99.fangfang.AppIcon.file(iconAt)) } ?: darkIcon
        // (as it was left last time; the first time 1280 × 880; never bigger than the screen without the taskbar)
        val place = remember { WindowPlace.start() }
        val state = rememberWindowState(placement = if (place.full) androidx.compose.ui.window.WindowPlacement.Maximized else androidx.compose.ui.window.WindowPlacement.Floating,
            size = DpSize(place.w.dp, place.h.dp), position = WindowPosition(place.x.dp, place.y.dp))
        LaunchedEffect(state) {
            androidx.compose.runtime.snapshotFlow { Triple(state.placement, state.size, state.position) }.collectLatest { (p, s, at) ->
                delay(600)
                WindowPlace.keep(p == androidx.compose.ui.window.WindowPlacement.Maximized, p == androidx.compose.ui.window.WindowPlacement.Floating, s.width.value, s.height.value,
                    (at as? WindowPosition.Absolute)?.x?.value, (at as? WindowPosition.Absolute)?.y?.value)
            }
        }
        fun quit() {
            Quitting.prepare()
            exitApplication()
        }
        Window(onCloseRequest = ::quit, state = state, title = "方方詞卡", icon = icon,
            // (歌詞對時's 對時間 open: its keys first, before any button or field: 空白鍵, Enter, ↑ ↓, Backspace, Ctrl+Z)
            onPreviewKeyEvent = { e -> EditorKeys.handler?.invoke(e) ?: false },
            // (Escape: back. ← →: the card deck on screen swiped, like its buttons; not when a text field has them)
            onKeyEvent = { e ->
                // (⇧ pressed and let go by itself, nothing typed with it: the top card's 詳細 open / closed, as on the iPad)
                val shiftKey = e.key == Key.ShiftLeft || e.key == Key.ShiftRight
                if (e.type == KeyEventType.KeyDown) LoneShift.down = shiftKey && !e.isCtrlPressed && !e.isMetaPressed && !e.isAltPressed
                if (e.type == KeyEventType.KeyUp && shiftKey) { val lone = LoneShift.down; LoneShift.down = false; if (lone) SwipeKeys.shift() else false }
                else if (e.type != KeyEventType.KeyDown) false
                else when (e.key) {
                    Key.Escape -> Back.go()
                    Key.DirectionLeft -> SwipeKeys.arrow(false)
                    Key.DirectionRight -> SwipeKeys.arrow(true)
                    Key.DirectionDown -> SwipeKeys.down()
                    // (⌫: the last card back, as on the iPad; ⇧ by itself: see below)
                    Key.Backspace -> SwipeKeys.back()
                    // (P: the top card's sound; not with ⌘ / Ctrl, not while typing: a text field has the key then)
                    Key.P -> if (!e.isCtrlPressed && !e.isMetaPressed && !e.isAltPressed) SwipeKeys.play() else false
                    // (⌘+ ⌘− ⌘0 / Ctrl: the app's text size bigger, smaller, back to 100%, as on the iPad and the Mac)
                    Key.Equals, Key.Plus, Key.NumPadAdd -> if (e.isCtrlPressed && Desk.on) { Desk.step(1); true } else if (e.isCtrlPressed || e.isMetaPressed) {
                        Prefs.textSize.value = (Prefs.textSize.value + 1).coerceAtMost(TextSize.names.size - 1); true } else false
                    Key.Minus, Key.NumPadSubtract -> if (e.isCtrlPressed && Desk.on) { Desk.step(-1); true } else if (e.isCtrlPressed || e.isMetaPressed) {
                        Prefs.textSize.value = (Prefs.textSize.value - 1).coerceAtLeast(0); true } else false
                    Key.Zero, Key.NumPad0 -> if (e.isCtrlPressed && Desk.on) { Prefs.deskZoom.value = Desk.USUAL; true } else if (e.isCtrlPressed || e.isMetaPressed) { Prefs.textSize.value = 0; true } else false
                    // (⌘F / Ctrl+F: the cursor into the search field on screen)
                    Key.F -> if (e.isCtrlPressed || e.isMetaPressed) SearchFocus.focus() else false
                    // (Ctrl+⇧R: 螢幕讀字; the Mac's ⌘⇧R is its menu's)
                    Key.R -> if (!Os.mac && e.isCtrlPressed && e.isShiftPressed) { ScreenRead.toggle(); true } else false
                    else -> false
                }
            }) {
            FilePick.window = window
            Links.window = window
            // (the Mac's menu bar: 工具 → 螢幕讀字, ⌘⇧R)
            if (Os.mac) MenuBar {
                Menu(tr("工具")) {
                    Item(if (ScreenRead.on) tr("關掉螢幕讀字") else tr("螢幕讀字"),
                        shortcut = androidx.compose.ui.input.key.KeyShortcut(Key.R, meta = true, shift = true), onClick = { ScreenRead.toggle() })
                }
            }
            // (the window left: saved, and the backup folder written; coming back: the other devices' read)
            DisposableEffect(window) {
                var lastSync = 0L
                val l = object : WindowAdapter() {
                    override fun windowGainedFocus(e: WindowEvent?) {
                        if (!Store.loaded) return
                        val now = System.currentTimeMillis()
                        // (away from the window: a backup folder iCloud keeps can take long to read, and the window froze)
                        if (now - lastSync > 120_000) { lastSync = now; FocusWork.run { try { Backup.syncNow() } catch (_: Exception) {}; javax.swing.SwingUtilities.invokeLater { BrowserImport.apply() } } }
                    }
                    override fun windowLostFocus(e: WindowEvent?) {
                        if (!Store.loaded) return
                        val text = try { Store.progressJson() } catch (_: Exception) { null } ?: return
                        FocusWork.run { try { Store.writeProgress(text) } catch (_: Exception) {} }
                    }
                }
                window.addWindowFocusListener(l)
                onDispose { window.removeWindowFocusListener(l) }
            }
            // links that came (at the start, or from a second start), once the words are loaded
            LaunchedEffect(Store.loaded, Links.version) {
                if (Store.loaded) Links.takeAll()
            }
            // (Windows: 介面大小; the window's size in the app's units goes with it)
            val dens = androidx.compose.ui.platform.LocalDensity.current
            val zoom = Desk.zoom()
            CompositionLocalProvider(androidx.compose.ui.platform.LocalDensity provides androidx.compose.ui.unit.Density(dens.density * zoom, dens.fontScale)) { BoxWithConstraints(Modifier.fillMaxSize().pointerInput(Unit) {
                awaitPointerEventScope {
                    while (true) {
                        val e = awaitPointerEvent(PointerEventPass.Initial)
                        if (e.type == PointerEventType.Press && e.buttons.isBackPressed) Back.go()
                    }
                }
            }) {
                val conf = Configuration(maxWidth.value.toInt(), maxHeight.value.toInt())
                CompositionLocalProvider(LocalConfiguration provides conf) {
                    App()
                }
                Note.text?.let { t ->
                    LaunchedEffect(t) { delay(3500); Note.text = null }
                    Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 96.dp).clip(RoundedCornerShape(14.dp))
                        .background(T.fn).border(1.5.dp, T.fnEdge, RoundedCornerShape(14.dp)).padding(horizontal = 18.dp, vertical = 10.dp)) {
                        Txt(t, ff(FF.Body), T.glyph)
                    }
                }
            } }
        }
        // 螢幕讀字: a frame over the screen's words, and the lines read from it to click (ScreenRead.kt)
        ScreenReadWindows(icon)
        // 浮動歌詞: the line being sung in a small window of its own, over everything (drag it anywhere)
        if (UI.lyricsFloat) {
            val fs = rememberWindowState(size = DpSize(floatingLyricsWidth().dp, floatingLyricsHeight().dp), position = WindowPosition(Alignment.BottomCenter))
            // (just as tall as its lines, for the letters' size and the reading set in YouTube 歌詞; a word clicked: taller,
            // sliding down to show its entry, and kept on the screen)
            val wantH = floatingLyricsHeight() + if (FloatWord.key != null) FLOAT_DICT_HEIGHT else 0f
            val h by androidx.compose.animation.core.animateFloatAsState(wantH, androidx.compose.animation.core.tween(260), label = "float")
            LaunchedEffect(h, Prefs.lyricsFloatWidth.value) {
                // (the width set in YouTube 歌詞; the height the lines' own: smaller letters, a smaller window too)
                fs.size = DpSize(floatingLyricsWidth().dp, h.dp)
                val p = fs.position
                if (p is WindowPosition.Absolute) {
                    val screen = java.awt.GraphicsEnvironment.getLocalGraphicsEnvironment().maximumWindowBounds
                    // (the screen in the same units as the window's: Java gives them already scaled)
                    val bottom = (screen.y + screen.height).toFloat()
                    if (p.y.value + h > bottom) fs.position = WindowPosition(p.x, maxOf(0f, bottom - h).dp)
                }
            }
            Window(onCloseRequest = { UI.lyricsFloat = false; FloatWord.key = null }, state = fs, title = "浮動歌詞", icon = icon,
                alwaysOnTop = true, undecorated = true, transparent = true, resizable = false, onPreviewKeyEvent = { floatSpaceKey(it) }) {
                // (over full-screen apps too, on the Mac)
                LaunchedEffect(Unit) { delay(300); MacFloat.over(window) }
                WindowDraggableArea(Modifier.fillMaxSize()) {
                    FloatingLyrics { UI.lyricsFloat = false }
                }
            }
        }
    }
}

/** where the window is and how big, kept for the next time. In the same units as the window's own: Java gives the screen
 *  already scaled (a 1920 × 1080 laptop at 150 % is 1280 × 720, less the taskbar: 1280 × 880 didn't fit) */
private class WindowPlace(val w: Float, val h: Float, val x: Float, val y: Float, val full: Boolean) {
    companion object {
        private const val KEY = "desktopWindow"
        fun start(): WindowPlace {
            val b = try { java.awt.GraphicsEnvironment.getLocalGraphicsEnvironment().maximumWindowBounds } catch (_: Exception) { java.awt.Rectangle(0, 0, 1280, 800) }
            val kept = Prefs.sp.getString(KEY, null)?.split(",")?.mapNotNull { it.toFloatOrNull() }?.takeIf { it.size == 5 }
            // (the first time: a little room left around it)
            val w = (kept?.get(0) ?: minOf(1280f, b.width * 0.94f)).coerceIn(minOf(420f, b.width.toFloat()), b.width.toFloat())
            val h = (kept?.get(1) ?: minOf(880f, b.height * 0.94f)).coerceIn(minOf(420f, b.height.toFloat()), b.height.toFloat())
            // (all of it on the screen, also when it was on another one that isn't there now)
            val x = (kept?.get(2) ?: (b.x + (b.width - w) / 2)).coerceIn(b.x.toFloat(), b.x + b.width - w)
            val y = (kept?.get(3) ?: (b.y + (b.height - h) / 2)).coerceIn(b.y.toFloat(), b.y + b.height - h)
            return WindowPlace(w, h, x, y, kept?.get(4) == 1f)
        }
        /** (maximized: only that; its size and place as a window stay what they were) */
        fun keep(full: Boolean, floating: Boolean, w: Float, h: Float, x: Float?, y: Float?) {
            val old = Prefs.sp.getString(KEY, null)?.split(",")?.takeIf { it.size == 5 }
            val v = if (floating && x != null && y != null) listOf(w, h, x, y).map { it.toString() } else old?.take(4) ?: return
            Prefs.sp.edit().putString(KEY, (v + if (full) "1" else "0").joinToString(",")).apply()
        }
    }
}

/** when the program stops answering (the window frozen) for 8 seconds: what every part of it was doing is written to
 *  freeze-….txt next to the progress (~/Library/Application Support/FangfangCards on a Mac, %LOCALAPPDATA%\FangfangCards on
 *  Windows), to send to be fixed. The last 3 are kept */
object FreezeWatch {
    @Volatile private var answered = System.currentTimeMillis()
    @Volatile private var written = 0L
    fun start() {
        Thread({
            while (true) {
                try {
                    Thread.sleep(2000)
                    javax.swing.SwingUtilities.invokeLater { answered = System.currentTimeMillis() }
                    val now = System.currentTimeMillis()
                    if (now - answered > 8000 && now - written > 60000) { written = now; write(now - answered) }
                } catch (_: Throwable) {}
            }
        }, "freeze-watch").apply { isDaemon = true }.start()
    }
    private fun write(ms: Long) {
        val dir = DesktopContext.base.apply { mkdirs() }
        val f = File(dir, "freeze-" + java.text.SimpleDateFormat("yyyyMMdd-HHmmss").format(java.util.Date()) + ".txt")
        val sb = StringBuilder("方方詞卡 stopped answering for ${ms / 1000} s (${Os.name})\n\n")
        // (the window's thread first: the one that's stuck)
        val all = Thread.getAllStackTraces().entries.sortedBy { if (it.key.name.startsWith("AWT-EventQueue")) 0 else 1 }
        for ((t, st) in all) {
            sb.append("\"").append(t.name).append("\" ").append(t.state).append('\n')
            for (e in st.take(60)) sb.append("    at ").append(e).append('\n')
            sb.append('\n')
        }
        try {
            f.writeText(sb.toString())
            dir.listFiles { x -> x.name.startsWith("freeze-") }?.sortedByDescending { it.name }?.drop(3)?.forEach { it.delete() }
        } catch (_: Exception) {}
    }
}

/** what switching to and from the window does (saving, the backup folder): one thing at a time, away from the window */
object FocusWork {
    private val pool = java.util.concurrent.Executors.newSingleThreadExecutor { r -> Thread(r, "focus-work").apply { isDaemon = true } }
    fun run(f: () -> Unit) { pool.execute(f) }
}

/** quitting quickly: saved, this computer's backup file written (at most 3 seconds), the radio stopped; and the
 *  program ended for sure 2 seconds later (something still running kept it open a long while) */
object Quitting {
    fun prepare() {
        try { Store.saveNow() } catch (_: Exception) {}
        val t = Thread({ try { Backup.writeOwn() } catch (_: Exception) {} }, "quit-backup").apply { isDaemon = true; start() }
        try { t.join(3000) } catch (_: Exception) {}
        try { Radio.stop() } catch (_: Exception) {}
        Thread({ try { Thread.sleep(2000) } catch (_: Exception) {}; Runtime.getRuntime().halt(0) }, "quit-end").apply { isDaemon = true; start() }
    }
}

/** a ⇧ pressed with nothing else since (for 新詞's 詳細) */
private object LoneShift { var down = false }
