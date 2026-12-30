import SwiftUI

// MARK: - an entry's meanings lit together
//
// With a pointer on a meaning at the top of an entry (華語, English, Swedish), the same meaning in the other column and
// its box below, with its sentences, light up; on a box, its meanings at the top do. (As 各地讀音 and the map.) A tap on
// a meaning's number goes to its box; on a source's name at the bottom, to the meanings at the top, and the ones from that
// source light up.

/// which meanings are pointed at (one for each entry shown)
@MainActor
final class SenseLight: ObservableObject {
    @Published private(set) var on: Set<Int> = []
    /// (a tap: the box to go to)
    @Published private(set) var goTo: Goal?
    struct Goal: Equatable { let n: Int; let id = UUID() }
    /// (a source's name tapped: its meanings lit, by the columns' and TwEnglish's letters: z 華語, v Swedish, c h w e English)
    @Published private(set) var sources: Set<Character> = []
    @Published private(set) var goTop: UUID?
    private var clear: Task<Void, Never>?
    /// where the pointer last was on the screen (in any entry)
    private static var last: CGPoint?

    /// the pointer over something (its place on the screen), or gone from it. Only its own moves count: two fingers
    /// scrolling a trackpad take one box after the other under a pointer that stays still, and lighting each made it lag
    func hover(_ ns: Set<Int>, _ phase: HoverPhase) {
        switch phase {
        case .active(let p):
            if let l = Self.last, abs(l.x - p.x) < 2, abs(l.y - p.y) < 2 { return }
            Self.last = p
            point(ns, true)
        case .ended:
            point(ns, false)
        }
    }
    func point(_ ns: Set<Int>, _ here: Bool) {
        clear?.cancel()
        if here { if on != ns { on = ns } } else if on == ns { on = [] }
    }
    func go(_ ns: Set<Int>) {
        clear?.cancel()
        on = ns; sources = []
        if let n = ns.min() { goTo = Goal(n: n) }
        clear = Task { try? await Task.sleep(nanoseconds: 1_800_000_000); if !Task.isCancelled { on = [] } }
    }
    func go(sources s: Set<Character>) {
        clear?.cancel()
        on = []; sources = s
        goTop = UUID()
        clear = Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if !Task.isCancelled { sources = [] } }
    }
}

private struct SenseLightKey: EnvironmentKey { static let defaultValue: SenseLight? = nil }
extension EnvironmentValues {
    /// (in an entry; nil on the cards: nothing lights up there)
    var senseLight: SenseLight? { get { self[SenseLightKey.self] } set { self[SenseLightKey.self] = newValue } }
}

private struct SenseLights: ViewModifier {
    @StateObject private var light = SenseLight()
    func body(content: Content) -> some View { content.environment(\.senseLight, light) }
}

private struct SenseLit: ViewModifier {
    let ns: Set<Int>
    let box: Bool
    let color: Color
    var from: Character? = nil
    @Environment(\.senseLight) private var light
    @ViewBuilder func body(content: Content) -> some View {
        if let light, !ns.isEmpty || from != nil { content.modifier(SenseLitOn(light: light, ns: ns, box: box, color: color, from: from)) } else { content }
    }
}

private struct SenseLitOn: ViewModifier {
    @ObservedObject var light: SenseLight
    let ns: Set<Int>
    let box: Bool
    let color: Color
    var from: Character? = nil
    func body(content: Content) -> some View {
        let hot = !light.on.isDisjoint(with: ns) || (from.map { light.sources.contains($0) } ?? false)
        let shape = RoundedRectangle(cornerRadius: box ? 14 : 8)
        content
            // (the glow is the shape's own, not the content's: a shadow of a box's every word was drawn anew on each
            // step of scrolling)
            .background {
                if box, hot { shape.stroke(color.opacity(0.6), lineWidth: 5).blur(radius: 6).transition(.opacity) }
            }
            .background(shape.fill(color.opacity(hot ? (box ? 0.16 : 0.32) : 0)).padding(box ? 0 : -4))
            .overlay(shape.stroke(color.opacity(hot ? 0.9 : 0), lineWidth: 1.5).padding(box ? 0 : -4).allowsHitTesting(false))
            .background { if box, let n = ns.first { ScrollHere(goal: light.goTo.flatMap { $0.n == n ? $0.id : nil }) } }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .global) { if !ns.isEmpty { light.hover(ns, $0) } }
            .animation(.easeInOut(duration: 0.2), value: hot)
    }
}

/// a meaning's number: a tap goes to its box
private struct SenseTap: ViewModifier {
    let ns: Set<Int>
    @Environment(\.senseLight) private var light
    @ViewBuilder func body(content: Content) -> some View {
        if let light, !ns.isEmpty {
            content.contentShape(Rectangle().inset(by: -5)).onTapGesture { light.go(ns) }
        } else { content }
    }
}

extension View {
    /// the entry whose meanings light up together
    func senseLights() -> some View { modifier(SenseLights()) }
    /// a meaning at the top (ns: the numbers of its boxes), lit in its number's colour
    /// from: where it's from (its source tapped lights it)
    func senseLit(_ ns: [Int], _ color: Color, from: Character? = nil) -> some View { modifier(SenseLit(ns: Set(ns), box: false, color: color, from: from)) }
    /// the meanings at the top: where a tap on a source's name goes
    func sourcesGoHere() -> some View { modifier(SourceTop()) }
    /// done when a source's name is tapped (the page with the meanings shown first)
    func onSourceTap(_ act: @escaping () -> Void) -> some View { modifier(SourceTapped(act: act)) }
    /// a meaning's box, lit in the theme's own colour
    func senseBox(_ n: Int) -> some View { modifier(SenseLit(ns: [n], box: true, color: T.themeLight)) }
    func senseTap(_ ns: [Int]) -> some View { modifier(SenseTap(ns: Set(ns))) }
}

private struct SourceTop: ViewModifier {
    @Environment(\.senseLight) private var light
    @ViewBuilder func body(content: Content) -> some View {
        if let light { content.modifier(SourceTopOn(light: light)) } else { content }
    }
}
private struct SourceTopOn: ViewModifier {
    @ObservedObject var light: SenseLight
    func body(content: Content) -> some View { content.background { ScrollHere(goal: light.goTop) } }
}
private struct SourceTapped: ViewModifier {
    let act: () -> Void
    @Environment(\.senseLight) private var light
    @ViewBuilder func body(content: Content) -> some View {
        if let light { content.modifier(SourceTappedOn(light: light, act: act)) } else { content }
    }
}
private struct SourceTappedOn: ViewModifier {
    @ObservedObject var light: SenseLight
    let act: () -> Void
    func body(content: Content) -> some View { content.onChange(of: light.goTop) { act() } }
}

/// where an entry is from, at its very bottom: each source's name in its numbers' colour; a tap goes up to its meanings
struct EntrySources: View {
    struct Source { let name: String; let from: Set<Character>; let edge: Color; let ink: Color }
    let list: [Source]
    var note = ""

    /// (the dictionary's own meanings, the yellow numbers)
    static func own(_ name: String, _ from: Set<Character> = ["z"]) -> Source { Source(name: name, from: from, edge: T.oliveEdge, ink: T.oliveInk) }
    static func english(_ name: String, _ c: Character = "w") -> Source {
        let k = TwEnglish.colors(c)
        return Source(name: name, from: [c], edge: k.edge, ink: k.ink)
    }
    static func swedish(_ name: String) -> Source { Source(name: name, from: ["v"], edge: T.svEdge, ink: T.svInk) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6) { ForEach(list.indices, id: \.self) { i in SourceButton(s: list[i]) } }
            if !note.isEmpty { Text(note).ffFont(.caption2).foregroundStyle(T.muted) }
        }
    }
}

private struct SourceButton: View {
    let s: EntrySources.Source
    @Environment(\.senseLight) private var light
    var body: some View {
        let name = Text(s.name).ffFont(.caption2, .semibold).foregroundStyle(s.ink).multilineTextAlignment(.leading)
        if let light, !s.from.isEmpty {
            Button { light.go(sources: s.from) } label: { name }.tip("#來源")
                .softButton().controlSize(.small)
                .buttonBorderShape(.roundedRectangle(radius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(s.edge, lineWidth: 1.5).allowsHitTesting(false))
        } else {
            name.padding(.vertical, 4)
        }
    }
}

/// scrolls the page it's on until it can be seen, each time it gets another goal
private struct ScrollHere: UIViewRepresentable {
    let goal: UUID?
    final class Coordinator { var done: UUID? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        context.coordinator.done = goal
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {
        guard let goal, context.coordinator.done != goal else { return }
        context.coordinator.done = goal
        DispatchQueue.main.async {
            // (the page's own scrolling: not the sideways one between 解釋 and 各地讀音)
            var up = v.superview
            while let s = up {
                if let sc = s as? UIScrollView, !sc.isPagingEnabled, sc.contentSize.width <= sc.bounds.width + 1, sc.contentSize.height > sc.bounds.height + 1 {
                    let r = v.convert(v.bounds, to: sc)
                    let top = sc.adjustedContentInset.top, room = sc.bounds.height - top - sc.adjustedContentInset.bottom
                    let y = sc.contentOffset.y + top
                    if r.minY >= y && r.maxY <= y + room { return }
                    let most = max(-top, sc.contentSize.height + sc.adjustedContentInset.bottom - sc.bounds.height)
                    let want = min(max(r.minY - top - max(12, (room - r.height) / 3), -top), most)
                    sc.setContentOffset(CGPoint(x: sc.contentOffset.x, y: want), animated: true)
                    return
                }
                up = s.superview
            }
        }
    }
}

// MARK: - which meaning is which

/// the boxes each short meaning at the top of a 華語, 粵語, 客語, 瑞典語 or 英語 entry belongs to (their numbers as shown; none:
/// not known, and nothing lights up). 瑞典語, 英語 and 粵語: their English is the meanings' own. 華語 and 客語: the English is
/// CC-CEDICT's, another dictionary with its own meanings; matched by what the words of the explanation mean in English,
/// and only when one meaning fits clearly better than the others.
@MainActor
enum MeaningLinks {
    struct Links { var zh: [[Int]] = [], en: [[Int]] = [], sv: [[Int]] = [] }
    private static var kept: [String: Links] = [:]

    static func of(_ dict: ZhDict, _ e: ZhEntry, zh: [(n: Int, t: String)], zhPos: [String], en: [String], sv: [String]) -> Links {
        let m = dict.lang == 1 ? dict : ZhSynonyms.dict.flatMap { $0.lang == 1 ? $0 : nil }
        let id = "\(m != nil) \(zh.count) \(en.count) \(sv.count) " + e.k
        if let l = kept[id] { return l }
        let l = make(dict, e, zh, zhPos, en, sv, m)
        if kept.count > 150 { kept = [:] }
        kept[id] = l
        return l
    }

    private static func make(_ dict: ZhDict, _ e: ZhEntry, _ zh: [(n: Int, t: String)], _ zhPos: [String], _ en: [String], _ sv: [String],
                             _ m: ZhDict?) -> Links {
        let ss = e.shownSenses
        var out = Links()
        guard !ss.isEmpty else { return out }
        let only: [Int]? = ss.count == 1 ? [ss[0].no] : nil
        out.sv = sv.map { _ in only ?? [] }
        if dict.isEn {
            // (the Chinese: a line for each word class, which goes with every meaning of that class)
            func cls(_ p: String) -> String { p == "及物動詞" || p == "不及物動詞" ? "動詞" : p }
            let ps = zhPos.map(cls)
            out.zh = zh.indices.map { i -> [Int] in
                if let only, zh.count == 1 { return only }
                guard ps.indices.contains(i), !ps[i].isEmpty, ps.filter({ $0 == ps[i] }).count == 1 else { return [] }
                return ss.filter { cls($0.s.pos) == ps[i] }.map(\.no)
            }
            out.en = en.map { g -> [Int] in ss.filter { parts($0.s.text).contains(plain(g)) }.map(\.no) }
        } else if dict.isSv {
            out.en = en.map { g -> [Int] in only ?? ss.filter { parts($0.s.text).contains(plain(g)) }.map(\.no) }
            out.zh = zh.map { z -> [Int] in
                if let only { return only }
                guard let m else { return [] }
                let sc = ss.map { x -> Double in x.s.text.split(whereSeparator: { ";,".contains($0) }).map { score(z.t, "", String($0), e.h, m) }.max() ?? 0 }
                return best(sc).map { [ss[$0].no] } ?? []
            }
        } else if dict.isYue {
            out.en = en.map { g -> [Int] in ss.filter { plain($0.s.text) == plain(g) }.map(\.no) }
        } else {
            out.zh = zh.map { [$0.n] }
            out.en = chinese(ss, en, e.h, m)
        }
        return out
    }

    private static func plain(_ t: String) -> String { t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    /// a meaning's English in its parts ("receive; get", "child; kid (young person…)"), each also without its note
    private static func parts(_ t: String) -> Set<String> {
        var out: Set<String> = [plain(t)]
        for p in t.split(separator: ";") {
            out.insert(plain(String(p)))
            if let r = p.range(of: " (") { out.insert(plain(String(p[..<r.lowerBound]))) }
        }
        return out
    }

    /// the one that fits clearly best
    private static func best(_ sc: [Double]) -> Int? {
        let o = sc.sorted(by: >)
        guard let top = o.first, top >= 0.5, top - (o.count > 1 ? o[1] : 0) >= 0.15 else { return nil }
        return sc.firstIndex(of: top)
    }

    private static func has(_ t: String, _ re: String) -> Bool { t.range(of: re, options: .regularExpression) != nil }

    private static func chinese(_ ss: [(no: Int, s: ZhSense)], _ en: [String], _ h: String, _ m: ZhDict?) -> [[Int]] {
        if ss.count == 1 { return en.map { _ in [ss[0].no] } }
        // (a surname, a place…: a meaning of its own)
        let real = ss.filter { !has($0.s.text.trimmingCharacters(in: .whitespaces),
                                    "^(〔大陸〕|〈書〉)?(姓|複姓|篇名|地名|山名|水名|河川名|朝代名|國名|古國名)氏?。?$") }
        if real.count == 1 {
            return en.map { has($0, "surname|name of|short name|abbr|dynasty|province") ? [] : [real[0].no] }
        }
        guard let m else { return en.map { _ in [] } }
        var out: [[Int]] = en.map { g -> [Int] in
            if g.contains("surname") {
                let q = ss.filter { has($0.s.text, "^(〔大陸〕|〈書〉)?姓") }
                return q.count == 1 ? [q[0].no] : []
            }
            return best(ss.map { score($0.s.text, $0.s.pos, g, h, m) }).map { [ss[$0].no] } ?? []
        }
        // (as many of each, and only one of each left: each other's)
        if ss.count >= 3, en.count == ss.count, real.count == ss.count {
            let none = out.indices.filter { out[$0].isEmpty }, used = Set(out.flatMap { $0 })
            let left = ss.filter { !used.contains($0.no) }
            if none.count == 1, left.count == 1 { out[none[0]] = [left[0].no] }
        }
        return out
    }

    // MARK: how well a Chinese explanation and an English meaning go together (0–1)

    private static let stop = Set(("a an the of to in on at for with by and or be is are as from that this it its one sb sth somebody something someone " +
        "oneself etc esp used not into some any which who other so all no have has make do get being been variant old see also lit fig coll " +
        "loanword bound form classifier literary dialect tw taiwan pr abbr").split(separator: " ").map(String.init))
    private static let faint = Set("person people thing make take put give go come way kind type use used certain other time place part group able large small good great"
        .split(separator: " ").map { stem(String($0)) })
    private static let common = Set("的了是在和或與及之以而就也不有指比喻形容表示用於某等一個人事物者所其為被把對從到使可能做這那")
    private static let ends: [(String, String)] = [("iness", "y"), ("ies", "y"), ("ied", "y"), ("ing", ""), ("edly", ""), ("ed", ""), ("ness", ""),
        ("ment", ""), ("ly", ""), ("es", ""), ("s", ""), ("e", "")]

    private static func stem(_ w0: String) -> String {
        var w = w0
        for (a, b) in ends where w.hasSuffix(a) && w.count - a.count >= 3 { w = String(w.dropLast(a.count)) + b; break }
        if w.count > 3, let l = w.last, w.dropLast().last == l, !"aeiouls".contains(l) { w.removeLast() }
        if w.count > 3, w.hasSuffix("e") { w.removeLast() }
        if w.count > 3, w.hasSuffix("i") { w = String(w.dropLast()) + "y" }
        return w
    }
    private static func tokens(_ g: String) -> [String] {
        let t = g.lowercased().replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression).replacingOccurrences(of: "'s", with: "")
        return t.split(whereSeparator: { !($0.isASCII && $0.isLetter) }).map(String.init).filter { $0.count > 1 && !stop.contains($0) }.map(stem)
    }
    private static func core(_ g: String) -> String { g.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression) }

    /// a 華語 word's English, each word of it with how much of a meaning it is
    private static var englishOf: [String: [String: Double]] = [:]
    private static func english(_ w: String, _ m: ZhDict) -> [String: Double] {
        if let b = englishOf[w] { return b }
        var b: [String: Double] = [:]
        for i in m.byHan[w] ?? [] where m.entries[i].h == w {
            for g in m.entries[i].enList.prefix(8) {
                var ts = tokens(core(g))
                if ts.isEmpty { ts = tokens(g) }
                let v = min(1, 1.15 / Double(max(ts.count, 1)).squareRoot())
                for t in ts { b[t] = max(b[t] ?? 0, v) }
            }
        }
        if englishOf.count > 4000 { englishOf = [:] }
        englishOf[w] = b
        return b
    }

    /// the words of an explanation (the longest the dictionary has), the first ones counting for more
    private static func words(_ t: String, _ h: String, _ m: ZhDict) -> [(w: String, x: Double)] {
        let cs = Array(t)
        func han(_ c: Character) -> Bool { c.unicodeScalars.first.map { Zhuyin.isHan($0) } ?? false }
        var out: [(w: String, x: Double)] = [], i = 0, at = 0
        while i < cs.count {
            guard han(cs[i]) else { if cs[i] == "。" { at += 6 }; i += 1; continue }
            var j = i
            while j < cs.count, j - i < 6, han(cs[j]) { j += 1 }
            while j > i + 1, m.byHan[String(cs[i..<j])] == nil { j -= 1 }
            let w = String(cs[i..<j])
            if w != h, !(j - i == 1 && common.contains(cs[i])) { out.append((w, at < 5 ? 1 : 0.7)) }
            at += 1
            i = j
        }
        return out
    }

    private static func score(_ text: String, _ pos: String, _ g: String, _ h: String, _ m: ZhDict) -> Double {
        if g.contains("classifier") != (pos == "量詞" || text.contains("量詞")) { return 0 }
        var want = Set(tokens(core(g))), noted: Set<String> = []
        if want.isEmpty { want = Set(tokens(g)) } else { noted = Set(tokens(g)).subtracting(want) }
        guard !want.isEmpty else { return 0 }
        let bare = text.replacingOccurrences(of: "（[^）]*）", with: "", options: .regularExpression)
        let ws = words(bare.isEmpty ? text : bare, h, m).map { (b: english($0.w, m), x: $0.x * ($0.w.count > 1 ? 1 : 0.75)) }
        var all = 0.0, got = 0.0
        for t in want.union(noted) {
            let x = (faint.contains(t) ? 0.5 : 1) * (noted.contains(t) ? 0.5 : 1)
            all += x
            got += x * (ws.map { ($0.b[t] ?? 0) * $0.x }.max() ?? 0)
        }
        let s = got / all, verb = g.trimmingCharacters(in: .whitespaces).hasPrefix("to ")
        if verb && !pos.isEmpty && !pos.contains("動") { return s * 0.6 }
        if !verb && pos == "動詞" { return s * 0.8 }
        return s
    }
}
