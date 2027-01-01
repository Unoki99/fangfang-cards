package com.unoki99.fangfang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.unoki99.fangfang.*
import com.unoki99.fangfang.engine.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID

// 瑞典語 practice: its own questions, made from what Swedish is like (SvDrill.kt works out what to ask). As
// SvPractice.swift on the iPhone / iPad.
//
// A word goes from being recognised to being written: first its meaning, hearing it, its place in a sentence; then
// choosing it and putting it together from its parts; then spelling it from the meaning and from the sound. Between
// those, nouns are asked en or ett, and words with forms one of them.

/** the dictionary's words by class, for the wrong choices and for words to fill a round with */
class SvBank private constructor(val d: ZhDict) {
    private val byClass = HashMap<String, ArrayList<Int>>()
    private val all = ArrayList<Int>()

    init {
        for (i in 0 until minOf(d.cardCount, d.entries.size)) {
            val e = d.entries[i]
            if (e.h.contains(" ") || e.h.length < 2 || (e.jp.isEmpty() && e.enList.isEmpty())) continue
            all.add(i)
            byClass.getOrPut(e.pos.joinToString("|")) { ArrayList() }.add(i)
        }
    }

    fun item(i: Int): SvItem {
        val e = d.entries[i]
        return SvItem(e.k, e.h, e.pos, e.eq, e.svZhAll + e.svZhMore, e.enList, e.syn, SvMorpheme.parse(e.tw).map { it.text to it.kind.code }, i)
    }
    fun item(key: String): SvItem? = d.index[key]?.let { item(it) }
    /** a word's sentences: (Swedish, what it means) */
    fun sentences(w: SvItem): List<Pair<String, String>> = d.entries[w.rank].senses.flatMap { it.ex }.map { it.h to it.src }

    /** words of the same class, about as common */
    private fun near(w: SvItem): List<Int> {
        var pool: List<Int> = byClass[w.pos.joinToString("|")] ?: emptyList()
        if (pool.size < 30) pool = all
        // (a rare word or one of your own: among the common ones)
        val r = if (w.rank < d.cardCount) w.rank else 1500
        val at = pool.indexOfFirst { it >= r }.let { if (it < 0) maxOf(0, pool.size - 1) else it }
        val hi = minOf(pool.size, maxOf(0, at - 120) + 240)
        return pool.subList(maxOf(0, hi - 240), hi).shuffled()
    }
    fun others(w: SvItem, n: Int = 3): List<SvItem> {
        val out = ArrayList<SvItem>()
        for (i in near(w)) {
            val x = item(i)
            if (x.k == w.k || x.h == w.h || SvDrill.alikeInMeaning(w, x) || out.any { it.h == x.h || SvDrill.alikeInMeaning(it, x) }) continue
            out.add(x)
            if (out.size == n) break
        }
        return out
    }
    /** other words put in the same form (a past tense among past tenses: the form doesn't give the answer away) */
    fun inForm(w: SvItem, slot: Int, not: String, n: Int = 3): List<String> {
        val out = ArrayList<String>()
        for (i in near(w)) {
            val x = item(i)
            val f = SvForms.slots(x).getOrNull(slot) ?: continue
            if (x.k == w.k || f.lowercase() == not.lowercase() || f in out || SvDrill.alikeInMeaning(w, x)) continue
            out.add(f)
            if (out.size == n) break
        }
        return out
    }
    /** words written nearly the same (skön: kön, sköt, sken) */
    fun lookAlikes(w: SvItem, n: Int = 3): List<String> {
        val me = w.h.lowercase()
        val best = ArrayList<Pair<Int, String>>()
        for (i in all.take(6000)) {
            val h = d.entries[i].h.lowercase()
            if (h == me || Math.abs(h.length - me.length) > 2 || h in w.forms) continue
            val s = SvDrill.lookAlike(me, h)
            if (best.size < 8 || s < best.last().first) {
                if (best.any { it.second == h }) continue
                best.add(s to h); best.sortBy { it.first }
                if (best.size > 8) best.removeAt(best.size - 1)
            }
        }
        return best.map { it.second }.shuffled().take(n)
    }
    /** common words, each the only one written so (not var, the verb and the noun), that `fits` */
    fun common(n: Int, not: Set<String>, within: Int = 2500, fits: (SvItem) -> Boolean): List<SvItem> {
        val out = ArrayList<SvItem>()
        for (i in all.take(within).shuffled()) {
            val e = d.entries[i]
            if (e.k in not || !d.svIndices(e.h).all { d.entries[it].h == e.h && d.entries[it].k == e.k }) continue
            val x = item(i)
            if (fits(x)) { out.add(x); if (out.size == n) break }
        }
        return out
    }
    /** pieces of other long words */
    fun otherPieces(mine: List<String>, n: Int): List<String> {
        val out = ArrayList<String>()
        for (i in all.shuffled().take(3000)) {
            val p = SvDrill.pieces(item(i))?.firstOrNull { it.length >= 3 } ?: continue
            if (p in mine || p in out) continue
            out.add(p.lowercase())
            if (out.size == n) break
        }
        return out
    }

    companion object {
        private var kept: SvBank? = null
        fun of(d: ZhDict): SvBank = kept?.takeIf { it.d === d } ?: SvBank(d).also { kept = it }
    }
}

/** a Swedish word's meaning as practice shows it (設定 says which languages): Chinese, English */
fun svMeaning(k: String): Pair<String, String> {
    val e = Store.zh?.entry(k) ?: return "" to ""
    val zh = e.svZh.take(3).joinToString("、") { it.replace("≈", "") }
    val en = if (e.svHideEnglish) "" else e.enList.take(3).joinToString("; ")
    if (zh.isEmpty() && en.isEmpty()) return "" to (e.senses.firstOrNull()?.text ?: "")
    return zh to en
}
/** a few words of it, for a small tile */
fun svShort(k: String): String {
    val m = svMeaning(k)
    return m.first.ifEmpty { m.second }.split('、', '，', '；', ';', ',', '(', '（').first().trim()
}

/** (up to DICTATION: says whether the word is known; the others: only how it's used) */
enum class SvKind { MEANING, WORD, LISTEN, GAP, BUILD, SPELL, DICTATION, GENDER, FORM, FORM_TYPED;
    val knows get() = ordinal <= DICTATION.ordinal
    val typed get() = this == SPELL || this == DICTATION || this == FORM_TYPED
}

/** which questions a round has */
enum class SvMode { ALL, SPELL, FORMS, BUILD, GAP, GENDER }

/** options: the choices (GAP, LISTEN, FORM: words; MEANING, WORD: entries' keys), or the pieces to build with.
 *  at: which of the sentence's words is left out; form: which form, and the words around it; easy: the first letter shown */
data class SvQuestion(val k: String, val kind: SvKind, val options: List<String> = emptyList(), val answer: String = "", val sentence: String = "",
                      val at: Int = 0, val trans: String = "", val form: Int = 0, val before: String = "", val after: String = "", val easy: Boolean = false,
                      val id: String = UUID.randomUUID().toString()) {
    fun saved(): Map<String, Any?> = mapOf("k" to k, "kind" to kind.ordinal, "opts" to options, "ans" to answer, "sen" to sentence, "at" to at,
        "tr" to trans, "form" to form, "b" to before, "a" to after, "easy" to if (easy) 1 else 0)
    companion object {
        fun of(m: Map<*, *>): SvQuestion? {
            val k = m["k"] as? String ?: return null
            val kind = SvKind.entries.getOrNull(PracticeSave.int(m["kind"])) ?: return null
            fun s(n: String) = m[n] as? String ?: ""
            return SvQuestion(k, kind, PracticeSave.strings(m["opts"]), s("ans"), s("sen"), PracticeSave.int(m["at"]), s("tr"), PracticeSave.int(m["form"]), s("b"), s("a"), PracticeSave.int(m["easy"]) == 1)
        }
    }
}

private val SV_FORM_NAMES = listOf("現在式", "過去式", "完成式", "定形", "複數", "ett 形", "複數形", "比較級", "最高級")

private class SvRound(val mode: SvMode, val words: List<Card>?, val saveAs: String?) {
    var queue by mutableStateOf<List<SvQuestion>>(emptyList())
    var idx by mutableIntStateOf(0)
    /** answered: null not yet */
    var result by mutableStateOf<Boolean?>(null)
    var chosen by mutableStateOf<String?>(null)
    var typed by mutableStateOf("")
    /** what was typed the first time, close but not right: one more try */
    var slip: String? = null
    var note by mutableStateOf<String?>(null)
    /** the pieces put in place (their places in the options) */
    var placed by mutableStateOf<List<Int>>(emptyList())
    var right by mutableIntStateOf(0)
    var wrong by mutableIntStateOf(0)
    var learned by mutableStateOf<List<String>>(emptyList())
    var missed by mutableStateOf<List<String>>(emptyList())
    var retried: Set<String> = emptySet()
    /** en 或 ett: the nouns asked already (the next round takes others, until there are none left) */
    private var asked: Set<String> = emptySet()
    var resumed by mutableStateOf(false)
    var next: List<Card>? = null
    var started by mutableStateOf(false)

    private val saveName get() = "sv." + (saveAs ?: mode.name.lowercase())
    private val saveScope get() = if (words != null) -1 else Store.practiceSaveScope
    fun saveNow(next: Boolean = false) {
        val at = idx + if (next) 1 else 0
        if (at >= queue.size) { PracticeSave.clear(saveName, true); return }
        PracticeSave.save(saveName, true, saveScope, mapOf("qs" to queue.map { it.saved() }, "idx" to at, "right" to right, "wrong" to wrong,
            "learned" to learned, "missed" to missed, "retried" to retried.toList()))
    }
    fun restore(): Boolean {
        val s = PracticeSave.load(saveName, true, saveScope) ?: return false
        val qs = (s["qs"] as? List<*>)?.mapNotNull { (it as? Map<*, *>)?.let(SvQuestion::of) } ?: return false
        val at = PracticeSave.int(s["idx"])
        if (at >= qs.size || qs.any { Store.zh?.entry(it.k) == null }) return false
        queue = qs; idx = at; right = PracticeSave.int(s["right"]); wrong = PracticeSave.int(s["wrong"])
        learned = PracticeSave.strings(s["learned"]); missed = PracticeSave.strings(s["missed"]); retried = PracticeSave.strings(s["retried"]).toSet()
        resumed = true; started = true
        ready()
        return true
    }

    // MARK: making a round

    fun start() {
        right = 0; wrong = 0; learned = emptyList(); missed = emptyList(); retried = emptySet(); idx = 0; started = true
        val d = Store.zh
        if (d == null || !d.isSv || d.isEn) { queue = emptyList(); return }
        val bank = SvBank.of(d)
        val given = (next ?: words ?: if (mode == SvMode.GENDER) Store.practiceCards else Store.studyCards).distinctBy { it.k }
        // the ones due first, then the ones answered right the fewest times
        val sorted = given.shuffled().sortedBy { if (Store.isDue(it.k)) -1 else Store.streak(it) }
        val size = maxOf(1, if (words != null && mode == SvMode.ALL) given.size else Prefs.sessionSize.value)
        if (mode == SvMode.ALL) {
            val first = ArrayList<SvQuestion>(); val second = ArrayList<SvQuestion>()
            var asides = maxOf(2, size / 2)
            for (c in sorted.take(size)) {
                val w = bank.item(c.k) ?: continue
                val level = if (Store.isDue(c.k)) 3 else Store.streak(c)
                val (a, b) = steps(level)
                val q1 = a.shuffled().firstNotNullOfOrNull { make(w, it, bank, level) }
                q1?.let { first.add(it) }
                b.shuffled().filter { it != q1?.kind }.firstNotNullOfOrNull { make(w, it, bank, level) }?.let { second.add(it) }
                if (asides > 0) listOf(SvKind.GENDER, if (level > 0) SvKind.FORM_TYPED else SvKind.FORM).shuffled()
                    .firstNotNullOfOrNull { make(w, it, bank, level) }?.let { second.add(it); asides-- }
            }
            queue = first.shuffled() + second.shuffled()
        } else {
            // one kind only: 不熟's words it can be asked of, then common ones
            val ws = ArrayList<SvItem>()
            fun take(cs: List<Card>) { for (c in cs) { if (ws.size >= size) break; bank.item(c.k)?.let { if (fits(it, bank)) ws.add(it) } } }
            if (mode == SvMode.GENDER) {
                // (only the nouns you're learning, however well known: this doesn't count for that)
                take(given.filter { it.k !in asked }.shuffled())
                if (ws.isEmpty()) { asked = emptySet(); take(given.shuffled()) }
                asked = asked + ws.map { it.k }
            } else take(sorted)
            if (words == null && mode != SvMode.SPELL && mode != SvMode.GENDER && ws.size < size)
                ws += bank.common(size - ws.size, ws.mapTo(HashSet()) { it.k }) { fits(it, bank) }
            val qs = ArrayList<SvQuestion>(); val later = ArrayList<SvQuestion>()
            for (w in ws) when (mode) {
                SvMode.SPELL -> { make(w, SvKind.DICTATION, bank, 0)?.let { qs.add(it) }; make(w, SvKind.SPELL, bank, 1)?.let { later.add(it) } }
                // (another of its forms, typed)
                SvMode.FORMS -> make(w, SvKind.FORM, bank, 0)?.let { q -> qs.add(q); make(w, SvKind.FORM_TYPED, bank, 1, q.form)?.let { later.add(it) } }
                SvMode.BUILD -> make(w, SvKind.BUILD, bank, 1)?.let { qs.add(it) }
                SvMode.GENDER -> make(w, SvKind.GENDER, bank, 1)?.let { qs.add(it) }
                else -> make(w, SvKind.GAP, bank, 1)?.let { qs.add(it) }
            }
            queue = qs.shuffled() + later.shuffled()
        }
        ready()
        saveNow()
    }

    private fun fits(w: SvItem, bank: SvBank): Boolean = when (mode) {
        SvMode.FORMS -> SvDrill.formAsks(w).isNotEmpty()
        SvMode.BUILD -> SvDrill.pieces(w) != null
        SvMode.GENDER -> SvForms.noun(w) != null
        SvMode.GAP -> bank.sentences(w).any { it.second.isNotEmpty() && SvDrill.gap(w, it.first) != null } || Store.foundSentences(w.k).any { SvDrill.gap(w, it) != null }
        else -> true
    }

    /** what's asked the nearer a word is to known: first, and later in the round */
    private fun steps(level: Int): Pair<List<SvKind>, List<SvKind>> = when (level) {
        0 -> listOf(SvKind.MEANING) to listOf(SvKind.GAP, SvKind.LISTEN, SvKind.WORD)
        1 -> listOf(SvKind.WORD, SvKind.GAP, SvKind.BUILD) to listOf(SvKind.DICTATION, SvKind.SPELL)
        else -> listOf(SvKind.SPELL) to listOf(SvKind.DICTATION, SvKind.GAP, SvKind.BUILD)
    }

    private fun make(w: SvItem, kind: SvKind, bank: SvBank, level: Int, notForm: Int? = null): SvQuestion? {
        val q = SvQuestion(w.k, kind, answer = w.h)
        return when (kind) {
            SvKind.MEANING, SvKind.WORD -> bank.others(w).map { it.k }.takeIf { it.size == 3 }?.let { q.copy(options = (it + w.k).shuffled(), answer = w.k) }
            SvKind.LISTEN -> if (w.h.contains(" ")) null else bank.lookAlikes(w).takeIf { it.size == 3 }?.let { q.copy(options = (it + w.h).shuffled()) }
            SvKind.GAP -> {
                // (a sentence you saved the word from yourself first)
                val xs = Store.foundSentences(w.k).map { it to Store.foundTranslation(it) }.shuffled() + bank.sentences(w).filter { it.second.isNotEmpty() }.shuffled()
                val (x, g) = xs.firstNotNullOfOrNull { x -> SvDrill.gap(w, x.first)?.let { x to it } } ?: return null
                val o = bank.inForm(w, g.slot, g.form)
                if (o.size != 3) return null
                // (all written as the answer is: a capital at the start would give it away)
                val a = if (g.form.lowercase() == w.h.lowercase()) w.h else g.form.lowercase()
                q.copy(answer = a, options = (o + a).shuffled(), sentence = x.first, at = g.at, trans = x.second)
            }
            SvKind.BUILD -> SvDrill.pieces(w)?.let { p -> q.copy(options = (p + bank.otherPieces(p, 2)).shuffled()) }
            SvKind.SPELL -> q.copy(easy = level < 2)
            SvKind.DICTATION -> q
            SvKind.GENDER -> SvForms.noun(w)?.let { q.copy(answer = it.article, options = listOf("en", "ett")) }
            SvKind.FORM, SvKind.FORM_TYPED -> {
                val a = SvDrill.formAsks(w).filter { it.kind != notForm }.randomOrNull() ?: return null
                val f = q.copy(answer = a.answer, form = a.kind, before = a.before, after = a.after)
                if (kind == SvKind.FORM_TYPED) f
                else SvDrill.wrongForms(w, a).takeIf { it.size >= 2 }?.let { f.copy(options = (it + a.answer).shuffled()) }
            }
        }
    }

    // MARK: answering

    private fun ready() {
        result = null; chosen = null; typed = ""; slip = null; note = null; placed = emptyList()
        val q = queue.getOrNull(idx) ?: return
        if (q.kind == SvKind.LISTEN || q.kind == SvKind.DICTATION) Player.play("tts:" + word(q))
    }
    fun word(q: SvQuestion): String = Store.zh?.entry(q.k)?.h ?: ""

    fun pick(o: String, q: SvQuestion) { if (result == null) { chosen = o; finish(q, o == q.answer) } }

    fun submit(q: SvQuestion) {
        val t = SvDrill.fold(typed)
        if (result != null || t.isEmpty()) return
        when (SvDrill.judge(t, q.answer)) {
            SvDrill.Typed.RIGHT -> finish(q, true)
            // (one letter off: once more)
            SvDrill.Typed.ACCENTS, SvDrill.Typed.NEAR -> if (slip == null) { slip = t; note = tr("很接近，請再檢查") } else finish(q, false)
            SvDrill.Typed.WRONG -> {
                // (another word that means the same isn't wrong, only not the one asked)
                val d = Store.zh; val bank = d?.let { SvBank.of(it) }; val me = bank?.item(q.k)
                if (q.kind == SvKind.SPELL && d != null && me != null && d.svIndices(t).any { d.entries[it].h.lowercase() == t && SvDrill.alikeInMeaning(me, bank.item(it)) }) {
                    note = tr("意思相符，但答案是另一個詞"); typed = ""
                } else finish(q, false)
            }
        }
    }

    fun put(i: Int, q: SvQuestion) {
        if (result != null || i in placed) return
        placed = placed + i
        val made = placed.joinToString("") { q.options[it] }.lowercase(); val whole = q.answer.lowercase()
        if (made == whole) finish(q, true) else if (made.length >= whole.length) finish(q, false)
    }

    fun finish(q: SvQuestion, ok: Boolean) {
        result = ok
        if (ok) right++ else { wrong++; if (q.k !in missed) missed = missed + q.k }
        Player.play("tts:" + when (q.kind) { SvKind.FORM, SvKind.FORM_TYPED -> q.answer; SvKind.GENDER -> q.answer + " " + word(q); else -> word(q) })
        val c = Store.cardFor(q.k)
        val practised = c != null && (WordMark.learns(Store.status(c)) || Store.isDue(c.k))
        if (q.kind.knows && practised && c != null) {
            if (Store.answer(c, ok, Prefs.goal.value)) {
                learned = learned + q.k
                // learned: its other questions about knowing it go
                queue = queue.take(idx + 1) + queue.drop(idx + 1).filter { it.k != q.k || !it.kind.knows }
            }
        } else Store.tally(ok)
        val tag = q.k + q.kind.ordinal
        if (!ok && tag !in retried) {
            // once more at the end of the round
            retried = retried + tag
            queue = queue + q.copy(id = UUID.randomUUID().toString(), options = if (q.kind == SvKind.GENDER) q.options else q.options.shuffled())
        }
        saveNow(next = true)
    }
    fun advance() { idx++; ready(); saveNow() }
}

/** more: the next round's words, when this one is done */
@Composable
fun SvStudyScreen(mode: SvMode, words: List<Card>? = null, saveAs: String? = null, more: (() -> List<Card>)? = null, onClose: () -> Unit) {
    val r = remember { SvRound(mode, words, saveAs) }
    LaunchedEffect(Unit) { if (!r.started && !r.restore()) r.start() }
    Column(Modifier.fillMaxSize()) {
        TopBar("", onClose, close = true, settings = false) {
            if (r.idx > 0 && r.idx < r.queue.size) IconButton(onClick = { r.start() }) { Icon(Icons.Rounded.Refresh, tr("重新開始"), tint = T.glyph) }
        }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) { ResumedNote(r.resumed) { r.resumed = false } }
        if (r.idx < r.queue.size) Row(Modifier.align(Alignment.CenterHorizontally).fillMaxWidth().widthIn(max = 700.dp).padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PotionBar(r.idx.toDouble() / maxOf(r.queue.size, 1), 22.dp, showMarks = false, label = tr("練習進度"), modifier = Modifier.weight(1f))
            Txt(tr("{0}／{1}", r.idx + 1, r.queue.size), lat(14f), T.muted)
        }
        Box(Modifier.fillMaxSize()) {
            when {
                !r.started -> {}
                r.queue.isEmpty() -> Txt(if (mode == SvMode.GENDER) tr("沒有不熟的名詞") else tr("沒有不熟的詞"), ff(FF.Body), T.muted, Modifier.align(Alignment.Center))
                r.idx >= r.queue.size -> SvSummary(r, more, onClose)
                else -> { val q = r.queue[r.idx]; key(q.id) { SvPage(r, q) } }
            }
        }
    }
}

@Composable
private fun BoxScope.SvPage(r: SvRound, q: SvQuestion) {
    val scroll = rememberScrollState()
    val result = r.result
    // (en 或 ett, right: the next one by itself, once it has been said)
    LaunchedEffect(result) {
        if (r.mode == SvMode.GENDER && result == true) { delay(1300); if (r.queue.getOrNull(r.idx)?.id == q.id) r.advance() }
        else if (result != null) { delay(60); scroll.animateScrollTo(scroll.maxValue) }
    }
    Column(Modifier.align(Alignment.TopCenter).fillMaxSize().widthIn(max = 640.dp).dragScrollY(scroll).padding(16.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Panel { SvPrompt(r, q) }
        when {
            q.kind.typed -> SvTyping(r, q)
            q.kind == SvKind.BUILD -> SvBuilding(r, q)
            q.kind == SvKind.GENDER -> Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                for (o in q.options) ProminentButton({ r.pick(o, q) }, Modifier.weight(1f).heightIn(min = 60.dp),
                    if (result == null) (if (o == "en") T.blueEdge else T.pinkEdge) else if (o == q.answer) T.correctEdge else if (o == r.chosen) T.wrongEdge else T.fnEdge) {
                    Text(o, style = sz(30f, FontWeight.Bold))
                }
            }
            else -> SvChoices(r, q)
        }
        if (result != null && !(r.mode == SvMode.GENDER && result)) SvFeedback(r, q, result)
    }
}

private fun svTitle(q: SvQuestion): String = when (q.kind) {
    SvKind.MEANING -> tr("選出意思"); SvKind.WORD -> tr("選出瑞典語"); SvKind.LISTEN -> tr("聽音選詞"); SvKind.GAP -> tr("例句填空")
    SvKind.BUILD -> tr("拼出複合詞"); SvKind.SPELL -> tr("拼出這個詞"); SvKind.DICTATION -> tr("聽寫"); SvKind.GENDER -> "en / ett"
    SvKind.FORM, SvKind.FORM_TYPED -> tr(SV_FORM_NAMES[q.form.coerceIn(0, 8)])
}

@Composable
private fun SvMeaningText(k: String, size: FF) {
    val (zh, en) = svMeaning(k)
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        if (zh.isNotEmpty()) Txt(zh, ff(size), T.glyph)
        if (en.isNotEmpty()) Txt(en, ff(if (zh.isEmpty()) size else FF.Subheadline), if (zh.isEmpty()) T.glyph else T.muted)
    }
}

@Composable
private fun SvPrompt(r: SvRound, q: SvQuestion) {
    val word = r.word(q); val done = r.result != null
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Txt(svTitle(q), ff(FF.Subheadline, FontWeight.Bold), T.oliveInk)
        when (q.kind) {
            SvKind.MEANING -> Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(word, sz(if (word.length > 12) 30f else 44f, FontWeight.Medium), T.blueInk, Modifier.weight(1f)); PlayButton("tts:$word", 44.dp)
            }
            SvKind.WORD, SvKind.BUILD -> SvMeaningText(q.k, FF.Title2)
            SvKind.SPELL -> { SvMeaningText(q.k, FF.Title2); Txt(SvDrill.dots(q.answer, q.easy), sz(22f, FontWeight.SemiBold), T.muted) }
            SvKind.LISTEN, SvKind.DICTATION -> Box(Modifier.fillMaxWidth().padding(vertical = 6.dp), contentAlignment = Alignment.Center) { PlayButton("tts:$word", 84.dp) }
            SvKind.GAP -> { SvGapSentence(q.sentence, q.at, done); if (q.trans.isNotEmpty()) Txt(q.trans, ff(FF.Subheadline), T.muted) }
            SvKind.GENDER -> {
                Txt(buildAnnotatedString {
                    withStyle(SpanStyle(color = if (done) T.correctInk else T.muted)) { append(if (done) q.answer else "＿＿") }
                    withStyle(SpanStyle(color = T.blueInk)) { append(" $word") }
                }, sz(if (word.length > 12) 28f else 40f, FontWeight.Medium))
                SvMeaningText(q.k, FF.Subheadline)
            }
            SvKind.FORM, SvKind.FORM_TYPED -> {
                Txt(word, sz(if (word.length > 14) 28f else 38f, FontWeight.Medium), T.blueInk)
                SvMeaningText(q.k, FF.Subheadline)
                // i går ＿＿ (the answer in it once it's answered)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (q.before.isNotEmpty()) Txt(q.before, sz(24f, FontWeight.SemiBold), T.glyph)
                    Txt(if (done) q.answer else "＿＿＿", sz(24f, FontWeight.SemiBold), if (done) T.correctInk else T.muted)
                    if (q.after.isNotEmpty()) Txt(q.after, sz(24f, FontWeight.SemiBold), T.glyph)
                }
            }
        }
    }
}

/** a Swedish sentence with one word left out; the others open their entries */
@Composable
private fun SvGapSentence(sentence: String, at: Int, shown: Boolean) {
    val ts = remember(sentence) { SvDrill.tokens(sentence) }
    val z = Store.zh
    TapWords(ts.size, lineSpacing = 4.dp, isTappable = { it != at && z?.svKey(ts[it].core) != null }, onTap = { i -> z?.svKey(ts[i].core)?.let { openPracticeWord(it) } }) { i, hot ->
        val t = ts[i]
        Txt(if (i == at) t.lead + (if (shown) t.core else "＿＿＿") + t.tail else t.whole, sz(22f, FontWeight.Medium),
            if (i != at) T.blueInk else if (shown) T.correctInk else T.muted, Modifier.swell(hot).padding(horizontal = 3.5.dp))
    }
}

@Composable
private fun SvChoices(r: SvRound, q: SvQuestion) {
    val wide = q.kind == SvKind.MEANING
    val done = r.result != null
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        for (row in q.options.chunked(if (wide) 1 else 2)) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (o in row) {
                val good = done && o == q.answer
                Box(Modifier.weight(1f).heightIn(min = 64.dp).answerOption(done, good, done && o == r.chosen && !good) { r.pick(o, q) }.padding(14.dp),
                    contentAlignment = if (wide) Alignment.CenterStart else Alignment.Center) {
                    if (wide) SvMeaningText(o, FF.Body)
                    else { val t = if (q.kind == SvKind.WORD) Store.zh?.entry(o)?.h ?: "" else o
                        Txt(t, sz(if (t.length > 12) 18f else 24f, FontWeight.Medium).copy(textAlign = TextAlign.Center), T.blueInk) }
                }
            }
            if (row.size == 1 && !wide) Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
private fun SvTyping(r: SvRound, q: SvQuestion) {
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { delay(250); try { focus.requestFocus() } catch (_: Exception) {} }
    val res = r.result
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        val edge = if (res == false) T.wrongEdge else if (res == true) T.correctEdge else T.fnEdge
        GameField(r.typed, { if (r.result == null) r.typed = it }, "", Modifier.border(1.5.dp, edge, RoundedCornerShape(12.dp)), enabled = res == null,
            style = sz(26f, FontWeight.Medium), focus = focus) { r.submit(q) }
        if (res == null) {
            r.note?.let { Txt(it, ff(FF.Footnote, FontWeight.SemiBold), T.oliveInk) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                // (a keyboard without them)
                for (l in listOf("å", "ä", "ö")) SoftButton({ r.typed += l; try { focus.requestFocus() } catch (_: Exception) {} }) { Text(l, style = ff(FF.Title3, FontWeight.SemiBold)) }
                Spacer(Modifier.weight(1f))
                SoftButton({ r.finish(q, false) }) { Text(tr("不會")) }
                ProminentButton({ r.submit(q) }, enabled = SvDrill.fold(r.typed).isNotEmpty()) { Text(tr("對答案")) }
            }
        }
    }
}

@Composable
private fun SvBuilding(r: SvRound, q: SvQuestion) {
    val res = r.result
    val shape = RoundedCornerShape(18.dp)
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Flow(Modifier.fillMaxWidth().heightIn(min = 78.dp).clip(shape).background(T.fn.copy(alpha = 0.6f))
            .border(1.5.dp, if (res == null) T.fnEdge else if (res) T.correctEdge else T.wrongEdge, shape).padding(10.dp), spacing = 6.dp, lineSpacing = 6.dp) {
            for (i in r.placed) key(i) { SvPiece(q.options[i], 0.6f) { if (r.result == null) r.placed = r.placed - i } }
        }
        if (res == null) Flow(Modifier.fillMaxWidth(), spacing = 8.dp, lineSpacing = 8.dp) {
            for (i in q.options.indices) if (i !in r.placed) key(i) { SvPiece(q.options[i], 0.35f) { r.put(i, q) } }
        }
    }
}
@Composable
private fun SvPiece(s: String, a: Float, onClick: () -> Unit) {
    val shape = RoundedCornerShape(14.dp)
    Txt(s, sz(24f, FontWeight.SemiBold), T.blueInk, Modifier.clip(shape).glass(shape, T.key.copy(alpha = a)).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 9.dp))
}

@Composable
private fun SvFeedback(r: SvRound, q: SvQuestion, ok: Boolean) {
    val shine = AnswerShine.colour(ok)
    val z = Store.zh; val c = Store.cardFor(q.k)
    val w = remember(q.k) { z?.let { SvBank.of(it).item(q.k) } }
    ShineBox(shine) {
        Txt(if (ok) (if (q.k in r.learned) tr("正確！已學會") else tr("答對了！")) else tr("答錯了"), ff(FF.Headline), shine)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt(r.word(q), sz(30f, FontWeight.Medium), T.blueInk, Modifier.weight(1f).clickable { openPracticeWord(q.k) })
            PlayButton("tts:" + r.word(q), 34.dp)
        }
        SvMeaningText(q.k, FF.Body)
        // its forms, its parts, a sentence with it
        val line = w?.let { SvForms.line(it) } ?: emptyList()
        if (line.isNotEmpty()) Flow(Modifier.fillMaxWidth(), spacing = 6.dp, lineSpacing = 6.dp) {
            for ((i, f) in line.withIndex()) {
                val asked = ((q.kind == SvKind.FORM || q.kind == SvKind.FORM_TYPED) && f == q.answer) || (q.kind == SvKind.GENDER && i == 0)
                Txt(f, ff(FF.Subheadline, FontWeight.SemiBold), if (asked) T.correctInk else T.glyph, Modifier.clip(CircleShape)
                    .background(if (asked) T.correctFill else T.fn.copy(alpha = 0.7f)).border(1.dp, if (asked) T.correctEdge else T.fnEdge, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp))
            }
        }
        // kyl 冷 ＋ skåp 櫃子
        if (q.kind == SvKind.BUILD && z != null) for (m in SvMorpheme.parse(z.entry(q.k)?.tw ?: emptyList()).filter { it.kind == SvMorpheme.Kind.ROOT }) {
            val key = z.svKey(m.word)
            Row(Modifier.clickable(enabled = key != null) { key?.let { openPracticeWord(it) } }, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Txt(m.word, ff(FF.Subheadline, FontWeight.SemiBold), T.blueInk)
                Txt(key?.let { svShort(it) } ?: "", ff(FF.Subheadline), T.muted)
            }
        }
        if (q.kind != SvKind.GAP && c != null) c.d.firstNotNullOfOrNull { it.x.firstOrNull() }?.let { PracticeExample(c, it) }
    }
    ProminentButton({ r.advance() }, Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(if (r.idx + 1 >= r.queue.size) tr("看結果") else tr("下一題"), style = ff(FF.Headline)) }
}

@Composable
private fun BoxScope.SvSummary(r: SvRound, more: (() -> List<Card>)?, onClose: () -> Unit) {
    val again = remember(r.right, r.wrong) { more?.invoke() }
    Column(Modifier.align(Alignment.TopCenter).widthIn(max = 560.dp).dragScrollY(rememberScrollState()).padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Txt(tr("練習完成"), ff(FF.LargeTitle, FontWeight.Bold), T.glyph)
        Txt(tr("答對 {0}・答錯 {1}", r.right, r.wrong), ff(FF.Body), T.muted)
        for ((name, ks, ink) in listOf(Triple(tr("已學會："), r.learned, T.doneInk), Triple(tr("答錯的詞"), r.missed, T.wrongInk))) if (ks.isNotEmpty()) Panel {
            Txt(name, ff(FF.Headline), ink)
            for (k in ks) Store.cardFor(k)?.let { c -> Box(Modifier.clickable { openPracticeWord(k) }) { WordRow(c) } }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SoftButton({ again?.let { r.next = it }; r.start() }, Modifier.weight(1f), enabled = again?.isNotEmpty() ?: true) { Text(if (more == null) tr("再練一次") else tr("下一輪")) }
            ProminentButton(onClose, Modifier.weight(1f)) { Text(tr("完成")) }
        }
    }
}

// MARK: - en 還是 ett: a noun comes down; choose before it lands

@Composable
fun SvGenderGame(stars: StarField, onClose: () -> Unit) {
    var best by Prefs.svGenderBest
    var en by remember { mutableStateOf<List<SvItem>>(emptyList()) }
    var ett by remember { mutableStateOf<List<SvItem>>(emptyList()) }
    var now by remember { mutableStateOf<SvItem?>(null) }
    var y by remember { mutableFloatStateOf(0f) }
    var speed by remember { mutableFloatStateOf(70f) }
    var hearts by remember { mutableIntStateOf(3) }
    var score by remember { mutableIntStateOf(0) }
    var missed by remember { mutableStateOf<List<String>>(emptyList()) }
    /** the word just answered wrong, shown with its article for a moment */
    var shown by remember { mutableStateOf<String?>(null) }
    var over by remember { mutableStateOf(false) }
    var record by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    fun deal() {
        y = 0f
        val useEtt = ett.isNotEmpty() && (en.isEmpty() || Math.random() < 0.5)
        now = if (useEtt) ett.first().also { ett = ett.drop(1) + it } else en.firstOrNull()?.also { en = en.drop(1) + it }
        now?.let { Player.play("tts:" + it.h) }
    }
    fun start() {
        val d = Store.zh ?: return
        if (!d.isSv || d.isEn) return
        val bank = SvBank.of(d)
        val mine = (Store.studyCards + Store.activeCards.shuffled().take(120)).distinctBy { it.k }
        val nouns = mine.mapNotNull { bank.item(it.k) }.filter { SvForms.noun(it) != null }
        val all = nouns.shuffled() + bank.common(240, mine.mapTo(HashSet()) { it.k }) { SvForms.noun(it) != null }
        // (as many ett as en: three in four nouns are en, and always answering that would nearly do)
        en = all.filter { SvForms.noun(it)?.article == "en" }; ett = all.filter { SvForms.noun(it)?.article == "ett" }
        hearts = 3; score = 0; missed = emptyList(); speed = 70f; over = false; shown = null; record = false
        deal()
    }
    fun answer(a: String?) {
        val w = now ?: return
        val n = SvForms.noun(w) ?: return
        if (over) return
        val ok = a == n.article
        Store.tally(ok)
        if (ok) { score++; speed += 5f }
        else {
            hearts--
            if (w.k !in missed) missed = missed + w.k
            val s = SvForms.line(w).take(2).joinToString(" · ")
            shown = s
            scope.launch { delay(1800); if (shown == s) shown = null }
        }
        if (hearts <= 0) { over = true; if (score > best) { best = score; record = true } } else deal()
    }
    LaunchedEffect(Unit) { if (now == null) start() }
    Column(Modifier.fillMaxSize()) {
        TopBar("en / ett", onClose, close = true, settings = false) {}
        if (over) Column(Modifier.align(Alignment.CenterHorizontally).widthIn(max = 560.dp).dragScrollY(rememberScrollState()).padding(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Txt(tr("遊戲結束"), ff(FF.Title, FontWeight.Bold), T.glyph)
            Txt(tr("分數 {0}", score), ff(FF.Title2), T.btnInk)
            if (record) Txt(tr("新紀錄！"), ff(FF.Body), T.oliveInk)
            val z = Store.zh
            if (missed.isNotEmpty() && z != null) Panel {
                for (k in missed) SvBank.of(z).item(k)?.let { w ->
                    Row(Modifier.fillMaxWidth().clickable { openPracticeWord(k) }.padding(vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Txt(SvForms.line(w).take(2).joinToString(" · "), ff(FF.Headline), T.blueInk, Modifier.weight(1f))
                        Txt(svShort(k), ff(FF.Subheadline), T.muted, maxLines = 1)
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                SoftButton({ start() }, Modifier.weight(1f)) { Text(tr("再玩一次")) }
                ProminentButton(onClose, Modifier.weight(1f)) { Text(tr("完成")) }
            }
        } else Column(Modifier.align(Alignment.CenterHorizontally).fillMaxSize().widthIn(max = 640.dp)) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Txt(tr("分數 {0}", score), lat(16f), T.glyph, Modifier.weight(1f))
                for (i in 0 until 3) Icon(if (i < hearts) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null, tint = Color(0xFFFF6B6B))
            }
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
                val floor = maxHeight.value - 84f
                LaunchedEffect(over, floor) {
                    var last = withFrameNanos { it }
                    while (!over) { val t = withFrameNanos { it }; y += speed * minOf(0.1f, (t - last) / 1e9f); last = t; if (y > floor) answer(null) }
                }
                now?.let { w ->
                    val shape = RoundedCornerShape(22.dp)
                    Column(Modifier.offset(y = y.dp).padding(horizontal = 16.dp).clip(shape).glass(shape, T.key.copy(alpha = 0.4f)).padding(horizontal = 24.dp, vertical = 14.dp),
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Txt(w.h, sz(if (w.h.length > 14) 24f else 34f, FontWeight.SemiBold), T.blueInk, maxLines = 1)
                        Txt(svShort(w.k), ff(FF.Subheadline), T.muted, maxLines = 1)
                    }
                }
                shown?.let { Txt(it, ff(FF.Title3, FontWeight.Bold), T.wrongInk, Modifier.align(Alignment.Center).clip(CircleShape).background(T.wrongFill)
                    .border(1.5.dp, T.wrongEdge, CircleShape).padding(horizontal = 18.dp, vertical = 8.dp)) }
                Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(2.dp).background(T.btnEdge))
            }
            Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                for (a in listOf("en", "ett")) ProminentButton({ answer(a) }, Modifier.weight(1f).heightIn(min = 60.dp), if (a == "en") T.blueEdge else T.pinkEdge) { Text(a, style = sz(30f, FontWeight.Bold)) }
            }
        }
    }
}
