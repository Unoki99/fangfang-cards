import SwiftUI

enum QuizKind: CaseIterable {
    case meaningToWord   // 華語意思 → 選台語詞
    case wordToMeaning   // 台語詞 → 選意思
    case listen          // 聽發音 → 選詞
    case fillBlank       // 例句填空
    case romanization    // 漢字 → 選讀音
    case write           // 寫字題: 看意思和讀音 → 把詞寫出來 (自己對答案)
}

struct Question: Identifiable {
    let id = UUID()
    let card: Card
    let kind: QuizKind
    let options: [Card]
    let example: Example?
}

// MARK: - the colours of an answer: 答對 our shining green, 答錯 our shining red (unless chosen in 按鈕與標籤顏色)

enum AnswerShine {
    static func colour(_ ok: Bool) -> Color {
        if let v = CustomColors.map[ok ? "correct.e" : "wrong.e"] { return Color(hex: v) }
        let c = ok ? ToneColors.green : ToneColors.red
        return ToneColors.onPaper(c) ?? c
    }
}

/// a box that shines in a colour
struct ShineBox<C: View>: View {
    let colour: Color
    var radius: CGFloat = 22
    @ViewBuilder let content: () -> C
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(colour.opacity(0.2)))
            .background(shape.fill(T.fn))
            .overlay(shape.stroke(colour.opacity(0.9), lineWidth: 1.5))
            .shadow(color: colour.opacity(0.4), radius: 10)
    }
}

extension View {
    /// a choice of a question: shining green when it's the right one, red when it's the one picked and wrong
    func answerOption(done: Bool, good: Bool, bad: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let shines = good || bad, c = AnswerShine.colour(good)
        return padding(14)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(shape.fill(shines ? c.opacity(0.22) : .clear))
            .background(shape.fill(T.fn))
            // (not picked yet: the same edge as the app's other boxes)
            .overlay(shape.strokeBorder(shines ? c.opacity(0.9) : T.fnEdge, lineWidth: 1.5))
            .shadow(color: good || bad ? c.opacity(0.45) : .clear, radius: 9)
            .opacity(done && !good && !bad ? 0.5 : 1)
            .contentShape(shape)
    }
}

struct StudyView: View {
    /// true: only 例句填空 (fill in the blank in example sentences)
    var blanksOnly = false
    /// only these words (今天要學的詞, 要複習); nil = all of 不熟
    var words: [Card]? = nil
    /// only 寫字題
    var writeOnly = false
    /// the name a round left half way is kept under (要複習's own rounds: not mixed up with 今天要學的詞's)
    var saveAs: String? = nil
    /// 今天要學的詞: the next round's words, when this one is done (nil: the same ones again)
    var more: (() -> [Card])? = nil
    @State private var next: [Card]?
    /// the words given: the next round's, once there's one
    private var given: [Card]? { next ?? words }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @AppStorage("goal") private var goal = 3
    @AppStorage("sessionSize") private var sessionSize = 10
    @AppStorage(WordWrite.key) private var practiceWrite = true
    @Environment(\.horizontalSizeClass) private var hSize
    /// (華語's meanings in English: read so the page follows 設定)
    @AppStorage(ZhMeaning.key) private var zhEnglish = false

    @State private var queue: [Question] = []
    @State private var idx = 0
    @State private var chosen: Card?
    /// 寫字題: what you said about your writing
    @State private var wroteRight: Bool?
    @State private var right = 0
    @State private var wrong = 0
    @State private var learned: [Card] = []
    @State private var retried: Set<String> = []
    /// 寫字題: how many times a word not written right has been asked again
    @State private var writeTries: [String: Int] = [:]
    @AppStorage(Kaiti.styleKey) private var fontStyle = 0
    @StateObject private var stars = StarField()
    @State private var resumed = false
    /// a word tapped in a sentence, its entry open over the question
    @State private var opened: PracticeWord?
    /// a word without sentences of its own: other words' sentences that use it (its key → whose, the sentence)
    @State private var others: [String: [Shown]] = [:]

    private struct Shown { let card: Card; let x: Example }

    // MARK: the round as it is right now

    /// Kept while the page is open: were the page made again under you, it goes on at the same question, answered as it
    /// was (the round kept on the disk goes on at the next one).
    private struct Live {
        var queue: [Question], idx: Int, chosen: Card?, wroteRight: Bool?, right: Int, wrong: Int
        var learned: [Card], retried: Set<String>, writeTries: [String: Int]
        var opened: PracticeWord?
    }
    @MainActor private static var live: [String: Live] = [:]
    private var liveKey: String { "\(store.lang)|\(saveName)|\(saveScope)|\(store.practiceGroup ?? "")" }
    private func keepLive() {
        Self.live[liveKey] = idx < queue.count
            ? Live(queue: queue, idx: idx, chosen: chosen, wroteRight: wroteRight, right: right, wrong: wrong,
                   learned: learned, retried: retried, writeTries: writeTries, opened: opened) : nil
    }
    private func goOn() -> Bool {
        guard let l = Self.live[liveKey], l.idx < l.queue.count else { return false }
        queue = l.queue; idx = l.idx; chosen = l.chosen; wroteRight = l.wroteRight; right = l.right; wrong = l.wrong
        learned = l.learned; retried = l.retried; writeTries = l.writeTries
        opened = l.opened
        return true
    }
    private func leave() { Self.live[liveKey] = nil; dismiss() }

    // MARK: a round left half way

    private struct SavedQ: Codable { let k: String; let kind: Int; let opts: [String]; let ex: String? }
    private struct Saved: Codable {
        let qs: [SavedQ]; let idx: Int; let right: Int; let wrong: Int
        let learned: [String]; let retried: [String]
    }
    private var saveName: String { saveAs ?? (blanksOnly ? "blanks" : (writeOnly ? "write" : (words != nil ? "words" : "study"))) }
    private var saveScope: Int { words != nil ? -1 : store.practiceSaveScope }

    /// next: the question on show has been answered (it isn't asked again when the round is picked up)
    private func saveNow(next: Bool = false) {
        let at = idx + (next ? 1 : 0)
        guard at < queue.count else { PracticeSave.clear(saveName, zh: store.isZh); return }
        let qs = queue.map { q in
            SavedQ(k: q.card.k, kind: QuizKind.allCases.firstIndex(of: q.kind) ?? 0, opts: q.options.map(\.k), ex: q.example?.h)
        }
        PracticeSave.save(Saved(qs: qs, idx: at, right: right, wrong: wrong, learned: learned.map(\.k),
                                retried: Array(retried)),
                          saveName, zh: store.isZh, scope: saveScope)
    }

    private func restore() -> Bool {
        guard let s = PracticeSave.load(Saved.self, saveName, zh: store.isZh, scope: saveScope) else { return false }
        var qs: [Question] = []
        var at = 0
        for (i, sq) in s.qs.enumerated() {
            guard let c = store.card(for: sq.k), sq.kind < QuizKind.allCases.count else { continue }
            let kind = QuizKind.allCases[sq.kind]
            var opts = sq.opts.compactMap { store.card(for: $0) }
            guard opts.contains(c) else { continue }
            // (kept by an older version: choices of other lengths)
            if kind == .romanization, opts.contains(where: { store.syllables($0) != store.syllables(c) }) {
                opts = (store.distractors(for: c) + [c]).shuffled()
            }
            var ex: Example? = nil
            if let h = sq.ex {
                ex = (kind == .fillBlank ? store.blanks(c) : c.d.flatMap { $0.x }).first { $0.h == h }
                if ex == nil && kind == .fillBlank { continue }
            }
            if i < s.idx { at += 1 }
            qs.append(Question(card: c, kind: kind, options: opts, example: ex))
        }
        guard at < qs.count else { return false }
        queue = qs; idx = at; chosen = nil; right = s.right; wrong = s.wrong
        learned = s.learned.compactMap { store.card(for: $0) }
        retried = Set(s.retried)
        resumed = true
        return true
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // how far through the round: the potion fills up
                if !queue.isEmpty && idx < queue.count {
                    HStack(spacing: 10) {
                        PotionBar(value: Double(idx) / Double(max(queue.count, 1)), height: 22, showMarks: false, label: trs("練習進度"))
                        Text(tr("\(idx + 1)／\(queue.count)")).latFont(14).monospacedDigit().foregroundStyle(T.muted)
                    }
                    .padding(.horizontal).padding(.top, 2)
                    .frame(maxWidth: 700)
                }
                Group {
                    if queue.isEmpty {
                        Text(blanksOnly ? trs("沒有可填空的例句") : (writeOnly ? trs("沒有可書寫的詞") : trs("沒有不熟的詞"))).foregroundStyle(T.muted)
                    } else if idx >= queue.count {
                        summary
                    } else {
                        question(queue[idx])
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { ResumedNote(shown: $resumed).padding(.top, 4) }
            .starBursts(stars)
            .appBackground()
            .practicePage(store, $opened)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { leave() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        if idx > 0 && idx < queue.count { RestartPracticeButton { start() } }
                        RomButton()
                    }
                }
            }
        }
        .onAppear {
            // (台語: the dictionary, for the sentences' words)
            if !store.isZh && store.dict == nil { store.loadDict() }
            if queue.isEmpty && !goOn() && !restore() { start() }
        }
        .onChange(of: idx) { saveNow(); keepLive() }
        // (a word's entry open: it stays open too)
        .onChange(of: opened) { keepLive() }
    }

    // MARK: building a session

    private func start() { wroteRight = nil; begin(); saveNow(); keepLive() }

    private func begin() {
        if blanksOnly { startBlanks(); return }
        if writeOnly {
            // every word that can be written, once (one wrong is asked again later)
            let ws = (given ?? store.studyCards).filter { Store.canWrite($0.h) }
            queue = (charsOnly(ws) ? byFrequency(ws) : ws.shuffled()).map { make($0, .write) }
            idx = 0; chosen = nil; right = 0; wrong = 0; learned = []; retried = []
            return
        }
        // (the words due for review first, then the 不熟 ones that have been answered right the fewest times)
        let pool = given ?? store.studyCards
        // (single characters only: the most common first, always; those due for review before them)
        let chars = charsOnly(pool)
        let picked = (chars ? byFrequency(pool).sorted { (store.isDue($0.k) ? 0 : 1) < (store.isDue($1.k) ? 0 : 1) }
                            : pool.shuffled().sorted { order($0) < order($1) })
            .prefix(max(1, words != nil ? pool.count : sessionSize))
        var first: [Question] = [], second: [Question] = []
        for c in picked {
            let ks = kinds(for: c).shuffled()
            if let k = ks.first { first.append(make(c, k)) }
            if ks.count > 1 { second.append(make(c, ks[1])) }
        }
        queue = chars ? first + second : first.shuffled() + second.shuffled()
        idx = 0; chosen = nil; right = 0; wrong = 0; learned = []; retried = []
    }

    /// 例句填空 only: one sentence per word, a second (different) sentence later in the round when there is one
    private func startBlanks() {
        let words = store.studyCards
            .filter { !store.blanks($0).isEmpty }
            .shuffled()
            .sorted { order($0) < order($1) }
            .prefix(max(1, sessionSize))
        var first: [Question] = [], second: [Question] = []
        for c in words {
            let xs = store.blanks(c).shuffled()
            let opts = (store.distractors(for: c) + [c]).shuffled()
            first.append(Question(card: c, kind: .fillBlank, options: opts, example: xs[0]))
            if xs.count > 1 {
                second.append(Question(card: c, kind: .fillBlank, options: (store.distractors(for: c) + [c]).shuffled(), example: xs[1]))
            }
        }
        queue = first.shuffled() + second.shuffled()
        idx = 0; chosen = nil; right = 0; wrong = 0; learned = []; retried = []
    }

    private func kinds(for c: Card) -> [QuizKind] {
        let all = QuizKind.allCases.filter {
            switch $0 {
            case .listen: return c.audio != nil
            case .fillBlank: return !store.blanks(c).isEmpty
            case .write: return (practiceWrite || writeOnly) && Store.canWrite(c.h)
            default: return !c.d.isEmpty
            }
        }
        // 熟悉: understood already, so asked the other way round: the word from its meaning, in a sentence, written
        guard store.status(c) == WordMark.familiar else { return all }
        let active = all.filter { $0 == .meaningToWord || $0 == .fillBlank || $0 == .write }
        return active.isEmpty ? all : active
    }

    private func make(_ c: Card, _ k: QuizKind) -> Question {
        Question(card: c, kind: k,
                 options: (store.distractors(for: c) + [c]).shuffled(),
                 example: k == .fillBlank ? store.blanks(c).randomElement() : nil)
    }

    // MARK: one question

    @ViewBuilder
    private func question(_ q: Question) -> some View {
        if q.kind == .write {
            // (no scrolling: the finger writes in the square)
            // (answered on an iPad: the squares move to the left and the sentences come on their right)
            let xs = chosen == nil ? [] : examples(q), wide = hSize == .regular
            VStack(alignment: .leading, spacing: 14) {
                if chosen != nil { answerBox(q) } else { prompt(q) }
                WordWriteArea(chars: q.card.h.map(String.init), answered: chosen != nil, dontKnow: { answer(q, ok: false, again: true) },
                              beside: wide && !xs.isEmpty ? AnyView(sentences(xs, of: q.card)) : nil) { ok in answer(q, ok: ok) }
                    .id(q.id)
                if chosen != nil {
                    if !wide { sentences(xs, of: q.card) }
                    nextButton
                }
            }
            .padding()
            // (an iPad: room for a square for every character)
            .frame(maxWidth: hSize == .regular ? 1100 : 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .task(id: q.id) { await findOthers(q.card) }
        } else {
            choiceQuestion(q)
        }
    }

    @ViewBuilder
    private func choiceQuestion(_ q: Question) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                // (answered: the question's box is the answer, shining green or red, and the sentences with the word
                // take the choices' place; a word without any: the choices stay)
                let xs = chosen == nil ? [] : examples(q)
                if chosen != nil { answerBox(q, wrongPick: !xs.isEmpty) } else { prompt(q) }
                if xs.isEmpty { options(q) } else { sentences(xs, of: q.card) }
                if chosen != nil { nextButton }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task(id: q.id) {
            if q.kind == .listen, chosen == nil, let a = q.card.audio { Player.shared.play(a) }
            await findOthers(q.card)
        }
    }

    @ViewBuilder
    private func prompt(_ q: Question) -> some View {
        let c = q.card
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                switch q.kind {
                case .meaningToWord:
                    label(store.isZh ? trs("選出對應的詞") : trs("選出台語"))
                    meaningLine(c, hide: true)
                case .wordToMeaning:
                    label(trs("選出意思"))
                    HStack {
                        Text(c.h).scaledFont(52, weight: .medium).foregroundStyle(T.blueInk)
                        Spacer()
                        if let a = c.audio { PlayButton(path: a, size: 44) }
                    }
                    Text(store.cardRom(c, rom, place)).latFont(24).foregroundStyle(T.readingInk)
                case .listen:
                    label(trs("聽音選詞"))
                    HStack {
                        Spacer()
                        if let a = c.audio { PlayButton(path: a, size: 84) }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                case .fillBlank:
                    label(trs("例句填空"))
                    if let x = q.example {
                        PracticeBlank(card: c, x: x)
                        if let br = store.blankRom(c, x, rom, place) { Text(br).latFont(17).foregroundStyle(T.readingInk) }
                        // (a sentence you saved the word from yourself: its second-language line when it's from a
                        // video's subtitles, and the video)
                        if !x.z.isEmpty { Text(x.z).ffFont(.subheadline).foregroundStyle(T.muted) }
                        if let src = store.foundSource(x.h) {
                            Text(tr("新增例句") + "・" + src).ffFont(.caption).foregroundStyle(T.oliveInk).lineLimit(2)
                        } else if x.z.isEmpty || store.foundSentences(c.k).contains(x.h) {
                            Text(tr("新增例句")).ffFont(.caption).foregroundStyle(T.oliveInk)
                        }
                        if !x.n.isEmpty {
                            HStack(spacing: 8) {
                                PlayButton(path: Audio.examplePath(x.n), size: 28)
                                Text(tr("例句提示")).ffFont(.caption).foregroundStyle(T.muted)
                            }
                        }
                    }
                case .romanization:
                    label(trs("選出讀音"))
                    Text(c.h).scaledFont(60, weight: .medium).foregroundStyle(T.blueInk)
                    Text(meaning(c).t).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2)
                case .write:
                    label(trs("寫出這個詞"))
                    // (fewer clues the nearer the word is to learned: see writeClues)
                    let clues = writeClues(c)
                    if clues.meaning { meaningLine(c, hide: true) }
                    HStack(spacing: 12) {
                        if clues.reading { Text(store.cardRom(c, rom, place)).latFont(24).foregroundStyle(T.readingInk) }
                        Spacer()
                        if clues.audio, let a = c.audio { PlayButton(path: a, size: 40) }
                    }
                }
            }
        }
    }

    /// 寫出這個詞: the clues, fewer the nearer the word is to learned (its dots: 連續答對 out of the number that learns it).
    /// No dots: the meaning, the reading and the sound; then the sound and the meaning; then only the sound; last (and a
    /// word learned before, back for review) only the meaning.
    private func writeClues(_ c: Card) -> (meaning: Bool, reading: Bool, audio: Bool) {
        let g = max(1, goal), n = store.streak(c)
        let stage = store.isDue(c.k) || WordMark.knows(store.status(c)) ? 3 : min(3, (n * 3 + g - 1) / g)
        switch stage {
        case 0: return (true, true, true)
        case 1: return (true, false, true)
        case 2: return c.audio == nil ? (true, false, false) : (false, false, true)      // (no sound: the meaning)
        default: return (true, false, false)
        }
    }

    /// the meaning practice shows (英文 when 華語's meanings are chosen to be English)
    private func meaning(_ c: Card) -> (p: String, t: String) {
        _ = zhEnglish
        return store.practiceMeaning(c)
    }

    /// the meaning as a question: the word itself in it is hidden (～)
    private func meaningLine(_ c: Card, hide: Bool) -> some View {
        let m = meaning(c)
        let t = hide && c.h.count > 1 ? m.t.replacingOccurrences(of: c.h, with: "～") : m.t
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !m.p.isEmpty { Chip(text: m.p) }
            Text(t).ffFont(.title3).foregroundStyle(T.glyph)
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).ffFont(.subheadline, .bold).foregroundStyle(T.oliveInk)
    }

    @ViewBuilder
    private func options(_ q: Question) -> some View {
        let wide = q.kind == .wordToMeaning || q.kind == .romanization
        let cols = wide ? [GridItem(.flexible())] : [GridItem(.flexible()), GridItem(.flexible())]
        LazyVGrid(columns: cols, spacing: 12) {
            ForEach(q.options) { o in
                Button { pick(o, in: q) } label: { optionLabel(o, q) }.tip("#答案")
                    .buttonStyle(.fangPlain)
                    .disabled(chosen != nil)
            }
        }
    }

    private func optionLabel(_ o: Card, _ q: Question) -> some View {
        let answered = chosen != nil
        let isRight = o == q.card
        let isPicked = chosen == o
        return VStack(spacing: 4) {
            switch q.kind {
            case .wordToMeaning:
                Text(meaning(o).t).foregroundStyle(T.glyph).lineLimit(3).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .romanization:
                Text(store.cardRom(o, rom, place)).latFont(22).foregroundStyle(T.readingInk)
            default:
                Text(o.h).scaledFont(30, weight: .medium).foregroundStyle(T.blueInk)
                    .lineLimit(1).minimumScaleFactor(0.5)
                if answered {
                    Text(store.cardRom(o, rom, place)).latFont(14).foregroundStyle(T.readingInk)
                }
            }
        }
        .answerOption(done: answered, good: answered && isRight, bad: answered && isPicked && !isRight)
        .animation(.smooth(duration: 0.25), value: answered)
    }

    /// due for review: first; then the fewest right answers in a row
    private func order(_ c: Card) -> Int { store.isDue(c.k) ? -1 : store.streak(c) }

    /// (every word a single character: a round of characters)
    private func charsOnly(_ cs: [Card]) -> Bool { !cs.isEmpty && cs.allSatisfy { $0.h.count == 1 } }

    /// the most common first: the dictionary's order, else the cards' (which go most common first)
    private func byFrequency(_ cs: [Card]) -> [Card] {
        var at: [String: Int] = [:]
        for (i, c) in store.cards.enumerated() where at[c.h] == nil && c.h.count == 1 { at[c.h] = i }
        func r(_ c: Card) -> Int {
            let d = store.rankOf(c.k)
            return d != Int.max ? d : (at[c.h].map { 1_000_000 + $0 } ?? Int.max)
        }
        return cs.sorted { r($0) < r($1) }
    }

    private func pick(_ o: Card, in q: Question) {
        guard chosen == nil else { return }
        chosen = o
        record(q, ok: o == q.card)
    }

    /// 寫字題: graded by you
    /// again: 不會寫 (the word is written again a little later; a wrong one written isn't asked again)
    private func answer(_ q: Question, ok: Bool, again: Bool = false) {
        guard chosen == nil else { return }
        withAnimation(.smooth(duration: 0.55)) {
            wroteRight = ok
            chosen = q.card
        }
        record(q, ok: ok, again: again)
    }

    private func isRight(_ q: Question) -> Bool { q.kind == .write ? wroteRight == true : chosen == q.card }

    private func record(_ q: Question, ok: Bool, again: Bool = false) {
        if ok { right += 1 } else { wrong += 1 }
        if let a = q.card.audio, q.kind != .listen { Player.shared.play(a) }
        if store.answer(q.card, correct: ok, goal: goal) {
            learned.append(q.card)
            // learned: drop its remaining questions
            let rest = queue[(idx + 1)...].filter { $0.card != q.card }
            queue = Array(queue[...idx]) + rest
        } else if !ok && q.kind == .write && again && writeTries[q.card.k, default: 0] < 3 {
            // 不會寫: asked again right after the next word (at most three more times)
            writeTries[q.card.k, default: 0] += 1
            retried.insert(q.card.k)
            queue.insert(make(q.card, .write), at: min(idx + 2, queue.count))
        } else if !ok && q.kind != .write && !retried.contains(q.card.k) {
            // ask once more later, in another way
            retried.insert(q.card.k)
            let other = writeOnly ? .write : (kinds(for: q.card).filter { $0 != q.kind }.randomElement() ?? q.kind)
            queue.append(make(q.card, other))
        }
        saveNow(next: true)
        keepLive()
    }

    // MARK: the answer

    /// the question's box once it's answered: green or red, the word, its reading, its sound, what it means
    /// (wrongPick: with the choice picked under it, when that was wrong and the choices are gone)
    private func answerBox(_ q: Question, wrongPick: Bool = false) -> some View {
        let ok = isRight(q)
        let c = q.card
        let shine = AnswerShine.colour(ok)
        return ShineBox(colour: shine) {
            VStack(alignment: .leading, spacing: 8) {
                Text(ok ? (learned.contains(c) ? (store.reviewDays(c).map { tr("正確！\($0) 天後複習") } ?? trs("正確！已學會")) : trs("答對了！")) : trs("答錯了"))
                    .ffFont(.headline).foregroundStyle(shine)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        // (寫字題: the word in the 楷體 chosen for writing)
                        if q.kind == .write {
                            KaitiText(text: c.h, size: 38, color: T.blueInk).id(fontStyle)
                        } else {
                            Text(c.h).scaledFont(40, weight: .medium).foregroundStyle(T.blueInk)
                                .lineLimit(1).minimumScaleFactor(0.5)
                        }
                        Text(store.cardRom(c, rom, place)).latFont(20).foregroundStyle(T.readingInk)
                        Text(store.cardZy(c, place)).foregroundStyle(T.purpleInk).hongimLine()
                    }
                    Spacer(minLength: 0)
                    if let a = c.audio { PlayButton(path: a, size: 40) }
                }
                // 例句填空: the meaning the sentence is about; otherwise the word's first meaning (英文: the English)
                let en = store.englishMeanings(c)
                let sense = q.kind == .fillBlank && en == nil ? q.example.flatMap { c.meaning(of: $0) } : nil
                let m = meaning(c)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let p = sense?.p ?? (m.p.isEmpty ? nil : m.p), !p.isEmpty { Chip(text: p) }
                    Text(sense?.t ?? (en.map { $0.prefix(3).joined(separator: "; ") } ?? m.t)).foregroundStyle(T.glyph)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if wrongPick, !ok, let o = chosen {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "xmark").ffFont(.footnote, .bold).foregroundStyle(shine)
                        if q.kind != .romanization { Text(o.h).foregroundStyle(T.blueInk) }
                        Text(store.cardRom(o, rom, place)).latFont(16).foregroundStyle(T.readingInk)
                        Text(meaning(o).t).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1)
                    }
                    .padding(.top, 2)
                }
            }
        }
        .transition(.opacity)
    }

    /// the sentences with the word: the question's own first, then those you saved the word from, then the dictionary's
    /// (one of each meaning first), else other words' sentences that use it. At most four
    private func examples(_ q: Question) -> [Shown] {
        let c = q.card
        var xs: [Example] = []
        if q.kind == .fillBlank, let x = q.example { xs.append(x) }
        xs += store.foundSentences(c.k).filter { !c.h.isEmpty && $0.contains(c.h) }.suffix(1).map { s in
            Example(h: s, r: [s, s, s], z: store.foundTranslation(s), n: store.clip(s) ?? "", bh: nil, br: nil)
        }
        xs += c.d.compactMap { $0.x.first }
        xs += c.d.flatMap { $0.x.dropFirst() }
        var seen = Set<String>()
        let own = xs.filter { !$0.h.isEmpty && seen.insert(Self.sentenceKey($0.h)).inserted }.prefix(4).map { Shown(card: c, x: $0) }
        return own.isEmpty ? (others[c.k] ?? []) : own
    }

    /// (the same sentence under two meanings can end in 。 under one and ！ under the other: only its words count)
    private static func sentenceKey(_ h: String) -> String {
        let k = h.lowercased().filter { $0.isLetter || $0.isNumber }
        return k.isEmpty ? h : k
    }

    /// (a word without sentences of its own: looked for in the other cards' sentences while the question is on show)
    private func findOthers(_ c: Card) async {
        guard others[c.k] == nil, c.h.count > 1, !store.isSv, !store.isEn, c.d.allSatisfy({ $0.x.isEmpty }) else { return }
        let all = store.cards, word = c.h, key = c.k
        let hits = await Task.detached(priority: .userInitiated) { () -> [Shown] in
            var out: [Shown] = []
            for card in all {
                for d in card.d {
                    for x in d.x where x.h.contains(word) { out.append(Shown(card: card, x: x)) }
                }
                if out.count >= 24 { break }
            }
            return out
        }.value
        guard !Task.isCancelled else { return }
        // (the word itself, not the end of one word and the beginning of the next)
        var seen = Set<String>()
        others[key] = Array(hits.filter { s in
            guard seen.insert(Self.sentenceKey(s.x.h)).inserted else { return false }
            if c.isZh, let d = store.zh { return d.convertPieces(s.x.h).contains { $0.text.joined() == word } }
            guard let d = store.dict, let e = store.dictExample(d, s.card, s.x), e.count > 1 else { return false }
            return d.exampleWords(e[0], e[1]).contains { $0.key == key }
        }
        .sorted { $0.x.h.count < $1.x.h.count }.prefix(3))
    }

    /// (as high as they are; scrolled when there isn't room for them all)
    @ViewBuilder private func sentences(_ xs: [Shown], of c: Card) -> some View {
        if !xs.isEmpty {
            ViewThatFits(in: .vertical) {
                sentenceList(xs, c)
                ScrollView { sentenceList(xs, c) }
            }
            .transition(.opacity)
        }
    }
    private func sentenceList(_ xs: [Shown], _ c: Card) -> some View {
        VStack(spacing: 10) {
            ForEach(xs.indices, id: \.self) { i in
                Panel { PracticeExample(card: xs[i].card, x: xs[i].x, own: c.k) }
            }
        }
    }

    private var nextButton: some View {
        Button {
            // (a word's entry open over the page, or just opening: the question stays)
            guard opened == nil else { return }
            chosen = nil
            wroteRight = nil
            idx += 1
        } label: {
            Text(idx + 1 >= queue.count ? trs("看結果") : trs("下一題")).ffFont(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }.tip("看結果")
        .prominentButton(T.btnEdge)
    }

    // MARK: end

    private var summary: some View {
        // (今天要學的詞: another round while there are words left)
        let again = more?()
        return ScrollView {
            VStack(spacing: 18) {
                Text(tr("練習完成")).ffFont(.largeTitle, .bold).foregroundStyle(T.glyph)
                Text(tr("答對 \(right)・答錯 \(wrong)")).foregroundStyle(T.muted)
                if !learned.isEmpty {
                    Panel {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("已學會：")).ffFont(.headline).foregroundStyle(T.doneInk)
                            ForEach(learned) { WordRow(card: $0) }
                        }
                    }
                }
                HStack(spacing: 12) {
                    Button {
                        if let again { next = again }
                        start()
                    } label: { Text(more == nil ? tr("再練一次") : tr("下一輪")).frame(maxWidth: .infinity, minHeight: 40) }.tip("再練一次")
                        .softButton()
                        .disabled((again ?? given ?? store.studyCards).isEmpty)
                    Button { leave() } label: { Text(tr("完成")).frame(maxWidth: .infinity, minHeight: 40) }.tip("完成")
                        .prominentButton(T.btnEdge)
                }
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }
}
