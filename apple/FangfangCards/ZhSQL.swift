import Foundation
import SQLite3
import UIKit

// MARK: - The dictionaries' SQLite copies (華語 zh.json, 台語 dict.json)
//
// A dictionary is installed as JSON (made on the phone from its makers' files, or by install.sh). Reading all of it
// each time the app opens it is what took the time: every meaning and sentence of every word was read and kept,
// although only a few are ever looked at. So the first time a dictionary is read, a SQLite copy of it is made next to
// it (in the background, after it's open): each word's meanings, sentences and readings by place are rows there, and
// are read only when a page shows them. From then on the dictionary opens from that copy. It's made again when the
// JSON changes (a new install) or the app's version changes.

/// a SQLite file (the parts of SQLite the copies use)
final class SQLiteFile: @unchecked Sendable {
    private(set) var db: OpaquePointer?
    let lock = NSLock()

    init?(_ url: URL, write: Bool) {
        let flags = write ? (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)
                          : (SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX)
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }
            return nil
        }
        // (read: memory-mapped, quick; write: one transaction, no journal on disk, as it's made in a file of its own)
        if write { exec("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;") } else { exec("PRAGMA mmap_size=268435456;") }
    }
    deinit { if let db { sqlite3_close(db) } }

    @discardableResult func exec(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }

    /// a statement (finalized when the block is done)
    @discardableResult func with<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) rethrows -> T? {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return nil }
        defer { sqlite3_finalize(st) }
        return try body(st)
    }

    static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    static func bind(_ st: OpaquePointer, _ i: Int32, _ s: String) { sqlite3_bind_text(st, i, s, -1, transient) }
    static func bind(_ st: OpaquePointer, _ i: Int32, _ d: Data) {
        _ = d.withUnsafeBytes { sqlite3_bind_blob(st, i, $0.baseAddress, Int32($0.count), transient) }
    }
    static func text(_ st: OpaquePointer, _ i: Int32) -> String? {
        guard let p = sqlite3_column_text(st, i) else { return nil }
        return String(cString: p)
    }
    /// a blob column, as bytes to read (only while the statement is on that row)
    static func blob(_ st: OpaquePointer, _ i: Int32) -> UnsafeRawBufferPointer {
        let n = Int(sqlite3_column_bytes(st, i))
        guard n > 0, let p = sqlite3_column_blob(st, i) else { return UnsafeRawBufferPointer(start: nil, count: 0) }
        return UnsafeRawBufferPointer(start: p, count: n)
    }
    static func data(_ st: OpaquePointer, _ i: Int32) -> Data {
        let b = blob(st, i)
        return b.count == 0 ? Data() : Data(b)
    }

    /// a meta value ("stamp", "head"…)
    func meta(_ k: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return with("SELECT v FROM meta WHERE k = ?") { st -> Data? in
            Self.bind(st, 1, k)
            return sqlite3_step(st) == SQLITE_ROW ? Self.data(st, 0) : nil
        } ?? nil
    }

    /// made in a file of its own first, then put in place: a copy half made is never read. nil: made; otherwise why not
    @discardableResult static func make(_ url: URL, _ fill: (SQLiteFile) throws -> Void) -> String? {
        let tmp = url.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: tmp)
        guard let f = SQLiteFile(tmp, write: true) else { return "SQLite: can't make \(tmp.lastPathComponent)" }
        do {
            f.exec("BEGIN")
            f.exec("CREATE TABLE meta(k TEXT PRIMARY KEY, v BLOB)")
            try fill(f)
            guard f.exec("COMMIT") else { throw SQLError(f.message) }
            if let db = f.db { sqlite3_close(db); f.db = nil }
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: tmp, to: url)
            return nil
        } catch {
            let why = (error as? SQLError)?.why ?? error.localizedDescription
            if let db = f.db { sqlite3_close(db); f.db = nil }
            try? FileManager.default.removeItem(at: tmp)
            return why
        }
    }
    struct SQLError: Error { let why: String; init(_ w: String) { why = w } }
    /// SQLite's last error
    var message: String { db.map { String(cString: sqlite3_errmsg($0)) } ?? "" }

    func putMeta(_ k: String, _ v: Data) {
        with("INSERT OR REPLACE INTO meta(k, v) VALUES(?, ?)") { st in
            Self.bind(st, 1, k); Self.bind(st, 2, v); sqlite3_step(st)
        }
    }

    /// where the copies are kept (made again whenever needed: not in the iCloud backup)
    static var folder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DictSQL", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// what a copy was made from: the file (its name, size and date), and the app's version
    static func stamp(_ src: URL, _ extra: String) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: src.path)
        let size = (a?[.size] as? NSNumber)?.int64Value ?? 0
        let date = Int64((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        // (not the app's own version, which goes up with every update: the copies would be made again each time. A change
        // to how they're written changes the version number beside them instead)
        let app = "1.0/1"
        let installed = src.path.contains("/Dictionaries/") ? "i" : "b"
        return "\(src.lastPathComponent)|\(installed)|\(size)|\(date)|\(extra)|\(app)"
    }
}

// MARK: 華語 (zh.json)

/// 華語's SQLite copy: each word a row, what's needed to find and list it read when the dictionary opens, its
/// meanings and sentences only when they're shown
final class ZhSQL: @unchecked Sendable {
    private static let version = "1"
    let file: SQLiteFile
    private let cache = NSCache<NSNumber, Box>()
    private final class Box { let s: [ZhSense]; init(_ s: [ZhSense]) { self.s = s } }

    private init(_ f: SQLiteFile) { file = f; cache.countLimit = 4000 }

    static func url(_ src: URL, _ accent: Int) -> URL {
        SQLiteFile.folder.appendingPathComponent(src.deletingPathExtension().lastPathComponent + "-\(accent).sqlite")
    }
    static func stamp(_ src: URL, _ accent: Int) -> String { SQLiteFile.stamp(src, "zh\(version)|\(accent)") }

    /// the copy, when it's there and made from this very file
    static func open(_ src: URL, accent: Int) -> ZhSQL? {
        let u = url(src, accent)
        guard FileManager.default.fileExists(atPath: u.path), let f = SQLiteFile(u, write: false),
              let st = f.meta("stamp"), String(decoding: st, as: UTF8.self) == stamp(src, accent) else { return nil }
        return ZhSQL(f)
    }

    /// the head of the file (everything but the words) and the words, without their meanings
    func read() throws -> (obj: [String: Any], entries: [ZhEntry]) {
        guard let head = file.meta("head"),
              let obj = try JSONSerialization.jsonObject(with: head) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        var out: [ZhEntry] = []
        var failed = false
        file.lock.lock(); defer { file.lock.unlock() }
        file.with("SELECT row, light FROM e ORDER BY row") { st in
            while sqlite3_step(st) == SQLITE_ROW {
                let row = sqlite3_column_int(st, 0)
                var r = BinIn(SQLiteFile.blob(st, 1))
                guard var e = try? Self.light(&r) else { failed = true; break }
                e.sql = self; e.row = row
                out.append(e)
            }
        }
        if failed || out.isEmpty { throw CocoaError(.fileReadCorruptFile) }
        return (obj, out)
    }

    /// a word's meanings (kept for the next time: a page is drawn again and again)
    func senses(_ row: Int32) -> [ZhSense] {
        if let b = cache.object(forKey: NSNumber(value: row)) { return b.s }
        file.lock.lock()
        let s: [ZhSense] = file.with("SELECT senses FROM e WHERE row = ?") { st -> [ZhSense] in
            sqlite3_bind_int(st, 1, row)
            guard sqlite3_step(st) == SQLITE_ROW else { return [] }
            var r = BinIn(SQLiteFile.blob(st, 0))
            return (try? Self.senses(&r)) ?? []
        } ?? []
        file.lock.unlock()
        cache.setObject(Box(s), forKey: NSNumber(value: row))
        return s
    }

    /// many words' meanings at once (the cards of a word list): one pass instead of a question for each
    func prefetch(_ rows: [Int32]) {
        let want = Set(rows.filter { cache.object(forKey: NSNumber(value: $0)) == nil })
        guard !want.isEmpty else { return }
        cache.countLimit = max(cache.countLimit, want.count + 4000)
        file.lock.lock(); defer { file.lock.unlock() }
        // (one statement asked again for each word, in the file's order: only their pages are read)
        file.with("SELECT senses FROM e WHERE row = ?") { st in
            for row in want.sorted() {
                sqlite3_reset(st)
                sqlite3_bind_int(st, 1, row)
                guard sqlite3_step(st) == SQLITE_ROW else { continue }
                var r = BinIn(SQLiteFile.blob(st, 0))
                if let s = try? Self.senses(&r) { cache.setObject(Box(s), forKey: NSNumber(value: row)) }
            }
        }
    }

    /// the words whose meanings have this text in them, in the dictionary's order
    func rowsWithText(_ q: String, limit: Int) -> [Int] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT row FROM e WHERE instr(stext, ?) > 0 ORDER BY row LIMIT ?") { st -> [Int] in
            SQLiteFile.bind(st, 1, q)
            sqlite3_bind_int(st, 2, Int32(limit))
            var out: [Int] = []
            while sqlite3_step(st) == SQLITE_ROW { out.append(Int(sqlite3_column_int(st, 0))) }
            return out
        } ?? []
    }

    /// made from the words just read from the JSON (in the background, after the dictionary is open)
    @discardableResult static func write(_ src: URL, accent: Int, head: Data, entries: [ZhEntry]) -> String? {
        SQLiteFile.make(url(src, accent)) { f in
            f.exec("CREATE TABLE e(row INTEGER PRIMARY KEY, light BLOB, senses BLOB, stext TEXT)")
            f.putMeta("head", head)
            try f.with("INSERT INTO e(row, light, senses, stext) VALUES(?, ?, ?, ?)") { st in
                for (i, e) in entries.enumerated() {
                    let ss = e.senses
                    var l = BinOut(); light(e, ss, &l)
                    var s = BinOut(); senses(ss, &s)
                    sqlite3_reset(st)
                    sqlite3_bind_int(st, 1, Int32(i))
                    SQLiteFile.bind(st, 2, l.d)
                    SQLiteFile.bind(st, 3, s.d)
                    SQLiteFile.bind(st, 4, ss.map(\.text).joined(separator: "\n"))
                    guard sqlite3_step(st) == SQLITE_DONE else { throw SQLiteFile.SQLError(f.message) }
                }
            }
            f.putMeta("stamp", Data(stamp(src, accent).utf8))
        }
    }

    // (a word without its meanings; and its meanings)
    private static func light(_ e: ZhEntry, _ ss: [ZhSense], _ w: inout BinOut) {
        w.str(e.k); w.str(e.h); w.strs(e.tw); w.optStrs(e.lu); w.int(e.spec); w.optStr(e.alt)
        w.optStr(e.en); w.int(e.hsk); w.int(e.tocfl); w.int(e.exam); w.int(e.extra ? 1 : (e.moe ? 2 : 0))
        w.strs(e.pos); w.strs(e.syn); w.strs(e.ant); w.strs(e.eq); w.optStr(e.audio)
        if let acc = e.acc {
            w.u32(UInt32(acc.count))
            for a in acc { w.optStrs(a) }
        } else { w.u32(0xFFFF_FFFF) }
        let others = e.otherWords.sorted { $0.key < $1.key }
        w.u32(UInt32(others.count))
        for (k, v) in others { w.int(k); w.str(v) }
        w.strs(e.jp); w.strs(e.sw); w.int(e.oxford ? 1 : 0); w.int(e.rank)
        w.int(ss.count); w.int(ss.allSatisfy { $0.text.hasPrefix("參見") } ? 1 : 0)
    }
    private static func light(_ r: inout BinIn) throws -> ZhEntry {
        let k = try r.str(), h = try r.str(), tw = try r.strs(), lu = try r.optStrs(), spec = try r.int(), alt = try r.optStr()
        let en = try r.optStr(), hsk = try r.int(), tocfl = try r.int(), exam = try r.int(), src = try r.int()
        let extra = src == 1
        let pos = try r.strs(), syn = try r.strs(), ant = try r.strs(), eq = try r.strs(), audio = try r.optStr()
        var acc: [[String]?]? = nil
        let na = try r.u32()
        if na != 0xFFFF_FFFF {
            var a: [[String]?] = []
            for _ in 0..<Int(na) { a.append(try r.optStrs()) }
            acc = a
        }
        var others: [Int: String] = [:]
        for _ in 0..<(try r.count()) { let a = try r.int(); others[a] = try r.str() }
        let jp = try r.strs(), sw = try r.strs(), oxford = try r.int() == 1, rank = try r.int()
        let n = try r.int(), see = try r.int() == 1
        var e = ZhEntry(k: k, h: h, tw: tw, lu: lu, spec: spec, alt: alt, sensesMem: [], en: en,
                        hsk: hsk, tocfl: tocfl, exam: exam, sw: sw, oxford: oxford, rank: rank, extra: extra,
                        pos: pos, syn: syn, ant: ant, eq: eq, audio: audio, acc: acc, otherWords: others, jp: jp)
        e.nSenses = n; e.seeOnly = see; e.moe = src == 2
        return e
    }
    private static func senses(_ ss: [ZhSense], _ w: inout BinOut) {
        w.u32(UInt32(ss.count))
        for s in ss {
            w.int(s.n); w.str(s.raw)
            w.u32(UInt32(s.ex.count))
            for x in s.ex { w.str(x.h); w.str(x.src); w.str(x.code) }
        }
    }
    private static func senses(_ r: inout BinIn) throws -> [ZhSense] {
        let ns = try r.count()
        var out: [ZhSense] = []
        out.reserveCapacity(ns)
        for _ in 0..<ns {
            let n = try r.int(), text = try r.str()
            let nx = try r.count()
            var ex: [ZhEx] = []
            ex.reserveCapacity(nx)
            for _ in 0..<nx { ex.append(ZhEx(h: try r.str(), src: try r.str(), code: try r.str())) }
            out.append(ZhSense(n: n, text: text, ex: ex))
        }
        return out
    }
}

// MARK: 台語 (dict.json)

/// a value kept in 台語's SQLite copy (read and written quickly, not as JSON)
protocol TwValue {
    static func read(_ r: inout BinIn) throws -> Self
    func write(_ w: inout BinOut)
}
extension String: TwValue {
    static func read(_ r: inout BinIn) throws -> String { try r.str() }
    func write(_ w: inout BinOut) { w.str(self) }
}
extension Array: TwValue where Element: TwValue {
    static func read(_ r: inout BinIn) throws -> [Element] {
        let n = try r.count()
        var out: [Element] = []
        out.reserveCapacity(n)
        for _ in 0..<n { out.append(try Element.read(&r)) }
        return out
    }
    func write(_ w: inout BinOut) { w.u32(UInt32(count)); for x in self { x.write(&w) } }
}
extension Dictionary: TwValue where Key == String, Value: TwValue {
    static func read(_ r: inout BinIn) throws -> [String: Value] {
        let n = try r.count()
        var out: [String: Value] = [:]
        out.reserveCapacity(n)
        for _ in 0..<n { let k = try r.str(); out[k] = try Value.read(&r) }
        return out
    }
    func write(_ w: inout BinOut) { w.u32(UInt32(count)); for (k, v) in self { w.str(k); v.write(&w) } }
}

extension CodingUserInfoKey {
    /// (reading dict.json's light part from the SQLite copy: the big maps are read from there, when asked)
    static let twSQL = CodingUserInfoKey(rawValue: "twSQL")!
}

/// one of dict.json's big maps (the example sentences, the readings by place, 近義 / 反義…): in memory when the
/// dictionary was read from the JSON, in the SQLite copy otherwise (a word's value read when it's asked for)
struct TwMap<V: TwValue & Decodable>: Codable, Sequence {
    let mem: [String: V]?
    private let sql: TwSQL?
    private let name: String
    /// (in memory: from 台語's quick copy, TwQuick.swift)
    init(memOnly mem: [String: V]) { self.mem = mem; sql = nil; name = "" }

    init(from decoder: Decoder) throws {
        if let s = decoder.userInfo[.twSQL] as? TwSQL {
            sql = s; mem = nil
            name = decoder.codingPath.map(\.stringValue).joined(separator: ".")
        } else {
            mem = try [String: V](from: decoder); sql = nil; name = ""
        }
    }

    /// (in the light part: empty)
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode([String: String]()) }

    subscript(_ k: String) -> V? {
        if let mem { return mem[k] }
        return sql?.value(name, k, V.self)
    }
    /// every word that has one (the whole map read: for the indexes made the first time they're needed)
    var keys: [String] { mem.map { Array($0.keys) } ?? (sql?.keys(name) ?? []) }
    var values: [V] { mem.map { Array($0.values) } ?? (sql?.all(name, V.self).map(\.value) ?? []) }
    func makeIterator() -> IndexingIterator<[(key: String, value: V)]> {
        if let mem { return mem.map { (key: $0.key, value: $0.value) }.makeIterator() }
        return (sql?.all(name, V.self) ?? []).makeIterator()
    }
}

/// the meanings' texts (dict.json's defs.t): in memory, or in the SQLite copy
struct TwTexts: Codable, Sequence {
    let mem: [String]?
    private let sql: TwSQL?
    init(memOnly mem: [String]) { self.mem = mem; sql = nil }

    init(from decoder: Decoder) throws {
        if let s = decoder.userInfo[.twSQL] as? TwSQL { sql = s; mem = nil }
        else { mem = try [String](from: decoder); sql = nil }
    }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode([String]()) }

    subscript(_ i: Int) -> String {
        if let mem { return i >= 0 && i < mem.count ? mem[i] : "" }
        return sql?.text(i) ?? ""
    }
    /// the ones with this text in them
    func indices(containing q: String) -> Set<Int> {
        if let mem { return Set(mem.indices.filter { mem[$0].contains(q) }) }
        return sql?.texts(containing: q) ?? []
    }
    /// all of them, in order
    func makeIterator() -> IndexingIterator<[String]> { (mem ?? sql?.allTexts() ?? []).makeIterator() }
}

/// 台語's SQLite copy: dict.json without its big maps (read when the dictionary opens), and the big maps' values, a
/// word each, read when they're asked for
final class TwSQL: @unchecked Sendable {
    private static let version = "1"
    let file: SQLiteFile
    private let cache = NSCache<NSString, Box>()
    private final class Box { let v: Any; init(_ v: Any) { self.v = v } }

    private init(_ f: SQLiteFile) { file = f; cache.countLimit = 6000 }

    static func url(_ src: URL) -> URL { SQLiteFile.folder.appendingPathComponent(src.deletingPathExtension().lastPathComponent + ".sqlite") }
    static func stamp(_ src: URL) -> String { SQLiteFile.stamp(src, "tw\(version)") }

    static func open(_ src: URL) -> TwSQL? {
        let u = url(src)
        guard FileManager.default.fileExists(atPath: u.path), let f = SQLiteFile(u, write: false),
              let st = f.meta("stamp"), String(decoding: st, as: UTF8.self) == stamp(src) else { return nil }
        return TwSQL(f)
    }

    /// dict.json's light part (its big maps read from here, when asked)
    func read() throws -> DictRaw {
        guard let light = file.meta("light") else { throw CocoaError(.fileReadCorruptFile) }
        let dec = JSONDecoder()
        dec.userInfo[.twSQL] = self
        return try dec.decode(DictRaw.self, from: light)
    }

    func value<V: TwValue>(_ map: String, _ k: String, _ t: V.Type) -> V? {
        let ck = (map + "\u{1}" + k) as NSString
        if let b = cache.object(forKey: ck) { return b.v as? V }
        file.lock.lock()
        let v: V? = file.with("SELECT v FROM kv WHERE m = ? AND k = ?") { st -> V? in
            SQLiteFile.bind(st, 1, map); SQLiteFile.bind(st, 2, k)
            guard sqlite3_step(st) == SQLITE_ROW else { return nil }
            var r = BinIn(SQLiteFile.blob(st, 0))
            return try? V.read(&r)
        } ?? nil
        file.lock.unlock()
        // (none is kept too: a word without one is asked about again and again)
        cache.setObject(Box(v as Any), forKey: ck)
        return v
    }
    func keys(_ map: String) -> [String] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT k FROM kv WHERE m = ?") { st -> [String] in
            SQLiteFile.bind(st, 1, map)
            var out: [String] = []
            while sqlite3_step(st) == SQLITE_ROW { if let k = SQLiteFile.text(st, 0) { out.append(k) } }
            return out
        } ?? []
    }
    func all<V: TwValue>(_ map: String, _ t: V.Type) -> [(key: String, value: V)] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT k, v FROM kv WHERE m = ?") { st -> [(key: String, value: V)] in
            SQLiteFile.bind(st, 1, map)
            var out: [(key: String, value: V)] = []
            while sqlite3_step(st) == SQLITE_ROW {
                guard let k = SQLiteFile.text(st, 0) else { continue }
                var r = BinIn(SQLiteFile.blob(st, 1))
                if let v = try? V.read(&r) { out.append((k, v)) }
            }
            return out
        } ?? []
    }
    func text(_ i: Int) -> String {
        let ck = ("t\u{1}\(i)") as NSString
        if let b = cache.object(forKey: ck) { return b.v as? String ?? "" }
        file.lock.lock()
        let t = file.with("SELECT t FROM defs WHERE i = ?") { st -> String in
            sqlite3_bind_int(st, 1, Int32(i))
            return sqlite3_step(st) == SQLITE_ROW ? (SQLiteFile.text(st, 0) ?? "") : ""
        } ?? ""
        file.lock.unlock()
        cache.setObject(Box(t), forKey: ck)
        return t
    }
    func texts(containing q: String) -> Set<Int> {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT i FROM defs WHERE instr(t, ?) > 0") { st -> Set<Int> in
            SQLiteFile.bind(st, 1, q)
            var out = Set<Int>()
            while sqlite3_step(st) == SQLITE_ROW { out.insert(Int(sqlite3_column_int(st, 0))) }
            return out
        } ?? []
    }
    func allTexts() -> [String] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT t FROM defs ORDER BY i") { st -> [String] in
            var out: [String] = []
            while sqlite3_step(st) == SQLITE_ROW { out.append(SQLiteFile.text(st, 0) ?? "") }
            return out
        } ?? []
    }

    /// made from dict.json just read (in the background, after the dictionary is open)
    @discardableResult static func write(_ src: URL, raw: DictRaw) -> String? {
        // the light part: dict.json with its big maps (and the meanings' texts) left empty
        let light: Data
        do { light = try JSONEncoder().encode(raw) } catch { return "JSON: \(error.localizedDescription)" }
        return SQLiteFile.make(url(src)) { f in
            f.exec("CREATE TABLE kv(m TEXT, k TEXT, v BLOB, PRIMARY KEY(m, k)) WITHOUT ROWID")
            f.exec("CREATE TABLE defs(i INTEGER PRIMARY KEY, t TEXT)")
            f.putMeta("light", light)
            try f.with("INSERT INTO kv(m, k, v) VALUES(?, ?, ?)") { st in
                func put<V: TwValue>(_ name: String, _ m: [String: V]?) throws {
                    for (k, v) in m ?? [:] {
                        var w = BinOut(); v.write(&w)
                        sqlite3_reset(st)
                        SQLiteFile.bind(st, 1, name); SQLiteFile.bind(st, 2, k); SQLiteFile.bind(st, 3, w.d)
                        guard sqlite3_step(st) == SQLITE_DONE else { throw SQLiteFile.SQLError(f.message) }
                    }
                }
                try put("ex", raw.ex.mem); try put("dia", raw.dia.mem); try put("dia2", raw.dia2?.mem)
                try put("sdia", raw.sdia?.mem); try put("sy", raw.sy.mem); try put("an", raw.an.mem)
                try put("names", raw.names.mem); try put("sur", raw.sur.mem)
            }
            try f.with("INSERT INTO defs(i, t) VALUES(?, ?)") { st in
                for (i, t) in (raw.defs.t.mem ?? []).enumerated() {
                    sqlite3_reset(st)
                    sqlite3_bind_int(st, 1, Int32(i)); SQLiteFile.bind(st, 2, t)
                    guard sqlite3_step(st) == SQLITE_DONE else { throw SQLiteFile.SQLError(f.message) }
                }
            }
            f.putMeta("stamp", Data(stamp(src).utf8))
        }
    }
}

extension Dict {
    /// 台語's dictionary: from its SQLite copy when it's there; otherwise from dict.json, and the copy made (in the
    /// background) for next time
    static func read(_ url: URL) throws -> Dict {
        let t0 = Date()
        DictSQLJob.removeCopies()
        if DictSQLJob.useCopies, let sql = TwSQL.open(url), let raw = try? sql.read() {
            DictOpenInfo.record("dictRead", secs: Date().timeIntervalSince(t0), sql: true)
            let t1 = Date()
            let d = Dict(raw); d.fromSQL = true
            DictOpenInfo.record("dictMaps", secs: Date().timeIntervalSince(t1), sql: false)
            return d
        }
        // (its quick copy, when there is one made from this dict.json: read side by side, no JSON)
        if let raw = TwQuick.read(url) {
            DictOpenInfo.record("dictRead", secs: Date().timeIntervalSince(t0), sql: false)
            let t1 = Date()
            let d = Dict(raw)
            DictOpenInfo.record("dictMaps", secs: Date().timeIntervalSince(t1), sql: false)
            return d
        }
        CrashLog.shared.note("詞典：沒有快速的副本，讀整個 dict.json")
        let data = try Data(contentsOf: url)
        let raw = try JSONDecoder().decode(DictRaw.self, from: data)
        if DictSQLJob.useCopies { DictSQLJob.run("dict") { TwSQL.write(url, raw: raw) } }
        // (the quick copy for next time, in the background)
        else { DictSQLJob.run("dictQuick") { TwQuick.write(raw, from: url); return nil } }
        DictOpenInfo.record("dictRead", secs: Date().timeIntervalSince(t0), sql: false)
        let t1 = Date()
        let d = Dict(raw)
        DictOpenInfo.record("dictMaps", secs: Date().timeIntervalSince(t1), sql: false)
        return d
    }
}

// MARK: making a copy, and how the opening went

/// making a SQLite copy: not at the lowest priority (it took long enough to be cut off when the app was closed), and
/// with time asked of iOS to finish it when the app goes to the background
enum DictSQLJob {
    private final class Ask: @unchecked Sendable { var id = UIBackgroundTaskIdentifier.invalid }
    /// the SQLite copies of 華語 and 台語 (ZhSQL, TwSQL, ZhIx): off. Reading a word at a time from them made looking
    /// words up slower than reading the whole dictionary into memory as before, so the dictionaries are read the
    /// way they were (台語 from dict.json, 華語 from its quick copy like the other languages)
    nonisolated static let useCopies = false
    nonisolated(unsafe) private static var removed = false

    /// (copies made before: taken away, once, for the room they take)
    nonisolated static func removeCopies() {
        guard !useCopies, !removed else { return }
        removed = true
        try? FileManager.default.removeItem(at: SQLiteFile.folder)
    }

    static func run(_ name: String, _ work: @escaping @Sendable () -> String?) {
        Task { @MainActor in
            let ask = Ask()
            ask.id = UIApplication.shared.beginBackgroundTask(withName: "sqlite-\(name)") {
                UIApplication.shared.endBackgroundTask(ask.id); ask.id = .invalid
            }
            DictOpenInfo.shared.making.insert(name)
            DictOpenInfo.shared.failed[name] = nil
            let started = Date()
            Task.detached(priority: .utility) {
                let why = work()
                let secs = Date().timeIntervalSince(started)
                await MainActor.run {
                    DictOpenInfo.shared.making.remove(name)
                    if let why { DictOpenInfo.shared.failed[name] = why } else { DictOpenInfo.shared.made[name] = secs }
                    if ask.id != .invalid { UIApplication.shared.endBackgroundTask(ask.id); ask.id = .invalid }
                }
            }
        }
    }
}

/// how long the dictionaries took to open, and from what (詞典資料 shows it)
@MainActor
final class DictOpenInfo: ObservableObject {
    static let shared = DictOpenInfo()
    /// when the app started (the times "since the app opened" are counted from it)
    nonisolated(unsafe) static let launched = Date()

    /// 打開的時候: what happened when (seconds since the app started), and the times the main thread was stuck (where
    /// the screen can't change and the dictionary can't be handed over): to see where the start's time goes
    struct Step: Identifiable { let id = UUID(); let t: Double; let what: String; let stuck: Double }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stepsKept: [Step] = []
    nonisolated static var steps: [Step] { lock.lock(); defer { lock.unlock() }; return stepsKept.sorted { $0.t < $1.t } }
    nonisolated static func mark(_ what: String, at: Date = Date(), stuck: Double = 0) {
        let t = at.timeIntervalSince(launched)
        guard t < 60 else { return }
        lock.lock(); stepsKept.append(Step(t: t, what: what, stuck: stuck)); lock.unlock()
    }
    /// the first 25 seconds: every 50 ms, how long the main thread takes to answer; over a quarter second: kept
    nonisolated static func watchMain() {
        Thread.detachNewThread {
            while Date().timeIntervalSince(launched) < 25 {
                let sent = Date()
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { sem.signal() }
                sem.wait()
                let lag = Date().timeIntervalSince(sent)
                if lag > 0.25 { mark("主執行緒卡住", at: sent, stuck: lag) }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
    }
    /// "zh", "dict": seconds, and whether from the SQLite copy
    @Published var opened: [String: (secs: Double, sql: Bool)] = [:]
    @Published var making: Set<String> = []
    @Published var made: [String: Double] = [:]
    @Published var failed: [String: String] = [:]

    nonisolated static func record(_ name: String, secs: Double, sql: Bool) {
        CrashLog.shared.note("詞典 " + name + String(format: "：%.1f 秒", secs))
        if name.hasPrefix("zh") && name != "zhWait" && name != "zhUsable" {
            mark("華語 " + name + String(format: " 好了（%.2f 秒）", secs))
        }
        Task { @MainActor in shared.opened[name] = (secs, sql) }
    }
}

// MARK: - the 華語 dictionary's search maps, in a copy of their own

/// what finds a word: its 漢字 (and other spelling), its 拼音 and 注音 with and without tones, its key, the 華語 words of
/// 四川話's. Made from the opened dictionary once (in the background), then read a word at a time: opening the
/// dictionary no longer makes them again from every word. A file of its own, put in place whole, beside the copy.
final class ZhIx: @unchecked Sendable {
    private static let version = "1"
    let file: SQLiteFile
    let maxLen: Int

    private init(_ f: SQLiteFile, maxLen: Int) { file = f; self.maxLen = maxLen }

    static func url(_ src: URL, _ accent: Int) -> URL {
        SQLiteFile.folder.appendingPathComponent(src.deletingPathExtension().lastPathComponent + "-\(accent)-ix.sqlite")
    }
    /// (made for this very copy, and the same 四川話 data)
    static func stamp(_ src: URL, _ accent: Int, _ extra: String) -> String {
        ZhSQL.stamp(src, accent) + "|ix\(version)|" + extra
    }

    static func open(_ src: URL, accent: Int, stamp st: String) -> ZhIx? {
        let u = url(src, accent)
        guard FileManager.default.fileExists(atPath: u.path), let f = SQLiteFile(u, write: false),
              let s = f.meta("stamp"), String(decoding: s, as: UTF8.self) == st else { return nil }
        let m = f.meta("max").flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 12
        return ZhIx(f, maxLen: m)
    }

    private static func ints(_ b: UnsafeRawBufferPointer) -> [Int] {
        var out: [Int] = []
        out.reserveCapacity(b.count / 4)
        var i = 0
        while i + 4 <= b.count {
            out.append(Int(Int32(littleEndian: b.loadUnaligned(fromByteOffset: i, as: Int32.self))))
            i += 4
        }
        return out
    }

    /// map m's words for k (m 0: the key's word)
    func get(_ m: Int, _ k: String) -> [Int] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT v FROM ix WHERE m = ? AND k = ?") { st -> [Int] in
            sqlite3_bind_int(st, 1, Int32(m))
            SQLiteFile.bind(st, 2, k)
            return sqlite3_step(st) == SQLITE_ROW ? Self.ints(SQLiteFile.blob(st, 0)) : []
        } ?? []
    }

    /// map m's keys (all of them)
    func keys(_ m: Int) -> [String] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT k FROM ix WHERE m = ?") { st -> [String] in
            sqlite3_bind_int(st, 1, Int32(m))
            var out: [String] = []
            while sqlite3_step(st) == SQLITE_ROW { if let k = SQLiteFile.text(st, 0) { out.append(k) } }
            return out
        } ?? []
    }

    /// map m's keys that start with p, with their words
    func prefixed(_ m: Int, _ p: String, limit: Int) -> [(key: String, value: [Int])] {
        file.lock.lock(); defer { file.lock.unlock() }
        return file.with("SELECT k, v FROM ix WHERE m = ? AND k > ? AND k < ? ORDER BY k LIMIT ?") { st -> [(key: String, value: [Int])] in
            sqlite3_bind_int(st, 1, Int32(m))
            SQLiteFile.bind(st, 2, p)
            SQLiteFile.bind(st, 3, p + "\u{10FFFF}")
            sqlite3_bind_int(st, 4, Int32(limit))
            var out: [(key: String, value: [Int])] = []
            while sqlite3_step(st) == SQLITE_ROW {
                if let k = SQLiteFile.text(st, 0) { out.append((k, Self.ints(SQLiteFile.blob(st, 1)))) }
            }
            return out
        } ?? []
    }

    /// made from the maps of the opened dictionary (only its own words: not 四川話's or yours, added after them)
    @discardableResult static func write(_ src: URL, accent: Int, stamp st: String, index: [String: Int],
                                         maps: [[String: [Int]]], below n: Int, maxLen: Int) -> String? {
        SQLiteFile.make(url(src, accent)) { f in
            f.exec("CREATE TABLE ix(m INTEGER, k TEXT, v BLOB, PRIMARY KEY(m, k)) WITHOUT ROWID")
            try f.with("INSERT INTO ix(m, k, v) VALUES(?, ?, ?)") { s in
                func put(_ m: Int, _ k: String, _ v: [Int]) throws {
                    let w = v.filter { $0 < n }
                    guard !w.isEmpty else { return }
                    var d = Data(capacity: w.count * 4)
                    for x in w { var le = Int32(x).littleEndian; withUnsafeBytes(of: &le) { d.append(contentsOf: $0) } }
                    sqlite3_reset(s)
                    sqlite3_bind_int(s, 1, Int32(m))
                    SQLiteFile.bind(s, 2, k)
                    SQLiteFile.bind(s, 3, d)
                    guard sqlite3_step(s) == SQLITE_DONE else { throw SQLiteFile.SQLError(f.message) }
                }
                for (k, v) in index { try put(0, k, [v]) }
                for (m, map) in maps.enumerated() { for (k, v) in map { try put(m + 1, k, v) } }
            }
            f.putMeta("max", Data(String(maxLen).utf8))
            f.putMeta("stamp", Data(st.utf8))
        }
    }
}

/// a search map (漢字 → words, 拼音 → words …): in memory, or read from ZhIx a key at a time (with what's added
/// after the dictionary's own words, 四川話's and yours, in memory beside it)
final class ZhMap: @unchecked Sendable {
    private let mem: [String: [Int]]
    private let ix: ZhIx?
    private let m: Int
    private var cache: [String: [Int]] = [:]
    private var missing = Set<String>()
    private let lock = NSLock()

    init(_ d: [String: [Int]]) { mem = d; ix = nil; m = 0 }
    init(ix: ZhIx, m: Int, extra: [String: [Int]]) { mem = extra; self.ix = ix; self.m = m }

    subscript(k: String) -> [Int]? {
        guard let ix else { return mem[k] }
        lock.lock(); defer { lock.unlock() }
        if let c = cache[k] { return c }
        if missing.contains(k) { return nil }
        var r = ix.get(m, k)
        if let x = mem[k] { r += x }
        if r.isEmpty {
            if missing.count > 200_000 { missing.removeAll() }
            missing.insert(k)
            return nil
        }
        if cache.count > 100_000 { cache.removeAll() }
        cache[k] = r
        return r
    }

    /// every key (a game's list of words)
    var keys: [String] {
        guard let ix else { return Array(mem.keys) }
        return Array(Set(ix.keys(m)).union(mem.keys))
    }

    /// the keys that start with p (not p itself), with their words
    func prefixed(_ p: String, limit: Int = 600) -> [(key: String, value: [Int])] {
        var out: [(key: String, value: [Int])] = []
        if let ix { out = ix.prefixed(m, p, limit: limit) }
        for (k, v) in mem where k != p && k.hasPrefix(p) { out.append((k, v)) }
        return out
    }
}

/// a word's key → where it is (the same, for keys)
final class ZhIndex: @unchecked Sendable {
    private let mem: [String: Int]
    private let map: ZhMap?

    init(_ d: [String: Int]) { mem = d; map = nil }
    init(ix: ZhIx, extra: [String: Int]) { mem = extra; map = ZhMap(ix: ix, m: 0, extra: [:]) }

    subscript(k: String) -> Int? {
        if let i = mem[k] { return i }
        return map?[k]?.first
    }
}
