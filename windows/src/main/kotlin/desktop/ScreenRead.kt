package com.unoki99.fangfang.desktop

import com.unoki99.fangfang.foreign
import com.unoki99.fangfang.ZhMeaning
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.window.WindowDraggableArea
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.TextButton
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.ApplicationScope
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.WindowScope
import androidx.compose.ui.window.rememberWindowState
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.TwEnglish
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.ui.text.style.TextOverflow
import com.unoki99.fangfang.engine.Simp
import com.unoki99.fangfang.engine.Zhuyin
import com.unoki99.fangfang.engine.cps
import com.unoki99.fangfang.engine.firstCp
import com.unoki99.fangfang.tr
import com.unoki99.fangfang.ui.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.awt.Rectangle
import java.awt.Robot
import java.awt.image.BufferedImage
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import javax.imageio.ImageIO

// MARK: - 螢幕讀字: the words on the screen (a game's lines, a video's subtitles) read from the screen's pixels, and shown
// as lines to click
//
// Two windows over everything: a frame put over where the text comes up (its inside see-through: clicks go through to
// what's under it), and the lines read from it, each word clickable for its entry, 認識 / 不熟 / 收藏, as in 浮動歌詞.
// It only looks at the screen, as a screen recording does: nothing is read from, put into or sent to another program.
// The characters are read by the computer itself (the Mac: Apple's Vision; Windows: Windows' own OCR), or by Gemini.

object ScreenRead {
    /** the two windows open */
    var on by mutableStateOf(false)
    /** reading (or paused: the windows stay, nothing is read) */
    var running by mutableStateOf(true)
    /** what's been read, the newest last */
    val lines = mutableStateListOf<String>()
    /** a word clicked: its entry */
    var word by mutableStateOf<String?>(null)
    var wordZh by mutableStateOf(false)
    /** a problem to show (no permission, no Chinese OCR…) */
    var status by mutableStateOf<String?>(null)
    /** 0: the computer's own reading; 1: Gemini */
    var engine by mutableIntStateOf(Settings.int("engine", 0))
    /** a short meaning under each word not marked 認識 (as the add-on does on pages) */
    var glosses by mutableStateOf(Settings.int("glosses", 1) == 1)
    /** 簡體 read turned into 繁體 (the dictionary's) */
    var toTrad by mutableStateOf(Settings.int("toTrad", 1) == 1)
    /** where the lines' window is (the word's entry opens beside it) */
    @Volatile var linesBox: Rectangle? = null
    /** the frame's inside, on the screen (Java's units) */
    @Volatile var area: Rectangle? = null

    fun toggle() { on = !on; if (on) { running = true; status = null } else { word = null; Ocr.stop() } }

    /** what's kept between times: the frame's place, the engine */
    object Settings {
        private val f get() = File(DesktopContext.base, "screen-read.txt")
        private val map: MutableMap<String, String> by lazy {
            try { f.readLines().mapNotNull { l -> l.split('=', limit = 2).takeIf { it.size == 2 }?.let { it[0] to it[1] } }.toMap().toMutableMap() }
            catch (_: Exception) { mutableMapOf() }
        }
        fun int(k: String, d: Int) = map[k]?.toIntOrNull() ?: d
        fun set(k: String, v: Int) {
            map[k] = v.toString()
            try { f.parentFile.mkdirs(); f.writeText(map.entries.joinToString("\n") { "${it.key}=${it.value}" }) } catch (_: Exception) {}
        }
    }

    /** the loop: the frame's inside looked at a few times a second, and read whenever it changed. In a game the
     *  picture behind the words never stands still (it moved all the time, and waiting for it to stop meant nothing
     *  was ever read but a still loading screen's "100%"), so it's the words that have to stay the same: a text read
     *  the same twice running is taken (a line typed out letter by letter: once it's all there). Gemini, which costs
     *  a question each time: only when the picture has stood still a moment, or every few seconds */
    suspend fun loop() = withContext(Dispatchers.IO) {
        val robot = try { Robot() } catch (e: Exception) { status = tr("這台電腦不能截取畫面。"); return@withContext }
        var lastRead: IntArray? = null
        var lastSig: IntArray? = null
        var still = 0L
        var lastAt = 0L
        var pending: String? = null
        var blankShown = false
        while (isActive) {
            delay(300)
            val r = area ?: continue
            if (!running || r.width < 20 || r.height < 12) continue
            val img = capture(robot, r) ?: continue
            val sig = signature(img)
            val now = System.currentTimeMillis()
            if (lastSig == null || differs(lastSig, sig)) still = now
            lastSig = sig
            // (nothing new since the last reading: nothing to do)
            if (lastRead != null && !differs(lastRead, sig) && pending == null) continue
            val gemini = engine == 1
            if (gemini && now - still < 600 && now - lastAt < 4000) continue
            if (!gemini && now - lastAt < 650) continue
            // (all one colour: nothing on it, or the Mac not letting this program see other windows)
            if (sig.max() - sig.min() < 6) {
                if (Os.mac && !blankShown) { blankShown = true; status = tr("看不到畫面：到「系統設定 → 隱私權與安全性 → 螢幕與系統錄音」打開方方詞卡（電腦版），再重新打開它。") }
                continue
            }
            lastAt = now; lastRead = sig
            val got = try { if (gemini) Gemini.readImage(png(img)) else Ocr.read(img) } catch (e: Exception) {
                status = if (gemini) Gemini.message(e) else (e.message ?: tr("讀不出來。")); continue
            }
            if (status != null && got.isNotEmpty()) status = null
            val t = joined(got)
            if (t.isEmpty()) { pending = null; continue }
            // (Gemini's answer is taken at once; the computer's own reading when it says the same twice)
            if (gemini || t == pending) { add(t); pending = null } else pending = t
        }
    }

    /** the frame's inside: at the screen's full sharpness (a Retina screen's every pixel), for the reading */
    private fun capture(robot: Robot, r: Rectangle): BufferedImage? = try {
        val m = robot.createMultiResolutionScreenCapture(r)
        val best = m.resolutionVariants.maxByOrNull { it.getWidth(null) * it.getHeight(null) } ?: return null
        val w = best.getWidth(null); val h = best.getHeight(null)
        val out = BufferedImage(w, h, BufferedImage.TYPE_INT_RGB)
        out.createGraphics().apply { drawImage(best, 0, 0, null); dispose() }
        out
    } catch (_: Exception) { null }

    /** a small grey picture of it, to see whether it changed */
    private fun signature(img: BufferedImage): IntArray {
        val w = 48; val h = 16
        val out = IntArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            val p = img.getRGB(x * img.width / w, y * img.height / h)
            out[y * w + x] = ((p shr 16 and 0xff) * 3 + (p shr 8 and 0xff) * 6 + (p and 0xff)) / 10
        }
        return out
    }
    private fun differs(a: IntArray, b: IntArray): Boolean {
        var n = 0
        for (i in a.indices) if (kotlin.math.abs(a[i] - b[i]) > 18) n++
        return n > a.size / 120
    }
    private fun png(img: BufferedImage): ByteArray = java.io.ByteArrayOutputStream().also { ImageIO.write(img, "png", it) }.toByteArray()

    /** what was read, as one text: Chinese lines put together without spaces (a line that wrapped is one sentence),
     *  簡體 turned into 繁體 when that's chosen */
    private fun joined(got: List<String>): String {
        val all = got.joinToString("")
        val han = all.cps().count { Zhuyin.isHan(it.firstCp()) }
        var t = (if (han * 2 >= all.length) all else got.joinToString(" ")).trim()
        if (toTrad) t = t.cps().joinToString("") { c -> Simp.reverse(c.firstCp())?.let { String(Character.toChars(it)) } ?: c }
        return t
    }

    /** a text taken: the same again left out; the same line read again further along (typed out letter by letter):
     *  the one before replaced */
    private suspend fun add(t: String) {
        withContext(Dispatchers.Main) {
            val prev = lines.lastOrNull()
            when {
                prev == t -> {}
                prev != null && t.startsWith(prev) -> lines[lines.size - 1] = t
                else -> { lines.add(t); while (lines.size > 40) lines.removeAt(0) }
            }
        }
    }
}

/** the computer's own text reading, as a helper program kept running (a picture's path in, its lines out as JSON) */
object Ocr {
    private var proc: Process? = null
    private var input: OutputStreamWriter? = null
    private var output: BufferedReader? = null

    @Synchronized fun stop() { try { proc?.destroy() } catch (_: Exception) {}; proc = null; input = null; output = null }

    @Synchronized fun read(img: BufferedImage): List<String> {
        val p = proc?.takeIf { it.isAlive } ?: start()
        val f = File(DesktopContext.base, "screen-read.png")
        ImageIO.write(img, "png", f)
        input!!.write(f.absolutePath + "\n"); input!!.flush()
        val l = output!!.readLine() ?: run { stop(); throw Exception(tr("讀字的小程式停了。")) }
        if (l == "NOLANG") throw Exception(tr("Windows 還沒有中文的文字辨識：設定 → 時間與語言 → 語言與地區 → 中文 → 語言選項，裝「光學字元辨識」；或改用 Gemini。"))
        val a = JSONArray(l)
        if (!p.isAlive) stop()
        return (0 until a.length()).map { a.optString(it) }.filter { it.isNotBlank() }
    }

    private fun start(): Process {
        val dir = File(DesktopContext.base, "bin").apply { mkdirs() }
        val p = if (Os.mac) {
            // (a small Swift program using Apple's Vision, made on this Mac the first time: Xcode's swiftc)
            val bin = File(dir, "fangfang-ocr")
            val src = File(dir, "fangfang-ocr.swift")
            if (!bin.exists() || src.readTextOrNull() != SWIFT) {
                src.writeText(SWIFT)
                val c = ProcessBuilder("xcrun", "swiftc", "-O", "-o", bin.absolutePath, src.absolutePath).redirectErrorStream(true).start()
                val log = c.inputStream.bufferedReader().readText()
                if (c.waitFor() != 0 || !bin.exists()) throw Exception(tr("做不出讀字的小程式（要有 Xcode）：") + log.take(200))
            }
            ProcessBuilder(bin.absolutePath).start()
        } else {
            // (Windows' own OCR, through PowerShell)
            val ps = File(dir, "fangfang-ocr.ps1")
            if (ps.readTextOrNull() != PS) ps.writeText("\uFEFF" + PS)
            ProcessBuilder("powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ps.absolutePath).start()
        }
        proc = p
        input = OutputStreamWriter(p.outputStream, Charsets.UTF_8)
        output = BufferedReader(InputStreamReader(p.inputStream, Charsets.UTF_8))
        return p
    }

    private fun File.readTextOrNull() = try { readText().removePrefix("\uFEFF") } catch (_: Exception) { null }

    private val SWIFT = """
        import Foundation
        import Vision
        import AppKit
        setvbuf(stdout, nil, _IOLBF, 0)
        while let path = readLine() {
            var out: [String] = []
            if let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
                req.usesLanguageCorrection = true
                try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
                let obs = (req.results ?? []).sorted { a, b in
                    abs(a.boundingBox.midY - b.boundingBox.midY) > 0.02 ? a.boundingBox.midY > b.boundingBox.midY : a.boundingBox.minX < b.boundingBox.minX
                }
                out = obs.compactMap { ${'$'}0.topCandidates(1).first?.string }
            }
            let d = (try? JSONSerialization.data(withJSONObject: out)) ?? Data("[]".utf8)
            print(String(data: d, encoding: .utf8) ?? "[]")
        }
    """.trimIndent()

    private val PS = """
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        [Console]::InputEncoding = [Text.Encoding]::UTF8
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        ${'$'}null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
        ${'$'}null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
        ${'$'}null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
        ${'$'}null = [Windows.Globalization.Language, Windows.Globalization, ContentType = WindowsRuntime]
        ${'$'}asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { ${'$'}_.Name -eq 'AsTask' -and ${'$'}_.GetParameters().Count -eq 1 -and ${'$'}_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        function Await(${'$'}op, [Type]${'$'}t) { ${'$'}task = ${'$'}asTask.MakeGenericMethod(${'$'}t).Invoke(${'$'}null, @(${'$'}op)); ${'$'}task.Wait(-1) | Out-Null; ${'$'}task.Result }
        ${'$'}engine = ${'$'}null
        foreach (${'$'}l in @('zh-Hant-TW', 'zh-TW', 'zh-Hant', 'zh-Hans-CN', 'zh-CN', 'zh-Hans')) {
            try { ${'$'}e = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new(${'$'}l)); if (${'$'}e) { ${'$'}engine = ${'$'}e; break } } catch {}
        }
        while (${'$'}true) {
            ${'$'}p = [Console]::In.ReadLine()
            if (${'$'}p -eq ${'$'}null) { break }
            if (-not ${'$'}engine) { [Console]::Out.WriteLine('NOLANG'); [Console]::Out.Flush(); continue }
            try {
                ${'$'}f = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync(${'$'}p)) ([Windows.Storage.StorageFile])
                ${'$'}s = Await (${'$'}f.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
                ${'$'}d = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync(${'$'}s)) ([Windows.Graphics.Imaging.BitmapDecoder])
                ${'$'}b = Await (${'$'}d.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
                ${'$'}r = Await (${'$'}engine.RecognizeAsync(${'$'}b)) ([Windows.Media.Ocr.OcrResult])
                ${'$'}lines = @(${'$'}r.Lines | ForEach-Object { (${'$'}_.Words | ForEach-Object { ${'$'}_.Text }) -join '' })
                ${'$'}s.Dispose()
                [Console]::Out.WriteLine((ConvertTo-Json -Compress -InputObject ${'$'}lines))
            } catch { [Console]::Out.WriteLine('[]') }
            [Console]::Out.Flush()
        }
    """.trimIndent()
}

/** the two windows (opened from the menu: 工具 → 螢幕讀字) */
@Composable
fun ApplicationScope.ScreenReadWindows(icon: androidx.compose.ui.graphics.painter.Painter?) {
    if (!ScreenRead.on) return
    LaunchedEffect(Unit) { ScreenRead.loop() }
    // the frame: put it over where the text comes up
    val fx = ScreenRead.Settings.int("fx", -1); val fy = ScreenRead.Settings.int("fy", -1)
    val frame = rememberWindowState(
        size = DpSize(ScreenRead.Settings.int("fw", 760).dp, ScreenRead.Settings.int("fh", 170).dp),
        position = if (fx >= 0) WindowPosition(fx.dp, fy.dp) else WindowPosition(Alignment.Center))
    Window(onCloseRequest = { ScreenRead.toggle() }, state = frame, title = tr("螢幕讀字：框"), icon = icon,
        alwaysOnTop = true, undecorated = true, transparent = true, resizable = true, focusable = false) {
        // (over full-screen games too: MacFloat.kt; where its inside is on the screen, as it moves or changes size)
        LaunchedEffect(Unit) { delay(300); MacFloat.over(window) }
        LaunchedEffect(Unit) {
            while (true) {
                val b = window.bounds
                ScreenRead.area = Rectangle(b.x + BORDER, b.y + HANDLE, b.width - BORDER * 2, b.height - HANDLE - BORDER)
                delay(250)
            }
        }
        DisposableEffect(Unit) {
            onDispose {
                val b = window.bounds
                ScreenRead.Settings.set("fx", b.x); ScreenRead.Settings.set("fy", b.y)
                ScreenRead.Settings.set("fw", b.width); ScreenRead.Settings.set("fh", b.height)
                ScreenRead.area = null
            }
        }
        FrameView(window)
    }
    // the lines read, to click (it keeps the size you give it)
    val lines = rememberWindowState(size = DpSize(620.dp, 300.dp), position = WindowPosition(Alignment.BottomEnd))
    Window(onCloseRequest = { ScreenRead.toggle() }, state = lines, title = tr("螢幕讀字"), icon = icon,
        alwaysOnTop = true, undecorated = true, transparent = true, resizable = true) {
        // (where it is: the word's entry opens beside it)
        LaunchedEffect(Unit) { delay(300); MacFloat.over(window) }
        LaunchedEffect(Unit) { while (true) { ScreenRead.linesBox = window.bounds; delay(300) } }
        LinesView()
    }
    // a word clicked: its entry in a small window of its own beside the lines (the lines' window stays as it is)
    ScreenRead.word?.let { k ->
        val w = 380; val h = 470
        val at = remember {
            val b = ScreenRead.linesBox
            val screen = java.awt.GraphicsEnvironment.getLocalGraphicsEnvironment().maximumWindowBounds
            if (b == null) WindowPosition(Alignment.Center) else {
                // (to its left, its bottom with the lines' bottom; no room there: to its right)
                val x = if (b.x - w - 10 >= screen.x) b.x - w - 10 else minOf(b.x + b.width + 10, screen.x + screen.width - w)
                val y = (b.y + b.height - h).coerceIn(screen.y, maxOf(screen.y, screen.y + screen.height - h))
                WindowPosition(x.dp, y.dp)
            }
        }
        val ds = rememberWindowState(size = DpSize(w.dp, h.dp), position = at)
        Window(onCloseRequest = { ScreenRead.word = null }, state = ds, title = tr("詞典"), icon = icon,
            alwaysOnTop = true, undecorated = true, transparent = true, resizable = true) {
            LaunchedEffect(Unit) { delay(300); MacFloat.over(window) }
            WordView(k, h)
        }
    }
}

/** the word's entry: 認識 / 不熟 / 收藏 on top, the entry under them; drag it by its top */
@Composable
private fun WindowScope.WordView(k: String, h: Int) {
    Column(Modifier.fillMaxSize().clip(RoundedCornerShape(16.dp)).background(T.bg.copy(alpha = 0.96f)).border(1.dp, T.fnEdge, RoundedCornerShape(16.dp))) {
        WindowDraggableArea(Modifier.fillMaxWidth().height(10.dp)) { Box(Modifier.fillMaxSize()) }
        FloatDict(k, ScreenRead.wordZh, height = (h - 12).toFloat(),
            open = { key, zh -> ScreenRead.word = key; ScreenRead.wordZh = zh },
            close = { ScreenRead.word = null }) {
            Store.rev
            val st = Store.wordStatus(k)
            TextButton(onClick = { Store.setWord(k, if (st == 1) 0 else 1) }) { Text(tr("認識"), color = if (st == 1) T.greenInk else T.muted) }
            TextButton(onClick = { Store.toggleFamiliar(k) }) { Text(tr("熟悉"), color = if (st == 3) T.familiarInk else T.muted) }
            TextButton(onClick = { Store.setWord(k, if (st == 2) 0 else 2) }) { Text(tr("不熟"), color = if (st == 2) T.unknownInk else T.muted) }
            TextButton(onClick = { Store.toggleSaved(k) }) { Text(if (Store.isSaved(k)) tr("已收藏") else tr("收藏"), color = if (Store.isSaved(k)) T.oliveInk else T.muted) }
        }
    }
}

private const val BORDER = 4
private const val HANDLE = 0

/** the frame: a faint edge (drag it to move the frame), a corner to make it bigger or smaller; see-through inside, no
 *  words on it */
@Composable
private fun WindowScope.FrameView(window: java.awt.Window) {
    Box(Modifier.fillMaxSize()) {
        // (only the edge is drawn: the inside, not drawn at all, lets clicks through to what's under it)
        WindowDraggableArea(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxSize().border(BORDER.dp, T.fnEdge.copy(alpha = if (ScreenRead.running) 0.75f else 0.35f), RoundedCornerShape(8.dp)))
        }
        // (the corner: dragged, the frame bigger or smaller)
        Box(Modifier.align(Alignment.BottomEnd).size(14.dp).background(T.fnEdge.copy(alpha = 0.8f), RoundedCornerShape(topStart = 6.dp, bottomEnd = 8.dp))
            .pointerInput(Unit) {
                detectDragGestures { ch, d ->
                    ch.consume()
                    val b = window.bounds
                    window.setSize(maxOf(120, b.width + d.x.toInt()), maxOf(40, b.height + d.y.toInt()))
                }
            })
    }
}

/** the lines read: each word clickable (its entry slides out under them), the newest at the bottom */
@Composable
private fun WindowScope.LinesView() {
    val list = rememberLazyListState()
    var gear by remember { mutableStateOf(false) }
    LaunchedEffect(ScreenRead.lines.size, ScreenRead.lines.lastOrNull()) { if (ScreenRead.lines.isNotEmpty()) list.animateScrollToItem(ScreenRead.lines.size - 1) }
    // (no words on top: the whole window drags it, the few buttons sit small at its top right)
    WindowDraggableArea(Modifier.fillMaxSize()) {
    Column(Modifier.fillMaxSize().clip(RoundedCornerShape(16.dp)).background(T.bg.copy(alpha = 0.92f)).border(1.dp, T.fnEdge, RoundedCornerShape(16.dp))) {
        Row(Modifier.fillMaxWidth().padding(end = 4.dp, top = 2.dp), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
            for ((icon, act) in listOf(
                (if (ScreenRead.running) Icons.Rounded.Pause else Icons.Rounded.PlayArrow) to { ScreenRead.running = !ScreenRead.running },
                Icons.Rounded.DeleteSweep to { ScreenRead.lines.clear() },
                Icons.Rounded.Settings to { gear = !gear },
                Icons.Rounded.Close to { ScreenRead.toggle() })) {
                IconButton(onClick = act, Modifier.size(22.dp)) { Icon(icon, null, tint = T.muted.copy(alpha = 0.7f), modifier = Modifier.size(15.dp)) }
            }
        }
        if (gear) Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("讀字"), ff(FF.Footnote), T.muted)
                for ((v, name) in listOf(0 to (if (Os.mac) tr("Mac 自己讀") else tr("Windows 自己讀")), 1 to "Gemini")) {
                    Chip(name, ScreenRead.engine == v) { ScreenRead.engine = v; ScreenRead.Settings.set("engine", v) }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("詞下面的意思"), ff(FF.Footnote), T.muted)
                Chip(tr("不熟的詞"), ScreenRead.glosses) { ScreenRead.glosses = true; ScreenRead.Settings.set("glosses", 1) }
                Chip(tr("不顯示"), !ScreenRead.glosses) { ScreenRead.glosses = false; ScreenRead.Settings.set("glosses", 0) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("簡體"), ff(FF.Footnote), T.muted)
                Chip(tr("轉成繁體"), ScreenRead.toTrad) { ScreenRead.toTrad = true; ScreenRead.Settings.set("toTrad", 1) }
                Chip(tr("照原樣"), !ScreenRead.toTrad) { ScreenRead.toTrad = false; ScreenRead.Settings.set("toTrad", 0) }
            }
            Txt(tr("只看畫面上的字，像錄影一樣：不讀、不改、也不操作其他程式。Windows 的遊戲要用「無邊框視窗」：獨佔全螢幕時，什麼都蓋不上去。"), ff(FF.Caption), T.muted)
        }
        ScreenRead.status?.let { Txt(it, ff(FF.Footnote), T.unknownInk, Modifier.padding(horizontal = 14.dp, vertical = 4.dp)) }
        CompositionLocalProvider(LocalLyricOpen provides { w: LyricWord -> if (w.key != null) { ScreenRead.word = w.key; ScreenRead.wordZh = w.zh } }) {
            LazyColumn(Modifier.fillMaxWidth().weight(1f).padding(horizontal = 14.dp), state = list,
                verticalArrangement = Arrangement.spacedBy(10.dp), contentPadding = PaddingValues(vertical = 8.dp)) {
                if (ScreenRead.lines.isEmpty()) item {
                    Txt(tr("把另一個框拖到遊戲或影片的字上。字一出來，這裡就會出現，點詞看意思。"), ff(FF.Body), T.muted)
                }
                items(ScreenRead.lines.size) { i ->
                    val newest = i == ScreenRead.lines.size - 1
                    Box(Modifier.fillMaxWidth()) {
                        ScreenLine(ScreenRead.lines[i], if (newest) 24f else 19f, if (newest) T.glyph else T.glyph.copy(alpha = 0.6f))
                    }
                }
            }
        }
    }
    }
}

@Composable
private fun Chip(name: String, on: Boolean, onClick: () -> Unit) {
    Txt(name, ff(FF.Footnote, if (on) FontWeight.SemiBold else null), if (on) T.btnInk else T.glyph,
        Modifier.clip(RoundedCornerShape(50)).border(1.dp, if (on) T.btnEdge else T.fnEdge, RoundedCornerShape(50))
            .clickable(onClick = onClick).padding(horizontal = 10.dp, vertical = 3.dp))
}

/** a line read: its words (clickable), each word you haven't marked 認識 with a short meaning under it, as the add-on
 *  shows them on pages (the meaning in the language 設定 shows them in) */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ScreenLine(line: String, size: Float, color: Color) {
    val zk = listOf(Prefs.zhPlace.value, Prefs.rom.value, Prefs.place.value, Prefs.toneSys.value, Prefs.toneGlow.value)
    val words = remember(line, zk, Store.isZh, Store.lang) { lyricWords(line, "screen-read") }
    if (words.isEmpty()) { Txt(line, sz(size), color); return }
    Store.rev
    val open = LocalLyricOpen.current
    FlowRow(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        for ((i, w) in words.withIndex()) key(i) {
            val key = w.key
            val g = if (key != null && ScreenRead.glosses && !com.unoki99.fangfang.engine.WordMark.knows(Store.wordStatus(key))) remember(key, w.zh, zk) { screenGloss(key, w.zh) } else null
            Column(Modifier.padding(end = 3.dp).then(if (key != null) Modifier.clickable { open?.invoke(w) } else Modifier),
                horizontalAlignment = Alignment.CenterHorizontally) {
                Text(w.text, style = sz(size), color = color)
                if (g != null) Text(g, style = sz(maxOf(10f, size * 0.46f)), color = T.purpleInk, maxLines = 2, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = maxOf(64f, size * 1.05f * w.letters + 16f).dp))
            }
        }
    }
}

/** a word's short meaning: English when 設定 shows that language's meanings in English, else the first meaning (台語:
 *  its 華語 words) */
private fun screenGloss(key: String, zh: Boolean): String? {
    fun short(t: String) = t.substringBefore("\n").substringBefore("。").substringBefore("；").trim().let { if (it.length > 24) it.take(23) + "…" else it }
    if (zh) {
        val z = LyricDicts.forKey(key) ?: Store.zh ?: return null
        val e = z.entry(key) ?: return null
        val en = when (z.lang) { 1 -> ZhMeaning.main; 3 -> Prefs.hakEnglish.value; else -> false }
        if (en) (if (z.lang == 1) e.foreign else e.enList).firstOrNull()?.let { return short(it) }
        return e.senses.firstOrNull()?.text?.let { short(it) } ?: e.enList.firstOrNull()?.let { short(it) }
    }
    val d = Store.dict ?: return null
    if (Prefs.twEnglish.value) TwEnglish.meanings(key).firstOrNull()?.let { return short(it) }
    d.gl[key]?.takeIf { it.isNotEmpty() }?.let { g -> return g.take(3).joinToString("、") { it.t } }
    return d.defText(key)?.let { short(it.replace(Regex("^\\d+[.．、]\\s*"), "")) }
}
