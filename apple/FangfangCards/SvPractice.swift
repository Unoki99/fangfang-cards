import SwiftUI

// MARK: - 瑞典語 practice: its own questions, made from what Swedish is like (SvDrill.swift works out what to ask)
//
// A word goes from being recognised to being written: first its meaning, hearing it, its place in a sentence; then
// choosing it and putting it together from its parts; then spelling it from the meaning and from the sound. Between
// those, nouns are asked en or ett, and words with forms one of them.

/// the dictionary's words by class, for the wrong choices and for words to fill a round with
@MainActor
final class SvBank {
    private static var kept: (ObjectIdentifier, SvBank)?
    static func of(_ d: ZhDict) -> SvBank {
        if let k = kept, k.0 == ObjectIdentifier(d) { return k.1 }
        let b = SvBank(d)
        kept = (ObjectIdentifier(d), b)
        return b
    }

    let d: ZhDict
    /// word class → its words, the most common first
    private var byClass: [String: [Int]] = [:]
    private var all: [Int] = []

    init(_ d: ZhDict) {
        self.d = d
        for i in 0..<min(d.cardCount, d.entries.count) {
            let e = d.entries[i]
            guard !e.h.contains(" "), e.h.count >= 2, !(e.jp.isEmpty && e.enList.isEmpty) else { continue }
            all.append(i)
            byClass[e.pos.joined(separator: "|"), default: []].append(i)
        }
    }

    func item(_ i: Int, sentences: Bool = false) -> SvItem {
        let e = d.entries[i]
        var s = SvItem(k: e.k, h: e.h, pos: e.pos, forms: e.eq, zh: e.svZhAll + e.svZhMore, en: e.enList, syn: e.syn,
                       parts: SvMorpheme.parse(e.tw).map { (text: $0.text, kind: $0.kind.rawValue) })
        if sentences { s.ex = e.senses.flatMap(\.ex).map { (h: $0.h, z: $0.src) } }
        s.rank = i
        return s
    }
    func item(key: String, sentences: Bool = false) -> SvItem? { d.index[key].map { item($0, sentences: sentences) } }

    /// words of the same class, about as common, that don't mean the same
    private func near(_ w: SvItem) -> [Int] {
        var pool = byClass[w.pos.joined(separator: "|")] ?? []
        if pool.count < 30 { pool = all }
        // (a rare word or one of your own: among the common ones)
        let r = w.rank < d.cardCount ? w.rank : 1500
        let at = pool.firstIndex { $0 >= r } ?? max(0, pool.count - 1)
        let lo = max(0, at - 120), hi = min(pool.count, lo + 240)
        return pool[max(0, hi - 240)..<hi].shuffled()
    }
    func others(_ w: SvItem, _ n: Int = 3) -> [SvItem] {
        var out: [SvItem] = []
        for i in near(w) where d.entries[i].k != w.k && d.entries[i].h != w.h {
            let x = item(i)
            if SvDrill.alikeInMeaning(w, x) || out.contains(where: { $0.h == x.h || SvDrill.alikeInMeaning($0, x) }) { continue }
            out.append(x)
            if out.count == n { break }
        }
        return out
    }
    /// other words put in the same form (a past tense among past tenses: the form doesn't give the answer away)
    func inForm(_ w: SvItem, slot: Int, not form: String, _ n: Int = 3) -> [String] {
        var out: [String] = []
        for i in near(w) where d.entries[i].k != w.k {
            let x = item(i), s = SvForms.slots(x)
            guard slot < s.count, let f = s[slot], f.lowercased() != form.lowercased(), !out.contains(f), !SvDrill.alikeInMeaning(w, x) else { continue }
            out.append(f)
            if out.count == n { break }
        }
        return out
    }
    /// words written nearly the same (skön: kön, sköt, sken)
    func lookAlikes(_ w: SvItem, _ n: Int = 3) -> [String] {
        let me = w.h.lowercased()
        var best: [(Int, String)] = []
        for i in all.prefix(6000) {
            let h = d.entries[i].h.lowercased()
            guard h != me, abs(h.count - me.count) <= 2, !w.forms.contains(h) else { continue }
            let s = SvDrill.lookAlike(me, h)
            if best.count < 8 || s < best[best.count - 1].0 {
                guard !best.contains(where: { $0.1 == h }) else { continue }
                best.append((s, h)); best.sort { $0.0 < $1.0 }
                if best.count > 8 { best.removeLast() }
            }
        }
        return best.map(\.1).shuffled().prefix(n).map { $0 }
    }
    /// common words, each the only one written so (not var, the verb and the noun), that `fits`
    func common(_ n: Int, within: Int = 2500, not used: Set<String>, _ fits: (SvItem) -> Bool) -> [SvItem] {
        var out: [SvItem] = []
        for i in all.prefix(within).shuffled() {
            let e = d.entries[i]
            guard !used.contains(e.k), d.svIndices(e.h).allSatisfy({ d.entries[$0].h == e.h && d.entries[$0].k == e.k }) else { continue }
            let x = item(i, sentences: true)
            if fits(x) { out.append(x); if out.count == n { break } }
        }
        return out
    }
    /// pieces of other long words
    func otherPieces(_ mine: [String], _ n: Int) -> [String] {
        var out: [String] = []
        for i in all.shuffled().prefix(3000) {
            guard let p = SvDrill.pieces(item(i))?.first(where: { $0.count >= 3 }), !mine.contains(p), !out.contains(p) else { continue }
            out.append(p.lowercased())
            if out.count == n { break }
        }
        return out
    }
}

extension Store {
    /// a Swedish word's meaning as practice shows it (設定 says which languages): Chinese, English
    func svMeaning(_ k: String) -> (zh: String, en: String) {
        guard let e = zh?.entry(k) else { return ("", "") }
        let zh = e.svZh.prefix(3).map { $0.replacingOccurrences(of: "≈", with: "") }.joined(separator: "、")
        let en = e.svHideEnglish ? "" : e.enList.prefix(3).joined(separator: "; ")
        if zh.isEmpty && en.isEmpty { return ("", e.senseTexts.first ?? "") }
        return (zh, en)
    }
    /// a few words of it, for a small tile
    func svShort(_ k: String) -> String {
        let m = svMeaning(k)
        let one = (m.zh.isEmpty ? m.en : m.zh).components(separatedBy: CharacterSet(charactersIn: "、，；;,(（")).first ?? ""
        return one.trimmingCharacters(in: .whitespaces)
    }
}

enum SvKind: Int, Codable {
    case meaning     // the word → what it means
    case word        // what it means → the word
    case listen      // the sound → the word, among ones spelled nearly the same
    case gap         // a sentence → the word that fits, in its form
    case build       // what it means → the long word from its pieces
    case spell       // what it means → typed
    case dictation   // the sound → typed
    case gender      // en or ett
    case form        // a form of it, chosen
    case formTyped   // a form of it, typed

    /// says whether the word is known (the others: only how it's used)
    var knows: Bool { rawValue <= SvKind.dictation.rawValue }
    var typed: Bool { self == .spell || self == .dictation || self == .formTyped }
}

/// which questions a round has
enum SvMode: String, Identifiable {
    case all, spell, forms, build, gap, gender
    var id: String { rawValue }
}

struct SvQuestion: Identifiable, Codable, Equatable {
    var id = UUID()
    let k: String
    let kind: SvKind
    /// the choices (gap, listen, form: words; meaning, word: entries' keys), or the pieces to build with
    var options: [String] = []
    var answer = ""
    /// gap: the sentence, which of its words, what it means
    var sentence = ""
    var at = 0
    var trans = ""
    /// form: what kind, and the words around it
    var form = 0
    var before = ""
    var after = ""
    /// spell: the first letter shown
    var easy = false
}

/// every way of practising words opens this: 瑞典語 has its own page
struct PracticeRun: View {
    var blanksOnly = false
    var words: [Card]? = nil
    var writeOnly = false
    var saveAs: String? = nil
    var more: (() -> [Card])? = nil
    @EnvironmentObject var store: Store
    var body: some View {
        if store.lang == 5 {
            SvStudyView(mode: blanksOnly ? .gap : writeOnly ? .spell : .all, words: words, saveAs: saveAs, more: more)
        } else {
            StudyView(blanksOnly: blanksOnly, words: words, writeOnly: writeOnly, saveAs: saveAs, more: more)
        }
    }
}

struct SvStudyView: View {
    var mode: SvMode = .all
    /// only these words; nil: 不熟's (the ones due first)
    var words: [Card]? = nil
    var saveAs: String? = nil
    /// the next round's words, when this one is done
    var more: (() -> [Card])? = nil

    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("goal") private var goal = 3
    @AppStorage("sessionSize") private var sessionSize = 10
    @State private var next: [Card]?
    @State private var queue: [SvQuestion] = []
    @State private var idx = 0
    /// answered: nil not yet
    @State private var result: Bool?
    @State private var chosen: String?
    @State private var typed = ""
    /// what was typed the first time, close but not right: one more try
    @State private var slip: String?
    @State private var note: String?
    /// the pieces put in place (their places in the options)
    @State private var placed: [Int] = []
    @State private var right = 0
    @State private var wrong = 0
    @State private var learned: [String] = []
    @State private var missed: [String] = []
    @State private var retried: Set<String> = []
    /// en 或 ett: the nouns asked already (the next round takes others, until there are none left)
    @State private var asked: Set<String> = []
    @State private var resumed = false
    @State private var opened: PracticeWord?
    @FocusState private var focused: Bool
    @StateObject private var stars = StarField()

    // MARK: a round left half way

    private struct Saved: Codable {
        let qs: [SvQuestion]; let idx: Int; let right: Int; let wrong: Int
        let learned: [String]; let missed: [String]; let retried: [String]
    }
    private var saveName: String { "sv." + (saveAs ?? mode.rawValue) }
    private var saveScope: Int { words != nil ? -1 : store.practiceTopic }
    private func saveNow(next: Bool = false) {
        let at = idx + (next ? 1 : 0)
        guard at < queue.count else { PracticeSave.clear(saveName, zh: true); return }
        PracticeSave.save(Saved(qs: queue, idx: at, right: right, wrong: wrong, learned: learned, missed: missed, retried: Array(retried)),
                          saveName, zh: true, scope: saveScope)
    }
    private func restore() -> Bool {
        guard let s = PracticeSave.load(Saved.self, saveName, zh: true, scope: saveScope), s.idx < s.qs.count,
              s.qs.allSatisfy({ store.zh?.entry($0.k) != nil }) else { return false }
        queue = s.qs; idx = s.idx; right = s.right; wrong = s.wrong
        learned = s.learned; missed = s.missed; retried = Set(s.retried)
        resumed = true
        ready()
        return true
    }

    // MARK: making a round

    private func start() {
        right = 0; wrong = 0; learned = []; missed = []; retried = []; idx = 0
        guard let d = store.zh, d.isSv, !d.isEn else { queue = []; return }
        let bank = SvBank.of(d)
        var seen = Set<String>()
        let given = (next ?? words ?? (mode == .gender ? store.practiceCards : store.studyCards)).filter { seen.insert($0.k).inserted }
        // the ones due first, then the ones answered right the fewest times
        let sorted = given.shuffled().sorted { step($0) < step($1) }
        let size = max(1, words != nil && mode == .all ? given.count : sessionSize)
        if mode == .all {
            var first: [SvQuestion] = [], second: [SvQuestion] = []
            var asides = max(2, size / 2)
            for c in sorted.prefix(size) {
                guard let w = bank.item(key: c.k, sentences: true) else { continue }
                let level = store.isDue(c.k) ? 3 : store.streak(c)
                let ladder = steps(w, level)
                if let q = ladder.0.shuffled().lazy.compactMap({ make(w, $0, bank, level) }).first { first.append(q) }
                if let q = ladder.1.shuffled().lazy.compactMap({ make(w, $0, bank, level) }).first(where: { q in q.kind != first.last?.kind }) { second.append(q) }
                if asides > 0, let q = [SvKind.gender, level > 0 ? .formTyped : .form].shuffled().lazy.compactMap({ make(w, $0, bank, level) }).first {
                    second.append(q); asides -= 1
                }
            }
            queue = first.shuffled() + second.shuffled()
        } else {
            // one kind only: 不熟's words it can be asked of, then common ones
            var ws: [SvItem] = []
            func take(_ cs: [Card]) {
                for c in cs {
                    if ws.count >= size { break }
                    if let w = bank.item(key: c.k, sentences: true), fits(w) { ws.append(w) }
                }
            }
            if mode == .gender {
                // (only the nouns you're learning, however well known: this doesn't count for that)
                take(given.filter { !asked.contains($0.k) }.shuffled())
                if ws.isEmpty { asked = []; take(given.shuffled()) }
                asked.formUnion(ws.map(\.k))
            } else { take(sorted) }
            if words == nil, mode != .spell, mode != .gender, ws.count < size {
                ws += bank.common(size - ws.count, not: Set(ws.map(\.k))) { fits($0) }
            }
            var qs: [SvQuestion] = [], later: [SvQuestion] = []
            for w in ws {
                switch mode {
                case .spell:
                    if let q = make(w, .dictation, bank, 0) { qs.append(q) }
                    if let q = make(w, .spell, bank, 1) { later.append(q) }
                case .forms:
                    if let q = make(w, .form, bank, 0) {
                        qs.append(q)
                        // (another of its forms, typed)
                        if let t = make(w, .formTyped, bank, 1, not: q.form) { later.append(t) }
                    }
                case .build: if let q = make(w, .build, bank, 1) { qs.append(q) }
                case .gender: if let q = make(w, .gender, bank, 1) { qs.append(q) }
                default: if let q = make(w, .gap, bank, 1) { qs.append(q) }
                }
            }
            queue = qs.shuffled() + later.shuffled()
        }
        ready()
        saveNow()
    }

    private func step(_ c: Card) -> Int { store.isDue(c.k) ? -1 : store.streak(c) }

    private func fits(_ w: SvItem) -> Bool {
        switch mode {
        case .forms: return !SvDrill.formAsks(w).isEmpty
        case .build: return SvDrill.pieces(w) != nil
        case .gender: return SvForms.noun(w) != nil
        case .gap: return w.ex.contains { !$0.z.isEmpty && SvDrill.gap(w, $0.h) != nil } || store.foundSentences(w.k).contains { SvDrill.gap(w, $0) != nil }
        default: return true
        }
    }

    /// what's asked the nearer a word is to known: first, and later in the round
    private func steps(_ w: SvItem, _ level: Int) -> ([SvKind], [SvKind]) {
        switch level {
        case 0: return ([.meaning], [.gap, .listen, .word])
        case 1: return ([.word, .gap, .build], [.dictation, .spell])
        default: return ([.spell], [.dictation, .gap, .build])
        }
    }

    private func make(_ w: SvItem, _ kind: SvKind, _ bank: SvBank, _ level: Int, not form: Int? = nil) -> SvQuestion? {
        var q = SvQuestion(k: w.k, kind: kind)
        q.answer = w.h
        switch kind {
        case .meaning, .word:
            let o = bank.others(w).map(\.k)
            guard o.count == 3 else { return nil }
            q.options = (o + [w.k]).shuffled(); q.answer = w.k
        case .listen:
            guard !w.h.contains(" ") else { return nil }
            let o = bank.lookAlikes(w)
            guard o.count == 3 else { return nil }
            q.options = (o + [w.h]).shuffled()
        case .gap:
            // (a sentence you saved the word from yourself first)
            let mine = store.foundSentences(w.k).map { (h: $0, z: store.foundTranslation($0)) }
            let xs = mine.shuffled() + w.ex.filter { !$0.z.isEmpty }.shuffled()
            guard let (x, g) = xs.lazy.compactMap({ x in SvDrill.gap(w, x.h).map { (x, $0) } }).first else { return nil }
            let o = bank.inForm(w, slot: g.slot, not: g.form)
            guard o.count == 3 else { return nil }
            // (all written as the answer is: a capital at the start would give it away)
            q.answer = g.form.lowercased() == w.h.lowercased() ? w.h : g.form.lowercased()
            q.options = (o + [q.answer]).shuffled()
            q.sentence = x.h; q.at = g.at; q.trans = x.z
        case .build:
            guard let p = SvDrill.pieces(w) else { return nil }
            q.options = (p + bank.otherPieces(p, 2)).shuffled()
        case .spell: q.easy = level < 2
        case .dictation: break
        case .gender:
            guard let n = SvForms.noun(w) else { return nil }
            q.answer = n.article; q.options = ["en", "ett"]
        case .form, .formTyped:
            let asks = SvDrill.formAsks(w).filter { $0.kind != form }
            guard let a = asks.randomElement() else { return nil }
            q.answer = a.answer; q.form = a.kind; q.before = a.before; q.after = a.after
            if kind == .form {
                let o = SvDrill.wrongForms(w, a)
                guard o.count >= 2 else { return nil }
                q.options = (o + [a.answer]).shuffled()
            }
        }
        return q
    }

    // MARK: answering

    /// a new question on show
    private func ready() {
        result = nil; chosen = nil; typed = ""; slip = nil; note = nil; placed = []
        guard idx < queue.count else { return }
        let q = queue[idx]
        if q.kind == .listen || q.kind == .dictation { Player.shared.play("tts:" + word(q)) }
    }
    private func word(_ q: SvQuestion) -> String { store.zh?.entry(q.k)?.h ?? "" }

    private func pick(_ o: String, _ q: SvQuestion) {
        guard result == nil else { return }
        chosen = o
        finish(q, ok: o == q.answer)
    }

    private func submit(_ q: SvQuestion) {
        let t = SvDrill.fold(typed)
        guard result == nil, !t.isEmpty else { return }
        switch SvDrill.judge(t, q.answer) {
        case .right: finish(q, ok: true)
        case .accents, .near:
            // (one letter off: once more)
            if slip == nil { slip = t; note = trs("很接近，請再檢查"); focused = true } else { finish(q, ok: false) }
        case .wrong:
            // (another word that means the same isn't wrong, only not the one asked)
            if q.kind == .spell, let d = store.zh, let me = SvBank.of(d).item(key: q.k),
               d.svIndices(t).contains(where: { d.entries[$0].h.lowercased() == t && SvDrill.alikeInMeaning(me, SvBank.of(d).item($0)) }) {
                note = trs("意思相符，但答案是另一個詞"); typed = ""; focused = true
            } else { finish(q, ok: false) }
        }
    }

    private func put(_ i: Int, _ q: SvQuestion) {
        guard result == nil, !placed.contains(i) else { return }
        withAnimation(.snappy) { placed.append(i) }
        let made = placed.map { q.options[$0] }.joined().lowercased(), whole = q.answer.lowercased()
        if made == whole { finish(q, ok: true) } else if made.count >= whole.count { finish(q, ok: false) }
    }

    private func finish(_ q: SvQuestion, ok: Bool) {
        focused = false
        withAnimation(.snappy) { result = ok }
        if ok { right += 1 } else { wrong += 1; if !missed.contains(q.k) { missed.append(q.k) } }
        Player.shared.play("tts:" + (q.kind == .form || q.kind == .formTyped ? q.answer : q.kind == .gender ? q.answer + " " + word(q) : word(q)))
        let c = store.card(for: q.k)
        let practised = c.map { store.progress.status[$0.k] == 2 || store.isDue($0.k) } ?? false
        if q.kind.knows, practised, let c {
            if store.answer(c, correct: ok, goal: goal) {
                learned.append(q.k)
                // learned: its other questions about knowing it go
                queue = Array(queue[...idx]) + queue[(idx + 1)...].filter { $0.k != q.k || !$0.kind.knows }
            }
        } else { store.tally(correct: ok) }
        if !ok, !retried.contains(q.k + "\(q.kind.rawValue)") {
            // once more at the end of the round
            retried.insert(q.k + "\(q.kind.rawValue)")
            var again = q
            again.id = UUID()
            if again.kind != .gender { again.options.shuffle() }
            queue.append(again)
        }
        saveNow(next: true)
        // (en 或 ett, right: the next one by itself, once it has been said)
        if mode == .gender && ok {
            Task {
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                if idx < queue.count, queue[idx].id == q.id, result != nil { advance() }
            }
        }
    }
    private func advance() { idx += 1; ready(); saveNow() }

    // MARK: the page

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !queue.isEmpty && idx < queue.count {
                    HStack(spacing: 10) {
                        PotionBar(value: Double(idx) / Double(max(queue.count, 1)), height: 22, showMarks: false, label: trs("練習進度"))
                        Text(tr("\(idx + 1)／\(queue.count)")).latFont(14).monospacedDigit().foregroundStyle(T.muted)
                    }
                    .padding(.horizontal).padding(.top, 2)
                    .frame(maxWidth: 700)
                }
                Group {
                    if queue.isEmpty { Text(mode == .gender ? tr("沒有不熟的名詞") : tr("沒有不熟的詞")).foregroundStyle(T.muted) }
                    else if idx >= queue.count { summary }
                    else { page(queue[idx]) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(alignment: .top) { ResumedNote(shown: $resumed).padding(.top, 4) }
            .starBursts(stars)
            .appBackground()
            .practiceWordOpener(store, $opened)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if idx > 0 && idx < queue.count { RestartPracticeButton { start() } }
                }
            }
        }
        .onAppear { if queue.isEmpty && !restore() { start() } }
    }

    private func page(_ q: SvQuestion) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Panel { prompt(q).frame(maxWidth: .infinity, alignment: .leading) }
                    if q.kind.typed { typing(q) }
                    else if q.kind == .build { building(q) }
                    else if q.kind == .gender { genders(q) }
                    else { choices(q) }
                    if result != nil, !(mode == .gender && result == true) { feedback(q).id("feedback") }
                }
                .padding()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: result) { _, r in if r != nil { withAnimation { proxy.scrollTo("feedback", anchor: .bottom) } } }
        }
        .id(q.id)
    }

    private static let formNames = ["現在式", "過去式", "完成式", "定形", "複數", "ett 形", "複數形", "比較級", "最高級"]

    private func title(_ q: SvQuestion) -> String {
        switch q.kind {
        case .meaning: return trs("選出意思")
        case .word: return trs("選出瑞典語")
        case .listen: return trs("聽音選詞")
        case .gap: return trs("例句填空")
        case .build: return trs("拼出複合詞")
        case .spell: return trs("拼出這個詞")
        case .dictation: return trs("聽寫")
        case .gender: return "en / ett"
        case .form, .formTyped: return trs(Self.formNames[min(q.form, 8)])
        }
    }

    @ViewBuilder private func prompt(_ q: SvQuestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title(q)).ffFont(.subheadline, .bold).foregroundStyle(T.oliveInk)
            switch q.kind {
            case .meaning:
                HStack {
                    Text(word(q)).scaledFont(44, weight: .medium).foregroundStyle(T.blueInk).minimumScaleFactor(0.5).lineLimit(2)
                    Spacer()
                    PlayButton(path: "tts:" + word(q), size: 44)
                }
            case .word, .build:
                meaningText(q.k, size: .title2)
            case .spell:
                meaningText(q.k, size: .title2)
                Text(SvDrill.dots(q.answer, first: q.easy)).scaledFont(22, weight: .semibold).foregroundStyle(T.muted)
                    .lineLimit(1).minimumScaleFactor(0.4)
            case .listen, .dictation:
                HStack { Spacer(); PlayButton(path: "tts:" + word(q), size: 84); Spacer() }.padding(.vertical, 6)
            case .gap:
                SvGapSentence(sentence: q.sentence, at: q.at, shown: result != nil) { opened = $0 }
                if !q.trans.isEmpty { Text(q.trans).ffFont(.subheadline).foregroundStyle(T.muted) }
            case .gender:
                HStack {
                    (Text(result == nil ? "＿＿" : q.answer).foregroundStyle(result == nil ? T.muted : T.correctInk)
                        + Text(" " + word(q)).foregroundStyle(T.blueInk))
                        .scaledFont(40, weight: .medium).minimumScaleFactor(0.5).lineLimit(1)
                    Spacer()
                }
                meaningText(q.k, size: .subheadline)
            case .form, .formTyped:
                Text(word(q)).scaledFont(38, weight: .medium).foregroundStyle(T.blueInk).minimumScaleFactor(0.5).lineLimit(1)
                meaningText(q.k, size: .subheadline)
                formLine(q)
            }
        }
    }

    /// i går ＿＿ (the answer in it once it's answered)
    private func formLine(_ q: SvQuestion) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !q.before.isEmpty { Text(q.before) }
            Text(result == nil ? "＿＿＿" : q.answer).foregroundStyle(result == nil ? T.muted : T.correctInk)
            if !q.after.isEmpty { Text(q.after) }
        }
        .scaledFont(24, weight: .semibold)
        .foregroundStyle(T.glyph)
    }

    private func meaningText(_ k: String, size: FFStyle) -> some View {
        let m = store.svMeaning(k)
        return VStack(alignment: .leading, spacing: 3) {
            if !m.zh.isEmpty { Text(m.zh).ffFont(size).foregroundStyle(T.glyph) }
            if !m.en.isEmpty {
                Text(m.en).ffFont(m.zh.isEmpty ? size : .subheadline).foregroundStyle(m.zh.isEmpty ? T.glyph : T.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: ways to answer

    private func choices(_ q: SvQuestion) -> some View {
        let wide = q.kind == .meaning
        return LazyVGrid(columns: wide ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(q.options, id: \.self) { o in choice(o, q) }
        }
    }

    private func choice(_ o: String, _ q: SvQuestion) -> some View {
        let done = result != nil, good = done && o == q.answer, bad = done && o == chosen && !good
        return Button { pick(o, q) } label: {
            Group {
                if q.kind == .meaning { meaningText(o, size: .body).frame(maxWidth: .infinity, alignment: .leading) }
                else {
                    Text(q.kind == .word ? (store.zh?.entry(o)?.h ?? "") : o)
                        .scaledFont(24, weight: .medium).foregroundStyle(T.blueInk).lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 64)
            .glassSurface(RoundedRectangle(cornerRadius: 18),
                          tint: good ? T.correctEdge.opacity(0.75) : bad ? T.wrongEdge.opacity(0.75) : T.key.opacity(0.35),
                          interactive: !done,
                          fallback: good ? T.correctFill : bad ? T.wrongFill : T.key,
                          edge: good ? T.correctEdge : bad ? T.wrongEdge : T.keyEdge)
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }.tip("#答案")
        .buttonStyle(.fangPlain)
        .disabled(done)
    }

    private func genders(_ q: SvQuestion) -> some View {
        HStack(spacing: 14) {
            ForEach(q.options, id: \.self) { o in
                Button { pick(o, q) } label: { Text(o).scaledFont(30, weight: .bold).frame(maxWidth: .infinity, minHeight: 60) }.tip("#答案")
                    .prominentButton(genderTint(o, q))
                    .allowsHitTesting(result == nil)
                    .keyboardShortcut(o == "en" ? .leftArrow : .rightArrow, modifiers: [])
            }
        }
    }
    private func genderTint(_ o: String, _ q: SvQuestion) -> Color {
        if result == nil { return o == "en" ? T.blueEdge : T.pinkEdge }
        return o == q.answer ? T.correctEdge : o == chosen ? T.wrongEdge : T.fnEdge
    }

    private func typing(_ q: SvQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.alphabet)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { submit(q) }
                .scaledFont(26, weight: .medium)
                .foregroundStyle(result == false ? T.wrongInk : result == true ? T.correctInk : T.glyph)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 16).fill(T.fn.opacity(0.8)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(result == false ? T.wrongEdge : result == true ? T.correctEdge : T.fnEdge, lineWidth: 1.5))
                .disabled(result != nil)
                .accessibilityLabel(title(q))
                // (the keyboard, once the field is there)
                .task(id: q.id) {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    if result == nil { focused = true }
                }
            if result == nil {
                if let note { Text(note).ffFont(.footnote, .semibold).foregroundStyle(T.oliveInk) }
                HStack(spacing: 8) {
                    // (a keyboard without them)
                    ForEach(["å", "ä", "ö"], id: \.self) { l in
                        Button { typed += l; focused = true } label: { Text(l).ffFont(.title3, .semibold).frame(width: 30, height: 30) }.tip("#補字母")
                            .softButton()
                    }
                    Spacer()
                    Button { finish(q, ok: false) } label: { Text(tr("不會")).frame(minHeight: 30) }.tip("不會")
                        .softButton()
                    Button { submit(q) } label: { Text(tr("對答案")).frame(minHeight: 30) }.tip("對答案")
                        .prominentButton(T.btnEdge)
                        .disabled(SvDrill.fold(typed).isEmpty)
                }
            }
        }
    }

    private func building(_ q: SvQuestion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            FlowLayout(spacing: 6) {
                ForEach(placed, id: \.self) { i in
                    Button { if result == nil { withAnimation(.snappy) { placed.removeAll { $0 == i } } } } label: { piece(q.options[i], on: true) }.tip("#排好的詞")
                        .buttonStyle(.fangPlain)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(result == nil ? T.fnEdge : result == true ? T.correctEdge : T.wrongEdge, lineWidth: 1.5))
            if result == nil {
                FlowLayout(spacing: 8) {
                    ForEach(q.options.indices.filter { !placed.contains($0) }, id: \.self) { i in
                        Button { put(i, q) } label: { piece(q.options[i], on: false) }.tip("#排詞").buttonStyle(.fangPlain)
                    }
                }
            }
        }
    }
    private func piece(_ s: String, on: Bool) -> some View {
        Text(s).scaledFont(24, weight: .semibold).foregroundStyle(T.blueInk)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .glassSurface(RoundedRectangle(cornerRadius: 14), tint: T.key.opacity(on ? 0.6 : 0.35), interactive: result == nil, fallback: T.key, edge: T.keyEdge)
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: after the answer

    @ViewBuilder private func feedback(_ q: SvQuestion) -> some View {
        let ok = result == true
        VStack(alignment: .leading, spacing: 14) {
            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ok ? (learned.contains(q.k) ? trs("正確！已學會") : trs("答對了！")) : trs("答錯了"))
                        .ffFont(.headline).foregroundStyle(ok ? T.correctInk : T.wrongInk)
                    if let c = store.card(for: q.k) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Button { opened = PracticeWord(id: q.k) } label: {
                                Text(store.cardHan(c, -1, base: T.blueInk)).scaledFont(30, weight: .medium).toneGlow()
                                    .lineLimit(1).minimumScaleFactor(0.5)
                            }.tip("#詞條")
                            .buttonStyle(.fangPlain)
                            Spacer()
                            PlayButton(path: "tts:" + c.h, size: 34)
                        }
                        meaningText(q.k, size: .body)
                        details(q, c)
                    }
                }
            }
            Button { advance() } label: {
                Text(idx + 1 >= queue.count ? trs("看結果") : trs("下一題")).ffFont(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }.tip("看結果")
            .prominentButton(T.btnEdge)
            .keyboardShortcut(.defaultAction)
        }
    }

    /// its forms, its parts, a sentence with it
    @ViewBuilder private func details(_ q: SvQuestion, _ c: Card) -> some View {
        if let d = store.zh, let w = SvBank.of(d).item(key: q.k) {
            let line = SvForms.line(w)
            if !line.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(line.indices, id: \.self) { i in
                        let asked = (q.kind == .form || q.kind == .formTyped) && line[i] == q.answer || q.kind == .gender && i == 0
                        Text(line[i]).ffFont(.subheadline, .semibold).foregroundStyle(asked ? T.correctInk : T.glyph)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(asked ? T.correctFill : T.fn.opacity(0.7)))
                            .overlay(Capsule().stroke(asked ? T.correctEdge : T.fnEdge, lineWidth: 1))
                    }
                }
            }
            if q.kind == .build { partMeanings(d, q.k) }
            if q.kind != .gap, let x = c.d.lazy.flatMap({ $0.x }).first { PracticeExample(card: c, x: x) }
        }
    }

    /// kyl 冷 ＋ skåp 櫃子
    private func partMeanings(_ d: ZhDict, _ k: String) -> some View {
        let roots = SvMorpheme.parse(d.entry(k)?.tw ?? []).filter { $0.kind == .root }
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(roots) { m in
                Button { if let key = d.svKey(m.word) { opened = PracticeWord(id: key) } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(m.word).ffFont(.subheadline, .semibold).foregroundStyle(T.blueInk)
                        Text(d.svWordGloss(m.word)?.replacingOccurrences(of: "≈", with: "") ?? "").ffFont(.subheadline).foregroundStyle(T.muted)
                    }
                    .contentShape(Rectangle())
                }.tip("#詞條")
                .buttonStyle(.fangPlain)
            }
        }
    }

    private var summary: some View {
        let again = more?()
        return ScrollView {
            VStack(spacing: 18) {
                Text(tr("練習完成")).ffFont(.largeTitle, .bold).foregroundStyle(T.glyph)
                Text(tr("答對 \(right)・答錯 \(wrong)")).foregroundStyle(T.muted)
                list(tr("已學會："), learned, T.doneInk)
                list(tr("答錯的詞"), missed, T.wrongInk)
                HStack(spacing: 12) {
                    Button {
                        if let again { next = again }
                        start()
                    } label: { Text(more == nil ? tr("再練一次") : tr("下一輪")).frame(maxWidth: .infinity, minHeight: 40) }.tip("再練一次")
                        .softButton()
                        .disabled(again?.isEmpty ?? false)
                    Button { dismiss() } label: { Text(tr("完成")).frame(maxWidth: .infinity, minHeight: 40) }.tip("完成")
                        .prominentButton(T.btnEdge)
                }
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func list(_ name: String, _ ks: [String], _ ink: Color) -> some View {
        if !ks.isEmpty {
            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    Text(name).ffFont(.headline).foregroundStyle(ink)
                    ForEach(ks, id: \.self) { k in
                        if let c = store.card(for: k) {
                            Button { opened = PracticeWord(id: k) } label: { WordRow(card: c).contentShape(Rectangle()) }.tip("#詞條").buttonStyle(.fangPlain)
                        }
                    }
                }
            }
        }
    }
}

/// a Swedish sentence with one word left out; the others open their entries
struct SvGapSentence: View {
    let sentence: String
    let at: Int
    let shown: Bool
    let open: (PracticeWord) -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let ts = SvDrill.tokens(sentence)
        FlowLayout(spacing: 7, lineSpacing: 6) {
            ForEach(ts.indices, id: \.self) { i in
                let t = ts[i]
                if i == at {
                    Text(t.lead + (shown ? t.core : "＿＿＿") + t.tail).foregroundStyle(shown ? T.correctInk : T.muted)
                } else {
                    Button { if let k = store.zh?.svKey(t.core) { open(PracticeWord(id: k)) } } label: {
                        Text(t.lead + t.core + t.tail).foregroundStyle(T.blueInk).contentShape(Rectangle())
                    }.tip("#詞條")
                    .buttonStyle(.fangPlain)
                }
            }
        }
        .scaledFont(22, weight: .medium)
    }
}

// MARK: - en 還是 ett: a noun comes down; choose before it lands

struct SvGenderGame: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("svGenderBest") private var best = 0
    @StateObject private var stars = StarField()
    @State private var en: [SvItem] = []
    @State private var ett: [SvItem] = []
    @State private var now: SvItem?
    @State private var y: CGFloat = 0
    @State private var speed: CGFloat = 70
    @State private var hearts = 3
    @State private var score = 0
    @State private var missed: [String] = []
    /// the word just answered wrong, shown with its article for a moment
    @State private var shown: (text: String, until: Date)?
    @State private var over = false
    @State private var width: CGFloat = 320
    @State private var opened: PracticeWord?
    private let timer = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            Group { if over { end } else { play } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .appBackground()
                .practiceWordOpener(store, $opened)
                .navigationTitle("en / ett")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }.barTip("結束").accessibilityLabel(tr("結束"))
                    }
                }
        }
        .onAppear { if now == nil && !over { start() } }
    }

    private func start() {
        guard let d = store.zh, d.isSv, !d.isEn else { return }
        let bank = SvBank.of(d)
        var seen = Set<String>()
        let mine = (store.studyCards + store.knownCards.shuffled().prefix(120)).filter { seen.insert($0.k).inserted }
            .compactMap { bank.item(key: $0.k) }.filter { SvForms.noun($0) != nil }
        let more = bank.common(240, not: seen) { SvForms.noun($0) != nil }
        let all = mine.shuffled() + more
        // (as many ett as en: three in four nouns are en, and always answering that would nearly do)
        en = all.filter { SvForms.noun($0)?.article == "en" }
        ett = all.filter { SvForms.noun($0)?.article == "ett" }
        hearts = 3; score = 0; missed = []; speed = 70; over = false; shown = nil
        deal()
    }

    private func deal() {
        y = 0
        let useEtt = !ett.isEmpty && (en.isEmpty || Bool.random())
        if useEtt { let w = ett.removeFirst(); ett.append(w); now = w }
        else if !en.isEmpty { let w = en.removeFirst(); en.append(w); now = w }
        else { now = nil }
        if let w = now { Player.shared.play("tts:" + w.h) }
    }

    private func answer(_ a: String?) {
        guard let w = now, let n = SvForms.noun(w), !over else { return }
        let ok = a == n.article
        store.tally(correct: ok)
        if ok {
            score += 1; speed += 5
            stars.burst(at: CGPoint(x: width / 2, y: y + 40))
        } else {
            hearts -= 1
            if !missed.contains(w.k) { missed.append(w.k) }
            shown = (SvForms.line(w).prefix(2).joined(separator: " · "), Date().addingTimeInterval(1.8))
        }
        if hearts <= 0 {
            over = true
            if score > best { best = score }
        } else { deal() }
    }

    private var play: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("分數 \(score)")).latFont(16).foregroundStyle(T.glyph)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { i in Image(systemName: i < hearts ? "heart.fill" : "heart").foregroundStyle(ToneColors.red) }
                }
                .font(.title3)
            }
            .padding(.horizontal, 16).padding(.top, 8)
            GeometryReader { g in
                ZStack(alignment: .top) {
                    if let w = now {
                        VStack(spacing: 4) {
                            Text(w.h).scaledFont(34, weight: .semibold).foregroundStyle(T.blueInk).lineLimit(1).minimumScaleFactor(0.5)
                            Text(store.svShort(w.k)).ffFont(.subheadline).foregroundStyle(T.muted).lineLimit(1)
                        }
                        .padding(.horizontal, 24).padding(.vertical, 14)
                        .glassSurface(RoundedRectangle(cornerRadius: 22), tint: T.key.opacity(0.4), fallback: T.key, edge: T.keyEdge)
                        .frame(maxWidth: g.size.width - 32)
                        .offset(y: y)
                    }
                    if let s = shown {
                        Text(s.text).ffFont(.title3, .bold).foregroundStyle(T.wrongInk)
                            .padding(.horizontal, 18).padding(.vertical, 8)
                            .background(Capsule().fill(T.wrongFill))
                            .overlay(Capsule().stroke(T.wrongEdge, lineWidth: 1.5))
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
                .starBursts(stars)
                .onReceive(timer) { t in
                    guard !over, now != nil else { return }
                    if let s = shown, t > s.until { shown = nil }
                    y += speed / 30
                    width = g.size.width
                    if y > g.size.height - 84 { answer(nil) }
                }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(T.btnEdge).frame(height: 2)
                }
            }
            HStack(spacing: 14) {
                ForEach(["en", "ett"], id: \.self) { a in
                    Button { answer(a) } label: {
                        Text(a).scaledFont(30, weight: .bold).frame(maxWidth: .infinity, minHeight: 60)
                    }.tip("#答案")
                    .prominentButton(a == "en" ? T.blueEdge : T.pinkEdge)
                    .keyboardShortcut(a == "en" ? .leftArrow : .rightArrow, modifiers: [])
                }
            }
            .padding(16)
        }
        .frame(maxWidth: 640)
    }

    private var end: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(tr("遊戲結束")).ffFont(.title, .bold).foregroundStyle(T.glyph)
                Text(tr("分數 \(score)")).ffFont(.title2).foregroundStyle(T.btnInk)
                if score >= best && score > 0 { Text(tr("新紀錄！")).foregroundStyle(T.oliveInk) }
                if !missed.isEmpty, let d = store.zh {
                    Panel {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(missed, id: \.self) { k in
                                if let w = SvBank.of(d).item(key: k) {
                                    Button { opened = PracticeWord(id: k) } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text(SvForms.line(w).prefix(2).joined(separator: " · ")).ffFont(.headline).foregroundStyle(T.blueInk)
                                            Spacer(minLength: 6)
                                            Text(store.svShort(k)).ffFont(.subheadline).foregroundStyle(T.muted).lineLimit(1)
                                        }
                                        .contentShape(Rectangle())
                                    }.tip("#詞條")
                                    .buttonStyle(.fangPlain)
                                }
                            }
                        }
                    }
                }
                HStack(spacing: 12) {
                    Button { start() } label: { Text(tr("再玩一次")).frame(maxWidth: .infinity, minHeight: 40) }.tip("再玩一次").softButton()
                    Button { dismiss() } label: { Text(tr("完成")).frame(maxWidth: .infinity, minHeight: 40) }.tip("完成").prominentButton(T.btnEdge)
                }
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }
}
