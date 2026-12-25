package com.unoki99.fangfang.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import kotlinx.coroutines.launch

// 卡拉 OK's microphones on Android and the computer (the same as the iPhone / iPad's KaraokeMic.swift pages):
//   收麥克風: this device takes the others' voices; the queue of songs they asked for
//   當麥克風: this device joins a karaoke device, sings into it, sees the lyrics, asks for songs (點歌)

object KaraokeUI {
    var hostOpen by mutableStateOf(false)
    var micOpen by mutableStateOf(false)
    var addOpen by mutableStateOf(false)
    /** a queued song's lyrics, and who it's for (the karaoke device here, or the one joined as a microphone) */
    var lyricsOf by mutableStateOf<KQItem?>(null)
    var lyricsHere by mutableStateOf(false)
}

/** (over everything, from the root) the karaoke microphone pages that are open */
@Composable
fun KaraokePages() {
    if (KaraokeUI.hostOpen) { BackHandler { KaraokeUI.hostOpen = false }; AppBackground { KaraokeHostPage() } }
    if (KaraokeUI.micOpen) { BackHandler { closeMic() }; AppBackground { KaraokeMicPage() } }
    if (KaraokeUI.addOpen) { BackHandler { KaraokeUI.addOpen = false }; AppBackground { KaraokeAddSongPage() } }
    KaraokeUI.lyricsOf?.let { i -> BackHandler { KaraokeUI.lyricsOf = null }; AppBackground { KaraokeLyricsPage(i) } }
}

private fun closeMic() { KaraokeMic.close(); KaraokeUI.micOpen = false }

/** a page's top: × and the title, the page's own buttons on the right */
@Composable
private fun PageTop(title: String, onClose: () -> Unit, extra: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        GlassCircle(Icons.Rounded.Close, tr("關閉"), onClick = onClose)
        Txt(title, ff(FF.Headline), T.glyph, Modifier.weight(1f), maxLines = 1)
        extra()
    }
}

// MARK: 收麥克風 (the karaoke device)

@Composable
private fun KaraokeHostPage() {
    val h = KaraokeHost
    Column(Modifier.fillMaxSize()) {
        PageTop(tr("麥克風"), { KaraokeUI.hostOpen = false })
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item {
                ListCard {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Txt(tr("讓其他手機、平板、電腦當麥克風"), ff(FF.Body), T.glyph, Modifier.weight(1f))
                        Switch(h.on, { if (it) h.start() else h.stop() })
                    }
                    if (h.on) {
                        if (h.mics.isEmpty()) {
                            RowDivider()
                            Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                CircularProgressIndicator(Modifier.size(16.dp), color = T.muted, strokeWidth = 2.dp)
                                Txt(tr("等麥克風連上…"), ff(FF.Subheadline), T.muted)
                            }
                        }
                        for ((_, name) in h.mics.entries.sortedBy { it.value }) {
                            RowDivider()
                            Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Icon(Icons.Rounded.Mic, null, tint = T.greenInk, modifier = Modifier.size(20.dp))
                                Txt(name, ff(FF.Body), T.glyph)
                            }
                        }
                    }
                }
            }
            if (h.on && (h.playing != null || h.upcoming.isNotEmpty())) {
                item { SectionTitle(tr("點歌")) }
                item {
                    ListCard {
                        h.playing?.let { n -> QueueRow(n, now = true, onClick = { KaraokeUI.lyricsHere = true; KaraokeUI.lyricsOf = n }) }
                        for (i in h.upcoming) {
                            RowDivider()
                            QueueRow(i, onClick = { KaraokeUI.lyricsHere = true; KaraokeUI.lyricsOf = i }) {
                                IconButton(onClick = { h.move(i, -1) }) { Icon(Icons.Rounded.KeyboardArrowUp, tr("往上"), tint = T.muted) }
                                IconButton(onClick = { h.move(i, 1) }) { Icon(Icons.Rounded.KeyboardArrowDown, tr("往下"), tint = T.muted) }
                                IconButton(onClick = { h.remove(i) }) { Icon(Icons.Rounded.Delete, tr("移除"), tint = T.muted) }
                            }
                        }
                    }
                }
                if (h.upcoming.isNotEmpty()) item {
                    SoftButton({ h.playNext() }, Modifier.fillMaxWidth().heightIn(min = 44.dp)) { IconLabel(Icons.Rounded.SkipNext, tr("下一首"), ff(FF.Subheadline)) }
                }
            }
            item {
                SoftButton({ KaraokeUI.micOpen = true }, Modifier.fillMaxWidth().heightIn(min = 44.dp)) { IconLabel(Icons.Rounded.Mic, tr("這台當麥克風"), ff(FF.Subheadline)) }
            }
        }
    }
}

/** one song in the queue: its name, singer and who asked for it */
@Composable
private fun QueueRow(i: KQItem, now: Boolean = false, onClick: () -> Unit, extra: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        val yt = i.kind == "yt"
        Icon(if (yt) Icons.Rounded.SmartDisplay else Icons.Rounded.MusicNote, null, tint = if (yt) Color(0xFFFF6B6B) else Color(0xFFFF8CC6), modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f)) {
            Txt(i.title, ff(FF.Body), if (now) T.btnInk else T.glyph, maxLines = 1)
            Txt(listOf(i.artist, i.by).filter { it.isNotEmpty() }.joinToString(" · "), ff(FF.Caption), T.muted, maxLines = 1)
        }
        if (now) Icon(Icons.Rounded.GraphicEq, null, tint = T.btnInk, modifier = Modifier.size(20.dp))
        extra()
    }
}

// MARK: 當麥克風 (this device as a microphone)

@Composable
private fun KaraokeMicPage() {
    val m = KaraokeMic
    var want by remember { mutableStateOf<KaraokeFound?>(null) }
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { ok ->
        val h = want
        if (ok && h != null) m.join(h) else if (!ok) m.noMic = true
    }
    DisposableEffect(Unit) { m.open(); onDispose { } }
    Column(Modifier.fillMaxSize()) {
        PageTop(if (m.joined == null) tr("當麥克風") else "", { closeMic() }) {
            if (m.joined != null) {
                Box {
                    GlassCircle(Icons.Rounded.PlaylistAdd, tr("點歌")) { KaraokeUI.addOpen = true }
                    if (m.queue.isNotEmpty()) Txt("${m.queue.size}", ff(FF.Caption2, FontWeight.Bold), T.btnInk,
                        Modifier.align(Alignment.TopEnd).offset(x = 4.dp, y = (-4).dp).background(T.greenInk, CircleShape).padding(horizontal = 5.dp, vertical = 1.dp))
                }
                GlassPill(tr("離開")) { m.leave() }
            }
        }
        val j = m.joined
        if (j == null) {
            Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(Icons.Rounded.Mic, null, tint = T.muted, modifier = Modifier.size(44.dp).padding(top = 4.dp))
                if (m.hosts.isEmpty()) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    CircularProgressIndicator(Modifier.size(16.dp), color = T.muted, strokeWidth = 2.dp)
                    Txt(tr("找附近的卡拉 OK…"), ff(FF.Subheadline), T.muted)
                }
                for (h in m.hosts) {
                    ProminentButton({ want = h; ask.launch("android.permission.RECORD_AUDIO") }, Modifier.widthIn(max = 360.dp).fillMaxWidth().heightIn(min = 48.dp),
                        enabled = !m.connecting) {
                        IconLabel(Icons.Rounded.Mic, h.name, ff(FF.Headline))
                    }
                }
                if (m.connecting) CircularProgressIndicator(Modifier.size(22.dp), color = T.btnInk, strokeWidth = 2.dp)
                if (m.noMic) Txt(tr("不能用麥克風：請在系統設定裡讓方方詞卡用麥克風。"), ff(FF.Footnote).copy(textAlign = TextAlign.Center), T.rustInk)
            }
        } else {
            BoxWithConstraints(Modifier.fillMaxSize()) {
            val big = if (maxWidth > 600.dp) 40f else 28f
            Column(Modifier.fillMaxSize().padding(horizontal = 20.dp, vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Txt(m.title.ifEmpty { j.name }, ff(FF.Subheadline, FontWeight.SemiBold), T.muted, maxLines = 1)
                if (m.remoteLyrics != null) {
                    // (the lyrics as the karaoke page shows them: word by word, readings, colours)
                    KaraokeLines(Modifier.weight(1f).fillMaxWidth())
                } else {
                    Spacer(Modifier.weight(1f))
                    val cur = m.line
                    Txt(m.lines.getOrNull(cur)?.ifBlank { " " } ?: " ", sz(big, FontWeight.Bold).copy(textAlign = TextAlign.Center), T.glyph)
                    Spacer(Modifier.height(14.dp))
                    var k = maxOf(cur, -1) + 1
                    while (k < m.lines.size && m.lines[k].isBlank()) k++
                    Txt(m.lines.getOrNull(k) ?: " ", sz(big * 0.6f, FontWeight.SemiBold).copy(textAlign = TextAlign.Center), T.muted)
                    Spacer(Modifier.weight(1f))
                }
                // the voice: its level (the ring), mute, volume, echo; the karaoke device's song: 播放 / 暫停, 下一首
                val ring = if (m.muted) 0f else minOf(1f, m.level * 2.5f)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(22.dp)) {
                GlassCircle(if (m.hostPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (m.hostPlaying) tr("暫停") else tr("播放"), size = 48.dp) { m.togglePlay() }
                Box(Modifier.size(80.dp).clip(CircleShape).background(if (m.muted) T.rust else T.btnEdge.copy(alpha = 0.85f))
                    .border(4.dp, T.greenInk.copy(alpha = ring), CircleShape).clickable { m.toggleMute() }, contentAlignment = Alignment.Center) {
                    Icon(if (m.muted) Icons.Rounded.MicOff else Icons.Rounded.Mic, if (m.muted) tr("開麥克風") else tr("靜音"), tint = Color.White, modifier = Modifier.size(34.dp))
                }
                GlassCircle(Icons.Rounded.SkipNext, tr("下一首"), size = 48.dp) { m.next() }
                }
                Spacer(Modifier.height(16.dp))
                Column(Modifier.widthIn(max = 460.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    MicSlider(Icons.Rounded.VolumeUp, tr("音量"), Prefs.micVolume.value, 0f..2f) { m.setVolume(it) }
                    MicSlider(Icons.Rounded.SurroundSound, tr("回音"), Prefs.micEcho.value, 0f..1f) { m.setEcho(it) }
                }
                Spacer(Modifier.height(20.dp))
            }
            }
        }
    }
}

@Composable
private fun MicSlider(icon: androidx.compose.ui.graphics.vector.ImageVector, name: String, value: Float, range: ClosedFloatingPointRange<Float>, set: (Float) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, tint = T.muted, modifier = Modifier.size(20.dp))
        Txt(name, ff(FF.Subheadline), T.glyph, Modifier.width(44.dp))
        Slider(value, set, Modifier.weight(1f), valueRange = range)
        Txt("${Math.round(value * 100)}%", ff(FF.Caption), T.muted, Modifier.width(48.dp), maxLines = 1)
    }
}

// MARK: 點歌 (on a microphone)

@Composable
private fun KaraokeAddSongPage() {
    val m = KaraokeMic
    val am = m.appleMusic
    var source by remember { mutableIntStateOf(if (am) 0 else 1) }
    var query by remember { mutableStateOf("") }
    var hits by remember { mutableStateOf<List<Map<String, Any?>>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var link by remember { mutableStateOf("") }
    var video by remember { mutableStateOf<KQItem?>(null) }
    val sent = remember { mutableStateListOf<String>() }
    val scope = rememberCoroutineScope()
    val clip = androidx.compose.ui.platform.LocalClipboardManager.current
    fun search() {
        val q = query.trim(); if (q.isEmpty()) return
        busy = true
        scope.launch { hits = KaraokeAppleSearch.search(q); busy = false }
    }
    fun look(t: String) {
        val id = YouTubeIds.of(t) ?: run { video = null; return }
        busy = true
        scope.launch {
            val info = YouTubeIds.info(id)
            video = KQItem(KQItem.newId(), "yt", info?.first ?: id, info?.second ?: "", video = id, art = "https://i.ytimg.com/vi/$id/mqdefault.jpg")
            busy = false
        }
    }
    @Composable fun addButton(key: String, send: () -> Unit) {
        val done = key in sent
        GlassCircle(if (done) Icons.Rounded.Check else Icons.Rounded.Add, tr("點歌"), enabled = !done) { send(); sent.add(key) }
    }
    Column(Modifier.fillMaxSize()) {
        PageTop(tr("點歌"), { KaraokeUI.addOpen = false })
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (m.queueNow != null || m.queue.isNotEmpty()) item {
                ListCard {
                    m.queueNow?.let { n -> QueueRow(n, now = true, onClick = { KaraokeUI.lyricsHere = false; KaraokeUI.lyricsOf = n }) }
                    for (i in m.queue) {
                        RowDivider()
                        QueueRow(i, onClick = { KaraokeUI.lyricsHere = false; KaraokeUI.lyricsOf = i }) {
                            IconButton(onClick = { m.removeQueued(i) }) { Icon(Icons.Rounded.Delete, tr("移除"), tint = T.muted) }
                        }
                    }
                }
            }
            // (a karaoke device that can't play Apple Music: YouTube only)
            if (am) item { Segmented(listOf(0 to "Apple Music", 1 to "YouTube"), source, { source = it }) }
            if (am && source == 0) {
                item { SearchField(query, { query = it }, tr("歌名或歌手"), onSubmit = { search() }) }
                if (busy) item { Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(22.dp), color = T.muted, strokeWidth = 2.dp) } }
                items(hits) { h ->
                    val id = (h["trackId"] as? Number)?.toLong() ?: 0L
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f)).padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Column(Modifier.weight(1f)) {
                            Txt(h["trackName"] as? String ?: "", ff(FF.Body), T.glyph, maxLines = 1)
                            Txt(h["artistName"] as? String ?: "", ff(FF.Caption), T.muted, maxLines = 1)
                        }
                        addButton("am$id") {
                            m.add(KQItem(KQItem.newId(), "am", h["trackName"] as? String ?: "", h["artistName"] as? String ?: "", song = h, art = h["artworkUrl100"] as? String))
                        }
                    }
                }
            } else {
                item {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SearchField(link, { link = it; look(it) }, tr("YouTube 連結"), Modifier.weight(1f), onSubmit = { look(link) })
                        GlassCircle(Icons.Rounded.ContentPaste, tr("貼上")) { clip.getText()?.text?.let { link = it; look(it) } }
                    }
                }
                if (busy) item { Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(22.dp), color = T.muted, strokeWidth = 2.dp) } }
                video?.let { v -> item {
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f)).padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Rounded.SmartDisplay, null, tint = Color(0xFFFF6B6B), modifier = Modifier.size(26.dp))
                        Column(Modifier.weight(1f)) {
                            Txt(v.title, ff(FF.Body), T.glyph, maxLines = 2)
                            if (v.artist.isNotEmpty()) Txt(v.artist, ff(FF.Caption), T.muted, maxLines = 1)
                        }
                        addButton("yt" + (v.video ?: "")) { m.add(v.copy(id = KQItem.newId())) }
                    }
                } }
            }
        }
    }
}

// MARK: a queued song's lyrics: check them, choose others (LRCLIB), or type them

@Composable
private fun KaraokeLyricsPage(item: KQItem) {
    var shown by remember(item.id) { mutableStateOf(KLyrics.of(item.lyrics)) }
    var busy by remember(item.id) { mutableStateOf(shown == null) }
    var searching by remember { mutableStateOf(false) }
    var typing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    fun pick(l: KLyrics) {
        shown = l
        if (KaraokeUI.lyricsHere) KaraokeHost.setLyrics(item.id, l) else KaraokeMic.setLyrics(item.id, l)
    }
    LaunchedEffect(item.id) {
        if (shown != null) return@LaunchedEffect
        val qs = if (item.kind == "yt") YtLyrics.queries(item.title, item.artist, false) else listOf(item.artist + " " + item.title, item.title)
        var found: List<KLyrics> = emptyList()
        for (q in qs) { if (q.isBlank()) continue; found = KLyrics.search(q); if (found.any { it.timed }) break }
        val len = (item.song?.get("trackTimeMillis") as? Number)?.toDouble()?.div(1000) ?: 0.0
        shown = found.minByOrNull { (if (it.timed) 0.0 else 1000.0) + if (len > 0) minOf(999.0, Math.abs((it.duration ?: 0.0) - len)) else 0.0 }
        busy = false
    }
    if (searching) { BackHandler { searching = false }; LyricsSearchPage(listOf(item.artist, item.title).filter { it.isNotEmpty() }.joinToString(" "), { searching = false }) { pick(it); searching = false }; return }
    if (typing) { BackHandler { typing = false }; LyricsTypingPage(shown?.text ?: "", { typing = false }) { t -> pick(KLyrics.typed(item.title, item.artist, t)); typing = false }; return }
    Column(Modifier.fillMaxSize()) {
        PageTop(tr("歌詞"), { KaraokeUI.lyricsOf = null }) {
            GlassCircle(Icons.Rounded.Search, tr("找歌詞")) { searching = true }
            GlassCircle(Icons.Rounded.Edit, tr("自己打歌詞")) { typing = true }
        }
        Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Txt(item.title, ff(FF.Headline), T.glyph)
            if (item.artist.isNotEmpty()) Txt(item.artist, ff(FF.Subheadline), T.muted)
            Spacer(Modifier.height(8.dp))
            val l = shown
            if (busy) CircularProgressIndicator(Modifier.size(22.dp), color = T.muted, strokeWidth = 2.dp)
            else if (l == null) Txt(tr("找不到歌詞"), ff(FF.Body), T.muted)
            else androidx.compose.foundation.text.selection.SelectionContainer { Txt(l.text, ff(FF.Body), T.glyph) }
            Spacer(Modifier.height(40.dp))
        }
    }
}

@Composable
private fun LyricsSearchPage(start: String, onClose: () -> Unit, onPick: (KLyrics) -> Unit) {
    var query by remember { mutableStateOf(start) }
    var hits by remember { mutableStateOf<List<KLyrics>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var open by remember { mutableStateOf<KLyrics?>(null) }
    val scope = rememberCoroutineScope()
    fun run() { val q = query.trim(); if (q.isEmpty()) return; busy = true; scope.launch { hits = KLyrics.search(q); busy = false } }
    LaunchedEffect(Unit) { run() }
    val o = open
    if (o != null) {
        BackHandler { open = null }
        Column(Modifier.fillMaxSize()) {
            PageTop(o.title, { open = null }) { GlassPill(tr("用這個"), prominent = true) { onPick(o) } }
            Column(Modifier.fillMaxSize().dragScrollY(rememberScrollState()).padding(20.dp)) { Txt(o.text, ff(FF.Body), T.glyph) }
        }
        return
    }
    Column(Modifier.fillMaxSize()) {
        PageTop(tr("找歌詞"), onClose)
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item { SearchField(query, { query = it }, tr("歌名或歌手"), onSubmit = { run() }) }
            if (busy) item { Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(22.dp), color = T.muted, strokeWidth = 2.dp) } }
            items(hits) { h ->
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(T.fn.copy(alpha = 0.6f)).clickable { open = h }.padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Txt(h.title, ff(FF.Body), T.glyph, maxLines = 1)
                        Txt(h.artist, ff(FF.Caption), T.muted, maxLines = 1)
                    }
                    if (h.timed) Icon(Icons.Rounded.Schedule, null, tint = T.btnInk, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}

@Composable
private fun LyricsTypingPage(start: String, onClose: () -> Unit, onDone: (String) -> Unit) {
    var text by remember { mutableStateOf(start) }
    Column(Modifier.fillMaxSize()) {
        PageTop(tr("自己打歌詞"), onClose) { GlassPill(tr("好"), prominent = true) { text.trim().takeIf { it.isNotEmpty() }?.let(onDone) ?: onClose() } }
        OutlinedTextField(text, { text = it }, Modifier.fillMaxSize().padding(16.dp), textStyle = ff(FF.Body).copy(color = T.glyph))
    }
}
