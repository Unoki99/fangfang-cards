package com.unoki99.fangfang.ui

import com.unoki99.fangfang.tr
import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.Player
import com.unoki99.fangfang.Prefs
import com.unoki99.fangfang.Store
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID
import kotlin.random.Random

/** the practice screens, over everything */
@Composable
fun PracticeHost(p: Practice) {
    BackHandler { UI.practice = null; UI.handwritingOnly = null }
    val stars = remember { StarField() }
    AppBackground {
        StarBox(stars, Modifier.fillMaxSize().navigationBarsPadding()) {
            when (p) {
                Practice.STUDY -> PracticeRun(stars)
                Practice.BLANKS -> PracticeRun(stars, blanksOnly = true)
                Practice.TODAY -> PracticeRun(stars, remember { Store.todayRound() }, saveAs = "today", more = { Store.todayRound() })
                Practice.TODAY_WRITE -> PracticeRun(stars, remember { Store.todayRound() }, writeOnly = true, saveAs = "todayWrite", more = { Store.todayRound() })
                Practice.REVIEW -> PracticeRun(stars, remember { Store.allDueCards }, saveAs = "review")
                Practice.REVIEW_WRITE -> PracticeRun(stars, remember { Store.allDueCards }, writeOnly = true, saveAs = "reviewWrite")
                Practice.SV_SPELL -> SvStudyScreen(SvMode.SPELL) { close() }
                Practice.SV_FORMS -> SvStudyScreen(SvMode.FORMS) { close() }
                Practice.SV_BUILD -> SvStudyScreen(SvMode.BUILD) { close() }
                Practice.SV_GENDER -> SvStudyScreen(SvMode.GENDER) { close() }
                Practice.SV_GENDER_GAME -> SvGenderGame(stars) { close() }
                Practice.MEMORY -> MemoryScreen(stars)
                Practice.SCRAMBLE -> ScrambleScreen(false, stars)
                Practice.READING -> ScrambleScreen(true, stars)
                Practice.TONES -> ToneScreen(stars)
                Practice.JA_PARTICLES -> JaParticleQuiz { close() }
                Practice.FALLING -> FallingGameScreen { close() }
                Practice.SWIPE -> PracticeSwipeScreen { close() }
                Practice.TONE_GAME -> ToneGameScreen(stars) { close() }
                Practice.FREE_WRITING -> FreeWritingScreen { close() }
                Practice.IDIOM_WRITE -> IdiomWriteScreen { close() }
                Practice.NUMBERS -> NumbersScreen { close() }
                Practice.DRAGON -> WordDragonScreen { close() }
                Practice.CHAR_MEANING -> CharMeaningScreen { close() }
                Practice.COOP -> CoopScreen { close() }
                Practice.USAGE -> UsagePracticeScreen(remember { Store.todayRound() }) { close() }
                Practice.STATS -> ReviewStatsScreen { close() }
                Practice.WORD_WRITE -> UI.writeCard?.let { WordWriteScreen(it) { UI.writeCard = null; close() } }
                Practice.HANDWRITING -> HandwritingScreen(only = UI.handwritingOnly) { UI.handwritingOnly = null; handwritingGiven = emptyMap(); close() }
            }
        }
    }
}

/** every way of practising words opens this: 瑞典語 has its own page */
@Composable
private fun PracticeRun(stars: StarField, words: List<Card>? = null, blanksOnly: Boolean = false, writeOnly: Boolean = false, saveAs: String? = null, more: (() -> List<Card>)? = null) {
    if (Store.lang == 5) SvStudyScreen(if (blanksOnly) SvMode.GAP else if (writeOnly) SvMode.SPELL else SvMode.ALL, words, saveAs, more) { close() }
    else StudyScreen(blanksOnly, stars, words, writeOnly, saveAs, more)
}

private fun close() { UI.practice = null; Player.stop() }

// MARK: - 練習 (multiple choice)

/** WRITE: 寫字題 — the meaning and reading, write the whole word (you say whether you got it) */
enum class QuizKind { MEANING_TO_WORD, WORD_TO_MEANING, LISTEN, FILL_BLANK, ROMANIZATION, WRITE }

class Question(val card: Card, val kind: QuizKind, val options: List<Card>, val example: Example?) { val id: String = UUID.randomUUID().toString() }

private fun kinds(c: Card): List<QuizKind> = QuizKind.entries.filter {
    when (it) {
        QuizKind.LISTEN -> c.audio != null
        QuizKind.FILL_BLANK -> Store.blanks(c).isNotEmpty()
        QuizKind.WRITE -> Prefs.practiceWrite.value && Store.canWrite(c.h)
        else -> c.d.isNotEmpty()
    }
}

private fun make(c: Card, k: QuizKind) = Question(c, k, (Store.distractors(c) + c).shuffled(),
    if (k == QuizKind.FILL_BLANK) Store.blanks(c).randomOrNull() else null)

/** words = only these (今天要學的詞, 要複習); saveAs: the name a round left half way is kept under; more: the next round's words, when
 *  this one is done */
@Composable
private fun StudyScreen(blanksOnly: Boolean, stars: StarField, words: List<Card>? = null, writeOnly: Boolean = false, saveAs: String? = null, more: (() -> List<Card>)? = null) {
    val rom = Prefs.rom.value; val place = Prefs.place.value
    val goal = Prefs.goal.value; val size = Prefs.sessionSize.value
    val queue = remember { mutableStateListOf<Question>() }
    var idx by remember { mutableIntStateOf(0) }
    var chosen by remember { mutableStateOf<Card?>(null) }
    /** 寫字題: what you said about your writing */
    var wroteRight by remember { mutableStateOf<Boolean?>(null) }
    var right by remember { mutableIntStateOf(0) }
    var wrong by remember { mutableIntStateOf(0) }
    val learned = remember { mutableStateListOf<Card>() }
    val retried = remember { HashSet<String>() }
    /** 寫字題: how many times a word was asked again after 不會寫 */
    val writeTries = remember { HashMap<String, Int>() }
    var started by remember { mutableStateOf(false) }
    var pool0 by remember { mutableStateOf(words) }
    var resumed by remember { mutableStateOf(false) }

    // a round left half way
    val saveName = saveAs ?: if (blanksOnly) "blanks" else if (writeOnly) "write" else "study"
    val saveScope = if (pool0 != null) -1 else Store.practiceSaveScope
    /** next: the question on show has been answered (it isn't asked again when the round is picked up) */
    fun saveNow(next: Boolean = false) {
        val at = idx + if (next) 1 else 0
        if (at >= queue.size) { PracticeSave.clear(saveName, Store.isZh); return }
        PracticeSave.save(saveName, Store.isZh, saveScope, mapOf(
            "qs" to queue.map { q -> mapOf("k" to q.card.k, "kind" to q.kind.ordinal, "opts" to q.options.map { it.k }, "ex" to q.example?.h) },
            "idx" to at, "right" to right, "wrong" to wrong, "learned" to learned.map { it.k }, "retried" to retried.toList()))
    }
    @Suppress("UNCHECKED_CAST")
    fun restore(): Boolean {
        val s = PracticeSave.load(saveName, Store.isZh, saveScope) ?: return false
        val saved = (s["qs"] as? List<Any?>)?.filterIsInstance<Map<String, Any?>>() ?: return false
        val at0 = PracticeSave.int(s["idx"])
        val qs = ArrayList<Question>(); var at = 0
        for ((i, sq) in saved.withIndex()) {
            val c = Store.cardFor(sq["k"] as? String ?: continue) ?: continue
            val kind = QuizKind.entries.getOrNull(PracticeSave.int(sq["kind"])) ?: continue
            val opts = PracticeSave.strings(sq["opts"]).mapNotNull { Store.cardFor(it) }
            if (!opts.contains(c)) continue
            val exH = sq["ex"] as? String
            val ex = exH?.let { h -> (if (kind == QuizKind.FILL_BLANK) Store.blanks(c) else c.d.flatMap { it.x }).firstOrNull { it.h == h } }
            if (kind == QuizKind.FILL_BLANK && ex == null) continue
            if (i < at0) at++
            qs.add(Question(c, kind, opts, ex))
        }
        if (at >= qs.size) return false
        queue.clear(); queue.addAll(qs); idx = at; chosen = null
        right = PracticeSave.int(s["right"]); wrong = PracticeSave.int(s["wrong"])
        learned.clear(); learned.addAll(PracticeSave.strings(s["learned"]).mapNotNull { Store.cardFor(it) })
        retried.clear(); retried.addAll(PracticeSave.strings(s["retried"]))
        started = true; resumed = true
        return true
    }

    /** every word a single character: a round of characters */
    fun charsOnly(cs: List<Card>) = cs.isNotEmpty() && cs.all { it.h.codePointCount(0, it.h.length) == 1 }

    /** the most common first: the dictionary's order, else the cards' (which go most common first) */
    fun byFrequency(cs: List<Card>): List<Card> {
        val at = HashMap<String, Int>()
        for ((i, c) in Store.cards.withIndex()) if (c.h.codePointCount(0, c.h.length) == 1 && c.h !in at) at[c.h] = i
        fun r(c: Card): Long { val d = Store.rankOf(c.k); return if (d != Int.MAX_VALUE) d.toLong() else at[c.h]?.let { 1_000_000L + it } ?: Long.MAX_VALUE }
        return cs.sortedBy { r(it) }
    }

    fun start() {
        wroteRight = null
        if (writeOnly) {
            // every word that can be written, once (one wrong is asked again later)
            val ws = (pool0 ?: Store.studyCards).filter { Store.canWrite(it.h) }
            // (single characters only: the most common first)
            queue.clear(); queue.addAll((if (charsOnly(ws)) byFrequency(ws) else ws.shuffled()).map { make(it, QuizKind.WRITE) })
            idx = 0; chosen = null; right = 0; wrong = 0; learned.clear(); retried.clear(); writeTries.clear();
            started = true
            saveNow()
            return
        }
        val pool = pool0 ?: Store.studyCards
        // the words due for review first, then the ones answered right the fewest times
        val p1 = pool.filter { !blanksOnly || Store.blanks(it).isNotEmpty() }
        // (single characters only: the most common first, always; those due for review before them)
        val chars = !blanksOnly && charsOnly(p1)
        val words = (if (chars) byFrequency(p1).sortedBy { if (Store.isDue(it.k)) 0 else 1 }
                     else p1.shuffled().sortedBy { if (Store.isDue(it.k)) -1 else Store.streak(it) })
            .take(maxOf(1, if (pool0 != null) pool.size else size))
        val first = ArrayList<Question>(); val second = ArrayList<Question>()
        for (c in words) {
            if (blanksOnly) {
                val xs = Store.blanks(c).shuffled()
                first.add(Question(c, QuizKind.FILL_BLANK, (Store.distractors(c) + c).shuffled(), xs[0]))
                if (xs.size > 1) second.add(Question(c, QuizKind.FILL_BLANK, (Store.distractors(c) + c).shuffled(), xs[1]))
            } else {
                val ks = kinds(c).shuffled()
                ks.firstOrNull()?.let { first.add(make(c, it)) }
                if (ks.size > 1) second.add(make(c, ks[1]))
            }
        }
        // (characters: in that order, not shuffled)
        queue.clear(); queue.addAll(if (chars) first + second else first.shuffled() + second.shuffled())
        idx = 0; chosen = null; right = 0; wrong = 0; learned.clear(); retried.clear(); writeTries.clear();
        started = true
        saveNow()
    }
    LaunchedEffect(Unit) { if (!started && !restore()) start() }
    LaunchedEffect(idx) { if (started) saveNow() }

    /** again: 不會寫 (the word is written again a little later; a word written wrong isn't asked again) */
    fun record(q: Question, ok: Boolean, again: Boolean = false) {
        if (ok) right++ else wrong++
        if (q.kind != QuizKind.LISTEN) q.card.audio?.let { Player.play(it) }
        if (Store.answer(q.card, ok, goal)) {
            learned.add(q.card)
            val rest = queue.subList(idx + 1, queue.size).filter { it.card != q.card }
            val head = queue.subList(0, idx + 1).toList()
            queue.clear(); queue.addAll(head + rest)
        } else if (!ok && q.kind == QuizKind.WRITE && again && (writeTries[q.card.k] ?: 0) < 3) {
            // 不會寫: asked again right after the next word (at most three more times)
            writeTries[q.card.k] = (writeTries[q.card.k] ?: 0) + 1
            retried.add(q.card.k)
            queue.add(minOf(idx + 2, queue.size), make(q.card, QuizKind.WRITE))
        } else if (!ok && q.kind != QuizKind.WRITE && !retried.contains(q.card.k)) {
            retried.add(q.card.k)
            val other = if (writeOnly) QuizKind.WRITE else kinds(q.card).filter { it != q.kind }.randomOrNull() ?: q.kind
            queue.add(make(q.card, other))
        }
        saveNow(true)
    }
    fun pick(o: Card, q: Question) {
        if (chosen != null) return
        chosen = o
        record(q, o == q.card)
    }
    /** 寫字題: graded by you */
    fun wrote(q: Question, ok: Boolean, again: Boolean = false) {
        if (chosen != null) return
        wroteRight = ok; chosen = q.card
        record(q, ok, again)
    }

    Column(Modifier.fillMaxSize()) {
        TopBar(if (saveAs == "review" || saveAs == "reviewWrite") tr("要複習") else if (pool0 != null) tr("今天要學的詞") else "", { close() }, close = true, settings = false) {
            if (idx > 0 && idx < queue.size) IconButton(onClick = { start() }) { Icon(Icons.Rounded.Refresh, tr("重新開始"), tint = T.glyph) }
        }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) { ResumedNote(resumed) { resumed = false } }
        if (queue.isNotEmpty() && idx < queue.size) Row(Modifier.fillMaxWidth().widthIn(max = 700.dp).padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PotionBar(idx.toDouble() / maxOf(queue.size, 1), 22.dp, showMarks = false, label = tr("練習進度"), modifier = Modifier.weight(1f))
            Txt(tr("{0}／{1}", idx + 1, queue.size), lat(14f), T.muted)
        }
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val space = maxWidth
            when {
                !started -> {}
                queue.isEmpty() -> Txt(if (blanksOnly) tr("沒有可填空的例句") else if (writeOnly) tr("沒有可書寫的詞") else tr("沒有不熟的詞"),
                    ff(FF.Body), T.muted, Modifier.align(Alignment.Center))
                idx >= queue.size -> Summary(tr("答對 {0}・答錯 {1}", right, wrong), learned, onAgain = { more?.let { pool0 = it() }; start() },
                    againEnabled = (if (more != null) more() else pool0 ?: Store.studyCards).isNotEmpty(), nextRound = more != null)
                else -> {
                    val q = queue[idx]
                    LaunchedEffect(q.id) { if (q.kind == QuizKind.LISTEN) q.card.audio?.let { Player.play(it) } }
                    val xs = remember(q.id, chosen != null) { if (chosen != null) practiceExamples(q.card, if (q.kind == QuizKind.FILL_BLANK) q.example else null) else emptyList() }
                    val next: () -> Unit = { chosen = null; wroteRight = null; idx++ }
                    // answered: the sentences with the word in place of the choices (none: the choices stay, coloured)
                    if (chosen != null && q.kind != QuizKind.WRITE && xs.isNotEmpty()) key(q.id) {
                        Column(Modifier.fillMaxSize().widthIn(max = 640.dp).align(Alignment.TopCenter).padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            Column(Modifier.weight(1f, fill = false).dragScrollY(androidx.compose.foundation.rememberScrollState()).padding(4.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                                AnswerBox(q, chosen == q.card, learned.contains(q.card), rom, place, wrongPick = chosen)
                                for (s in xs) Panel { PracticeExample(s.first, s.second, own = q.card.k) }
                            }
                            NextButton(idx + 1 >= queue.size, next)
                        }
                    } else if (q.kind == QuizKind.WRITE && space >= 732.dp) {
                        // 寫字題 with room: no scrolling (the pen writes in the squares); once answered the squares go to the left,
                        // one under the other, and the sentences are on their right; the button at the bottom
                        Column(Modifier.fillMaxSize().widthIn(max = 1100.dp).align(Alignment.TopCenter).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                            if (chosen == null) Prompt(q, rom, place) else AnswerBox(q, wroteRight == true, learned.contains(q.card), rom, place)
                            key(q.id) {
                                WordWriteArea(q.card.h.codePoints().toArray().map { String(Character.toChars(it)) }, chosen != null, Modifier.weight(1f),
                                    dontKnow = { wrote(q, false, again = true) }, beside = if (chosen == null || xs.isEmpty()) null else ({
                                        Column(Modifier.dragScrollY(androidx.compose.foundation.rememberScrollState()).padding(4.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                                            for (s in xs) Panel { PracticeExample(s.first, s.second, own = q.card.k) }
                                        }
                                    })) { ok -> wrote(q, ok) }
                            }
                            if (chosen != null) NextButton(idx + 1 >= queue.size, next)
                        }
                    } else Column(Modifier.fillMaxSize().widthIn(max = if (q.kind == QuizKind.WRITE) 1100.dp else 640.dp).align(Alignment.TopCenter)
                        .then(if (q.kind == QuizKind.WRITE && chosen == null) Modifier else Modifier.dragScrollY(androidx.compose.foundation.rememberScrollState()))
                        .padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        if (q.kind != QuizKind.WRITE || chosen == null) Prompt(q, rom, place)
                        // (寫字題: no scrolling, the finger writes in the square)
                        if (q.kind == QuizKind.WRITE) key(q.id) {
                            WordWriteArea(q.card.h.codePoints().toArray().map { String(Character.toChars(it)) }, chosen != null,
                                if (chosen == null) Modifier.weight(1f) else Modifier, dontKnow = { wrote(q, false, again = true) }) { ok -> wrote(q, ok) }
                        } else Options(q, chosen, rom, place) { pick(it, q) }
                        chosen?.let { c ->
                            val ok = if (q.kind == QuizKind.WRITE) wroteRight == true else c == q.card
                            AnswerBox(q, ok, learned.contains(q.card), rom, place)
                            for (s in xs) Panel { PracticeExample(s.first, s.second, own = q.card.k) }
                            NextButton(idx + 1 >= queue.size, next)
                        }
                    }
                }
            }
        }
    }
}

/** 寫出這個詞: the clues [meaning, reading, sound], fewer the nearer the word is to learned (its dots: 連續答對 out of
 *  the number that learns it). No dots: all three; then the sound and the meaning; then only the sound; last (and a
 *  word learned before, back for review) only the meaning. (As on the iPhone / iPad.) */
private fun writeClues(c: Card): List<Boolean> {
    val g = maxOf(1, Prefs.goal.value)
    val n = Store.streak(c)
    val stage = if (Store.isDue(c.k) || Store.progressStatus()[c.k] == 1) 3 else minOf(3, (n * 3 + g - 1) / g)
    return when (stage) {
        0 -> listOf(true, true, true)
        1 -> listOf(true, false, true)
        2 -> if (c.audio == null) listOf(true, false, false) else listOf(false, false, true)
        else -> listOf(true, false, false)
    }
}

@Composable
private fun QLabel(s: String) = Txt(s, ff(FF.Subheadline, FontWeight.Bold), T.oliveInk)

@Composable
private fun Prompt(q: Question, rom: Int, place: Int) {
    val c = q.card
    Panel {
        when (q.kind) {
            QuizKind.MEANING_TO_WORD -> {
                QLabel(if (Store.isZh) tr("選出對應的詞") else tr("選出台語")); Spacer(Modifier.height(10.dp))
                MeaningLine(c)
            }
            QuizKind.WORD_TO_MEANING -> {
                QLabel(tr("選出意思"))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(c.h, sz(52f, FontWeight.Medium), T.blueInk, Modifier.weight(1f))
                    c.audio?.let { PlayButton(it, 44.dp) }
                }
                Txt(Store.cardRom(c, rom, place).annotated(), lat(24f), T.readingInk)
            }
            QuizKind.LISTEN -> {
                QLabel(tr("聽音選詞"))
                Box(Modifier.fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) { c.audio?.let { PlayButton(it, 84.dp) } }
            }
            QuizKind.FILL_BLANK -> {
                QLabel(tr("例句填空")); Spacer(Modifier.height(10.dp))
                q.example?.let { x ->
                    PracticeBlank(c, x)
                    Store.blankRom(c, x, rom, place)?.let { Txt(it.annotated(), lat(17f), T.readingInk) }
                    if (x.z.isNotEmpty()) Txt(x.z, ff(FF.Subheadline), T.muted)
                    // (a sentence you saved the word from yourself: the video it's from)
                    val src = Store.foundSource(x.h)
                    if (src != null) Txt(tr("新增例句") + "・" + src, ff(FF.Caption), T.oliveInk, maxLines = 2)
                    else if (x.h in Store.foundSentences(c.k)) Txt(tr("新增例句"), ff(FF.Caption), T.oliveInk)
                    if (x.n.isNotEmpty()) Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        PlayButton(Audio.examplePath(x.n), 28.dp); Txt(tr("例句提示"), ff(FF.Caption), T.muted)
                    }
                }
            }
            QuizKind.ROMANIZATION -> {
                QLabel(tr("選出讀音"))
                Txt(c.h, sz(60f, FontWeight.Medium), T.blueInk)
                Txt(Store.practiceMeaning(c).second, ff(FF.Footnote), T.muted, maxLines = 2)
            }
            QuizKind.WRITE -> {
                QLabel(tr("寫出這個詞")); Spacer(Modifier.height(10.dp))
                // (fewer clues the nearer the word is to learned: see writeClues)
                val clues = writeClues(c)
                if (clues[0]) MeaningLine(c)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (clues[1]) Txt(Store.cardRom(c, rom, place).annotated(), lat(24f), T.readingInk, Modifier.weight(1f))
                    else Spacer(Modifier.weight(1f))
                    if (clues[2]) c.audio?.let { PlayButton(it, 40.dp) }
                }
            }
        }
    }
}

/** the meaning as a question (英文 when 華語's meanings are chosen to be English); the word itself in it is hidden (～) */
@Composable
private fun MeaningLine(c: Card) {
    Prefs.zhEnglish.value; Prefs.zhMeaningPair.value
    val (p, t0) = Store.practiceMeaning(c)
    val t = if (c.h.codePointCount(0, c.h.length) > 1) t0.replace(c.h, "～") else t0
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (p.isNotEmpty()) Chip(p)
        Txt(t, ff(FF.Title3), T.glyph)
    }
}

@Composable
private fun Options(q: Question, chosen: Card?, rom: Int, place: Int, onPick: (Card) -> Unit) {
    val wide = q.kind == QuizKind.WORD_TO_MEANING || q.kind == QuizKind.ROMANIZATION
    val rows = if (wide) q.options.map { listOf(it) } else q.options.chunked(2)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        for (row in rows) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (o in row) {
                val answered = chosen != null
                val isRight = o == q.card; val isPicked = chosen == o
                Column(Modifier.weight(1f).heightIn(min = 64.dp).answerOption(answered, answered && isRight, answered && isPicked && !isRight) { onPick(o) }.padding(14.dp),
                    horizontalAlignment = if (q.kind == QuizKind.WORD_TO_MEANING) Alignment.Start else Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center) {
                    when (q.kind) {
                        QuizKind.WORD_TO_MEANING -> Txt(Store.practiceMeaning(o).second, ff(FF.Body), T.glyph, maxLines = 3)
                        QuizKind.ROMANIZATION -> Txt(Store.cardRom(o, rom, place).annotated(), lat(22f), T.readingInk)
                        else -> {
                            Txt(o.h, sz(30f, FontWeight.Medium), T.blueInk, maxLines = 1)
                            if (answered) Txt(Store.cardRom(o, rom, place).annotated(), lat(14f), T.readingInk)
                        }
                    }
                }
            }
            if (row.size == 1 && !wide) Spacer(Modifier.weight(1f))
        }
    }
}

/** the question's box once it's answered: green or red, the word, its reading, its sound, what it means
 *  (wrongPick: the choice picked under it, when that was wrong and the choices are gone) */
@Composable
private fun AnswerBox(q: Question, ok: Boolean, learnedNow: Boolean, rom: Int, place: Int, wrongPick: Card? = null) {
    val c = q.card
    val shine = AnswerShine.colour(ok)
    ShineBox(shine) {
        Txt(if (ok) (if (learnedNow) (Store.reviewDays(c)?.let { tr("正確！{0} 天後複習", it) } ?: tr("正確！已學會")) else tr("答對了！")) else tr("答錯了"), ff(FF.Headline), shine)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Txt(c.h, sz(if (c.h.length > 8) 28f else 40f, FontWeight.Medium), T.blueInk)
                Txt(Store.cardRom(c, rom, place).annotated(), lat(20f), T.readingInk)
                if (TwRom.line) Txt(Store.cardZy(c, place).annotated(), ff(FF.Body), T.purpleInk)
            }
            c.audio?.let { PlayButton(it, 40.dp) }
        }
        // 例句填空: the meaning the sentence is about; otherwise the word's first meaning (英文: the English)
        val en = Store.englishMeanings(c)
        val sense = if (q.kind == QuizKind.FILL_BLANK && en == null) q.example?.let { c.meaning(it) } else null
        val m = Store.practiceMeaning(c)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            (sense?.p ?: m.first).takeIf { it.isNotEmpty() }?.let { Chip(it) }
            Txt(sense?.t ?: en?.take(3)?.joinToString("; ") ?: m.second, ff(FF.Body), T.glyph)
        }
        if (!ok && wrongPick != null && wrongPick != c) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.Close, null, tint = shine, modifier = Modifier.size(16.dp))
            if (q.kind != QuizKind.ROMANIZATION) Txt(wrongPick.h, ff(FF.Body), T.blueInk)
            Txt(Store.cardRom(wrongPick, rom, place).annotated(), lat(16f), T.readingInk)
            Txt(Store.practiceMeaning(wrongPick).second, ff(FF.Footnote), T.muted, Modifier.weight(1f), maxLines = 1)
        }
    }
}

@Composable
private fun NextButton(last: Boolean, onNext: () -> Unit) =
    ProminentButton(onClick = onNext, Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(if (last) tr("看結果") else tr("下一題"), style = ff(FF.Headline)) }

@Composable
private fun BoxScope.Summary(line: String, learned: List<Card>, onAgain: () -> Unit, againEnabled: Boolean = true, nextRound: Boolean = false) {
    Column(Modifier.align(Alignment.Center).widthIn(max = 560.dp).padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Txt(tr("練習完成"), ff(FF.LargeTitle, FontWeight.Bold), T.glyph)
        Txt(line, ff(FF.Body), T.muted)
        if (learned.isNotEmpty()) Panel {
            Txt(tr("已學會："), ff(FF.Headline), T.doneInk)
            for (c in learned) WordRow(c)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SoftButton(onClick = onAgain, Modifier.weight(1f), enabled = againEnabled) { Text(if (nextRound) tr("下一輪") else tr("再練一次")) }
            ProminentButton(onClick = { close() }, Modifier.weight(1f)) { Text(tr("完成")) }
        }
    }
}

// MARK: - 聲調練習

class ToneOption(val id: String, val tone: Int, val rom: List<String>)
class ToneQuestion(val card: Card, val options: List<ToneOption>, val answer: ToneOption) { val id: String = UUID.randomUUID().toString() }

private val TONE_NAMES = mapOf(1 to "陰平", 2 to "陰上", 3 to "陰去", 4 to "陰入", 5 to "陽平", 7 to "陽去", 8 to "陽入")

private val ZH_TONE_NAMES = mapOf(0 to "輕聲", 1 to "陰平", 2 to "陽平", 3 to "上聲", 4 to "去聲")
private val YUE_TONE_NAMES = mapOf(1 to "陰平", 2 to "陰上", 3 to "陰去", 4 to "陽平", 5 to "陽上", 6 to "陽去")

/** 華語: the word with each tone on its last syllable (in 拼音 or 注音, as shown) */
private fun zhToneQuestion(c: Card): ToneQuestion? {
    val d = Store.zh ?: return null
    val tw = c.zs ?: return null
    val syl = if (Prefs.zhPlace.value >= 1) (c.zl ?: tw) else tw
    val li = syl.indexOfLast { it != "-" && it != "_" }
    if (li < 0) return null
    val tone = Zhuyin.tone(syl[li])
    val all = ArrayList<ToneOption>(); var answer: ToneOption? = null
    for (t in if (d.isYue) listOf(1, 2, 3, 4, 5, 6) else listOf(1, 2, 3, 4, 0)) {
        if (t == 0 && tone != 0) continue
        val s = syl.toMutableList(); s[li] = Zhuyin.withTone(syl[li], t)
        val r = d.readingPlain(s, Prefs.zhRom.value)
        val o = ToneOption("zh$t", t, listOf(r, r, r))
        all.add(o)
        if (t == tone) answer = o
    }
    return answer?.let { ToneQuestion(c, all, it) }
}

private fun toneQuestion(c: Card, rom: Int): ToneQuestion? {
    if (c.isZh) return zhToneQuestion(c)
    if (c.a == null) return null
    val codes = c.c ?: return null
    val last = codes.lastOrNull() ?: return null
    val tone = last.lastOrNull()?.digitToIntOrNull() ?: return null
    val base = last.dropLast(1)
    val prefix = codes.dropLast(1).map { Store.syl[it] ?: listOf("", "", "") }
    val all = ArrayList<ToneOption>(); var answer: ToneOption? = null
    for (t in listOf(1, 2, 3, 4, 5, 7, 8)) {
        val code = base + t
        val s = Store.syl[code] ?: continue
        if (s.size != 3) continue
        val r = (0 until 3).map { i -> (prefix.map { it[i] } + s[i]).joinToString("-") }
        val o = ToneOption(code, t, r)
        all.add(o)
        if (t == tone) answer = o
    }
    if (answer == null || all.size < 2) return null
    val pairs = if (rom == 0) mapOf(1 to 8, 8 to 1, 3 to 4, 4 to 3) else mapOf(1 to 4, 4 to 1)
    val pick = arrayListOf(answer)
    pairs[answer.tone]?.let { p -> all.firstOrNull { it.tone == p }?.let { pick.add(it) } }
    for (o in all.shuffled()) if (pick.size < 4 && !pick.contains(o)) pick.add(o)
    return ToneQuestion(c, pick.shuffled(), answer)
}

@Composable
private fun ToneScreen(stars: StarField) {
    val rom = Prefs.rom.value
    val queue = remember { mutableStateListOf<ToneQuestion>() }
    var idx by remember { mutableIntStateOf(0) }
    var chosen by remember { mutableStateOf<ToneOption?>(null) }
    var right by remember { mutableIntStateOf(0) }
    var wrong by remember { mutableIntStateOf(0) }
    var resumed by remember { mutableStateOf(false) }
    /** next: the question on show has been answered */
    fun saveNow(next: Boolean = false) {
        val at = idx + if (next) 1 else 0
        if (at >= queue.size) { PracticeSave.clear("tone", Store.isZh); return }
        PracticeSave.save("tone", Store.isZh, Store.practiceSaveScope, mapOf("keys" to queue.map { it.card.k }, "idx" to at, "right" to right, "wrong" to wrong))
    }
    fun restore(): Boolean {
        val s = PracticeSave.load("tone", Store.isZh, Store.practiceSaveScope) ?: return false
        val at0 = PracticeSave.int(s["idx"])
        val qs = ArrayList<ToneQuestion>(); var at = 0
        for ((i, k) in PracticeSave.strings(s["keys"]).withIndex()) {
            val q = Store.cardFor(k)?.let { toneQuestion(it, rom) } ?: continue
            if (i < at0) at++
            qs.add(q)
        }
        if (at >= qs.size) return false
        queue.clear(); queue.addAll(qs); idx = at; chosen = null; right = PracticeSave.int(s["right"]); wrong = PracticeSave.int(s["wrong"])
        resumed = true
        return true
    }
    fun start() {
        val words = Store.practiceCards.shuffled().toMutableList()
        val seen = words.map { it.k }.toSet()
        words.addAll(Store.cards.take(1500).filter { !seen.contains(it.k) }.shuffled())
        val qs = ArrayList<ToneQuestion>()
        for (c in words) { toneQuestion(c, rom)?.let { qs.add(it) }; if (qs.size == 15) break }
        queue.clear(); queue.addAll(qs); idx = 0; chosen = null; right = 0; wrong = 0
        saveNow()
    }
    LaunchedEffect(Unit) { if (queue.isEmpty() && !restore()) start() }
    LaunchedEffect(idx) { if (queue.isNotEmpty()) saveNow() }
    Column(Modifier.fillMaxSize()) {
        TopBar(tr("聲調練習"), { close() }, close = true, settings = false) {
            if (idx > 0 && idx < queue.size) IconButton(onClick = { start() }) { Icon(Icons.Rounded.Refresh, tr("重新開始"), tint = T.glyph) }
        }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) { ResumedNote(resumed) { resumed = false } }
        Box(Modifier.fillMaxSize()) {
            if (queue.isEmpty()) CircularProgressIndicator(Modifier.align(Alignment.Center), color = T.greenInk)
            else if (idx >= queue.size) Summary(tr("答對 {0}・答錯 {1}", right, wrong), emptyList(), onAgain = { start() })
            else {
                val q = queue[idx]
                LaunchedEffect(q.id) { q.card.audio?.let { Player.play(it) } }
                Column(Modifier.fillMaxSize().widthIn(max = 640.dp).align(Alignment.TopCenter).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Row { Txt("${idx + 1} / ${queue.size}", ff(FF.Footnote), T.muted, Modifier.weight(1f)); Txt(tr("答對 {0}", right), ff(FF.Footnote), T.greenInk) }
                    Panel {
                        QLabel(tr("聽音選拼法"))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Txt(q.card.h, sz(56f, FontWeight.Medium), T.blueInk, Modifier.weight(1f), maxLines = 1)
                            q.card.audio?.let { PlayButton(it, 60.dp) }
                        }
                        if (if (q.card.isZh) (q.card.zs?.size ?: 1) > 1 else q.card.syllables > 1)
                            Txt(if (q.card.isZh) tr("僅末字聲調不同") else tr("僅末字聲調不同"), ff(FF.Caption), T.muted)
                    }
                    for (o in q.options) {
                        val answered = chosen != null; val isRight = o === q.answer; val isPicked = chosen === o
                        Row(Modifier.fillMaxWidth().heightIn(min = 60.dp)
                            .answerOption(answered, answered && isRight, answered && isPicked && !isRight) {
                                chosen = o
                                if (o === q.answer) right++ else { wrong++; toneQuestion(q.card, rom)?.let { queue.add(it) } }
                                saveNow(true)
                            }.padding(horizontal = 18.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Txt(o.rom[rom.coerceIn(0, 2)], lat(28f), T.readingInk, Modifier.weight(1f))
                            if (answered) Txt(if (Store.isYue) tr("第 {0} 聲　{1}", o.tone, YUE_TONE_NAMES[o.tone] ?: "") else if (Store.isZh) (if (o.tone == 0) tr("輕聲") else tr("第 {0} 聲　{1}", o.tone, ZH_TONE_NAMES[o.tone] ?: "")) else "${o.tone}　${TONE_NAMES[o.tone] ?: ""}", ff(FF.Subheadline, FontWeight.Bold),
                                if (isRight || isPicked) AnswerShine.colour(isRight) else T.muted)
                        }
                    }
                    chosen?.let { ch ->
                        val ok = ch === q.answer; val t = q.answer.tone
                        ShineBox(AnswerShine.colour(ok)) {
                            Txt(if (ok) tr("答對了！") else tr("答錯了"), ff(FF.Headline), AnswerShine.colour(ok))
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Txt(q.card.h, ff(FF.Title2, FontWeight.Medium), T.blueInk)
                                Txt(q.answer.rom[rom.coerceIn(0, 2)], lat(22f), T.readingInk)
                                if (TwRom.line) Txt(q.card.zy(), ff(FF.Body), T.purpleInk)
                            }
                            Txt(if (Store.isYue) tr("第 {0} 聲（{1}）", t, YUE_TONE_NAMES[t] ?: "") else if (Store.isZh) (if (t == 0) tr("輕聲") else tr("第 {0} 聲（{1}）", t, ZH_TONE_NAMES[t] ?: "")) else tr("第 {0} 聲（{1}）{2}", t, TONE_NAMES[t] ?: "", hint(t, rom)), ff(FF.Subheadline), T.glyph)
                            Txt(Store.practiceMeaning(q.card).second, ff(FF.Footnote), T.muted)
                        }
                        ProminentButton(onClick = { chosen = null; idx++ }, Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                            Text(if (idx + 1 >= queue.size) tr("看結果") else tr("下一題"), style = ff(FF.Headline))
                        }
                    }
                    Txt(if (Store.isYue) tr("粵語：第 1 聲高平、第 2 聲高升、第 3 聲中平、第 4 聲低降、第 5 聲低升、第 6 聲低平（粵拼寫數字，耶魯用記號和 h）。") else if (Store.isZh) tr("華語：第 1 聲 ā／ㄚ（注音不標）、第 2 聲 á／ˊ、第 3 聲 ǎ／ˇ、第 4 聲 à／ˋ、輕聲 a／˙。") else if (rom == 0) tr("皓羅：第 1 聲和第 8 聲記號一樣，第 3 聲和第 4 聲記號一樣；第 4、8 聲結尾有 p／t／k／h。")
                        else tr("台羅／白話字：第 1 聲和第 4 聲都沒有記號；第 4、8 聲結尾有 p／t／k／h。"), ff(FF.Caption), T.muted)
                }
            }
        }
    }
}

private fun hint(t: Int, rom: Int): String = if (rom == 0) when (t) {
    8 -> tr("：記號跟第 1 聲一樣，但是結尾有 p／t／k／h")
    1 -> tr("：記號跟第 8 聲一樣，但是結尾沒有 p／t／k／h")
    4 -> tr("：記號跟第 3 聲一樣，但是結尾有 p／t／k／h")
    3 -> tr("：記號跟第 4 聲一樣，但是結尾沒有 p／t／k／h")
    else -> ""
} else when (t) {
    4 -> tr("：跟第 1 聲一樣沒有記號，但是結尾有 p／t／k／h")
    1 -> tr("：跟第 4 聲一樣沒有記號，但是結尾沒有 p／t／k／h")
    8 -> tr("：結尾有 p／t／k／h")
    else -> ""
}

// MARK: - 排句子 / 看字排讀音

private class Tile(val id: Int, val han: Styled, val rom: Styled, val reading: Boolean, val start: Int, val count: Int) {
    val text: String get() = if (reading) rom.plain() else han.plain() + "|" + rom.plain()
}
private class Puzzle(val card: Card, val example: Example, val tiles: List<Tile>, val end: String)

private val punctSet = ",.!?;:\"“”‘’()（），。！？；：、…".toSet()

/** the sentence cut into its words (the romanization's words, joined by "-"), with the matching 漢字 */
private fun makePuzzle(c: Card, x: Example, rom: Int, place: Int, reading: Boolean): Puzzle? {
    // 華語: the sentence's own words (from the dictionary), each a card
    val z = Store.zh
    // (客語: the sentence split into the dictionary's words, as in 轉換; its 華語 translation is the hint)
    if (c.isZh && z != null && (x.w != null || z.isHak)) {
        if (x.z.isNotEmpty() && !z.isHak) return null        // sentences quoted from old books aren't used
        val ps = x.w?.let { ZhDict.pieces(x.h, it) } ?: z.convertPieces(x.h)
        val tiles = ArrayList<Tile>(); var n = 0
        for (p in ps) {
            if (p.tw == null) continue
            tiles.add(Tile(tiles.size, z.sentenceHan(listOf(p), Prefs.zhPlace.value, T.blueInk.argbInt()),
                z.sentence(listOf(p), Prefs.zhRom.value, Prefs.zhPlace.value), reading, n, p.text.size))
            n += p.text.size
        }
        if (tiles.size < 3 || tiles.size > 12) return null
        // no capital letter on the first card (it would give it away)
        val f = tiles[0].rom
        if (Prefs.zhRom.value == 0 && f.isNotEmpty() && f[0].t.isNotEmpty() && f[0].t[0].isUpperCase()) {
            tiles[0] = Tile(0, tiles[0].han, listOf(Seg(f[0].t.substring(0, 1).lowercase() + f[0].t.substring(1), f[0].c)) + f.drop(1), reading, 0, tiles[0].count)
        }
        val last = ps.lastOrNull()
        val end = if (last != null && last.tw == null) last.text.joinToString("") else ""
        return Puzzle(c, x, tiles, end)
    }
    val romA = Store.exampleRom(c, x, rom, place)
    val hanA = Store.exampleHan(c, x, place, T.glyph.argbInt())
    // romanization words, split at spaces, punctuation around them dropped
    val words = ArrayList<StyledBuilder>()
    var cur = StyledBuilder()
    for (s in romA) for (ch in s.t) {
        if (ch == ' ') { if (cur.out.isNotEmpty()) { words.add(cur); cur = StyledBuilder() } }
        else cur.add(ch.toString(), s.c)
    }
    if (cur.out.isNotEmpty()) words.add(cur)
    fun trimmed(b: StyledBuilder): Styled? {
        val segs = ArrayList(b.out)
        while (segs.isNotEmpty()) {
            val l = segs.last()
            if (l.t.isNotEmpty() && punctSet.contains(l.t.last())) { val t = l.t.dropLast(1); if (t.isEmpty()) segs.removeAt(segs.size - 1) else segs[segs.size - 1] = Seg(t, l.c) } else break
        }
        while (segs.isNotEmpty()) {
            val f = segs.first()
            if (f.t.isNotEmpty() && punctSet.contains(f.t.first())) { val t = f.t.drop(1); if (t.isEmpty()) segs.removeAt(0) else segs[0] = Seg(t, f.c) } else break
        }
        return if (segs.isEmpty()) null else segs
    }
    val ws = words.mapNotNull { trimmed(it) }.toMutableList()
    if (ws.size < 3 || ws.size > 12) return null
    val all = romA.plain()
    val end = all.lastOrNull()?.let { if (punctSet.contains(it)) it.toString() else "" } ?: ""
    // don't give away the first word by its capital letter
    val f = ws[0]
    if (f.isNotEmpty() && f[0].t.isNotEmpty() && f[0].t[0].isUpperCase()) {
        ws[0] = listOf(Seg(f[0].t.substring(0, 1).lowercase() + f[0].t.substring(1), f[0].c)) + f.drop(1)
    }
    val counts = ws.map { w -> w.plain().split("-").count { it.isNotEmpty() } }
    val hanChars = ArrayList<Seg>()
    for (s in hanA) for (ch in s.t.cps()) if (ConvertEngine.isHan(ch.firstCp())) hanChars.add(Seg(ch, s.c))
    if (counts.sum() != hanChars.size) return null
    val tiles = ArrayList<Tile>(); var n = 0
    for ((i, w) in ws.withIndex()) {
        val hb = StyledBuilder()
        for (k in n until n + counts[i]) hb.add(hanChars[k].t, hanChars[k].c)
        if (hb.out.isEmpty()) return null
        tiles.add(Tile(i, hb.build(), w, reading, n, counts[i]))
        n += counts[i]
    }
    return Puzzle(c, x, tiles, end)
}

@Composable
private fun ScrambleScreen(reading: Boolean, stars: StarField) {
    val rom = Prefs.rom.value; val place = Prefs.place.value; val toneSys = Prefs.toneSys.value
    val size = Prefs.sessionSize.value
    var puzzles by remember { mutableStateOf<List<Puzzle>?>(null) }
    var idx by remember { mutableIntStateOf(0) }
    val pool = remember { mutableStateListOf<Tile>() }
    val placed = remember { mutableStateListOf<Tile>() }
    var solved by remember { mutableIntStateOf(0) }
    var revealed by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current.density
    val screenW = LocalConfiguration.current.screenWidthDp
    var resumed by remember { mutableStateOf(false) }
    val saveName = if (reading) "reading" else "scramble"
    fun saveNow() {
        val ps = puzzles ?: return
        if (idx >= ps.size) { PracticeSave.clear(saveName, Store.isZh); return }
        PracticeSave.save(saveName, Store.isZh, Store.practiceSaveScope, mapOf("items" to ps.map { listOf(it.card.k, it.example.h) }, "idx" to idx, "solved" to solved))
    }

    fun setUp(p: Puzzle) {
        var s = p.tiles.shuffled(); var tries = 0
        while (s.map { it.text } == p.tiles.map { it.text } && tries < 10) { s = s.shuffled(); tries++ }
        pool.clear(); pool.addAll(s); placed.clear(); revealed = false
    }
    /** the round left last time, if there is one */
    @Suppress("UNCHECKED_CAST")
    fun restore(): Boolean {
        val s = PracticeSave.load(saveName, Store.isZh, Store.practiceSaveScope) ?: return false
        val out = ArrayList<Puzzle>()
        for (it in (s["items"] as? List<Any?>) ?: emptyList()) {
            val pair = PracticeSave.strings(it)
            if (pair.size != 2) continue
            val c = Store.cardFor(pair[0]) ?: continue
            val x = c.d.flatMap { d -> d.x }.firstOrNull { e -> e.h == pair[1] } ?: continue
            makePuzzle(c, x, rom, place, reading)?.let { p -> out.add(p) }
        }
        val i = PracticeSave.int(s["idx"])
        if (out.isEmpty() || i >= out.size) return false
        puzzles = out; idx = i; solved = PracticeSave.int(s["solved"])
        setUp(out[i])
        resumed = true
        return true
    }
    fun build() {
        // a round left half way: carry on with it
        if (puzzles == null && restore()) return
        val out = ArrayList<Puzzle>()
        for (c in Store.practiceCards.shuffled()) {
            for (x in c.d.flatMap { it.x }.shuffled()) { val p = makePuzzle(c, x, rom, place, reading); if (p != null) { out.add(p); break } }
            if (out.size >= maxOf(1, size)) break
        }
        puzzles = out; idx = 0; solved = 0
        out.firstOrNull()?.let { setUp(it) }
        saveNow()
    }
    LaunchedEffect(idx) { saveNow() }
    val dict = Store.dict
    LaunchedEffect(dict) {
        if (dict == null) Store.loadDict()
        // local readings and tone colours need the dictionary: wait for it
        if (puzzles == null && (Store.isZh || !((place >= 0 || toneSys != 0) && dict == null))) build()
    }
    val ps = puzzles
    Column(Modifier.fillMaxSize()) {
        TopBar(if (ps != null && idx < ps.size) tr("{0}　{1}／{2}", if (reading) tr("看字排讀音") else tr("排句子"), idx + 1, ps.size) else if (reading) tr("看字排讀音") else tr("排句子"),
            { close() }, close = true, settings = false) {
            if (ps != null && idx > 0 && idx < ps.size) IconButton(onClick = { puzzles = emptyList(); build() }) { Icon(Icons.Rounded.Refresh, tr("重新開始"), tint = T.glyph) }
        }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) { ResumedNote(resumed) { resumed = false } }
        Box(Modifier.fillMaxSize()) {
            if (ps == null) CircularProgressIndicator(Modifier.align(Alignment.Center), color = T.greenInk)
            else if (ps.isEmpty()) Txt(tr("沒有可排列的例句"), ff(FF.Body), T.muted, Modifier.align(Alignment.Center))
            else if (idx >= ps.size) Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Icon(Icons.Rounded.AutoAwesome, null, tint = Color(ToneColors.yellow), modifier = Modifier.size(44.dp))
                Txt(tr("完成 {0}／{1} 句", solved, ps.size), ff(FF.Title2, FontWeight.Bold), T.glyph)
                ProminentButton(onClick = { puzzles = null; build() }, Modifier.widthIn(min = 220.dp)) { IconLabel(Icons.Rounded.Refresh, tr("再來一輪")) }
                TextButton(onClick = { close() }) { Text(tr("結束"), color = T.muted) }
            } else {
                val p = ps[idx]
                val done = pool.isEmpty() && placed.map { it.text } == p.tiles.map { it.text }
                val closeness = run {
                    val a = placed.map { it.text }; val b = p.tiles.map { it.text }
                    if (a.isEmpty()) 0.0 else {
                        val dp = IntArray(b.size + 1)
                        for (x in a) { var prev = 0; for (j in 1..b.size) { val tmp = dp[j]; dp[j] = if (x == b[j - 1]) prev + 1 else maxOf(dp[j], dp[j - 1]); prev = tmp } }
                        dp[b.size].toDouble() / b.size
                    }
                }
                fun wrongAt(i: Int) = pool.isEmpty() && !done && placed[i].text != p.tiles[i].text
                fun put(t: Tile) {
                    pool.remove(t); placed.add(t)
                    if (pool.isEmpty() && placed.map { it.text } == p.tiles.map { it.text } && !revealed) {
                        solved++
                        scope.launch {
                            for (i in 0 until 4) {
                                stars.burst(Offset(Random.nextInt(80, maxOf(81, screenW - 40)) * density, Random.nextInt(200, 380) * density), density)
                                delay(120)
                            }
                        }
                        Player.play(Audio.examplePath(p.example.n))
                    }
                }
                Column(Modifier.fillMaxSize().widthIn(max = 760.dp).align(Alignment.TopCenter).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    if (reading) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (done) PlayButton(Audio.examplePath(p.example.n), 34.dp)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Txt(Store.exampleHan(p.card, p.example, place, 0).plain(), sz(26f, FontWeight.SemiBold), T.blueInk)
                            if (done) Txt(p.example.z, ff(FF.Subheadline), T.muted)
                        }
                    } else Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PlayButton(Audio.examplePath(p.example.n), 34.dp)
                        Txt(p.example.z, ff(FF.Title3), T.glyph, Modifier.weight(1f))
                    }
                    PotionBar(closeness, 22.dp, showMarks = false, label = tr("接近程度"), palette = PotionPalette.BLUE)
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Txt(if (done) (if (revealed) tr("答案") else tr("正確！")) else if (reading) tr("依序排列讀音") else tr("依序點選"),
                            ff(FF.Caption, FontWeight.Bold), if (done) T.greenInk else T.muted)
                        Flow(Modifier.fillMaxWidth().heightIn(min = 70.dp).clip(RoundedCornerShape(18.dp)).background(T.fn.copy(alpha = 0.6f))
                            .border(2.dp, if (done) T.greenEdge else T.fnEdge, RoundedCornerShape(18.dp)).padding(12.dp).animateContentSize(),
                            spacing = 8.dp, lineSpacing = 10.dp) {
                            for ((i, t) in placed.withIndex()) key(t.id) {
                                TileView(t, reading, wrong = wrongAt(i), right = done) {
                                    if (done) keyOf(t, p, place)?.let { if (Store.isZh) UI.open(Sheet.ZhWord(it)) else UI.openWord(it) } else { placed.remove(t); pool.add(t) }
                                }
                            }
                            if (done && p.end.isNotEmpty()) Txt(p.end, ff(FF.Title2), T.muted, Modifier.padding(top = 14.dp))
                        }
                    }
                    if (pool.isNotEmpty()) Flow(Modifier.fillMaxWidth().animateContentSize(), spacing = 8.dp, lineSpacing = 10.dp) {
                        for (t in pool.toList()) key(t.id) { TileView(t, reading, wrong = false, right = false) { put(t) } }
                    }
                    if (pool.isEmpty() && !done) Txt(tr("紅框：位置錯誤"), ff(FF.Footnote), T.rustInk)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (!done) {
                            SoftButton(onClick = { val all = (pool + placed).shuffled(); pool.clear(); pool.addAll(all); placed.clear() }, Modifier.weight(1f), enabled = placed.isNotEmpty()) {
                                IconLabel(Icons.Rounded.Refresh, tr("重來"), ff(FF.Subheadline))
                            }
                            SoftButton(onClick = { revealed = true; placed.clear(); placed.addAll(p.tiles); pool.clear() }, Modifier.weight(1f)) {
                                IconLabel(Icons.Rounded.Visibility, tr("看答案"), ff(FF.Subheadline))
                            }
                        } else ProminentButton(onClick = { idx++; ps.getOrNull(idx)?.let { setUp(it) } }, Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                            IconLabel(Icons.AutoMirrored.Rounded.ArrowForward, if (idx + 1 < ps.size) tr("下一句") else tr("完成"))
                        }
                    }
                    if (done) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Txt(tr("出自"), ff(FF.Footnote), T.muted); Txt(p.card.h, ff(FF.Footnote), T.blueInk)
                    }
                }
            }
        }
    }
}

@Composable
private fun TileView(t: Tile, reading: Boolean, wrong: Boolean, right: Boolean, onClick: () -> Unit) {
    Column(Modifier.shadow(3.dp, RoundedCornerShape(12.dp)).clip(RoundedCornerShape(12.dp))
        .background(if (right) T.green.copy(alpha = 0.85f) else T.key.copy(alpha = 0.85f))
        .border(if (wrong) 2.5.dp else 1.5.dp, if (wrong) T.rustEdge else if (right) T.greenEdge else T.keyEdge, RoundedCornerShape(12.dp))
        .clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
        if (reading) Txt(t.rom.annotated(T.readingInk), lat(19f), T.readingInk, Modifier.padding(vertical = 4.dp))
        else {
            Txt(t.han.annotated(T.glyph), ff(FF.Title3, FontWeight.SemiBold), T.glyph)
            Txt(t.rom.annotated(T.readingInk), lat(14f), T.readingInk)
        }
    }
}

/** the dictionary word a card stands for: the word of its first 漢字 that the dictionary knows */
private fun keyOf(t: Tile, p: Puzzle, place: Int): String? {
    val w = p.example.w
    val z = Store.zh
    if (w != null && z != null) {
        // the word of the tile
        var n = 0
        for (piece in ZhDict.pieces(p.example.h, w)) {
            if (piece.tw == null) continue
            if (n == t.start) return z.entryFor(piece)?.k
            n += piece.text.size
        }
        return null
    }
    val d = Store.dict ?: return null
    val e = d.raw.ex[p.card.k]?.flatten()?.firstOrNull { it.size > 3 && it[0] == p.example.h && it[3] == p.example.n } ?: return null
    var han = e[0]; var tpl = e[1]
    if (place >= 0) { val loc = d.localizedExample(e[0], e[1], place, e.getOrNull(2)); han = loc.han; tpl = loc.tpl }
    val keys = ArrayList<String?>()
    for ((text, key) in d.exampleWords(han, tpl)) for (ch in text.cps()) if (ConvertEngine.isHan(ch.firstCp())) keys.add(key)
    if (t.start + t.count > keys.size) return null
    return keys.subList(t.start, t.start + t.count).firstNotNullOfOrNull { it }
}
