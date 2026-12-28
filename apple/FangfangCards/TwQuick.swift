import Foundation

// MARK: - 台語's quick copy
//
// dict.json read as JSON (JSONDecoder) every time the app opened was the slowest part of opening the 台語 dictionary.
// The first time, the dictionary read from the JSON is written into a quick copy: every part of it in a simple
// binary form, each part on its own, with where each starts at the top. The next times the parts are read from the
// copy side by side, one per core. Made again when dict.json or the app changes.

extension Int: TwValue {
    static func read(_ r: inout BinIn) throws -> Int { try r.int() }
    func write(_ w: inout BinOut) { w.int(self) }
}
extension Double: TwValue {
    static func read(_ r: inout BinIn) throws -> Double {
        let lo = UInt64(try r.u32()), hi = UInt64(try r.u32())
        return Double(bitPattern: hi << 32 | lo)
    }
    func write(_ w: inout BinOut) {
        let b = bitPattern
        w.u32(UInt32(truncatingIfNeeded: b)); w.u32(UInt32(truncatingIfNeeded: b >> 32))
    }
}
extension CmpRow: TwValue {
    init(place: Int, han: String, codes: String) { self.place = place; self.han = han; self.codes = codes }
    static func read(_ r: inout BinIn) throws -> CmpRow { CmpRow(place: try r.int(), han: try r.str(), codes: try r.str()) }
    func write(_ w: inout BinOut) { w.int(place); w.str(han); w.str(codes) }
}
extension CmpEntry: TwValue {
    init(zh: String, rows: [CmpRow]) { self.zh = zh; self.rows = rows }
    static func read(_ r: inout BinIn) throws -> CmpEntry { CmpEntry(zh: try r.str(), rows: try [CmpRow].read(&r)) }
    func write(_ w: inout BinOut) { w.str(zh); rows.write(&w) }
}

extension TwMap {
    init(mem: [String: V]) { self.init(memOnly: mem) }
}
extension TwTexts {
    init(mem: [String]) { self.init(memOnly: mem) }
}

enum TwQuick {
    private static let magic: UInt32 = 0x3154_4646      // "FFT1"
    private static let version = 1

    private static func url(_ src: URL) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TwCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(src.deletingPathExtension().lastPathComponent + ".bin")
    }

    /// what the copy was made from: dict.json (its size and date) and the app's version
    private static func stamp(_ src: URL) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: src.path)
        let size = (a?[.size] as? NSNumber)?.int64Value ?? 0
        let date = Int64((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        // (not the app's own version, which goes up with every update: the copies would be made again each time. A change
        // to how they're written changes the version number beside them instead)
        let app = "1.0/1"
        return "\(version)|\(src.lastPathComponent)|\(size)|\(date)|\(app)"
    }

    // (an optional part: a flag, then the part)
    private static func put<V: TwValue>(_ v: V?, _ w: inout BinOut) { if let v { w.u32(1); v.write(&w) } else { w.u32(0) } }
    private static func get<V: TwValue>(_ r: inout BinIn, _: V.Type) throws -> V? { try r.u32() == 1 ? try V.read(&r) : nil }

    /// the parts, in their order in the copy (each written by one closure and read by the same index)
    private static func writers(_ d: DictRaw) -> [(inout BinOut) -> Void] {
        [
            { d.words.write(&$0) }, { d.syl.write(&$0) }, { d.tl.write(&$0) }, { d.pj.write(&$0) },
            { (d.defs.t.mem ?? []).write(&$0); d.defs.m.write(&$0) },
            { d.pos.write(&$0) }, { (d.ex.mem ?? [:]).write(&$0) }, { d.reg.write(&$0) }, { d.own.write(&$0) },
            { d.au.write(&$0) }, { d.gl.write(&$0) }, { d.freq.write(&$0) }, { d.places.write(&$0) },
            { d.alt.write(&$0) }, { (d.dia.mem ?? [:]).write(&$0) }, { d.tok.write(&$0) }, { d.sub.write(&$0) },
            { d.typ.write(&$0) }, { (d.sy.mem ?? [:]).write(&$0) }, { (d.an.mem ?? [:]).write(&$0) },
            { d.variants.write(&$0) }, { d.cmp.write(&$0) }, { (d.names.mem ?? [:]).write(&$0) },
            { (d.sur.mem ?? [:]).write(&$0) },
            { put(d.types, &$0) }, { put(d.cats, &$0) }, { put(d.cat, &$0) },
            { w in
                if let c = d.ctx { w.u32(1); c.u.write(&w); c.l.write(&w); c.r.write(&w) } else { w.u32(0) }
            },
            { put(d.dia2?.mem, &$0) }, { put(d.dex, &$0) }, { put(d.sdia?.mem, &$0) }, { put(d.loc, &$0) },
            { put(d.lstd, &$0) },
        ]
    }

    private static func readers() -> [(inout BinIn) throws -> Any] {
        [
            { try [[String]].read(&$0) }, { try [String: [String]].read(&$0) }, { try [String: [String]].read(&$0) },
            { try [String: String].read(&$0) },
            { r in DefsRaw(t: TwTexts(mem: try [String].read(&r)), m: try [String: Int].read(&r)) },
            { try [String: String].read(&$0) }, { TwMap(mem: try [String: [[[String]]]].read(&$0)) },
            { try [String: String].read(&$0) }, { try [String].read(&$0) }, { try [String: Int].read(&$0) },
            { try [[String]].read(&$0) }, { try [String: Double].read(&$0) }, { try [String].read(&$0) },
            { try [String: [[String]]].read(&$0) }, { TwMap(mem: try [String: [String: String]].read(&$0)) },
            { try [String: String].read(&$0) }, { try [String].read(&$0) }, { try [String: Int].read(&$0) },
            { TwMap(mem: try [String: [String: [String]]].read(&$0)) }, { TwMap(mem: try [String: [String: [String]]].read(&$0)) },
            { try [String: [String]].read(&$0) }, { try [CmpEntry].read(&$0) }, { TwMap(mem: try [String: [[String]]].read(&$0)) },
            { TwMap(mem: try [String: [[String]]].read(&$0)) },
            { try get(&$0, [String].self) as Any }, { try get(&$0, [String].self) as Any }, { try get(&$0, [String: [Int]].self) as Any },
            { r in
                try r.u32() == 1 ? CtxRaw(u: try [String: Int].read(&r), l: try [String: Int].read(&r), r: try [String: Int].read(&r)) as Any
                    : (nil as CtxRaw?) as Any
            },
            { try get(&$0, [String: [String: [String]]].self).map { TwMap(mem: $0) } as Any },
            { try get(&$0, [String: String].self) as Any },
            { try get(&$0, [String: [String: [String: String]]].self).map { TwMap(mem: $0) } as Any },
            { try get(&$0, [String: [Int]].self) as Any },
            { try get(&$0, [String: [String]].self) as Any },
        ]
    }

    /// the dictionary from its quick copy (nil: none, or out of date)
    static func read(_ src: URL) -> DictRaw? {
        let q = url(src)
        guard let data = try? Data(contentsOf: q, options: .alwaysMapped) else { return nil }
        let want = stamp(src)
        return try? data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> DictRaw? in
            var r = BinIn(raw)
            guard try r.u32() == magic, try r.str() == want else { return nil }
            let n = try r.count()
            var starts0: [Int] = []
            for _ in 0..<n { starts0.append(Int(try r.u32())) }
            let starts = starts0, base = r.o
            let rd = readers()
            guard n == rd.count else { return nil }
            final class Slots: @unchecked Sendable {
                var v: [Any?]
                var failed = false
                let lock = NSLock()
                init(_ n: Int) { v = Array(repeating: nil, count: n) }
            }
            let slots = Slots(n)
            // (the parts side by side; the biggest are spread over the cores by iOS)
            DispatchQueue.concurrentPerform(iterations: n) { i in
                var r = BinIn(raw)
                r.o = base + starts[i]
                do {
                    let x = try rd[i](&r)
                    slots.lock.lock(); slots.v[i] = x; slots.lock.unlock()
                } catch {
                    slots.lock.lock(); slots.failed = true; slots.lock.unlock()
                }
            }
            guard !slots.failed else { return nil }
            let v = slots.v
            func f<T>(_ i: Int, _: T.Type) throws -> T {
                guard let x = v[i] as? T else { throw CocoaError(.fileReadCorruptFile) }
                return x
            }
            func o<T>(_ i: Int, _: T.Type) throws -> T? {
                guard let x = v[i] else { return nil }
                if let t = x as? T { return t }
                if let t = x as? T? { return t }
                return nil
            }
            return DictRaw(
                words: try f(0, [[String]].self), syl: try f(1, [String: [String]].self), tl: try f(2, [String: [String]].self),
                pj: try f(3, [String: String].self), defs: try f(4, DefsRaw.self), pos: try f(5, [String: String].self),
                ex: try f(6, TwMap<[[[String]]]>.self), reg: try f(7, [String: String].self), own: try f(8, [String].self),
                au: try f(9, [String: Int].self), gl: try f(10, [[String]].self), freq: try f(11, [String: Double].self),
                places: try f(12, [String].self), alt: try f(13, [String: [[String]]].self),
                dia: try f(14, TwMap<[String: String]>.self), tok: try f(15, [String: String].self), sub: try f(16, [String].self),
                typ: try f(17, [String: Int].self), sy: try f(18, TwMap<[String: [String]]>.self),
                an: try f(19, TwMap<[String: [String]]>.self), variants: try f(20, [String: [String]].self),
                cmp: try f(21, [CmpEntry].self), names: try f(22, TwMap<[[String]]>.self), sur: try f(23, TwMap<[[String]]>.self),
                types: try o(24, [String].self), cats: try o(25, [String].self), cat: try o(26, [String: [Int]].self),
                ctx: try o(27, CtxRaw.self), dia2: try o(28, TwMap<[String: [String]]>.self), dex: try o(29, [String: String].self),
                sdia: try o(30, TwMap<[String: [String: String]]>.self), loc: try o(31, [String: [Int]].self),
                lstd: try o(32, [String: [String]].self))
        } ?? nil
    }

    /// the quick copy written (in the background, after the dictionary was read from dict.json)
    static func write(_ d: DictRaw, from src: URL) {
        let ws = writers(d)
        var parts: [Data] = []
        for wr in ws { var w = BinOut(); wr(&w); parts.append(w.d) }
        var out = BinOut()
        out.u32(magic)
        out.str(stamp(src))
        out.u32(UInt32(parts.count))
        var at = 0
        for p in parts { out.u32(UInt32(at)); at += p.count }
        for p in parts { out.d.append(p) }
        let q = url(src)
        let tmp = q.appendingPathExtension("tmp")
        do {
            try out.d.write(to: tmp, options: .atomic)
            try? FileManager.default.removeItem(at: q)
            try FileManager.default.moveItem(at: tmp, to: q)
        } catch { try? FileManager.default.removeItem(at: tmp) }
    }
}

// MARK: - the search maps of 華語, 粵語 and 客語, kept
//
// Building the maps for finding a word (by its characters, its pinyin with and without tones, its 注音…) took 1.5 to
// 2 seconds each time 華語 was opened. They're kept in a file of their own the first time (for the dictionary's own
// words; your own words and 四川話's are added each time, they're few) and read back side by side, one map per core.

enum ZhMapsQuick {
    private static let magic: UInt32 = 0x3150_414D      // "MAP1"

    struct Maps {
        var index: [String: Int]
        var byHan: [String: [Int]], byPlain: [String: [Int]], byToned: [String: [Int]]
        var byZy: [String: [Int]], byZyToned: [String: [Int]], byM: [String: [Int]]
        var maxLen: Int
    }

    static func url(_ src: URL, _ accent: Int) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZhCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(src.deletingPathExtension().lastPathComponent + "-\(accent).maps")
    }

    /// what they were made from: the dictionary file, the accent, how many words, and the app's version
    static func stamp(_ src: URL, _ accent: Int, _ extra: String) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: src.path)
        let size = (a?[.size] as? NSNumber)?.int64Value ?? 0
        let date = Int64((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        // (not the app's own version, which goes up with every update: the copies would be made again each time. A change
        // to how they're written changes the version number beside them instead)
        let app = "1.0/1"
        return "1|\(src.lastPathComponent)|\(size)|\(date)|\(accent)|\(extra)|\(app)"
    }

    static func read(_ q: URL, stamp: String) -> Maps? {
        guard let data = try? Data(contentsOf: q, options: .alwaysMapped) else { return nil }
        return try? data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> Maps? in
            var r = BinIn(raw)
            guard try r.u32() == magic, try r.str() == stamp else { return nil }
            let maxLen = try r.int()
            let n = try r.count()
            guard n == 7 else { return nil }
            var s0: [Int] = []
            for _ in 0..<n { s0.append(Int(try r.u32())) }
            let starts = s0, base = r.o
            final class Slots: @unchecked Sendable {
                var index: [String: Int] = [:]
                var maps: [[String: [Int]]] = Array(repeating: [:], count: 6)
                var failed = false
                let lock = NSLock()
            }
            let slots = Slots()
            DispatchQueue.concurrentPerform(iterations: n) { i in
                var r = BinIn(raw)
                r.o = base + starts[i]
                do {
                    if i == 0 {
                        let x = try [String: Int].read(&r)
                        slots.lock.lock(); slots.index = x; slots.lock.unlock()
                    } else {
                        let x = try [String: [Int]].read(&r)
                        slots.lock.lock(); slots.maps[i - 1] = x; slots.lock.unlock()
                    }
                } catch {
                    slots.lock.lock(); slots.failed = true; slots.lock.unlock()
                }
            }
            guard !slots.failed else { return nil }
            let m = slots.maps
            return Maps(index: slots.index, byHan: m[0], byPlain: m[1], byToned: m[2], byZy: m[3], byZyToned: m[4], byM: m[5], maxLen: maxLen)
        } ?? nil
    }

    /// written (in the background): only the dictionary's own words (below `below`)
    static func write(_ q: URL, stamp: String, maps: Maps, below: Int) {
        let keep: ([String: [Int]]) -> [String: [Int]] = { m in
            var o: [String: [Int]] = [:]
            o.reserveCapacity(m.count)
            for (k, v) in m { let f = v.filter { $0 < below }; if !f.isEmpty { o[k] = f } }
            return o
        }
        var parts: [Data] = []
        var w0 = BinOut(); maps.index.filter { $0.value < below }.write(&w0); parts.append(w0.d)
        for m in [maps.byHan, maps.byPlain, maps.byToned, maps.byZy, maps.byZyToned, maps.byM] {
            var w = BinOut(); keep(m).write(&w); parts.append(w.d)
        }
        var out = BinOut()
        out.u32(magic)
        out.str(stamp)
        out.int(maps.maxLen)
        out.u32(UInt32(parts.count))
        var at = 0
        for p in parts { out.u32(UInt32(at)); at += p.count }
        for p in parts { out.d.append(p) }
        let tmp = q.appendingPathExtension("tmp")
        do {
            try out.d.write(to: tmp, options: .atomic)
            try? FileManager.default.removeItem(at: q)
            try FileManager.default.moveItem(at: tmp, to: q)
        } catch { try? FileManager.default.removeItem(at: tmp) }
    }
}
