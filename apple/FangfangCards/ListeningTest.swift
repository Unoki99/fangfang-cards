import SwiftUI
import AVFoundation

// MARK: - 聽力測驗 (華語): something said, not shown, and a question about it
//
// (listen_zh.json: the app's own dialogues and talks, twelve for each level, A1 to C2.) The question comes after it has
// been heard, and it can be heard once more. A round goes up after two right in a row and down after one wrong, so it
// finds the level where you stop following. What was said is only shown once it's answered.

struct ListenItem: Identifiable {
    /// who says it (A a man, B a woman, N one voice alone), and what
    struct Line { let who: String; let text: String }
    /// a choice, in Chinese and in English; the first of an item's is the right one
    struct Choice: Identifiable, Equatable {
        let zh: String; let en: String
        var id: String { zh }
        var text: String { UILang.english ? en : UILang.zh(zh) }
    }
    let id: String
    /// 0 A1 … 5 C2
    let level: Int
    let lines: [Line]
    let zh: String
    let en: String
    let choices: [Choice]
    var question: String { UILang.english ? en : UILang.zh(zh) }

    static let all: [ListenItem] = {
        guard let u = Bundle.main.url(forResource: "listen_zh", withExtension: "json"), let d = try? Data(contentsOf: u),
              let l = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return [] }
        return l.compactMap { x -> ListenItem? in
            guard let id = x["id"] as? String, let lv = x["l"] as? Int, let s = x["s"] as? [[String]],
                  let q = x["q"] as? [String], q.count == 2, let o = x["o"] as? [[String]] else { return nil }
            let lines = s.filter { $0.count == 2 }.map { Line(who: $0[0], text: $0[1]) }
            let choices = o.filter { $0.count == 2 }.map { Choice(zh: $0[0], en: $0[1]) }
            guard !lines.isEmpty, choices.count == 4 else { return nil }
            return ListenItem(id: id, level: lv, lines: lines, zh: q[0], en: q[1], choices: choices)
        }
    }()
}

// MARK: - the level it comes to

/// how listening stands, from the last answer to each item
struct ListenLevel {
    /// 0–6 as the others in 程度 (A1 is 1); nil: not enough answered yet
    var value: Double?
    var answered = 0
    static let enough = 12

    init(_ course: [String: [Double]]) {
        var got: [(level: Double, right: Bool)] = []
        for q in ListenItem.all {
            guard let last = course[Self.key(q)]?.first else { continue }
            got.append((Double(q.level), last >= 1))
        }
        answered = got.count
        guard answered >= Self.enough else { return }
        // (how likely each level is, with these answers: at a level just reached, four in five of its questions are
        // right; far above it, one in four by luck alone. A little low is taken rather than the middle: it's strict)
        var weigh: [Double] = []
        for i in 0...120 {
            let v = Double(i) * 0.05
            var s = -pow((v - 2) / 2.2, 2) / 2
            for a in got {
                let p: Double = 0.25 + 0.75 / (1 + exp(-2.5 * (v - (a.level + 0.6))))
                s += log(a.right ? p : 1 - p)
            }
            weigh.append(s)
        }
        let top = weigh.max() ?? 0
        weigh = weigh.map { exp($0 - top) }
        let half = weigh.reduce(0, +) * 0.35
        var sum = 0.0
        for (i, w) in weigh.enumerated() {
            sum += w
            if sum >= half { value = Double(i) * 0.05; break }
        }
    }

    static func key(_ q: ListenItem) -> String { "華語|~l:" + q.id }
}

extension Store {
    var listenLevel: ListenLevel { ListenLevel(progress.course) }

    /// (kept with the course, so it's synced: right last time or not, 0, when, times right, times wrong)
    func noteListen(_ q: ListenItem, right: Bool) {
        let k = ListenLevel.key(q), old = progress.course[k] ?? []
        keepCourse(k, [right ? 1 : 0, 0, Date().timeIntervalSince1970,
                       (old.count > 3 ? old[3] : 0) + (right ? 1 : 0), (old.count > 4 ? old[4] : 0) + (right ? 0 : 1)])
    }

    /// the next one at this level (or the nearest that has one left): not heard yet first, then the one heard longest ago
    func nextListen(_ level: Int, not used: Set<String>) -> ListenItem? {
        let near = [0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5].map { level + $0 }.filter { (0..<6).contains($0) }
        for l in near {
            let left = ListenItem.all.filter { $0.level == l && !used.contains($0.id) }
            let new = left.filter { progress.course[ListenLevel.key($0)] == nil }
            if let q = new.randomElement() { return q }
            if let q = left.min(by: { heardAt($0) < heardAt($1) }) { return q }
        }
        return nil
    }
    private func heardAt(_ q: ListenItem) -> Double {
        let v = progress.course[ListenLevel.key(q)] ?? []
        return v.count > 2 ? v[2] : 0
    }
}

// MARK: - the voices

/// reads the lines one after the other: a man's voice and a woman's when the device has both, else the same one lower
@MainActor
final class ListenVoice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    private let synth = AVSpeechSynthesizer()
    private var left = 0
    private var done: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func play(_ q: ListenItem, _ end: @escaping () -> Void) {
        stop()
        Player.shared.cancelRepeat()
        ZhSpeech.shared.stop()
        AudioMix.wordStarts()
        let main = ZhSpeech.voice(yue: false)
        let same = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == main?.language }
        func best(_ g: AVSpeechSynthesisVoiceGender) -> AVSpeechSynthesisVoice? {
            same.filter { $0.gender == g }.max { $0.quality.rawValue < $1.quality.rawValue }
        }
        let man = best(.male), woman = best(.female) ?? main
        // (slower for the first levels, a natural pace from B2)
        let pace: [Float] = [0.76, 0.82, 0.9, 0.96, 1, 1.02]
        done = end
        left = q.lines.count
        speaking = true
        for l in q.lines {
            let u = AVSpeechUtterance(string: l.text)
            if l.who == "A" {
                u.voice = man ?? woman
                u.pitchMultiplier = man == nil ? 0.72 : 1
            } else {
                u.voice = l.who == "B" ? woman : main
            }
            u.rate = AVSpeechUtteranceDefaultSpeechRate * pace[min(5, max(0, q.level))]
            u.postUtteranceDelay = 0.35
            u.volume = Float(UserDefaults.standard.object(forKey: "volume") as? Double ?? 0.8)
            synth.speak(u)
        }
    }

    func stop() {
        done = nil
        left = 0
        if speaking { AudioMix.wordEnds() }
        speaking = false
        synth.stopSpeaking(at: .immediate)
    }

    private func said() {
        guard left > 0 else { return }
        left -= 1
        guard left == 0 else { return }
        speaking = false
        AudioMix.wordEnds()
        let f = done
        done = nil
        f?()
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in self.said() }
    }
}

// MARK: - the test

struct ListeningTestView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voice = ListenVoice()
    @State private var now: ListenItem?
    @State private var options: [ListenItem.Choice] = []
    @State private var picked: ListenItem.Choice?
    /// how often this one has been started, and whether it was heard to the end once
    @State private var plays = 0
    @State private var heard = false
    @State private var used: Set<String> = []
    @State private var asked = 0
    @State private var right = 0
    @State private var level = 1
    @State private var streak = 0
    @State private var over = false
    @State private var tapped: PracticeWord?
    private static let count = 12
    private static let most = 2

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if over { summary } else if let q = now { item(q) }
                    }
                    .padding()
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                    .id("top")
                }
                .onChange(of: now?.id) { _, _ in reader.scrollTo("top", anchor: .top) }
            }
            .appBackground()
            .navigationTitle(over || now == nil ? tr("聽力測驗") : "\(asked + 1)／\(Self.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("結束")) { dismiss() }.barTip("結束").keyboardShortcut(.cancelAction) } }
        }
        .environment(\.courseMarks, false)
        .practicePage(store, $tapped)
        .onAppear { if now == nil { start() } }
        .onDisappear { voice.stop() }
    }

    private func start() {
        // (from where it stands; the first time from A2)
        let l = store.listenLevel.value
        level = min(5, max(0, l.map { Int($0) } ?? 1))
        used = []; asked = 0; right = 0; streak = 0; over = false
        next()
    }

    private func next() {
        voice.stop()
        guard asked < Self.count, let q = store.nextListen(level, not: used) else {
            withAnimation(.snappy) { over = true; now = nil }
            return
        }
        used.insert(q.id)
        options = q.choices.shuffled()
        picked = nil; plays = 0; heard = false
        now = q
    }

    private func play(_ q: ListenItem) {
        guard !voice.speaking, picked != nil || plays < Self.most else { return }
        if picked == nil { plays += 1 }
        voice.play(q) { withAnimation(.snappy) { heard = true } }
    }

    private func pick(_ o: ListenItem.Choice, _ q: ListenItem) {
        guard picked == nil else { return }
        voice.stop()
        let ok = o == q.choices[0]
        withAnimation(.snappy) { picked = o }
        store.tally(correct: ok)
        store.noteListen(q, right: ok)
        if ok {
            right += 1; streak += 1
            if streak >= 2 { level = min(5, q.level + 1); streak = 0 }
        } else {
            streak = 0
            level = max(0, q.level - 1)
        }
    }

    @ViewBuilder private func item(_ q: ListenItem) -> some View {
        Panel {
            VStack(spacing: 14) {
                Image(systemName: voice.speaking ? "waveform" : "headphones")
                    .font(.system(size: 52, weight: .semibold)).foregroundStyle(T.btnInk).frame(height: 64)
                    .symbolEffect(.variableColor.iterative, isActive: voice.speaking)
                let none = picked == nil && plays >= Self.most
                Button { play(q) } label: {
                    Label(plays == 0 ? tr("播放") : tr("再聽一次"), systemImage: "play.fill").padding(.horizontal, 10)
                }.tip("#聽力播放")
                .prominentButton()
                .disabled(voice.speaking || none)
                .opacity(none ? 0.4 : 1)
                .keyboardShortcut("r", modifiers: [])
            }
            .frame(maxWidth: .infinity)
        }
        if heard {
            Text(q.question).scaledFont(22, weight: .semibold).foregroundStyle(T.glyph)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                ForEach(options) { o in
                    Button { pick(o, q) } label: {
                        Text(o.text).scaledFont(18, weight: .medium).foregroundStyle(T.glyph).multilineTextAlignment(.center)
                            .answerOption(done: picked != nil, good: picked != nil && o == q.choices[0], bad: o == picked && o != q.choices[0])
                    }.tip("#選項")
                    .buttonStyle(.fangPlain)
                    .disabled(picked != nil)
                }
            }
        }
        if picked != nil {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(q.lines.indices, id: \.self) { i in
                    if let d = store.zh { ZhExampleBlock(dict: d, ex: ZhEx(h: q.lines[i].text, src: "", code: "")) }
                    else { Text(q.lines[i].text).ffFont(.body).foregroundStyle(T.glyph) }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
            HStack {
                LevelTag(level: q.level)
                Spacer()
                Button(tr("下一題")) { asked += 1; next() }.tip("下一題").prominentButton().keyboardShortcut(.defaultAction)
            }
        }
    }

    private var summary: some View {
        let v = store.listenLevel.value
        return VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text(v.map { Proficiency.name($0) } ?? tr("沒有測")).font(.system(size: 52, weight: .heavy, design: .rounded))
                    .foregroundStyle(T.btnInk).multilineTextAlignment(.center)
                Text(tr("聽力")).ffFont(.headline).foregroundStyle(T.muted)
                Text("\(right)／\(asked)").ffFont(.title3, .semibold, mono: true).foregroundStyle(T.glyph)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            HStack(spacing: 12) {
                Button(tr("再來一次")) { start() }.tip("#再聽一輪").softButton()
                Spacer()
                Button(tr("完成")) { dismiss() }.tip("完成").prominentButton().keyboardShortcut(.defaultAction)
            }
        }
    }
}
