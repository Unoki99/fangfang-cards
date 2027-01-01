import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 轉換 → 筆記: notes of your own about the language. What's written in the language learnt is read with the
// dictionary (its tone colours, words that swell and open their entry; in 台語 each word's reading can be picked, as in
// 轉換 and 歌詞), a word's meaning and the dictionary's sentences can be put in, and a finished note reads like a
// dictionary entry. Notes can be gathered under a theme.

// MARK: - the notes

extension KeyedDecodingContainer {
    /// a field read if it's there (a note kept by an older version, or sent by another device's, is read all the same)
    func nv<T: Decodable>(_ k: Key, _ d: T) -> T { (try? decodeIfPresent(T.self, forKey: k)).flatMap { $0 } ?? d }
}

struct NoteExample: Codable, Equatable, Identifiable {
    var id = UUID()
    var text: String
    /// 台語: its reading (the dictionary's template); 華語 and the others: its reading code
    var codes = ""
    /// 台語: its 華語; the others: where it's from
    var trans = ""
    var audio = ""
    init(text: String, codes: String = "", trans: String = "", audio: String = "") {
        self.text = text; self.codes = codes; self.trans = trans; self.audio = audio
    }
    enum CodingKeys: String, CodingKey { case id, text, codes, trans, audio }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.nv(.id, UUID()); text = c.nv(.text, ""); codes = c.nv(.codes, ""); trans = c.nv(.trans, ""); audio = c.nv(.audio, "")
    }
}

struct NoteBlock: Codable, Equatable, Identifiable {
    /// table: a spreadsheet (rows, the first its headings); diagram: a 圖解 (boxes and arrows); sample: an example
    /// sentence with what it shows highlighted (**…** in its text), its translation and why (word)
    enum Kind: Int { case text = 0, heading = 1, meaning = 2, example = 3, callout = 4, table = 5, diagram = 6, sample = 7 }
    var id = UUID()
    var kind: Kind = .text
    /// text, heading, callout: what's written; meaning: the meaning; example: the sentence
    var text = ""
    /// text, callout: the AI's translation; example: its 華語 (台語) or where it's from
    var trans = ""
    /// meaning, example: the dictionary word (its key)
    var key = ""
    /// meaning: the word as shown, its number in the entry, its word class
    var word = ""
    var sense = 0
    var pos = ""
    /// example: its reading and recording
    var codes = ""
    var audio = ""
    /// meaning: the dictionary's sentences picked for it
    var examples: [NoteExample] = []
    /// table: its cells, row by row (the first row its headings)
    var rows: [[String]] = []
    /// diagram: its boxes and arrows
    var diagram: NoteDiagram? = nil

    init(kind: Kind, text: String = "") { self.kind = kind; self.text = text }
    var isWriting: Bool { kind == .text || kind == .heading || kind == .callout }

    enum CodingKeys: String, CodingKey { case id, kind, text, trans, key, word, sense, pos, codes, audio, examples, rows, diagram }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.nv(.id, UUID())
        kind = Kind(rawValue: c.nv(.kind, 0)) ?? .text
        text = c.nv(.text, ""); trans = c.nv(.trans, ""); key = c.nv(.key, ""); word = c.nv(.word, "")
        sense = c.nv(.sense, 0); pos = c.nv(.pos, ""); codes = c.nv(.codes, ""); audio = c.nv(.audio, "")
        examples = c.nv(.examples, [])
        rows = c.nv(.rows, []); diagram = c.nv(.diagram, nil as NoteDiagram?)
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(kind.rawValue, forKey: .kind); try c.encode(text, forKey: .text)
        if !trans.isEmpty { try c.encode(trans, forKey: .trans) }
        if !key.isEmpty { try c.encode(key, forKey: .key) }
        if !word.isEmpty { try c.encode(word, forKey: .word) }
        if sense != 0 { try c.encode(sense, forKey: .sense) }
        if !pos.isEmpty { try c.encode(pos, forKey: .pos) }
        if !codes.isEmpty { try c.encode(codes, forKey: .codes) }
        if !audio.isEmpty { try c.encode(audio, forKey: .audio) }
        if !examples.isEmpty { try c.encode(examples, forKey: .examples) }
        if !rows.isEmpty { try c.encode(rows, forKey: .rows) }
        if let diagram { try c.encode(diagram, forKey: .diagram) }
    }
    /// what it says, as plain text (考考你, search): a table's cells, a diagram's boxes and arrows, a sample without
    /// its ** marks
    var plain: String {
        switch kind {
        case .table: return rows.map { $0.joined(separator: " | ") }.joined(separator: "\n")
        case .diagram: return diagram?.plain ?? ""
        case .sample: return text.replacingOccurrences(of: "**", with: "") + (word.isEmpty ? "" : "\n" + word)
        default: return text
        }
    }
}

/// a part of a note's diagram (a note made from a PDF / slides): its title, the parts under it; a heading of the
/// note is the part's (its block's key = the part's id, its sense = how deep: 0, 1, 2)
struct NoteTopic: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var children: [NoteTopic] = []
    enum CodingKeys: String, CodingKey { case id, title, children }
    init(id: String, title: String, children: [NoteTopic] = []) { self.id = id; self.title = title; self.children = children }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.nv(.id, UUID().uuidString); title = c.nv(.title, ""); children = c.nv(.children, [])
    }
    /// it and every part under it, in order
    var all: [NoteTopic] { [self] + children.flatMap(\.all) }
}

/// a line marked to come back to (重點): the block it's in, which line of it, and its words (so it's found again
/// when lines before it change)
struct NoteMark: Codable, Equatable, Hashable {
    var block: UUID
    var line: Int
    var text: String
    /// the highlighter's colour (NoteMarkStyle.colours; nil = the first, yellow)
    var color: Int? = nil
}

/// two parts of the diagram that have to do with each other (beside the tree's own lines), and how
struct NoteLink: Codable, Equatable, Hashable {
    var from: String
    var to: String
    var label = ""
}

struct Note: Codable, Equatable, Identifiable {
    var id = UUID()
    var lang: Int
    var title: String
    /// the theme it's gathered under ("": none)
    var theme = ""
    var blocks: [NoteBlock] = []
    var made = Date()
    /// last changed (備份與同步: of two devices' copies, the newer is kept)
    var edited = Date()
    /// made from files (PDF / slides): the diagram of what's in it, and how its parts link up
    var tree: [NoteTopic] = []
    var links: [NoteLink] = []
    /// 考考你: how well each part was known the last time (a part's id, or a heading's text → 0…1), and when
    var scores: [String: Double] = [:]
    var tested: Date? = nil
    /// the 螢光筆: lines highlighted in a colour (only how they look)
    var marks: [NoteMark] = []
    /// marks taken off (so another device's older copy doesn't bring them back when the two are put together)
    var unmarked: [NoteMark] = []
    /// 重點: the lines saved to come back to (the bookmark), and the ones taken off again
    var saves: [NoteMark] = []
    var unsaved: [NoteMark] = []

    init(lang: Int, title: String, theme: String = "") { self.lang = lang; self.title = title; self.theme = theme }
    enum CodingKeys: String, CodingKey { case id, lang, title, theme, blocks, made, edited, tree, links, scores, tested, marks, unmarked, saves, unsaved }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.nv(.id, UUID()); lang = c.nv(.lang, 0); title = c.nv(.title, ""); theme = c.nv(.theme, "")
        blocks = c.nv(.blocks, []); made = c.nv(.made, Date()); edited = c.nv(.edited, made)
        tree = c.nv(.tree, []); links = c.nv(.links, []); scores = c.nv(.scores, [:])
        tested = c.nv(.tested, nil as Date?)
        marks = c.nv(.marks, [])
        unmarked = c.nv(.unmarked, [])
        // (a note from before 重點 and the 螢光筆 were apart: what was marked was saved too)
        if c.contains(.saves) { saves = c.nv(.saves, []); unsaved = c.nv(.unsaved, []) } else { saves = marks.map { var m = $0; m.color = nil; return m } }
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(lang, forKey: .lang); try c.encode(title, forKey: .title)
        try c.encode(theme, forKey: .theme); try c.encode(blocks, forKey: .blocks)
        try c.encode(made, forKey: .made); try c.encode(edited, forKey: .edited)
        if !tree.isEmpty { try c.encode(tree, forKey: .tree) }
        if !links.isEmpty { try c.encode(links, forKey: .links) }
        if !scores.isEmpty { try c.encode(scores, forKey: .scores) }
        if let tested { try c.encode(tested, forKey: .tested) }
        if !marks.isEmpty { try c.encode(marks, forKey: .marks) }
        if !unmarked.isEmpty { try c.encode(unmarked, forKey: .unmarked) }
        try c.encode(saves, forKey: .saves)
        if !unsaved.isEmpty { try c.encode(unsaved, forKey: .unsaved) }
    }

    /// a block's lines, as they're shown (one per line of its text)
    static func lines(_ b: NoteBlock) -> [String] { b.text.components(separatedBy: "\n") }

    /// the marks that are still there: where each is now (the block's place, the line's), in the note's order
    var placedMarks: [(mark: NoteMark, block: Int, line: Int)] { placed(marks) }
    /// 重點: the lines saved that are still there, in the note's order
    var placedSaves: [(mark: NoteMark, block: Int, line: Int)] { placed(saves) }
    /// where the saved lines are now, as "block|line"
    var savedSpots: Set<String> { Set(placedSaves.map { "\($0.mark.block.uuidString)|\($0.line)" }) }
    func placed(_ list: [NoteMark]) -> [(mark: NoteMark, block: Int, line: Int)] {
        var out: [(mark: NoteMark, block: Int, line: Int)] = []
        let at = Dictionary(blocks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        for m in list {
            guard let bi = at[m.block] else { continue }
            let ls = Note.lines(blocks[bi])
            if ls.indices.contains(m.line), ls[m.line] == m.text { out.append((m, bi, m.line)) }
            else if blocks[bi].plain == m.text { out.append((m, bi, 0)) }
            else if let li = ls.firstIndex(of: m.text) { out.append((m, bi, li)) }
        }
        return out.sorted { ($0.block, $0.line) < ($1.block, $1.line) }
    }
    /// where the marks are now, as "block|line"
    var markedSpots: Set<String> { Set(placedMarks.map { "\($0.mark.block.uuidString)|\($0.line)" }) }
    /// each marked line's colour, by "block|line"
    var markColours: [String: Int] {
        Dictionary(placedMarks.map { ("\($0.mark.block.uuidString)|\($0.line)", $0.mark.color ?? 0) }, uniquingKeysWith: { a, _ in a })
    }

    /// the headings a block is under, outermost first (a diagram part's number with it)
    func path(before index: Int) -> [(title: String, number: String?, level: Int)] {
        let nums = NoteTreeView.numbers(tree)
        var out: [(title: String, number: String?, level: Int)] = []
        for b in blocks.prefix(index) where b.kind == .heading {
            let level = tree.isEmpty ? 0 : min(max(b.sense, 0), 2) + (b.key.isEmpty ? 1 : 0)
            out.removeAll { $0.level >= level }
            out.append((b.text, b.key.isEmpty ? nil : nums[b.key], level))
        }
        return out
    }

    /// headings that are parts of the 內容圖 (a key), as the tree they make: each one under the nearest part before
    /// it that's a level up (第一層 0, 第二層 1, 第三層 2)
    var partsTree: [NoteTopic] {
        var seen = Set<String>()
        let items = blocks.compactMap { b -> (id: String, title: String, level: Int)? in
            guard b.kind == .heading, !b.key.isEmpty, seen.insert(b.key).inserted else { return nil }
            let t = b.text.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
            return (b.key, t.trimmingCharacters(in: .whitespaces), min(max(b.sense, 0), 2))
        }
        var i = 0
        func build(_ level: Int) -> [NoteTopic] {
            var out: [NoteTopic] = []
            // (a part deeper than the one before it can be, with nothing above it: taken as this level)
            while i < items.count, items[i].level >= level, items[i].level == level || out.isEmpty {
                let it = items[i]; i += 1
                out.append(NoteTopic(id: it.id, title: it.title, children: level < 2 ? build(level + 1) : []))
            }
            return out
        }
        var out: [NoteTopic] = []
        while i < items.count { out += build(0) }
        return out
    }
    /// whether its headings make a 內容圖
    var usesParts: Bool { !tree.isEmpty || blocks.contains { $0.kind == .heading && !$0.key.isEmpty } }
    /// the 內容圖 made again from the headings (written in, renamed, moved, a level changed); its links between parts
    /// that are gone, let go
    mutating func rebuildTree() {
        // (two headings with the same key, one copied from the other: the second gets its own)
        var seen = Set<String>()
        for i in blocks.indices where blocks[i].kind == .heading && !blocks[i].key.isEmpty {
            if !seen.insert(blocks[i].key).inserted { blocks[i].key = Note.newPartKey(); seen.insert(blocks[i].key) }
        }
        tree = partsTree
        let ids = Set(tree.flatMap(\.all).map(\.id))
        links = links.filter { ids.contains($0.from) && ids.contains($0.to) }
    }
    static func newPartKey() -> String { "p" + String(UUID().uuidString.prefix(8)) }

    /// a line marked in a colour, or not any more (the same colour again: taken off; another: changed)
    mutating func toggleMark(block: UUID, line: Int, text: String, color: Int) {
        if let i = placedMarks.first(where: { $0.mark.block == block && $0.line == line }) {
            marks.removeAll { $0 == i.mark }
            if !unmarked.contains(i.mark) { unmarked.append(i.mark) }
            if (i.mark.color ?? 0) == color { return }
        }
        let m = NoteMark(block: block, line: line, text: text, color: color == 0 ? nil : color)
        marks.append(m)
        unmarked.removeAll { $0 == m }
    }
    /// the first lines written (for the list)
    var snippet: String {
        blocks.first { $0.isWriting && !$0.text.isEmpty }?.text.replacingOccurrences(of: "\n", with: " ") ?? ""
    }
    var wordCount: Int { blocks.filter { $0.kind == .meaning }.count }
    func matches(_ q: String) -> Bool {
        guard !q.isEmpty else { return true }
        if title.localizedCaseInsensitiveContains(q) || theme.localizedCaseInsensitiveContains(q) { return true }
        return blocks.contains { b in
            b.text.localizedCaseInsensitiveContains(q) || b.word.localizedCaseInsensitiveContains(q) || b.plain.localizedCaseInsensitiveContains(q)
                || b.trans.localizedCaseInsensitiveContains(q) || b.examples.contains { $0.text.localizedCaseInsensitiveContains(q) }
        }
    }
}

@MainActor
final class Notes: ObservableObject {
    static let shared = Notes()
    @Published private(set) var all: [Note] = []
    /// notes deleted, and when (備份與同步: so another device's copy doesn't bring them back)
    private var deleted: [String: Date] = [:]

    private static var dir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private static var file: URL { dir.appendingPathComponent("notes.json") }
    private static var deletedFile: URL { dir.appendingPathComponent("notesDeleted.json") }

    init() {
        if let d = try? Data(contentsOf: Self.file), let a = try? JSONDecoder().decode([Note].self, from: d) { all = a }
        if let d = try? Data(contentsOf: Self.deletedFile), let a = try? JSONDecoder().decode([String: Date].self, from: d) { deleted = a }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: Self.file, options: .atomic) }
        if let d = try? JSONEncoder().encode(deleted) { try? d.write(to: Self.deletedFile, options: .atomic) }
        syncLater()
    }

    /// another user: their notes read
    func reload() {
        pending?.cancel()
        all = []; deleted = [:]
        if let d = try? Data(contentsOf: Self.file), let a = try? JSONDecoder().decode([Note].self, from: d) { all = a }
        if let d = try? Data(contentsOf: Self.deletedFile), let a = try? JSONDecoder().decode([String: Date].self, from: d) { deleted = a }
    }

    /// 備份與同步 a few seconds after the last change (a 重點 marked, a note written), so the other devices get it
    /// without this one being left first; and while a note is open, now and then, so theirs come here too
    private var pending: Task<Void, Never>?
    private func syncLater() {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            Store.shared.syncSoon()
        }
    }

    func of(_ lang: Int) -> [Note] { all.filter { $0.lang == lang } }
    func note(_ id: UUID) -> Note? { all.first { $0.id == id } }
    func themes(_ lang: Int) -> [String] {
        Array(Set(of(lang).map(\.theme).filter { !$0.isEmpty })).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    @discardableResult
    func add(_ title: String, lang: Int, theme: String) -> Note {
        var n = Note(lang: lang, title: title.trimmingCharacters(in: .whitespacesAndNewlines), theme: theme)
        n.blocks = [NoteBlock(kind: .text)]
        all.append(n)
        save()
        return n
    }

    /// a line marked as 重點, or not any more
    /// the 螢光筆 while reading: a line coloured and saved to 重點 (again with the same colour: both taken off; another
    /// colour: coloured anew, still saved; a line only coloured while writing: saved now too)
    func pen(_ id: UUID, block: UUID, line: Int, text: String, color: Int) {
        guard var n = note(id) else { return }
        let mark = n.placedMarks.first { $0.mark.block == block && $0.line == line }
        let save = n.placedSaves.first { $0.mark.block == block && $0.line == line }
        if let mark, (mark.mark.color ?? 0) == color, save != nil {
            n.toggleMark(block: block, line: line, text: text, color: color)
            n.saves.removeAll { $0 == save!.mark }
            if !n.unsaved.contains(save!.mark) { n.unsaved.append(save!.mark) }
        } else {
            if (mark?.mark.color ?? -1) != color { n.toggleMark(block: block, line: line, text: text, color: color) }
            if save == nil {
                let m = NoteMark(block: block, line: line, text: text)
                n.saves.append(m)
                n.unsaved.removeAll { $0 == m }
            }
        }
        update(n)
    }

    /// a line saved to 重點, or not any more
    func toggleSave(_ id: UUID, block: UUID, line: Int, text: String) {
        guard var n = note(id) else { return }
        if let i = n.placedSaves.first(where: { $0.mark.block == block && $0.line == line }) {
            n.saves.removeAll { $0 == i.mark }
            if !n.unsaved.contains(i.mark) { n.unsaved.append(i.mark) }
        } else {
            let m = NoteMark(block: block, line: line, text: text)
            n.saves.append(m)
            n.unsaved.removeAll { $0 == m }
        }
        update(n)
    }

    /// (color: the highlighter's; a line marked in another colour takes this one instead)
    func toggleMark(_ id: UUID, block: UUID, line: Int, text: String, color: Int = 0) {
        guard var n = note(id) else { return }
        if let i = n.placedMarks.first(where: { $0.mark.block == block && $0.line == line }) {
            n.marks.removeAll { $0 == i.mark }
            if !n.unmarked.contains(i.mark) { n.unmarked.append(i.mark) }
            if (i.mark.color ?? 0) != color {
                let m = NoteMark(block: block, line: line, text: text, color: color == 0 ? nil : color)
                n.marks.append(m)
                n.unmarked.removeAll { $0 == m }
            }
        } else {
            let m = NoteMark(block: block, line: line, text: text, color: color == 0 ? nil : color)
            n.marks.append(m)
            n.unmarked.removeAll { $0 == m }
        }
        update(n)
    }

    /// a whole note made elsewhere (from files): kept as it is
    func insert(_ n: Note) {
        all.removeAll { $0.id == n.id }
        all.append(n)
        save()
    }

    /// a note as changed (only when it really changed: its date says when it was last changed)
    func update(_ n: Note) {
        guard let i = all.firstIndex(where: { $0.id == n.id }), all[i] != n else { return }
        var q = n
        q.edited = Date()
        all[i] = q
        save()
    }

    func remove(_ id: UUID) {
        all.removeAll { $0.id == id }
        deleted[id.uuidString] = Date()
        save()
    }

    func setTheme(_ id: UUID, _ theme: String) {
        guard var n = note(id) else { return }
        n.theme = theme
        update(n)
    }

    /// a theme renamed (or taken apart: "", its notes under no theme)
    func renameTheme(_ old: String, to new: String, lang: Int) {
        let t = new.trimmingCharacters(in: .whitespacesAndNewlines)
        for i in all.indices where all[i].lang == lang && all[i].theme == old {
            all[i].theme = t
            all[i].edited = Date()
        }
        save()
    }

    // MARK: 備份與同步

    func syncObject() -> [String: Any] {
        let ns = (try? JSONEncoder().encode(all)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? []
        return ["notes": ns, "deleted": deleted.mapValues { $0.timeIntervalSinceReferenceDate }]
    }

    /// another device's notes put together with these: the newer copy of each kept, the deleted ones deleted here too
    func merge(_ any: Any?) {
        guard let o = any as? [String: Any] else { return }
        var changed = false
        for (k, t) in o["deleted"] as? [String: Double] ?? [:] {
            let d = Date(timeIntervalSinceReferenceDate: t)
            if (deleted[k] ?? .distantPast) < d { deleted[k] = d; changed = true }
        }
        let before = all.count
        all.removeAll { n in (deleted[n.id.uuidString]).map { $0 >= n.edited } ?? false }
        if all.count != before { changed = true }
        let theirs: [Note] = (o["notes"]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { try? JSONDecoder().decode([Note].self, from: $0) } ?? []
        for q in theirs {
            if let d = deleted[q.id.uuidString], d >= q.edited { continue }
            guard let i = all.firstIndex(where: { $0.id == q.id }) else { all.append(q); changed = true; continue }
            if q.edited > all[i].edited {
                // (the newer copy wins; marks only the older one has, on lines still there, stay too)
                var n = q
                let have = Set(n.marks)
                let off = Set(q.unmarked + all[i].unmarked)
                let more = all[i].marks.filter { m in !have.contains(m) && !off.contains(m) && n.blocks.contains { $0.id == m.block } }
                n.marks += more
                n.unmarked = Array(off.subtracting(n.marks))
                // (重點 the same way)
                let haveS = Set(n.saves)
                let offS = Set(q.unsaved + all[i].unsaved)
                n.saves += all[i].saves.filter { m in !haveS.contains(m) && !offS.contains(m) && n.blocks.contains { $0.id == m.block } }
                n.unsaved = Array(offS.subtracting(n.saves))
                // (a copy without the 內容圖, from an app that didn't have it yet or that lost it: the other copy's
                // kept; it's only ever made from files, never taken out)
                if n.tree.isEmpty && !all[i].tree.isEmpty { n.tree = all[i].tree; n.links = all[i].links }
                if n.scores.isEmpty && !all[i].scores.isEmpty { n.scores = all[i].scores; n.tested = all[i].tested }
                all[i] = n; changed = true
            } else if all[i].tree.isEmpty && !q.tree.isEmpty {
                // (this copy is the newer one but lost its 內容圖: the older copy's put back, and this one marked as
                // changed so the other devices get it whole again)
                all[i].tree = q.tree; all[i].links = q.links
                if all[i].scores.isEmpty { all[i].scores = q.scores; all[i].tested = q.tested }
                all[i].edited = Date(); changed = true
            }
        }
        if changed { save() }
    }
}

// MARK: - 字形: a note's characters shown in 繁體 or 簡體 (what's kept stays as written)

enum NoteScript {
    static let key = "noteScript"
    /// 0 as written, 1 繁體, 2 簡體
    static var mode: Int { UserDefaults.standard.integer(forKey: key) }
    static let names = ["照寫的", "繁體", "簡體"]
    /// in 繁體: each 簡體 character the dictionaries know turned back (a 正體 one left as it is)
    static func trad(_ s: String) -> String {
        guard Simp.canReverse else { return s }
        return String(s.map { Simp.reverse($0) ?? $0 })
    }
    /// as chosen
    static func show(_ s: String) -> String {
        switch mode {
        case 1: return trad(s)
        case 2: return Simp.convert(trad(s))
        default: return s
        }
    }
    /// a piece of a line in 簡體, its colours kept
    static func simp(_ a: AttributedString) -> AttributedString {
        var out = AttributedString()
        for run in a.runs {
            var p = AttributedString(Simp.convert(String(a[run.range].characters)))
            p.setAttributes(run.attributes)
            out += p
        }
        return out
    }
}

// MARK: - reading what's written with the dictionary

/// a word whose reading can be picked (台語): where it is (its line), and the choices
struct NoteChoice {
    let scope: String
    let run: String
    let item: Int
    let opts: [Opt]
    let sel: Int
    let unsure: Bool
}

struct NoteLine {
    var pieces: [AttributedString] = []
    var keys: [String?] = []
    var choices: [NoteChoice?] = []
    var reading: AttributedString? = nil
}

@MainActor
enum NoteInk {
    /// the language learnt's characters (漢字, kana, 注音 and 方音, their punctuation)
    static func isTarget(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x02C7, 0x02C9...0x02CB, 0x02D9, 0x3000...0x303F, 0x3040...0x30FF, 0x3100...0x312F, 0x31A0...0x31FF,
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x3FFFF:
            return true
        default: return false
        }
    }

    /// the text in runs of the language learnt and of anything else (瑞典語, 英語: all of it is the language learnt)
    static func runs(_ s: String, all: Bool) -> [(text: String, target: Bool)] {
        if all { return s.isEmpty ? [] : [(s, true)] }
        var out: [(String, Bool)] = []
        var cur = "", curT = false
        for ch in s {
            let t = ch.unicodeScalars.first.map { isTarget($0) } ?? false
            if cur.isEmpty { curT = t; cur.append(ch); continue }
            if ch == " " || t == curT { cur.append(ch) } else { out.append((cur, curT)); cur = String(ch); curT = t }
        }
        if !cur.isEmpty { out.append((cur, curT)) }
        return out
    }

    /// other text cut at its spaces (so that it wraps)
    static func words(_ s: String) -> [String] {
        var out: [String] = []
        var cur = "", gap = false
        for ch in s {
            if ch == " " || ch == "\t" { cur.append(ch); gap = true }
            else { if gap { out.append(cur); cur = ""; gap = false }; cur.append(ch) }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// one line: its words in their tone colours (each with its dictionary word and, 台語, its reading choices) and how
    /// it's read. scope: where it is (a 台語 reading picked is kept for that place); nil: no picking
    /// lines already read (a long note re-read every time it's drawn was slow): by the line, where it is and how
    /// it's being read; a reading picked or a setting changed reads it again
    nonisolated(unsafe) private static var made: [String: NoteLine] = [:]
    /// a reading picked somewhere: everything read again
    nonisolated(unsafe) static var generation = 0

    static func line(_ s: String, store: Store, scope: String?, base: Color = T.glyph) -> NoteLine {
        let d = UserDefaults.standard
        let script = NoteScript.mode
        let key = "\(script)|\(generation)|\(store.lang)|\(store.zhRom)|\(store.zhPlace)|\(d.integer(forKey: "rom"))|\(d.object(forKey: "place") as? Int ?? -1)|\(ToneColors.system)|\(Simp.on)|\(AppTheme.paper)|\(base)|\(scope ?? "")|" + s
        if let l = made[key] { return l }
        // (繁體 or 簡體 chosen for notes: read as 繁體, the dictionary's; shown in the one chosen)
        var l = read(script == 0 ? s : NoteScript.trad(s), store: store, scope: scope, base: base)
        if script == 2 { l.pieces = l.pieces.map(NoteScript.simp) }
        if made.count > 6000 { made.removeAll(keepingCapacity: true) }
        made[key] = l
        return l
    }

    private static func read(_ s: String, store: Store, scope: String?, base: Color) -> NoteLine {
        var out = NoteLine()
        var rd = AttributedString()
        func addReading(_ r: AttributedString) {
            guard !r.characters.isEmpty else { return }
            if !rd.characters.isEmpty { rd += AttributedString("  ") }
            rd += r
        }
        for (ri, run) in runs(s, all: store.isSv).enumerated() {
            if run.target {
                if !store.isZh, let d = store.dict {
                    addReading(tw(run.text, d, scope: scope.map { "note:\($0)|\(ri)" }, base: base, into: &out))
                } else {
                    let g = GrammarInk.pieces(run.text, store: store, base: base)
                    out.pieces += g.pieces; out.keys += g.keys
                    out.choices += Array(repeating: nil, count: g.pieces.count)
                    if let r = g.reading { addReading(r) }
                }
            } else {
                for w in words(run.text) {
                    var a = AttributedString(w); a.swiftUI.foregroundColor = base
                    out.pieces.append(a); out.keys.append(nil); out.choices.append(nil)
                }
            }
        }
        out.reading = rd.characters.isEmpty ? nil : rd
        return out
    }

    /// 台語: read the way 轉換 reads it, the readings picked for this place first
    private static func tw(_ text: String, _ d: Dict, scope: String?, base: Color, into out: inout NoteLine) -> AttributedString {
        let rom = UserDefaults.standard.integer(forKey: "rom")
        let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
        let sys = ToneColors.system
        let e = GrammarInk.engine(d)
        e.songKey = scope
        defer { e.songKey = nil }
        let r = e.convert(text)
        let ps = e.pieces(r.items, mode: 0, rom: rom, place: place)
        let tones = d.convItemTones(r.items, place)
        for p in ps {
            var a: AttributedString
            if sys != 0, let i = p.item, i >= 0, let tt = tones[i] { a = d.hanToneText(p.text, tones: tt.tones, system: sys, base: base) }
            else { a = AttributedString(p.text); a.swiftUI.foregroundColor = base }
            out.pieces.append(a)
            if let i = p.item, i >= 0, i < r.items.count {
                let it = r.items[i]
                out.keys.append(it.opts.isEmpty ? nil : d.keyOf(it.current))
                if let scope, it.opts.count > 1 {
                    out.choices.append(NoteChoice(scope: scope, run: text, item: i, opts: it.opts, sel: it.sel, unsure: it.unsure))
                } else { out.choices.append(nil) }
            } else {
                out.keys.append(nil); out.choices.append(nil)
            }
        }
        return AttributedString(e.pieces(r.items, mode: 1, rom: min(max(rom, 0), 2), place: place).map(\.text).joined())
    }

    /// a reading picked for a word (kept for that place in the note, as 歌詞 keeps it for that place in the song)
    static func choose(_ c: NoteChoice, _ i: Int, store: Store) {
        guard let d = store.dict else { return }
        generation += 1
        let e = GrammarInk.engine(d)
        e.songKey = c.scope
        defer { e.songKey = nil }
        var r = e.convert(c.run)
        guard r.items.indices.contains(c.item), r.items[c.item].opts.indices.contains(i) else { return }
        r.items[c.item].sel = i
        r.items[c.item].likely = nil
        e.remember(r.items, c.item)
    }

    /// while writing: the colours of what's written (lines read differently from what's typed are left as they are)
    static func uiColours(_ text: String, store: Store, scope: String) -> [(NSRange, UIColor)] {
        var out: [(NSRange, UIColor)] = []
        var at = 0
        for (li, ln) in text.components(separatedBy: "\n").enumerated() {
            let len = (ln as NSString).length
            defer { at += len + 1 }
            guard !ln.isEmpty, ln.unicodeScalars.contains(where: { isTarget($0) }) || store.isSv else { continue }
            let l = line(ln, store: store, scope: "\(scope)|\(li)")
            guard l.pieces.map({ String($0.characters) }).joined() == ln else { continue }
            var o = at
            for p in l.pieces {
                for run in p.runs {
                    let n = (String(p[run.range].characters) as NSString).length
                    if let c = run[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] {
                        out.append((NSRange(location: o, length: n), UIColor(c)))
                    }
                    o += n
                }
            }
        }
        return out
    }
}

// MARK: - the list

/// the files picked for 從檔案做筆記
struct NoteImportFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct NotesView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var notes = Notes.shared
    @State private var query = ""
    /// the theme shown (nil: all)
    @State private var theme: String?
    @State private var askNew = false
    @State private var newTitle = ""
    @State private var open: UUID?
    @State private var renaming: String?
    @State private var renameText = ""
    /// 從檔案做筆記: choosing the files, then the files chosen
    @State private var picking = false
    @State private var importing: NoteImportFiles?

    private var lang: Int { Lang.current }
    private var shown: [Note] {
        notes.of(lang).filter { (theme == nil || $0.theme == theme) && $0.matches(query) }.sorted { $0.edited > $1.edited }
    }

    var body: some View {
        let themes = notes.themes(lang)
        List {
            Section {
                Button { newTitle = ""; askNew = true } label: {
                    Label(tr("新筆記"), systemImage: "square.and.pencil").ffFont(.body, .semibold)
                }.tip("新筆記")
                .keyboardShortcut("n", modifiers: .command)
                Button { picking = true } label: {
                    Label(tr("從檔案製作筆記"), systemImage: "doc.text.magnifyingglass").ffFont(.body, .semibold)
                }.tip("從檔案製作筆記")
            }
            if !themes.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip(trs("全部"), on: theme == nil) { theme = nil }
                            ForEach(themes, id: \.self) { t in chip(t, on: theme == t) { theme = t } }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }
            let ns = shown
            if theme == nil {
                ForEach(themes, id: \.self) { t in
                    let in_ = ns.filter { $0.theme == t }
                    if !in_.isEmpty { Section { rows(in_) } header: { themeHeader(t, count: in_.count) } }
                }
                let loose = ns.filter { $0.theme.isEmpty }
                if !loose.isEmpty {
                    Section { rows(loose) } header: { if !themes.isEmpty { Text(tr("沒有主題")) } }
                }
            } else if let t = theme {
                Section { rows(ns) } header: { themeHeader(t, count: ns.count) }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .searchable(text: $query, prompt: Text(tr("找筆記")))
        .navigationDestination(item: $open) { id in NotePage(id: id).environmentObject(store) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, NoteMaker.pptx], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r, !urls.isEmpty { importing = NoteImportFiles(urls: urls) }
        }
        .sheet(item: $importing) { f in
            NoteImportSheet(urls: f.urls, lang: lang, theme: theme ?? "") { id in
                // (the new note opened once the sheet has gone)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { open = id }
            }
            .environmentObject(store)
        }
        .alert(tr("新筆記"), isPresented: $askNew) {
            TextField(tr("標題"), text: $newTitle)
            Button(tr("建立")) {
                let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return }
                open = notes.add(t, lang: lang, theme: theme ?? "").id
            }
            Button(tr("取消"), role: .cancel) {}
        } message: {
            Text(tr("請輸入標題"))
        }
        .alert(tr("主題改名"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(tr("主題"), text: $renameText)
            Button(tr("好")) {
                if let old = renaming, !renameText.trimmingCharacters(in: .whitespaces).isEmpty {
                    notes.renameTheme(old, to: renameText, lang: lang)
                    if theme == old { theme = renameText.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                renaming = nil
            }
            Button(tr("取消"), role: .cancel) { renaming = nil }
        }
    }

    private func chip(_ t: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { act() } }) {
            Text(t).ffFont(.subheadline, on ? .semibold : nil)
                .foregroundStyle(on ? T.glyph : T.muted)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(on ? T.btn.opacity(0.7) : T.fn.opacity(0.6)))
                .overlay(Capsule().stroke(on ? T.fnEdge : Color.clear, lineWidth: 1))
        }.tip("#筆記主題")
        .buttonStyle(.fangPlain)
    }

    private func themeHeader(_ t: String, count: Int) -> some View {
        FitRow(spacing: 6) {
            Image(systemName: "folder")
            Text(t)
            Text("\(count)").foregroundStyle(T.muted)
            Spacer()
            Menu {
                Button { renameText = t; renaming = t } label: { Label(tr("改名"), systemImage: "pencil") }
                Button { notes.renameTheme(t, to: "", lang: lang); if theme == t { theme = nil } } label: {
                    Label(tr("解散主題"), systemImage: "folder.badge.minus")
                }
            } label: { Image(systemName: "ellipsis.circle") }.tip("#主題選單")
        }
        .textCase(nil)
    }

    @ViewBuilder private func rows(_ ns: [Note]) -> some View {
        ForEach(ns) { n in
            NavigationLink { NotePage(id: n.id).environmentObject(store) } label: { row(n) }.tip("#筆記")
                .contextMenu {
                    Menu {
                        Button(tr("沒有主題")) { notes.setTheme(n.id, "") }
                        ForEach(notes.themes(lang), id: \.self) { t in Button(t) { notes.setTheme(n.id, t) } }
                    } label: { Label(tr("移到主題"), systemImage: "folder") }
                    Button(role: .destructive) { notes.remove(n.id) } label: { Label(tr("刪除"), systemImage: "trash") }
                }
        }
        .onDelete { ix in for i in ix { notes.remove(ns[i].id) } }
    }

    private func row(_ n: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(n.title).scaledFont(18, weight: .semibold).foregroundStyle(T.glyph).lineLimit(1)
            if !n.snippet.isEmpty { Text(n.snippet).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(2) }
            HStack(spacing: 8) {
                if n.wordCount > 0 { Text(tr("\(n.wordCount) 個詞")) }
                Text(n.edited.formatted(.relative(presentation: .named)))
            }
            .ffFont(.caption2).foregroundStyle(T.muted)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - one note

struct NotePage: View {
    let id: UUID
    @EnvironmentObject var store: Store
    @ObservedObject private var notes = Notes.shared
    /// writing it (nil: a new note is written, one with something in it is read)
    @State private var editing: Bool?
    @State private var draft: Note?
    @State private var saving: Task<Void, Never>?
    @AppStorage("noteReadings") private var readings = true
    @State private var marking = false
    /// the bookmark on: lines tapped are saved to 重點
    @State private var bookmarking = false
    @State private var showMarks = false
    @State private var exporting = false
    @State private var jump: String?
    /// AI: picking lines for a 圖解, example sentences or a table; the lines; what it's making now; what went wrong
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var making: NoteAI.Make?
    @State private var aiError: String?
    @State private var showVersions = false
    @AppStorage(NoteScript.key) private var script = 0
    @AppStorage("noteMarkColor") private var markColor = 0

    var body: some View {
        if let n = notes.note(id) {
            let edit = editing ?? !n.blocks.contains { !($0.isWriting && $0.text.isEmpty) }
            Group {
                if edit, let b = Binding($draft) { NoteEditor(draft: b) }
                else { NoteEntryView(note: n, marking: marking, jump: $jump, saving: bookmarking, picking: picking, picked: $picked) }
            }
            .safeAreaInset(edge: .bottom) {
                if picking && !edit { aiBar }
                // (the pen's colours: down here, where they stay while the note scrolls)
                else if marking && !edit {
                    ScrollView(.horizontal, showsIndicators: false) {
                        NoteMarkColours(color: $markColor, size: 26).padding(.horizontal, 16).padding(.vertical, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                }
            }
            .alert(tr("AI 發生錯誤"), isPresented: Binding(get: { aiError != nil }, set: { if !$0 { aiError = nil } })) {
                Button(tr("好"), role: .cancel) {}
            } message: { Text(aiError ?? "") }
            .sheet(isPresented: $showVersions) { NoteVersionsSheet(noteID: id).environmentObject(store) }
            .sheet(isPresented: $showMarks) {
                NoteMarksView(noteID: id) { j in jump = j }.environmentObject(store)
            }
            .sheet(isPresented: $exporting) { NoteExportSheet(note: n).environmentObject(store) }
            // (the other devices' changes to it, now and every little while it stays open)
            .task {
                while !Task.isCancelled {
                    store.syncSoon()
                    try? await Task.sleep(nanoseconds: 45_000_000_000)
                }
            }
            .navigationTitle(edit ? "" : n.title)
            .pageTools()
            .navigationBarTitleDisplayMode(.inline)
            // (one layer: the main buttons in the bar, the rest straight in its ⋯ menu; never a menu in a menu)
            .toolbar {
                if !edit {
                    ToolbarItem(placement: .primaryAction) {
                        Button { withAnimation(.snappy) { picking.toggle(); marking = false; bookmarking = false; picked = [] } } label: {
                            Image(systemName: "wand.and.stars").foregroundStyle(picking ? T.blueInk : T.glyph)
                        }.barTip("AI 說明")
                        .accessibilityLabel(tr("AI 說明"))
                        .disabled(making != nil)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { withAnimation(.snappy) { marking.toggle(); picking = false; bookmarking = false } } label: {
                            Image(systemName: "highlighter")
                                .symbolVariant(marking ? .fill : .none)
                                .foregroundStyle(marking ? NoteMarkStyle.base(markColor) : T.glyph)
                        }.barTip("螢光筆")
                        .accessibilityLabel(tr("螢光筆"))
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if edit { commit(); editing = false } else {
                            // (a copy kept before it's written in: 備份 can bring it back)
                            NoteVersions.shared.keep(n, why: .edit)
                            draft = n; marking = false; picking = false; bookmarking = false; editing = true
                        }
                    } label: {
                        Label(edit ? tr("完成") : tr("編輯"), systemImage: edit ? "checkmark" : "square.and.pencil")
                    }.barTip("完成")
                    .disabled(edit && (draft?.title.trimmingCharacters(in: .whitespaces).isEmpty ?? false))
                    .keyboardShortcut("e", modifiers: .command)
                }
                // (the system's own ⋯ menu: these straight in it, and any of the buttons above with no room in the bar
                // beside them, all in one menu)
                if !edit {
                    ToolbarItemGroup(placement: .secondaryAction) {
                            Button { showMarks = true } label: {
                                Label(n.saves.isEmpty ? tr("重點") : tr("重點（\(n.placedSaves.count)）"), systemImage: "bookmark")
                            }.barTip("重點")
                            Button { exporting = true } label: { Label(tr("匯出 PDF"), systemImage: "square.and.arrow.up") }.barTip("匯出 PDF")
                            Button { showVersions = true } label: { Label(tr("備份"), systemImage: "clock.arrow.circlepath") }.barTip("備份")
                            Toggle(isOn: $readings) { Label(tr("讀音"), systemImage: "textformat.abc.dottedunderline") }.barTip("讀音")
                            // (字形: its three choices right here, not in a menu of their own)
                            ForEach(NoteScript.names.indices, id: \.self) { i in
                                Button { script = i } label: {
                                    Label(tr("字形・") + trs(NoteScript.names[i]), systemImage: script == i ? "checkmark" : "character")
                                }.barTip("字形・")
                            }
                    }
                }
            }
            .onAppear {
                if draft == nil { draft = n }
                // (decided once: a new note stays open for writing while what's typed is being kept)
                if editing == nil { editing = edit }
            }
            .onChange(of: draft) {
                saving?.cancel()
                saving = Task {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    guard !Task.isCancelled else { return }
                    commit()
                }
            }
            .onDisappear { saving?.cancel(); commit() }
        } else {
            Text(tr("此筆記已刪除")).foregroundStyle(T.muted)
        }
    }

    /// AI: what to make for the lines picked (busy: what it's making)
    private var aiBar: some View {
        VStack(spacing: 8) {
            if let m = making {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(tr("製作\(m.title)中…")).ffFont(.subheadline, .semibold)
                }
            } else {
                Text(picked.isEmpty ? tr("先點幾行") : tr("已選 \(picked.count) 行：製作")).ffFont(.caption).foregroundStyle(T.muted)
                HStack(spacing: 10) {
                    ForEach(NoteAI.Make.allCases) { m in
                        Button { run(m) } label: { Label(m.title, systemImage: m.icon).ffFont(.subheadline, .semibold) }.tip("#AI製作")
                            .softButton()
                            .disabled(picked.isEmpty)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func run(_ m: NoteAI.Make) {
        guard !Gemini.key.isEmpty else { aiError = tr("需要 Gemini 金鑰（設定 → 詞典）"); return }
        guard let n = notes.note(id) else { return }
        // (a copy kept first: 備份 can bring the note back as it was)
        NoteVersions.shared.keep(n, why: .ai)
        withAnimation(.snappy) { making = m }
        let spots = picked
        Task { @MainActor in
            do {
                let first = try await NoteAI.make(m, noteID: id, spots: spots)
                withAnimation(.snappy) { making = nil; picking = false; picked = [] }
                if let first { try? await Task.sleep(nanoseconds: 300_000_000); jump = first.uuidString }
            } catch {
                withAnimation(.snappy) { making = nil }
                aiError = (error as? NoteMakerError)?.errorDescription ?? Gemini.message(error)
            }
        }
    }

    /// the draft kept (a title left empty: the old one stays; empty paragraphs at the end left out)
    private func commit() {
        guard var d = draft, let old = notes.note(id) else { return }
        if d.title.trimmingCharacters(in: .whitespaces).isEmpty { d.title = old.title }
        // (a 例句 left empty: not kept)
        d.blocks.removeAll { b in
            b.kind == .example && (b.text + b.trans).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        while d.blocks.count > 1, let l = d.blocks.last, l.isWriting, l.text.isEmpty, l.trans.isEmpty { d.blocks.removeLast() }
        // (its headings that are parts: the 內容圖 made from them as they are now)
        if d.usesParts { d.rebuildTree() }
        notes.update(d)
    }
}

/// a note when it's done: like a dictionary entry: its title big, what's written in tone colours (its words swell and
/// open their entry; a 台語 word with several readings gets its choices), the meanings and sentences as the
/// dictionary shows them
struct NoteEntryView: View {
    let note: Note
    /// 螢光筆 on: a tap on a line marks it as 重點 (or takes the mark off)
    var marking = false
    /// a place to go to (a 重點 line's id), then back to nil
    @Binding var jump: String?
    /// the bookmark on: a tap on a line saves it to 重點 (or takes it off)
    var saving = false
    /// AI: lines being picked for a 圖解, example sentences or a table ("block|line")
    var picking = false
    var picked: Binding<Set<String>> = .constant([])
    /// the highlighter's colour
    @AppStorage("noteMarkColor") private var markColor = 0
    /// 字形: 照寫的, 繁體, 簡體 (drawn again when it changes)
    @AppStorage(NoteScript.key) private var script = 0
    @EnvironmentObject var store: Store
    @AppStorage("noteReadings") private var readings = true
    @State private var tap: NoteTap?
    /// (a reading picked: drawn again)
    @State private var picks = 0

    @State private var quizzing = false

    /// "block|line" of the lines marked, and their colours (worked out once per drawing)
    @State private var spots: Set<String> = []
    @State private var colours: [String: Int] = [:]
    @State private var saved: Set<String> = []
    /// a line just gone to: it glows a moment
    @State private var flash: String?

    var body: some View {
        let _ = picks
        let _ = script
        let numbers = NoteTreeView.numbers(note.tree)
        ScrollViewReader { proxy in
            ScrollView {
                // (lazy: only the parts on screen, and a little around them, are made; a long note stays quick)
                LazyVStack(alignment: .leading, spacing: 18) {
                    head
                    // (made from files: the diagram of what's in it; tap a part: its part of the note)
                    if !note.tree.isEmpty {
                        NoteTreeView(note: note) { id in
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { proxy.scrollTo("topic-" + id, anchor: .top) }
                        }
                    }
                    if NoteQuiz.canTest(note) && !marking { NoteQuizCard(note: note) { quizzing = true } }
                    if marking {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(tr("點選要標示的行"), systemImage: "highlighter")
                                .ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16).fill(NoteMarkStyle.fill(markColor).opacity(0.9)))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if saving {
                        Label(tr("點選要加入重點的行"), systemImage: "bookmark")
                            .ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 16).fill(T.blueInk.opacity(0.18)))
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if picking {
                        Label(tr("選擇要說明的行"), systemImage: "wand.and.stars")
                            .ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 16).fill(T.blueInk.opacity(0.18)))
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    ForEach(note.blocks) { b in
                        block(b, number: numbers[b.key])
                            .id(b.kind == .heading && !b.key.isEmpty ? "topic-" + b.key : b.id.uuidString)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: jump) {
                guard let j = jump else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { proxy.scrollTo(j, anchor: .center) }
                flash = j
                jump = nil
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    withAnimation(.easeOut(duration: 0.6)) { if flash == j { flash = nil } }
                }
            }
        }
        .animation(.snappy, value: marking)
        .animation(.snappy, value: saving)
        .onAppear { spots = note.markedSpots; colours = note.markColours; saved = note.savedSpots }
        .onChange(of: note) { withAnimation(.snappy) { spots = note.markedSpots; colours = note.markColours; saved = note.savedSpots } }
        .appBackground()
        .sheet(isPresented: $quizzing) { NoteQuizView(noteID: note.id).environmentObject(store) }
        .sheet(item: $tap) { t in
            if let c = t.choice, let d = store.dict {
                NoteChoiceSheet(dict: d, choice: c) { picks += 1 }.environmentObject(store)
            } else if let k = t.key {
                if store.isZh, let z = store.zh { ZhEntrySheet(dict: z, key: k).environmentObject(store) }
                else if let d = store.dict { WordEntrySheet(dict: d, key: k).environmentObject(store) }
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 8) {
            let l = NoteInk.line(note.title, store: store, scope: "t:\(note.id.uuidString)")
            words(l, size: 34, weight: .semibold)
            if readings, let r = l.reading {
                Text(r).latFont(17).foregroundStyle(T.readingInk).toneGlow().textSelection(.enabled)
            }
            HStack(spacing: 8) {
                if !note.theme.isEmpty { Chip(text: note.theme, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                Text(note.edited.formatted(date: .abbreviated, time: .omitted)).ffFont(.caption).foregroundStyle(T.muted)
            }
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder private func block(_ b: NoteBlock, number: String? = nil) -> some View {
        switch b.kind {
        case .heading where b.key.isEmpty && !note.tree.isEmpty && b.sense == 2:
            // (in a note made from files: a grammar pattern's form, as a tag of its own over how it's used)
            lines(b, size: 20, weight: .semibold)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.btn.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.btnEdge.opacity(0.5), lineWidth: 1))
                .padding(.top, 6)
        case .heading:
            // (a part of the diagram: as deep as it is in it, its number beside it in its branch's colour)
            let level = min(max(b.sense, 0), 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if let number {
                        Text(number).font(.system(size: [20, 17, 15][level], weight: .bold, design: .rounded))
                            .foregroundStyle(NoteTreeView.tint(number))
                            .monospacedDigit()
                    }
                    lines(b, size: [26, 22, 19][level], weight: .semibold)
                }
                if level < 2 { Rectangle().fill(level == 0 ? T.fnEdge : T.fnEdge.opacity(0.5)).frame(height: 1) }
            }
            .padding(.top, [12, 6, 2][level])
        case .callout:
            VStack(alignment: .leading, spacing: 6) {
                lines(b, size: 19)
                translation(b)
            }
            .padding(.vertical, 10).padding(.leading, 14).padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(T.olive.opacity(0.35)))
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(T.oliveEdge).frame(width: 4).padding(.vertical, 6)
            }
        case .meaning:
            meaning(b)
        case .example:
            let spot = "\(b.id.uuidString)|0"
            VStack(alignment: .leading, spacing: 4) {
                example(NoteExample(text: b.text, codes: b.codes, trans: b.trans, audio: b.audio), key: b.key)
                    .noteMark(on: spots.contains(spot), color: colours[spot] ?? 0, marking: marking, flash: flash == "mark-" + spot) {
                        Notes.shared.pen(note.id, block: b.id, line: 0, text: b.text, color: markColor)
                    }
                    .notePick(on: picked.wrappedValue.contains(spot), picking: picking) { pick(spot) }
                    .noteSave(on: saved.contains(spot), saving: saving) { Notes.shared.toggleSave(note.id, block: b.id, line: 0, text: b.text) }
                    .id("mark-" + spot)
                if !b.word.isEmpty {
                    Button { tap = NoteTap(key: b.key) } label: {
                        Text(tr("例句，來自「\(b.word)」")).ffFont(.caption).foregroundStyle(T.muted)
                    }.tip("例句，來自「{0}」")
                    .buttonStyle(.fangPlain)
                    .padding(.leading, 18)
                }
            }
        case .text:
            VStack(alignment: .leading, spacing: 6) {
                lines(b, size: 19)
                translation(b)
            }
        case .table, .diagram, .sample:
            // a table, a 圖解, a highlighted example sentence: marked (and picked) as one line
            let spot = "\(b.id.uuidString)|0"
            Group {
                switch b.kind {
                case .table: NoteTableView(rows: b.rows)
                case .diagram: if let d = b.diagram { NoteDiagramView(diagram: d) }
                default: NoteSampleView(block: b)
                }
            }
            .noteMark(on: spots.contains(spot), color: colours[spot] ?? 0, marking: marking, flash: flash == "mark-" + spot) {
                Notes.shared.pen(note.id, block: b.id, line: 0, text: b.kind == .sample ? b.text : b.plain, color: markColor)
            }
            .notePick(on: picked.wrappedValue.contains(spot), picking: picking) { pick(spot) }
            .noteSave(on: saved.contains(spot), saving: saving) {
                Notes.shared.toggleSave(note.id, block: b.id, line: 0, text: b.kind == .sample ? b.text : b.plain)
            }
            .id("mark-" + spot)
        }
    }

    private func pick(_ spot: String) {
        if picked.wrappedValue.contains(spot) { picked.wrappedValue.remove(spot) } else { picked.wrappedValue.insert(spot) }
    }

    /// what's written, a line at a time, each with how it's read under it
    private func lines(_ b: NoteBlock, size: CGFloat, weight: Font.Weight = .regular) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(b.text.components(separatedBy: "\n").enumerated()), id: \.offset) { li, s in
                if s.trimmingCharacters(in: .whitespaces).isEmpty {
                    Color.clear.frame(height: size * 0.5)
                } else {
                    let l = NoteInk.line(s, store: store, scope: "\(b.id.uuidString)|\(li)")
                    let spot = "\(b.id.uuidString)|\(li)"
                    let on = spots.contains(spot)
                    VStack(alignment: .leading, spacing: 1) {
                        words(l, size: size, weight: weight)
                        if readings, let r = l.reading {
                            Text(r).latFont(size * 0.72).foregroundStyle(T.readingInk).toneGlow().textSelection(.enabled)
                        }
                    }
                    .noteMark(on: on, color: colours[spot] ?? 0, marking: marking, flash: flash == "mark-" + spot) {
                        Notes.shared.pen(note.id, block: b.id, line: li, text: s, color: markColor)
                    }
                    .notePick(on: picked.wrappedValue.contains(spot), picking: picking) { pick(spot) }
                    .noteSave(on: saved.contains(spot), saving: saving) { Notes.shared.toggleSave(note.id, block: b.id, line: li, text: s) }
                    .id("mark-" + spot)
                }
            }
        }
    }

    @ViewBuilder private func translation(_ b: NoteBlock) -> some View {
        if !b.trans.isEmpty {
            Text(b.trans).ffFont(.subheadline).foregroundStyle(T.muted).textSelection(.enabled)
        }
    }

    /// the words, each swelling under the pointer or a finger (their glow is SwellWords' own, as in the dictionary's
    /// sentences); one with several readings is marked and gives its choices, another opens its dictionary entry
    private func words(_ l: NoteLine, size: CGFloat, weight: Font.Weight = .regular) -> some View {
        SwellWords(pieces: l.pieces.indices.map { i -> (text: AttributedString, tap: Bool, newLine: Bool, mark: Int) in
            let c = l.choices[i]
            return (l.pieces[i], l.keys[i] != nil || c != nil, false, c == nil ? 0 : (c!.unsure ? 4 : 3))
        }, lineSpacing: -4, vPad: 5) { i in
            if let c = l.choices[i] { tap = NoteTap(choice: c) }
            else if let k = l.keys[i] { tap = NoteTap(key: k) }
        }
        .scaledFont(size, weight: weight)
    }

    /// a meaning as the dictionary shows it: the word (opens its entry) and its reading, the meaning, its sentences
    private func meaning(_ b: NoteBlock) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button { tap = NoteTap(key: b.key) } label: {
                    Text(headWord(b)).scaledFont(26, weight: .semibold).toneGlow()
                }.tip("#詞條")
                .buttonStyle(.fangPlain)
                if let r = headReading(b) { Text(r).latFont(16).foregroundStyle(T.readingInk).toneGlow() }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if b.sense > 0 { Text("\(b.sense).").ffFont(.subheadline, .bold).foregroundStyle(T.muted) }
                if !b.pos.isEmpty { Chip(text: b.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                Text(b.text).ffFont(.body).foregroundStyle(T.glyph).textSelection(.enabled)
                Spacer(minLength: 4)
                if b.sense > 0, !b.key.isEmpty { SenseSaveButton(item: SavedSense(key: b.key, sense: b.sense - 1), store: store) }
            }
            ForEach(b.examples) { e in example(e, key: b.key).padding(.leading, 18) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
    }

    private func headWord(_ b: NoteBlock) -> AttributedString {
        if store.isZh, let z = store.zh, let e = z.entry(b.key) { return z.hanText(e.h, e.syl(store.zhPlace), base: T.glyph) }
        if !store.isZh, let d = store.dict, b.key.contains("\t") {
            let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
            if ToneColors.system != 0 { return d.wordHanToneText(b.key, place, system: ToneColors.system, base: T.glyph) }
        }
        var a = AttributedString(b.word.isEmpty ? Dict.hanOf(b.key) : b.word); a.swiftUI.foregroundColor = T.glyph
        return a
    }

    private func headReading(_ b: NoteBlock) -> AttributedString? {
        if store.isZh, let z = store.zh, let e = z.entry(b.key) { return z.reading(of: e, store.zhPlace, store.zhRom) }
        if !store.isZh, let d = store.dict, b.key.contains("\t") {
            let rom = UserDefaults.standard.integer(forKey: "rom")
            let place = UserDefaults.standard.object(forKey: "place") as? Int ?? -1
            return d.wordText(b.key, rom, place)
        }
        return nil
    }

    /// a sentence as the dictionary shows it
    @ViewBuilder private func example(_ e: NoteExample, key: String) -> some View {
        if store.isZh, let z = store.zh {
            ZhExampleBlock(dict: z, ex: ZhEx(h: e.text, src: e.trans, code: e.codes))
        } else if let d = store.dict {
            ExampleBlock(dict: d, ex: [e.text, e.codes, e.trans, e.audio], own: key.isEmpty ? nil : key, onWord: { tap = NoteTap(key: $0) })
        } else {
            Text(e.text).scaledFont(18).foregroundStyle(T.linkInk)
        }
    }
}

struct NoteTap: Identifiable {
    let id = UUID()
    var choice: NoteChoice? = nil
    var key: String? = nil
}

/// 台語: a word's readings to pick from (as in 轉換), and its dictionary entry
struct NoteChoiceSheet: View {
    let dict: Dict
    let choice: NoteChoice
    let onPick: () -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var sel: Int?

    var body: some View {
        let now = sel ?? choice.sel
        NavigationStack {
            List {
                Section {
                    ForEach(Array(choice.opts.enumerated()), id: \.offset) { i, o in
                        Button {
                            NoteInk.choose(choice, i, store: store)
                            withAnimation(.snappy) { sel = i }
                            onPick()
                        } label: { option(o, on: i == now) }.tip("#選讀音")
                        .buttonStyle(.fangPlain)
                    }
                } header: {
                    Text(tr("選讀音／漢字"))
                } footer: {
                    Text(tr("僅套用於此處"))
                }
                if choice.opts.indices.contains(now), let k = dict.keyOf(choice.opts[now]) {
                    Section {
                        NavigationLink { DictEntryView(dict: dict, key: k) } label: {
                            Label(tr("看詞典：\(Dict.hanOf(k))"), systemImage: "book")
                        }.tip("看詞典：{0}")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(choice.opts.indices.contains(now) ? (choice.opts[now].han ?? "") : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tr("完成")) { dismiss() }.barTip("完成") } }
            .dictDestinations(dict)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func option(_ o: Opt, on: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? T.greenInk : T.muted)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(o.han ?? "—").scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                    if let cs = o.codes {
                        let c = cs.joined(separator: " ")
                        Text(dict.codes(c, rom, place)).latFont(17).foregroundStyle(T.readingInk)
                        Text(dict.codes(c, 3, place)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
                    }
                    if let l = o.label { Chip(text: l) }
                }
                if let k = dict.keyOf(o), let g = gloss(k) {
                    Text(g).ffFont(.footnote).foregroundStyle(T.glyph.opacity(0.75)).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func gloss(_ k: String) -> String? {
        if let g = dict.gl[k], !g.isEmpty { return g.prefix(5).map { $0.t }.joined(separator: "、") }
        return dict.defText(k).map {
            $0.replacingOccurrences(of: #"\d+\.\s*"#, with: "", options: .regularExpression).replacingOccurrences(of: "\n", with: "／")
        }
    }
}

// MARK: - writing a note

/// which paragraph is being written, what's chosen in it, and which one should take the keyboard next
@MainActor
final class NoteEditState: ObservableObject {
    var focus: UUID?
    var selText = ""
    /// the line the cursor is on (螢光筆 while writing), and what's chosen (where, how long)
    var selLine = 0
    var selRange = NSRange(location: 0, length: 0)
    @Published var want: UUID?
}

struct NoteEditor: View {
    @Binding var draft: Note
    @EnvironmentObject var store: Store
    @ObservedObject private var notes = Notes.shared
    @StateObject private var ed = NoteEditState()
    @State private var picking: NotePick?
    @State private var askTheme = false
    @State private var newTheme = ""
    @State private var busy = false
    @State private var error: String?
    /// 排順序: picking lines and parts in order (their ids)
    @State private var ordering = false
    @State private var order: [String] = []
    /// (例句 of your own: the one whose sentence is being written)
    @FocusState private var quote: UUID?

    var body: some View {
        List {
            if ordering {
                Section {
                    NoteOrderPicker(note: draft, order: $order)
                } header: {
                    Text(tr("先選目的地，再依序選要移動的部分")).textCase(nil)
                }
            } else {
                Section {
                    TextField(tr("標題（必填）"), text: $draft.title)
                        .scaledFont(26, weight: .semibold)
                    themeMenu
                }
                Section {
                    ForEach($draft.blocks) { $b in row($b) }
                        .onDelete { draft.blocks.remove(atOffsets: $0) }
                        .onMove { draft.blocks.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    if let error { Text(error).foregroundStyle(T.unknownInk) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .safeAreaInset(edge: .bottom) { if ordering { orderBar } else { bar } }
        // (what's added next goes under the 例句 being written)
        .onChange(of: quote) { _, q in if let q { ed.focus = q; ed.selText = "" } }
        .sheet(item: $picking) { p in
            NoteMeaningPicker(pick: p) { bs in insert(bs, after: p.after) }.environmentObject(store)
        }
        .alert(tr("新主題"), isPresented: $askTheme) {
            TextField(tr("主題"), text: $newTheme)
            Button(tr("好")) {
                let t = newTheme.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { draft.theme = t }
            }
            Button(tr("取消"), role: .cancel) {}
        }
    }

    private var themeMenu: some View {
        Menu {
            Button(tr("沒有主題")) { draft.theme = "" }
            ForEach(notes.themes(draft.lang), id: \.self) { t in Button(t) { draft.theme = t } }
            Divider()
            Button { newTheme = ""; askTheme = true } label: { Label(tr("新主題…"), systemImage: "folder.badge.plus") }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                Text(draft.theme.isEmpty ? tr("主題：沒有") : draft.theme)
                Image(systemName: "chevron.up.chevron.down").ffFont(.caption2)
            }
            .ffFont(.subheadline)
            .foregroundStyle(T.muted)
        }.tip("主題：沒有")
    }

    @ViewBuilder private func row(_ b: Binding<NoteBlock>) -> some View {
        let v = b.wrappedValue
        switch v.kind {
        case .text, .heading, .callout:
            VStack(alignment: .leading, spacing: 4) {
                if v.kind == .heading {
                    partMenu(b)
                } else if v.kind != .text {
                    Text(tr("重點")).ffFont(.caption2, .bold).foregroundStyle(T.muted)
                }
                NoteTextView(text: b.text, id: v.id, size: v.kind == .heading ? 24 : 19, bold: v.kind == .heading, ed: ed,
                             colours: { [store] t in NoteInk.uiColours(t, store: store, scope: v.id.uuidString) },
                             highlights: highlights(v.id))
                    .overlay(alignment: .topLeading) {
                        if v.text.isEmpty {
                            Text(v.kind == .heading ? tr("小標題") : tr("輸入內容…"))
                                .scaledFont(v.kind == .heading ? 24 : 19).foregroundStyle(T.muted.opacity(0.7))
                                .padding(.top, 6).allowsHitTesting(false)
                        }
                    }
                if !v.trans.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text(v.trans).ffFont(.subheadline).foregroundStyle(T.muted)
                        Spacer()
                        Button { b.wrappedValue.trans = "" } label: { Image(systemName: "xmark.circle.fill") }.tip("#清除文字")
                            .buttonStyle(.borderless).foregroundStyle(T.muted)
                    }
                }
            }
            .listRowBackground(v.kind == .callout ? T.olive.opacity(0.35) : nil)
        case .meaning:
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "text.book.closed").foregroundStyle(T.muted)
                    Text(v.word).scaledFont(20, weight: .semibold).foregroundStyle(T.glyph)
                    Text((v.sense > 0 ? "\(v.sense). " : "") + v.text).ffFont(.subheadline).foregroundStyle(T.glyph).lineLimit(2)
                }
                if !v.examples.isEmpty {
                    Text(tr("例句 \(v.examples.count)")).ffFont(.caption).foregroundStyle(T.muted).padding(.leading, 28)
                }
            }
            .padding(.vertical, 2)
        case .table:
            NoteTableEditor(rows: b.rows)
        case .diagram:
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("圖解")).ffFont(.caption2, .bold).foregroundStyle(T.muted)
                if let d = v.diagram { NoteDiagramView(diagram: d, size: 13) }
            }
            .padding(.vertical, 4)
        case .sample:
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("例句")).ffFont(.caption2, .bold).foregroundStyle(T.muted)
                TextField(tr("例句（**重點**）"), text: b.text, axis: .vertical).scaledFont(17)
                TextField(tr("翻譯"), text: b.trans, axis: .vertical).ffFont(.subheadline).foregroundStyle(T.muted)
                TextField(tr("說明"), text: b.word, axis: .vertical).ffFont(.caption).foregroundStyle(T.muted)
            }
            .padding(.vertical, 2)
        case .example:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "quote.opening").foregroundStyle(T.muted)
                if v.key.isEmpty && v.codes.isEmpty && v.audio.isEmpty {
                    // (your own, or an imported one: written here; the dictionary's stay as they are)
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(tr("例句"), text: b.text, axis: .vertical).scaledFont(18).foregroundStyle(T.linkInk)
                            .focused($quote, equals: v.id)
                        TextField(tr("翻譯"), text: b.trans, axis: .vertical).ffFont(.caption).foregroundStyle(T.muted)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.text).scaledFont(18).foregroundStyle(T.linkInk).lineLimit(2)
                        if !v.trans.isEmpty { Text(v.trans).ffFont(.caption).foregroundStyle(T.muted).lineLimit(1) }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    /// a heading's place in the 內容圖: not in it, or a part of the first, second or third level (its number, in its
    /// branch's colour)
    private func partMenu(_ b: Binding<NoteBlock>) -> some View {
        let v = b.wrappedValue
        let nums = NoteTreeView.numbers(draft.partsTree)
        let number = v.key.isEmpty ? nil : nums[v.key]
        let levels = [tr("第一層"), tr("第二層"), tr("第三層")]
        return Menu {
            Button { b.wrappedValue.key = ""; b.wrappedValue.sense = 0 } label: {
                if v.key.isEmpty { Label(tr("一般標題"), systemImage: "checkmark") } else { Text(tr("一般標題")) }
            }
            ForEach(0..<3, id: \.self) { l in
                Button {
                    if b.wrappedValue.key.isEmpty { b.wrappedValue.key = Note.newPartKey() }
                    b.wrappedValue.sense = l
                } label: {
                    if !v.key.isEmpty && v.sense == l { Label(tr("內容圖・") + levels[l], systemImage: "checkmark") }
                    else { Text(tr("內容圖・") + levels[l]) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let number {
                    Text(number).font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(NoteTreeView.tint(number))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(NoteTreeView.tint(number).opacity(0.15)))
                    Text(tr("內容圖・") + levels[min(max(v.sense, 0), 2)])
                } else {
                    Text(tr("標題"))
                }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9))
            }
            .ffFont(.caption2, .bold).foregroundStyle(T.muted)
        }.tip("內容圖・")
        .padding(.leading, CGFloat(v.key.isEmpty ? 0 : min(max(v.sense, 0), 2)) * 14)
    }

    /// a new heading where the note's headings make a 內容圖: a part too, a level under the part before it (the first
    /// level when there's none)
    private func asPart(_ h: inout NoteBlock, at i: Int) {
        guard draft.usesParts else { return }
        h.key = Note.newPartKey()
        let prev = draft.blocks[..<min(i, draft.blocks.count)].last { $0.kind == .heading && !$0.key.isEmpty }
        h.sense = prev.map { min($0.sense + 1, 2) } ?? 0
    }

    /// the lines of a block marked with the 螢光筆, in their colours
    private func highlights(_ id: UUID) -> [Int: UIColor] {
        var out: [Int: UIColor] = [:]
        for p in draft.placedMarks where p.mark.block == id { out[p.line] = UIColor(NoteMarkStyle.fill(p.mark.color ?? 0)) }
        return out
    }

    /// 螢光筆 while writing: the line the cursor is on, in a colour (again: taken off)
    private func markLine(_ color: Int) {
        guard let i = current, draft.blocks[i].isWriting else { return }
        let b = draft.blocks[i]
        let ls = Note.lines(b)
        let li = ed.focus == b.id ? min(max(ed.selLine, 0), max(ls.count - 1, 0)) : 0
        guard ls.indices.contains(li), !ls[li].trimmingCharacters(in: .whitespaces).isEmpty else { return }
        draft.toggleMark(block: b.id, line: li, text: ls[li], color: color)
    }

    /// the tools, over the keyboard: what's used over and over right there (標題, the highlighter's colours, a new
    /// paragraph); the rest in one menu (+), and 翻譯
    private var bar: some View {
        HStack(spacing: 10) {
            tool(tr("標題"), "textformat.size") { makeHeading() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            // the highlighter: a tap on a colour marks the line the cursor is on (the same again: taken off)
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(NoteMarkStyle.colours.indices, id: \.self) { c in
                    Button { markLine(c) } label: {
                        Circle().fill(NoteMarkStyle.base(c)).frame(width: 22, height: 22)
                            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                            .frame(width: 28, height: 34)
                            .contentShape(Rectangle())
                    }.tip("螢光筆")
                    .buttonStyle(.fangPlain)
                    .accessibilityLabel(tr("螢光筆") + trs(NoteMarkStyle.names[c]))
                }
            }
            .padding(.horizontal, 4)
            }
            .background(Capsule().fill(T.fn.opacity(0.6)))
            .clipShape(Capsule())
            Button { addBlock(.text) } label: { Image(systemName: "text.append").frame(width: 34, height: 34) }.tip("新的一段")
                .accessibilityLabel(tr("新的一段"))
                .softButton()
            Menu {
                Button { openPicker() } label: { Label(tr("加意思"), systemImage: "text.book.closed") }
                    .keyboardShortcut("m", modifiers: .command)
                Button { addQuote() } label: { Label(tr("例句"), systemImage: "quote.opening") }
                Button { toggleKind(.callout) } label: { Label(tr("重點框"), systemImage: "exclamationmark.bubble") }
                Button {
                    var t = NoteBlock(kind: .table)
                    t.rows = [["", ""], ["", ""], ["", ""]]
                    let at = current.map { $0 + 1 } ?? draft.blocks.count
                    draft.blocks.insert(t, at: min(at, draft.blocks.count))
                } label: { Label(tr("表格"), systemImage: "tablecells") }
                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    order = []
                    withAnimation(.snappy) { ordering = true }
                } label: { Label(tr("排順序"), systemImage: "list.number") }
                Divider()
                Button { translate() } label: { Label(busy ? tr("翻譯中…") : tr("翻譯"), systemImage: "character.bubble") }
                    .disabled(busy)
            } label: {
                Image(systemName: busy ? "ellipsis" : "plus").frame(width: 34, height: 34)
            }.tip("更多")
            .accessibilityLabel(tr("更多"))
            .softButton()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    /// 排順序: how many picked, then move them under 1
    private var orderBar: some View {
        FitRow(spacing: 10) {
            Button(tr("取消")) { withAnimation(.snappy) { ordering = false; order = [] } }.tip("取消")
                .softButton()
            Spacer(minLength: 0)
            Text(order.isEmpty ? tr("點 1") : order.count == 1 ? tr("選擇要移動的部分") : tr("移動 \(order.count - 1) 個到 1"))
                .ffFont(.subheadline).foregroundStyle(T.muted)
            Spacer(minLength: 0)
            Button {
                withAnimation(.snappy) {
                    NoteOrder.apply(&draft, order: order)
                    ordering = false; order = []
                }
            } label: { Label(tr("搬過去"), systemImage: "arrow.turn.down.right").ffFont(.subheadline, .semibold) }.tip("搬過去")
                .softButton()
                .disabled(order.count < 2)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private func tool(_ t: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Label(t, systemImage: icon).ffFont(.subheadline, .semibold) }.tip(t)
            .softButton()
    }

    /// the paragraph being written (or the last one)
    private var current: Int? {
        if let f = ed.focus, let i = draft.blocks.firstIndex(where: { $0.id == f }) { return i }
        return draft.blocks.lastIndex { $0.isWriting }
    }

    private func addBlock(_ k: NoteBlock.Kind) {
        let b = NoteBlock(kind: k)
        let at = current.map { $0 + 1 } ?? draft.blocks.count
        draft.blocks.insert(b, at: min(at, draft.blocks.count))
        ed.focus = b.id
        ed.want = b.id
    }

    /// 例句: a sentence of your own and its translation, under what's being written; the keyboard goes to it
    private func addQuote() {
        let b = NoteBlock(kind: .example)
        let at = current.map { $0 + 1 } ?? draft.blocks.count
        draft.blocks.insert(b, at: min(at, draft.blocks.count))
        // (once its row is there)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { quote = b.id }
    }

    /// 標題: what's chosen made a heading where it is: what was before it stays above, what came after it goes on
    /// under it as it was. Nothing chosen: the line the cursor is on (a paragraph of one line: all of it, as before)
    private func makeHeading() {
        guard let i = current, draft.blocks[i].isWriting, draft.blocks[i].kind != .heading else { toggleKind(.heading); return }
        let b = draft.blocks[i]
        let ns = b.text as NSString
        var r = ed.focus == b.id ? ed.selRange : NSRange(location: 0, length: 0)
        if r.length == 0 {
            // (nothing chosen: the cursor's line)
            guard ed.focus == b.id, b.text.contains("\n"), r.location <= ns.length else { toggleKind(.heading); return }
            r = ns.lineRange(for: NSRange(location: r.location, length: 0))
        }
        guard NSMaxRange(r) <= ns.length else { toggleKind(.heading); return }
        let before = ns.substring(to: r.location)
        let title = ns.substring(with: r).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        let after = ns.substring(from: NSMaxRange(r))
        guard !title.isEmpty else { return }
        // (the line breaks at the cut taken off; the rest as it was)
        func trimEnd(_ s: String) -> String { var t = s; while t.hasSuffix("\n") || t.hasSuffix(" ") { t.removeLast() }; return t }
        func trimStart(_ s: String) -> String { var t = Substring(s); while t.hasPrefix("\n") || t.hasPrefix(" ") { t.removeFirst() }; return String(t) }
        var out: [NoteBlock] = []
        let top = trimEnd(before)
        if !top.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { var t = b; t.text = top; t.trans = ""; out.append(t) }
        var h = NoteBlock(kind: .heading, text: title)
        // (in a note whose headings make a 內容圖: a part too, a level under the part it's in)
        asPart(&h, at: i)
        out.append(h)
        let rest = trimStart(after)
        if !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var t = NoteBlock(kind: b.kind, text: rest)
            if out.count == 1 { t.trans = b.trans }
            out.append(t)
        }
        // (the 螢光筆's marks and 重點 on its lines go with them)
        func carry(_ list: inout [NoteMark]) {
            let moved = list.filter { $0.block == b.id }
            list.removeAll { $0.block == b.id }
            for m in moved {
                for nb in out where nb.kind != .heading {
                    if let li = Note.lines(nb).firstIndex(of: m.text) {
                        var x = m; x.block = nb.id; x.line = li; list.append(x); break
                    }
                }
            }
        }
        carry(&draft.marks)
        carry(&draft.saves)
        draft.blocks.replaceSubrange(i...i, with: out)
        if let last = out.last, last.kind != .heading { ed.focus = last.id }
    }

    private func toggleKind(_ k: NoteBlock.Kind) {
        guard let i = current, draft.blocks[i].isWriting else { addBlock(k); return }
        let to: NoteBlock.Kind = draft.blocks[i].kind == k ? .text : k
        draft.blocks[i].kind = to
        // (a heading made: a part of the 內容圖 when the note has one; one made a paragraph again: not a part any more)
        if to == .heading, draft.blocks[i].key.isEmpty { var h = draft.blocks[i]; asPart(&h, at: i); draft.blocks[i] = h }
        if to != .heading { draft.blocks[i].key = ""; draft.blocks[i].sense = 0 }
    }

    private func openPicker() {
        let i = current
        let b = i.map { draft.blocks[$0] }
        let sel = b != nil && ed.focus == b?.id ? ed.selText.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        // the paragraph's dictionary words, to pick from without choosing one in the text
        var cands: [NoteCand] = [], seen = Set<String>()
        if let b, b.isWriting {
            for (li, s) in b.text.components(separatedBy: "\n").enumerated() where !s.isEmpty {
                let l = NoteInk.line(s, store: store, scope: "\(b.id.uuidString)|\(li)")
                for j in l.pieces.indices {
                    guard let k = l.keys[j], seen.insert(k).inserted else { continue }
                    let t = String(l.pieces[j].characters).trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { cands.append(NoteCand(text: t, key: k)) }
                }
            }
        }
        picking = NotePick(after: b?.id, word: sel, candidates: cands)
    }

    /// the meanings and sentences picked, after the paragraph they're for (and a new paragraph after them when they
    /// end the note, to go on writing)
    private func insert(_ bs: [NoteBlock], after: UUID?) {
        guard !bs.isEmpty else { return }
        let at = after.flatMap { a in draft.blocks.firstIndex { $0.id == a } }.map { $0 + 1 } ?? draft.blocks.count
        draft.blocks.insert(contentsOf: bs, at: at)
        if at + bs.count >= draft.blocks.count {
            let p = NoteBlock(kind: .text)
            draft.blocks.append(p)
            ed.focus = p.id
            ed.want = p.id
        }
    }

    private func translate() {
        guard let i = current, draft.blocks[i].isWriting else { return }
        let b = draft.blocks[i]
        let text = b.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        busy = true; error = nil
        let lang = draft.lang
        Task {
            do {
                let prompt = """
                Translate this note written by a learner of \(GrammarFind.langName(lang)) into \(GrammarFind.answerLang). Parts already in that language stay as they are. Translate naturally and faithfully; keep line breaks. Answer JSON only: {"text":"…"}
                Text: \(text)
                """
                let j = try await Gemini.ask(prompt, fast: true)
                let t = (j["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if let k = draft.blocks.firstIndex(where: { $0.id == b.id }) { draft.blocks[k].trans = t }
            } catch { self.error = Gemini.message(error) }
            busy = false
        }
    }
}

// MARK: - the text box (UIKit: what's chosen in it is needed, and the words dip when they're written)

struct NoteTextView: UIViewRepresentable {
    @Binding var text: String
    let id: UUID
    var size: CGFloat
    var bold = false
    @ObservedObject var ed: NoteEditState
    let colours: @MainActor (String) -> [(NSRange, UIColor)]
    /// the lines marked with the 螢光筆, and their colours
    var highlights: [Int: UIColor] = [:]

    private var font: UIFont {
        UIFont.systemFont(ofSize: UIFontMetrics.default.scaledValue(for: size), weight: bold ? .semibold : .regular)
    }

    func makeCoordinator() -> Coord { Coord(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        v.textContainer.lineFragmentPadding = 0
        v.font = font
        v.textColor = UIColor(T.glyph)
        v.text = text
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.view = v
        context.coordinator.recolour(now: true)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if v.font?.pointSize != font.pointSize || v.font?.fontDescriptor.symbolicTraits != font.fontDescriptor.symbolicTraits {
            v.font = font
            c.recolour(now: true)
        }
        if v.text != text, v.markedTextRange == nil {
            v.text = text
            c.recolour(now: true)
        }
        if c.shownHighlights != Coord.sign(highlights) { c.recolour(now: true) }
        if ed.want == id {
            Task { @MainActor in
                ed.want = nil
                v.becomeFirstResponder()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        guard w.isFinite, w > 0 else { return nil }
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: max(s.height, font.lineHeight + 12))
    }

    @MainActor
    final class Coord: NSObject, UITextViewDelegate {
        var parent: NoteTextView
        weak var view: UITextView?
        private var work: Task<Void, Never>?
        /// where the text being put together by the keyboard (注音, 拼音, kana) starts
        private var markStart: Int?
        /// a letter just typed (it dips as it comes)
        private var pendingDip: NSRange?
        private var dipping = 0
        /// (the 螢光筆's lines as last drawn: which, in what colour)
        var shownHighlights = ""
        static func sign(_ h: [Int: UIColor]) -> String {
            h.keys.sorted().map { k in "\(k):" + (h[k]?.cgColor.components ?? []).map { String(format: "%.2f", $0) }.joined(separator: ",") }.joined(separator: ";")
        }

        init(_ p: NoteTextView) { parent = p }

        private var plain: [NSAttributedString.Key: Any] { [.font: parent.font, .foregroundColor: UIColor(T.glyph)] }

        func textViewDidBeginEditing(_ t: UITextView) { parent.ed.focus = parent.id }

        func textViewDidChangeSelection(_ t: UITextView) {
            guard parent.ed.focus == parent.id || t.isFirstResponder else { return }
            parent.ed.focus = parent.id
            let r = t.selectedRange
            let ns = (t.text ?? "") as NSString
            parent.ed.selText = r.length > 0 && NSMaxRange(r) <= ns.length ? ns.substring(with: r) : ""
            parent.ed.selRange = r
            parent.ed.selLine = r.location <= ns.length ? ns.substring(to: r.location).components(separatedBy: "\n").count - 1 : 0
        }

        func textView(_ t: UITextView, shouldChangeTextIn r: NSRange, replacementText s: String) -> Bool {
            // a letter typed (not one the keyboard is still putting together, not a space, not text pasted): it dips
            if t.markedTextRange == nil, r.length == 0, s.count == 1,
               let c = s.first, !c.isWhitespace, !c.isNewline {
                pendingDip = NSRange(location: r.location, length: (s as NSString).length)
            }
            return true
        }

        func textViewDidChange(_ t: UITextView) {
            parent.text = t.text ?? ""
            if dipping > 0 { t.typingAttributes = plain }
            if let m = t.markedTextRange {
                if markStart == nil { markStart = t.offset(from: t.beginningOfDocument, to: m.start) }
            } else if let s = markStart {
                // the keyboard's characters chosen and put in (Enter, or a candidate picked): they're written
                markStart = nil
                let end = t.selectedRange.location
                if end > s { ripple(NSRange(location: s, length: end - s)) }
            }
            if let p = pendingDip { pendingDip = nil; Task { @MainActor in self.dip(p, depth: 0.15) } }
            recolour()
        }

        /// the characters the keyboard put in: each dips in turn, a moment after the one before (a wave along them,
        /// not the whole piece at once)
        private func ripple(_ r: NSRange) {
            let ns = (view?.text ?? "") as NSString
            guard NSMaxRange(r) <= ns.length else { return }
            var parts: [NSRange] = []
            var i = r.location
            while i < NSMaxRange(r), parts.count < 40 {
                let c = ns.rangeOfComposedCharacterSequence(at: i)
                if !ns.substring(with: c).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(c) }
                i = NSMaxRange(c)
            }
            // (a long piece: the wave quicker, so it's over in about half a second)
            let step = min(0.06, 0.55 / Double(max(1, parts.count)))
            for (n, c) in parts.enumerated() {
                Task { @MainActor [weak self] in
                    if n > 0 { try? await Task.sleep(nanoseconds: UInt64(Double(n) * step * 1_000_000_000)) }
                    self?.dip(c, depth: 0.2)
                }
            }
        }

        // MARK: the tone colours, while writing

        func recolour(now: Bool = false) {
            work?.cancel()
            work = Task { @MainActor [weak self] in
                if !now { try? await Task.sleep(nanoseconds: 300_000_000) }
                guard !Task.isCancelled else { return }
                self?.applyColours()
            }
        }

        private func applyColours() {
            guard let t = view else { return }
            if t.markedTextRange != nil || dipping > 0 { recolour(); return }
            let text = t.text ?? ""
            let all = NSRange(location: 0, length: (text as NSString).length)
            let cs = parent.colours(text)
            let st = t.textStorage
            st.beginEditing()
            st.addAttribute(.foregroundColor, value: UIColor(T.glyph), range: all)
            st.addAttribute(.font, value: parent.font, range: all)
            for (r, c) in cs where NSMaxRange(r) <= all.length { st.addAttribute(.foregroundColor, value: c, range: r) }
            // the lines marked with the 螢光筆
            st.removeAttribute(.backgroundColor, range: all)
            let hs = parent.highlights
            if !hs.isEmpty {
                var loc = 0
                for (li, l) in text.components(separatedBy: "\n").enumerated() {
                    let n = (l as NSString).length
                    if let c = hs[li], n > 0, loc + n <= all.length { st.addAttribute(.backgroundColor, value: c, range: NSRange(location: loc, length: n)) }
                    loc += n + 1
                }
            }
            shownHighlights = Coord.sign(hs)
            st.endEditing()
            t.typingAttributes = plain
        }

        // MARK: what's written dips, and comes up again (a letter as it's typed; the keyboard's characters one by one)

        private func dip(_ r: NSRange, depth: CGFloat) {
            guard !UIAccessibility.isReduceMotionEnabled, let t = view, r.length > 0,
                  NSMaxRange(r) <= ((t.text ?? "") as NSString).length,
                  let a = t.position(from: t.beginningOfDocument, offset: r.location),
                  let b = t.position(from: a, offset: r.length),
                  let tr = t.textRange(from: a, to: b) else { return }
            t.layoutIfNeeded()
            let rects = t.selectionRects(for: tr).map(\.rect).filter { $0.width > 0.5 && $0.height > 0.5 && $0.origin.x.isFinite }
            var snaps: [UIView] = []
            // the text cursor kept out of the copies (it stands right after the letter just typed, and would otherwise
            // dip along with it and leave a line behind for a moment)
            let tint = t.tintColor
            let cursors = t.interactions.compactMap { ($0 as? UITextSelectionDisplayInteraction)?.cursorView }
                .filter { !$0.isHidden }
            t.tintColor = .clear
            for c in cursors { c.isHidden = true }
            defer {
                for c in cursors { c.isHidden = false }
                t.tintColor = tint
            }
            for rc in rects {
                let box = rc.insetBy(dx: -1, dy: -2)
                // (drawn first: a letter just typed may not be on the screen yet)
                if let s = t.resizableSnapshotView(from: box, afterScreenUpdates: true, withCapInsets: .zero) {
                    s.frame = box
                    snaps.append(s)
                }
            }
            guard !snaps.isEmpty else { return }
            // the copies move; the text under them is hidden meanwhile
            let saved = t.textStorage.attributedSubstring(from: r)
            dipping += 1
            t.textStorage.addAttribute(.foregroundColor, value: UIColor.clear, range: r)
            t.typingAttributes = plain
            for s in snaps { t.addSubview(s) }
            let d = (t.font?.pointSize ?? 18) * depth
            UIView.animate(withDuration: 0.1, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                for s in snaps { s.transform = CGAffineTransform(translationX: 0, y: d).scaledBy(x: 0.95, y: 0.95) }
            } completion: { _ in
                MainActor.assumeIsolated {
                    UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.45, initialSpringVelocity: 0.6,
                                   options: [.allowUserInteraction]) {
                        for s in snaps { s.transform = .identity }
                    } completion: { _ in
                        MainActor.assumeIsolated {
                            for s in snaps { s.removeFromSuperview() }
                            self.restore(saved, r)
                        }
                    }
                }
            }
        }

        private func restore(_ saved: NSAttributedString, _ r: NSRange) {
            dipping -= 1
            guard let t = view else { return }
            let ns = (t.text ?? "") as NSString
            if NSMaxRange(r) <= ns.length, ns.substring(with: r) == saved.string {
                saved.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: saved.length)) { v, sub, _ in
                    t.textStorage.addAttribute(.foregroundColor, value: (v as? UIColor) ?? UIColor(T.glyph),
                                               range: NSRange(location: r.location + sub.location, length: sub.length))
                }
            }
            if dipping == 0 { recolour(now: true) }
        }
    }
}

// MARK: - 加意思: a meaning (and the dictionary's sentences) for a word

struct NoteCand: Hashable { let text: String; let key: String }

struct NotePick: Identifiable {
    let id = UUID()
    /// the paragraph it's for
    let after: UUID?
    /// what was chosen in the text
    let word: String
    /// the paragraph's dictionary words
    let candidates: [NoteCand]
}

struct NoteMeaningPicker: View {
    let pick: NotePick
    let onAdd: ([NoteBlock]) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    @AppStorage("place") private var place = -1
    @State private var query = ""
    @State private var hits: [Hit] = []
    /// the meanings picked ("key|n") and the sentences ("key|n|i")
    @State private var senses = Set<String>()
    @State private var exs = Set<String>()

    struct Sense { let n: Int; let pos: String; let text: String; let ex: [NoteExample] }
    struct Hit: Identifiable {
        var id: String { key }
        let key: String
        let word: String
        let head: AttributedString
        let reading: AttributedString?
        let senses: [Sense]
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(tr("詞"), text: $query)
                        .scaledFont(20)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .clearButton($query)
                } footer: {
                    Text(tr("選擇意思或例句"))
                }
                if !pick.candidates.isEmpty {
                    Section(tr("這段的詞")) {
                        FlowLayout(spacing: 6) {
                            ForEach(pick.candidates, id: \.self) { c in
                                Button { query = c.text } label: {
                                    Text(c.text).scaledFont(18)
                                        .foregroundStyle(query == c.text ? T.glyph : T.linkInk)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Capsule().fill(query == c.text ? T.btn.opacity(0.7) : T.fn.opacity(0.6)))
                                }.tip("#選這個詞")
                                .buttonStyle(.fangPlain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                ForEach(hits) { h in
                    Section {
                        ForEach(h.senses, id: \.n) { s in senseRows(h, s) }
                        if h.senses.isEmpty { Text(tr("沒有可選的意思")).foregroundStyle(T.muted) }
                    } header: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(h.head).scaledFont(24, weight: .semibold).toneGlow()
                            if let r = h.reading { Text(r).latFont(15).foregroundStyle(T.readingInk) }
                        }
                        .textCase(nil)
                    }
                }
                if hits.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(tr("查無此詞")).foregroundStyle(T.muted).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("加意思"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() }.barTip("取消") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(senses.isEmpty && exs.isEmpty ? tr("加入") : tr("加入（\(senses.count + exs.count)）")) { add() }.barTip("加入")
                        .disabled(senses.isEmpty && exs.isEmpty)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .task(id: query) { find() }
            .onAppear {
                if query.isEmpty { query = pick.word.isEmpty ? (pick.candidates.count == 1 ? pick.candidates[0].text : "") : pick.word }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private func senseRows(_ h: Hit, _ s: Sense) -> some View {
        let sk = "\(h.key)|\(s.n)"
        Button { toggle(&senses, sk) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: senses.contains(sk) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(senses.contains(sk) ? T.greenInk : T.muted)
                Text("\(s.n).").ffFont(.subheadline, .bold).foregroundStyle(T.muted)
                if !s.pos.isEmpty { Chip(text: s.pos, fill: T.fn, edge: T.fnEdge, ink: T.muted) }
                Text(s.text).ffFont(.body).foregroundStyle(T.glyph).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }.tip("#選意思")
        .buttonStyle(.fangPlain)
        ForEach(Array(s.ex.enumerated()), id: \.offset) { i, e in
            let ek = "\(sk)|\(i)"
            Button { toggle(&exs, ek) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: exs.contains(ek) ? "checkmark.square.fill" : "square")
                        .foregroundStyle(exs.contains(ek) ? T.greenInk : T.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.text).scaledFont(17).foregroundStyle(T.linkInk).multilineTextAlignment(.leading)
                        if !e.trans.isEmpty { Text(e.trans).ffFont(.caption).foregroundStyle(T.muted) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 26)
                .contentShape(Rectangle())
            }.tip("#選例句")
            .buttonStyle(.fangPlain)
        }
    }

    private func toggle(_ s: inout Set<String>, _ k: String) {
        if s.contains(k) { s.remove(k) } else { s.insert(k) }
    }

    private func find() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { hits = []; return }
        let pinned = pick.candidates.first { $0.text == q }?.key
        var out: [Hit] = []
        if store.isZh, let z = store.zh {
            var ix = z.byHan[q] ?? []
            if ix.isEmpty { ix = Array(z.search(q, place: store.zhPlace).words.prefix(6)) }
            var es = ix.prefix(8).map { z.entries[$0] }
            if let p = pinned, let e = z.entry(p) { es.removeAll { $0.k == p }; es.insert(e, at: 0) }
            for e in es {
                let ss = e.senses.map { s in
                    Sense(n: s.n, pos: s.pos, text: s.text, ex: s.ex.map { NoteExample(text: $0.h, codes: $0.code, trans: $0.src) })
                }
                out.append(Hit(key: e.k, word: e.h, head: z.hanText(e.h, e.syl(store.zhPlace), base: T.glyph),
                               reading: z.reading(of: e, store.zhPlace, store.zhRom), senses: ss))
            }
        } else if let d = store.dict {
            var keys = (d.hanMap[q] ?? []).map { q + "\t" + $0 }.filter { d.baseKeys.contains($0) || d.isUser($0) }
            if let p = pinned { keys.removeAll { $0 == p }; keys.insert(p, at: 0) }
            for k in keys {
                let ss = d.senses(k).map { s in
                    Sense(n: s.n, pos: s.pos, text: s.text, ex: s.ex.compactMap { x in
                        x.isEmpty ? nil : NoteExample(text: x[0], codes: x.count > 1 ? x[1] : "", trans: x.count > 2 ? x[2] : "", audio: x.count > 3 ? x[3] : "")
                    })
                }
                let sys = ToneColors.system
                var head = AttributedString(Dict.hanOf(k)); head.swiftUI.foregroundColor = T.glyph
                if sys != 0 { head = d.wordHanToneText(k, place, system: sys, base: T.glyph) }
                out.append(Hit(key: k, word: Dict.hanOf(k), head: head, reading: d.wordText(k, rom, place), senses: ss))
            }
        }
        hits = out
    }

    private func add() {
        var bs: [NoteBlock] = []
        for h in hits {
            for s in h.senses {
                let sk = "\(h.key)|\(s.n)"
                let picked = s.ex.indices.filter { exs.contains("\(sk)|\($0)") }.map { s.ex[$0] }
                if senses.contains(sk) {
                    var b = NoteBlock(kind: .meaning, text: s.text)
                    b.key = h.key; b.word = h.word; b.sense = s.n; b.pos = s.pos
                    b.examples = picked
                    bs.append(b)
                } else {
                    for e in picked {
                        var b = NoteBlock(kind: .example, text: e.text)
                        b.key = h.key; b.word = h.word; b.codes = e.codes; b.trans = e.trans; b.audio = e.audio
                        bs.append(b)
                    }
                }
            }
        }
        onAdd(bs)
        dismiss()
    }
}
