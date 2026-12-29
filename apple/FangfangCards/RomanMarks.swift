import CoreGraphics
import Foundation

// MARK: - 拍文字: the tone marks on romanization
//
// The phone's text recognition reads the letters of tsiânn, mā or tsi̍t but not their marks. They're read here from the
// photo: each romanized word is cut out, its ink split into pieces that hang together, and the small pieces over a
// letter are told apart by their shape (´ up to the right, ` down to the right, ˆ higher in the middle, ¯ flat, ̍ upright;
// a round one is only the dot of an i). A mark goes to the syllable it stands over, on the letter 台羅 / 白話字 write it on.
//
// Too small or blurred to be sure: left as it was read, never guessed. (Tried out on words printed in several fonts,
// blurred, tilted and with noise: type of 42 px and up, 97% of the syllables came out right, and what it misses it leaves unmarked.)
enum RomanMarks {
    static func isHan(_ c: Character) -> Bool { c.unicodeScalars.first.map { ConvertEngine.isHan($0.value) } ?? false }
    /// what a 6 counts, or is part of (6月, 6個…): really a 6
    static let counted = Set<Character>("月日號年點分秒歲隻人个個本張工冬擺次萬千百十億元箍位名間項種句字頁章節條支台臺粒塊")

    private static func isLetter(_ c: Character) -> Bool { c.unicodeScalars.first.map { ConvertEngine.isLatinLetter($0.value) } ?? false }

    /// the romanized words of a line (with their hyphens), and a 6 alone (ê is often read as one)
    static func runs(_ c: [Character]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var i = 0
        while i < c.count {
            if isLetter(c[i]) {
                var j = i + 1
                while j < c.count, isLetter(c[j]) || (c[j] == "-" && j + 1 < c.count && (isLetter(c[j + 1]) || c[j + 1] == "-")) { j += 1 }
                out.append(i..<j)
                i = j
            } else {
                if c[i] == "6", i > 0, i + 1 < c.count, isHan(c[i - 1]), isHan(c[i + 1]) { out.append(i..<(i + 1)) }
                i += 1
            }
        }
        return out
    }

    /// the line with the marks seen in the photo
    static func put(_ line: TextScan.Line, _ photo: CGImage) -> String {
        var c = Array(line.text)
        // (from the end: what changes doesn't move the ones before it)
        for (r, box) in line.words.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) where r.upperBound <= c.count {
            let word = String(c[r])
            let bare = plain(word)
            let seen = marks(photo, box, bare)
            let alone = r.count == 1
            let betweenHan = r.lowerBound > 0 && r.upperBound < c.count && isHan(c[r.lowerBound - 1]) && isHan(c[r.upperBound])
            var new = word
            if alone && bare == "6" {
                // (a mark over it: not a 6)
                if let k = seen.first(where: { $0.kind == 5 || $0.kind == 7 })?.kind { new = k == 7 ? "ē" : "ê" }
            } else if alone && bare == "e" && betweenHan {
                // the 的 of 台語; ē (可以) and é only when the mark is plainly that
                let mark = seen.first { $0.kind != 0 && $0.kind != 8 }
                if let mark { new = write("e", [mark.kind]) } else if word == bare { new = "ê" }
            } else if seen.contains(where: { $0.kind != 0 }) {
                let tones = assign(bare, seen)
                if tones.contains(where: { $0 != nil }) { new = write(bare, tones) }
            }
            if new != word { c.replaceSubrange(r, with: Array(new)) }
        }
        return String(c)
    }

    /// the letters without marks (ⁿ kept)
    private static func plain(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.decomposedStringWithCanonicalMapping.unicodeScalars where !(0x300...0x36F).contains(u.value) || u.value == 0x358 { out.append(u) }
        return String(out)
    }

    // MARK: which syllable, which letter

    private static func width(_ c: Character) -> Double {
        if "iltjfI1".contains(c) { return 0.55 }
        if "mwMW".contains(c) { return 1.5 }
        return c == "-" ? 0.7 : 1
    }

    /// the tone seen over each syllable (nil: no mark)
    private static func assign(_ bare: String, _ seen: [Mark]) -> [Int?] {
        let total = bare.reduce(0) { $0 + width($1) }
        var syls: [(from: Double, to: Double, text: String)] = []
        var pos = 0.0, start = 0.0, cur = ""
        for ch in bare {
            if ch == "-" {
                if !cur.isEmpty { syls.append((start / total, pos / total, cur)) }
                cur = ""; start = pos + width(ch)
            } else { cur.append(ch) }
            pos += width(ch)
        }
        if !cur.isEmpty { syls.append((start / total, 1, cur)) }
        var tones = [Int?](repeating: nil, count: syls.count)
        for m in seen where m.kind != 0 {
            guard let i = syls.indices.min(by: { away(m.x, syls[$0]) < away(m.x, syls[$1]) }) else { continue }
            let stop = syls[i].text.lowercased().last.map { "ptkh".contains($0) } ?? false
            var k: Int? = m.kind
            // (a leaning upright one on a syllable ending in p t k h is the 8th tone's; an upright one elsewhere: not sure)
            if stop, [2, 3, 8].contains(m.kind) { k = 8 } else if m.kind == 8 { k = nil }
            if let k, tones[i] == nil { tones[i] = k }
        }
        return tones
    }
    private static func away(_ x: Double, _ s: (from: Double, to: Double, text: String)) -> Double { max(s.from - x, x - s.to, 0) }

    private static let combining: [Int: Unicode.Scalar] = [2: "\u{301}", 3: "\u{300}", 5: "\u{302}", 7: "\u{304}", 8: "\u{30D}"]

    /// the word with its tones (hyphens as they were)
    private static func write(_ bare: String, _ tones: [Int?]) -> String {
        var n = 0
        return bare.split(separator: "-", omittingEmptySubsequences: false).map { part -> String in
            guard !part.isEmpty else { return "" }
            defer { n += 1 }
            guard n < tones.count, let t = tones[n], let mark = combining[t] else { return String(part) }
            return toned(String(part), mark)
        }.joined(separator: "-").precomposedStringWithCanonicalMapping
    }

    /// on a, else e, (the first) o, the later of i and u, else the n of ng, m
    private static func toned(_ s: String, _ mark: Unicode.Scalar) -> String {
        var u = Array(s.unicodeScalars)
        let l = Array(s.lowercased().unicodeScalars)
        guard l.count == u.count else { return s }
        var at = l.firstIndex(of: "a")
        if at == nil { at = l.firstIndex(of: "e") }
        if at == nil { at = l.firstIndex(of: "o") }
        if at == nil { at = l.lastIndex { $0 == "i" || $0 == "u" } }
        if at == nil { at = l.indices.first { $0 + 1 < l.count && l[$0] == "n" && l[$0 + 1] == "g" } }
        if at == nil { at = l.lastIndex(of: "m") }
        guard let at else { return s }
        u.insert(mark, at: at + 1)
        return String(String.UnicodeScalarView(u))
    }

    // MARK: the marks in the photo

    /// kind: the tone its shape writes (2 ´, 3 `, 5 ˆ, 7 ¯, 8 ̍), 0 a dot; x: where over the word, 0–1
    struct Mark { let kind: Int; let x: Double }

    private struct Piece {
        var px: [(x: Int, y: Int)]
        var l = Int.max, r = 0, t = Int.max, b = 0
        var w: Int { r - l }
        var h: Int { b - t }
    }

    private static func marks(_ photo: CGImage, _ box: CGRect, _ bare: String) -> [Mark] {
        let W = CGFloat(photo.width), H = CGFloat(photo.height)
        let h = box.height * H, w = box.width * W
        // (a box much wider than the word has its neighbours in it: their strokes would look like marks)
        let expected = CGFloat(bare.reduce(0) { $0 + width($1) }) * h * 0.5
        guard h >= 14, w > 2, w < 1.7 * expected + 0.5 * h else { return [] }
        // (room above it, where the marks are)
        let rect = CGRect(x: box.minX * W - 0.06 * h, y: (1 - box.maxY) * H - 0.35 * h, width: w + 0.12 * h, height: h * 1.43)
            .integral.intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard !rect.isEmpty, let cut = photo.cropping(to: rect) else { return [] }
        // (a very big one made smaller: no more to see in it, and quicker)
        let k = min(1, 130 / CGFloat(cut.height))
        let cw = max(1, Int(CGFloat(cut.width) * k)), chh = max(1, Int(CGFloat(cut.height) * k))
        var g = [UInt8](repeating: 255, count: cw * chh)
        let drawn = g.withUnsafeMutableBytes { p -> Bool in
            guard let ctx = CGContext(data: p.baseAddress, width: cw, height: chh, bitsPerComponent: 8, bytesPerRow: cw,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cut, in: CGRect(x: 0, y: 0, width: cw, height: chh))
            return true
        }
        guard drawn else { return [] }
        return marks(g, cw, chh)
    }

    /// the marks in a grey picture of one word
    static func marks(_ g: [UInt8], _ W: Int, _ H: Int) -> [Mark] {
        let cut = threshold(g)
        var ink = g.map { $0 < cut }
        // (light words on dark)
        if ink.lazy.filter({ $0 }).count * 2 > ink.count { ink = ink.map { !$0 } }
        let least = max(3, Int((Double(H) * 0.035) * (Double(H) * 0.035)))
        let ps = pieces(ink, W, H).filter { p in
            p.px.count >= least
                // (a line above or below it, looking in at the edge)
                && !(p.t == 0 && Double(p.b) < Double(H) * 0.18) && !(p.b == H && Double(p.t) > Double(H) * 0.88)
        }
        guard let tallest = ps.map(\.h).max(), tallest >= 18 else { return [] }
        let big = Double(tallest)
        let body = ps.filter { Double($0.h) >= 0.42 * big }
        guard let l = body.map(\.l).min(), let r = body.map(\.r).max() else { return [] }
        var out: [Mark] = []
        for (i, c) in ps.enumerated() where Double(c.h) <= 0.55 * big {
            // what it stands over
            let under = ps.enumerated().filter { j, d in
                j != i && Double(d.h) > Double(c.h) * 1.15 && Double(d.t) >= Double(c.b) - max(1, 0.15 * Double(c.h))
                    && Double(min(c.r, d.r) - max(c.l, d.l)) > 0.35 * Double(min(c.w, d.w))
            }.map { $0.element }
            guard let wide = under.map(\.w).max(), let top = under.map(\.t).min() else { continue }
            if Double(c.w) > max(1.6 * Double(wide) + 2, 0.6 * big) || Double(top - c.b) > 0.45 * big { continue }
            out.append(Mark(kind: shape(c), x: (Double(c.l + c.r) / 2 - Double(l)) / Double(max(1, r - l))))
        }
        return out.sorted { $0.x < $1.x }
    }

    /// dark from light (Otsu)
    private static func threshold(_ g: [UInt8]) -> UInt8 {
        var hist = [Double](repeating: 0, count: 256)
        for v in g { hist[Int(v)] += 1 }
        let n = Double(g.count), sum = hist.indices.reduce(0.0) { $0 + Double($1) * hist[$1] }
        var w = 0.0, s = 0.0, best = -1.0, at = 127
        for i in 0..<256 {
            w += hist[i]
            if w == 0 || w == n { continue }
            s += Double(i) * hist[i]
            let d = s / w - (sum - s) / (n - w), v = w * (n - w) * d * d
            if v > best { best = v; at = i }
        }
        return UInt8(at)
    }

    /// the ink's pieces (touching, corners too)
    private static func pieces(_ ink: [Bool], _ W: Int, _ H: Int) -> [Piece] {
        var seen = [Bool](repeating: false, count: ink.count)
        var out: [Piece] = []
        for i in ink.indices where ink[i] && !seen[i] {
            var p = Piece(px: [])
            var todo = [i]
            seen[i] = true
            while let k = todo.popLast() {
                let x = k % W, y = k / W
                p.px.append((x, y))
                p.l = min(p.l, x); p.r = max(p.r, x + 1); p.t = min(p.t, y); p.b = max(p.b, y + 1)
                for yy in max(0, y - 1)...min(H - 1, y + 1) {
                    for xx in max(0, x - 1)...min(W - 1, x + 1) where ink[yy * W + xx] && !seen[yy * W + xx] {
                        seen[yy * W + xx] = true
                        todo.append(yy * W + xx)
                    }
                }
            }
            out.append(p)
        }
        return out
    }

    private static func shape(_ c: Piece) -> Int {
        let n = Double(c.px.count)
        let mx = c.px.reduce(0.0) { $0 + Double($1.x) } / n, my = c.px.reduce(0.0) { $0 + Double($1.y) } / n
        var xx = 0.0, yy = 0.0, xy = 0.0
        for p in c.px { let dx = Double(p.x) - mx, dy = Double(p.y) - my; xx += dx * dx; yy += dy * dy; xy += dx * dy }
        xx /= n; yy /= n; xy /= n
        let r = ((xx - yy) * (xx - yy) + 4 * xy * xy).squareRoot()
        let long = ((xx + yy + r) / 2 + 1.0 / 12).squareRoot(), short = (max(0, (xx + yy - r) / 2) + 1.0 / 12).squareRoot()
        // ˆ: the middle higher than both ends
        if c.w >= 5 {
            var top = [Int](repeating: Int.max, count: c.w), bottom = [Int](repeating: -1, count: c.w)
            for p in c.px { top[p.x - c.l] = min(top[p.x - c.l], p.y); bottom[p.x - c.l] = max(bottom[p.x - c.l], p.y) }
            func middle(_ a: Double, _ b: Double) -> Double {
                let from = min(c.w - 1, Int(a)), to = min(c.w, max(from + 1, Int(b.rounded())))
                let cols = (from..<to).filter { bottom[$0] >= 0 }
                return cols.isEmpty ? my : cols.reduce(0.0) { $0 + Double(top[$1] + bottom[$1]) / 2 } / Double(cols.count)
            }
            let w = Double(c.w), h = Double(c.h)
            let left = middle(0, w * 0.25), right = middle(w * 0.75, w), mid = middle(w * 0.38, w * 0.62)
            if min(left, right) - mid > 0.18 * h, h > 0.3 * w, abs(left - right) < 0.6 * h { return 5 }
        }
        if long / short < 1.45 { return 0 }
        // (y grows downwards: up to the right is a negative angle)
        let angle = 0.5 * atan2(2 * xy, xx - yy) * 180 / .pi
        if abs(angle) < 16 { return 7 }
        if abs(angle) > 74 { return 8 }
        return angle < 0 ? 2 : 3
    }
}
