import SwiftUI

// MARK: - 終極測驗 (華語): sentences with their structures taken out. Every choice is a real structure with as many parts as
// there are gaps, so its shape gives nothing away; after the answer, why it's this one, and what each of the others is for
//
// (ultimate_zh.json: the app's own sentences and explanations)

struct UltimateQuestion: Identifiable {
    let text: String
    let en: String
    let wrong: [String]
    let zhWhy: String
    let enWhy: String
    var id: String { text }
    var plain: String { CoursePoint.plain(text) }
    var why: String { UILang.english ? enWhy : UILang.zh(zhWhy) }
}

enum Ultimate {
    static let count = 20
    /// structure → what it's for (中文, English)
    static let uses: [String: [String]] = (top["uses"] as? [String: [String]]) ?? [:]
    static let all: [UltimateQuestion] = ((top["q"] as? [[Any]]) ?? []).compactMap { r in
        guard r.count >= 5, let t = r[0] as? String, let e = r[1] as? String, let w = r[2] as? [String],
              let z = r[3] as? String, let n = r[4] as? String else { return nil }
        return .init(text: t, en: e, wrong: w, zhWhy: z, enWhy: n)
    }
    private static let top: [String: Any] = {
        guard let u = Bundle.main.url(forResource: "ultimate_zh", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }()
    static func use(_ s: String) -> String {
        guard let u = uses[s], u.count >= 2 else { return "" }
        return UILang.english ? u[1] : UILang.zh(u[0])
    }
}

extension Store {
    private func ultKey(_ q: UltimateQuestion) -> String { "華語|=" + q.plain }
    /// (kept with the course: right last time or not, when, how often)
    func ultimateRight(_ q: UltimateQuestion) -> Bool { (progress.course[ultKey(q)]?.first ?? 0) >= 1 }
    var ultimateDone: Int { Ultimate.all.filter { ultimateRight($0) }.count }
    func noteUltimate(_ q: UltimateQuestion, right: Bool) {
        let old = progress.course[ultKey(q)] ?? [0, 0, 0, 0, 0]
        keepCourse(ultKey(q), [right ? 1 : 0, 0, Date().timeIntervalSince1970,
                               (old.count > 3 ? old[3] : 0) + (right ? 1 : 0), (old.count > 4 ? old[4] : 0) + (right ? 0 : 1)])
    }
    /// a round: the ones not right yet first, then the ones right longest ago
    func ultimateRound() -> [UltimateQuestion] {
        let not = Ultimate.all.filter { !ultimateRight($0) }.shuffled()
        let old = Ultimate.all.filter { ultimateRight($0) }.sorted { (progress.course[ultKey($0)]?[2] ?? 0) < (progress.course[ultKey($1)]?[2] ?? 0) }
        return Array((not + old).prefix(Ultimate.count)).shuffled()
    }
}

struct UltimateView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var round: [UltimateQuestion] = []
    @State private var options: [String] = []
    @State private var at = 0
    @State private var picked: String?
    @State private var missed: [UltimateQuestion] = []
    @State private var tapped: PracticeWord?

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if at < round.count { question(round[at]) } else if !round.isEmpty { summary }
                    }
                    .padding()
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                    .id("top")
                }
                .onChange(of: at) { _, _ in reader.scrollTo("top", anchor: .top) }
            }
            .appBackground()
            .navigationTitle(at < round.count ? "\(at + 1)／\(round.count)" : tr("終極測驗"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("結束")) { dismiss() }.barTip("結束").keyboardShortcut(.cancelAction) } }
        }
        .environment(\.courseMarks, false)
        .practicePage(store, $tapped)
        .onAppear { if round.isEmpty { start(store.ultimateRound()) } }
    }

    private func start(_ qs: [UltimateQuestion]) {
        round = qs; at = 0; missed = []
        ready()
    }
    private func ready() {
        picked = nil
        guard at < round.count else { return }
        options = (round[at].wrong + [answer(round[at])]).shuffled()
    }
    private func answer(_ q: UltimateQuestion) -> String { CoursePoint.cut(q.text).blanks.joined(separator: "…") }

    private func pick(_ o: String, _ q: UltimateQuestion) {
        guard picked == nil else { return }
        let ok = o == answer(q)
        withAnimation(.snappy) { picked = o }
        store.tally(correct: ok)
        store.noteUltimate(q, right: ok)
        if !ok { missed.append(q) }
    }

    @ViewBuilder private func question(_ q: UltimateQuestion) -> some View {
        let right = answer(q)
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                sentence(q).scaledFont(26).lineSpacing(8)
                Text(q.en).ffFont(.subheadline).foregroundStyle(T.muted)
            }
        }
        if let picked {
            ShineBox(colour: AnswerShine.colour(picked == right)) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(picked == right ? tr("答對了") : tr("答錯了"), systemImage: picked == right ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .ffFont(.headline).foregroundStyle(AnswerShine.colour(picked == right))
                    if let d = store.zh { ZhExampleBlock(dict: d, ex: ZhEx(h: q.plain, src: "", code: "")) }
                    Text(q.why).ffFont(.body).foregroundStyle(T.glyph).lineSpacing(3)
                }
            }
            // every choice, and what it's for
            VStack(alignment: .leading, spacing: 14) {
                ForEach([right] + options.filter { $0 != right }, id: \.self) { o in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: o == right ? "checkmark" : "xmark").ffFont(.caption, .bold)
                            .foregroundStyle(o == right ? AnswerShine.colour(true) : o == picked ? AnswerShine.colour(false) : T.muted)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o).ffFont(.headline).foregroundStyle(T.glyph)
                            Text(Ultimate.use(o)).ffFont(.subheadline).foregroundStyle(T.muted)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
            HStack {
                Spacer()
                Button(tr("下一題")) { at += 1; ready() }.tip("下一題").prominentButton().keyboardShortcut(.defaultAction)
            }
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(options, id: \.self) { o in
                    Button { pick(o, q) } label: {
                        Text(o).scaledFont(20, weight: .medium).foregroundStyle(T.glyph).multilineTextAlignment(.center)
                            .answerOption(done: false, good: false, bad: false)
                    }.tip("#選項")
                    .buttonStyle(.fangPlain)
                }
            }
        }
    }

    private func sentence(_ q: UltimateQuestion) -> Text {
        let c = CoursePoint.cut(q.text)
        var a = AttributedString()
        for i in c.around.indices {
            var t = AttributedString(c.around[i]); t.foregroundColor = T.glyph
            a += t
            guard i < c.blanks.count else { continue }
            var b = AttributedString(picked == nil ? " ＿＿ " : c.blanks[i])
            b.foregroundColor = picked == nil ? T.muted : T.correctInk
            b.inlinePresentationIntent = .stronglyEmphasized
            a += b
        }
        return Text(a)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 6) {
                Text("\(round.count - missed.count)／\(round.count)").font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(T.btnInk).monospacedDigit()
                Text(tr("答對")).ffFont(.subheadline).foregroundStyle(T.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            ForEach(missed) { q in
                VStack(alignment: .leading, spacing: 4) {
                    Text(answer(q)).ffFont(.headline).foregroundStyle(T.btnInk)
                    Text(q.plain).ffFont(.body).foregroundStyle(T.glyph)
                    Text(q.why).ffFont(.footnote).foregroundStyle(T.muted)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(T.fn.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.fnEdge, lineWidth: 1))
            }
            HStack(spacing: 12) {
                if !missed.isEmpty { Button(tr("再練錯的")) { start(missed.shuffled()) }.tip("再練錯的").softButton() }
                Spacer()
                Button(tr("再來一次")) { start(store.ultimateRound()) }.tip("#再來一輪").softButton()
                Button(tr("完成")) { dismiss() }.tip("完成").prominentButton().keyboardShortcut(.defaultAction)
            }
        }
    }
}
