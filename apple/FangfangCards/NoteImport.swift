import SwiftUI
import PDFKit
import Compression
import UniformTypeIdentifiers

// MARK: - 筆記 from files: PDFs and PowerPoint slides made into clean notes, with a diagram of what's in them
//
// The files go to Gemini (your own key): a PDF as it is (Gemini reads its pages, pictures and all; a very big one as
// its text), slides (.pptx) as the text of each slide and its speaker notes. Back come the parts of the material as a
// tree, how they link up, and notes for each part; made into a note whose headings are the tree's parts.

/// what's inside a .pptx (a zip of XML files): read without anything extra
enum MiniZip {
    /// the files in a zip whose names pass `want`, by name
    static func files(_ d: Data, where want: (String) -> Bool) -> [String: Data] {
        let b = [UInt8](d)
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { i + 3 < b.count ? u16(i) | u16(i + 2) << 16 : 0 }
        // the end of the central directory: from the end back
        guard b.count > 22 else { return [:] }
        var e = b.count - 22
        while e >= max(0, b.count - 65_557) && u32(e) != 0x06054b50 { e -= 1 }
        guard e >= 0, u32(e) == 0x06054b50 else { return [:] }
        let count = u16(e + 10)
        var p = u32(e + 16)
        var out: [String: Data] = [:]
        for _ in 0..<count {
            guard u32(p) == 0x02014b50 else { break }
            let method = u16(p + 10), csize = u32(p + 20), usize = u32(p + 24)
            let nl = u16(p + 28), xl = u16(p + 30), cl = u16(p + 32), local = u32(p + 42)
            let name = String(decoding: b[min(p + 46, b.count)..<min(p + 46 + nl, b.count)], as: UTF8.self)
            p += 46 + nl + xl + cl
            guard want(name), u32(local) == 0x04034b50 else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + csize <= b.count else { continue }
            let raw = Array(b[start..<(start + csize)])
            if method == 0 { out[name] = Data(raw) }
            else if method == 8, usize > 0 {
                var dst = [UInt8](repeating: 0, count: usize)
                let n = raw.withUnsafeBufferPointer { src in
                    compression_decode_buffer(&dst, usize, src.baseAddress!, csize, nil, COMPRESSION_ZLIB)
                }
                if n > 0 { out[name] = Data(dst.prefix(n)) }
            }
        }
        return out
    }
}

enum SlideText {
    /// a .pptx's words: each slide's text (and its speaker notes), in order
    static func of(_ d: Data) -> String {
        let fs = MiniZip.files(d) { $0.hasPrefix("ppt/slides/slide") || $0.hasPrefix("ppt/notesSlides/notesSlide") }
        func num(_ n: String) -> Int { Int(n.filter(\.isNumber)) ?? 0 }
        let slides = fs.keys.filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }.sorted { num($0) < num($1) }
        var out = ""
        for s in slides {
            let n = num(s)
            let t = text(fs[s] ?? Data())
            let notes = text(fs["ppt/notesSlides/notesSlide\(n).xml"] ?? Data())
            out += "--- Slide \(n) ---\n" + t + "\n"
            if !notes.isEmpty { out += "(Speaker notes) " + notes + "\n" }
        }
        return out
    }
    /// the text in a slide's XML: each <a:t>, paragraphs (</a:p>) on lines of their own
    static func text(_ d: Data) -> String {
        let x = String(decoding: d, as: UTF8.self)
        var lines: [String] = []
        for para in x.components(separatedBy: "</a:p>") {
            var line = ""
            var rest = para[...]
            while let a = rest.range(of: "<a:t>") ?? rest.range(of: "<a:t "), let close = rest[a.upperBound...].range(of: "</a:t>") {
                var inner = rest[a.upperBound..<close.lowerBound]
                if rest[a].hasSuffix(" "), let gt = inner.firstIndex(of: ">") { inner = inner[inner.index(after: gt)...] }
                line += String(inner)
                rest = rest[close.upperBound...]
            }
            line = line.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { lines.append(t) }
        }
        return lines.joined(separator: "\n")
    }
}

/// files to notes, by Gemini
enum NoteMaker {
    static let pptx = UTType(filenameExtension: "pptx") ?? .data
    /// (a request can carry about 20 MB; a PDF bigger than this goes as its text instead)
    static let inlineLimit = 14_000_000

    /// the languages notes can be written in: what's asked of the AI, and the choice's name
    static let languages: [(ask: String, name: String)] = [
        ("the same language as the material", "跟檔案一樣"),
        ("Traditional Chinese (繁體中文, as used in Taiwan)", "繁體中文"),
        ("English", "English"),
        ("Swedish", "Svenska"),
    ]

    struct Made { var title: String; var tree: [NoteTopic]; var links: [NoteLink]; var blocks: [NoteBlock]; var marks: [NoteMark] = [] }

    /// request: what you ask for besides (more examples, a comparison, a part the material leaves out…): worked into
    /// the notes as if the material had it, not put after them
    static func make(_ urls: [URL], language: Int, request: String = "") async throws -> Made {
        var files: [(mime: String, data: Data)] = []
        var texts: [String] = []
        for u in urls {
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            let d = try Data(contentsOf: u)
            let name = u.lastPathComponent
            if u.pathExtension.lowercased() == "pdf" {
                if d.count <= inlineLimit && files.reduce(0, { $0 + $1.data.count }) + d.count <= inlineLimit {
                    files.append(("application/pdf", d))
                } else if let doc = PDFDocument(data: d) {
                    var t = ""
                    for i in 0..<doc.pageCount { t += "--- Page \(i + 1) ---\n" + (doc.page(at: i)?.string ?? "") + "\n" }
                    texts.append("=== \(name) ===\n" + t)
                }
            } else {
                texts.append("=== \(name) (slides) ===\n" + SlideText.of(d))
            }
        }
        guard !files.isEmpty || texts.contains(where: { $0.count > 40 }) else { throw NoteMakerError.nothingToRead }
        let lang = languages[min(max(language, 0), languages.count - 1)].ask
        let ask = request.trimmingCharacters(in: .whitespacesAndNewlines)
        let wish = ask.isEmpty ? "" : """
        The learner also asks for this (in their words): «\(ask)»
        Do what it asks inside the notes themselves, as if the material had it: give it parts of the tree (or put it in
          the parts it belongs to), sections, points, grammar entries and links, written in the same style and depth as
          the rest, so nothing shows it was asked for separately. Never add it as an appendix, an extra section at the
          end, or a remark about the request. What the material doesn't cover, add from your own knowledge, accurately,
          where it fits best. If it asks for a different emphasis, depth or form, follow it throughout.

        """
        let prompt = """
        You are making clean study notes from the course material attached\(texts.isEmpty ? "" : " and/or given as text below").
        Answer with one JSON object:
        {"title": "a short title for the whole material",
         "tree": [{"id": "1", "title": "...", "children": [{"id": "1.1", "title": "...", "children": []}]}],
         "links": [{"from": "1.2", "to": "3", "label": "..."}],
         "sections": [{"id": "1", "paragraphs": ["..."], "points": ["...", {"text": "...", "highlight": "yellow"}],
                       "table": {"rows": [["heading", "heading"], ["...", "..."]]},
                       "diagram": {"nodes": [{"id": "a", "label": "...", "detail": "..."}], "edges": [{"from": "a", "to": "b", "label": "..."}]},
                       "samples": [{"text": "...**...**...", "trans": "...", "why": "..."}],
                       "grammar": [{"form": "...", "use": "...", "examples": [{"text": "...", "trans": "..."}],
                                    "contrast": "...", "mistake": "..."}],
                       "key": "..."}]}
        tree: the material's topics and how they are grouped: 3–8 main parts, at most 3 levels deep, each important topic once.
          Titles short (2–6 words), clear, and alike in style; ids are their numbers ("1", "1.2", "1.2.3").
        links: 0–8 important connections between parts in different branches that the tree doesn't show
          (label: a few words saying how they relate, e.g. "causes", "is used in", "contrasts with").
        sections: one for every part of the tree, in the tree's order (a part, then the parts under it).
          paragraphs: what the part says, explained clearly in 1–3 sentences each (empty for a part that only groups others);
          points: the facts, definitions, steps, formulas (written plainly) and examples worth remembering, each short;
          grammar: when the part is about language (grammar patterns, conjunctions, particles, word order, sentence
            types, collocations, registers), one entry for each pattern or word it covers, and go deep even when the
            material only lists them — the notes must teach the grammar, not just name it:
            form: the pattern written as a structure (e.g. "虽然 A，但是 B", "只有 A 才 B");
            use: what it expresses, when and where it's used (spoken / written / formal), what it combines with,
              its word order and any rules (2–4 sentences);
            examples: 2–3 natural example sentences in the language studied, each with a translation into the notes'
              language (text: the sentence, trans: its translation);
            contrast: how it differs from the similar patterns next to it and when to choose which, with a short
              example of the difference ("" if nothing is like it);
            mistake: a common mistake with it and the right way ("" if none).
            Leave grammar empty for parts that aren't about language.
          key: the one thing to remember from it, in one sentence ("" if none).
          Tools, each only where it really helps understanding (most parts need none; leave them out otherwise):
            table: when the part compares things, lists forms or cases side by side, or is best summed up in a grid
              (first row the column headings, 2–6 columns, short cells);
            diagram: when the part is a process, a cycle, causes and effects, or parts of a whole (3–9 boxes, labels
              1–5 words, arrows with a few words saying how);
            samples: 2–4 example sentences in the language studied that show the point, with the exact part that shows
              it wrapped in **double asterisks** (in addition to grammar examples; not for parts that aren't about language);
            a point may be an object {"text": ..., "highlight": color} to mark it with a highlighter: only the few
              must-know facts of the whole material, at most 1–2 per part; colours by kind: yellow the key facts and
              definitions, green rules and patterns, blue examples and uses, pink exceptions and common mistakes,
              orange dates, numbers and names, red warnings, purple terms to learn, teal links to other parts.
        \(wish)The notes must be complete enough to learn the material from without it, with nothing padded or repeated.
        Don't mention slides, pages or the files themselves.
        Write everything, titles too, in \(lang).
        \(texts.joined(separator: "\n\n"))
        """
        let j = try await Gemini.askAboutFiles(prompt, files: files, think: true)
        return build(j)
    }

    /// the answer made into a note's parts
    static func build(_ j: [String: Any]) -> Made {
        var used = Set<String>()
        func topic(_ o: Any) -> NoteTopic? {
            guard let o = o as? [String: Any] else { return nil }
            var id = (o["id"] as? String) ?? (o["id"].map { "\($0)" } ?? UUID().uuidString)
            // (each part's id once: a second one with the same gets its own)
            if !used.insert(id).inserted { id += "-" + UUID().uuidString.prefix(4); used.insert(id) }
            let t = (o["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return nil }
            return NoteTopic(id: id, title: t, children: (o["children"] as? [Any] ?? []).compactMap(topic))
        }
        let tree = (j["tree"] as? [Any] ?? []).compactMap(topic)
        let ids = Set(tree.flatMap(\.all).map(\.id))
        let links = (j["links"] as? [[String: Any]] ?? []).compactMap { l -> NoteLink? in
            let f = l["from"].map { "\($0)" } ?? "", t = l["to"].map { "\($0)" } ?? ""
            guard ids.contains(f), ids.contains(t), f != t else { return nil }
            return NoteLink(from: f, to: t, label: (l["label"] as? String ?? "").trimmingCharacters(in: .whitespaces))
        }
        var sections: [String: [String: Any]] = [:]
        for s in j["sections"] as? [[String: Any]] ?? [] { if let id = s["id"].map({ "\($0)" }) { sections[id] = s } }
        var blocks: [NoteBlock] = []
        var marks: [NoteMark] = []
        func add(_ t: NoteTopic, depth: Int) {
            var h = NoteBlock(kind: .heading, text: t.title)
            h.key = t.id; h.sense = min(depth, 2)
            blocks.append(h)
            let s = sections[t.id] ?? [:]
            let paras = (s["paragraphs"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !paras.isEmpty { blocks.append(NoteBlock(kind: .text, text: paras.joined(separator: "\n\n"))) }
            // (a point is words, or words the AI marked with a highlighter colour)
            var pts: [(text: String, color: Int?)] = []
            for p in s["points"] as? [Any] ?? [] {
                if let t = p as? String { pts.append((t, nil)) }
                else if let o = p as? [String: Any], let t = o["text"] as? String {
                    let c = (o["highlight"] as? String).flatMap { NoteMarkStyle.english.firstIndex(of: $0.lowercased()) }
                    pts.append((t, c))
                }
            }
            pts = pts.map { ($0.text.trimmingCharacters(in: .whitespacesAndNewlines), $0.color) }.filter { !$0.text.isEmpty }
            if !pts.isEmpty {
                let b = NoteBlock(kind: .text, text: pts.map { "• " + $0.text }.joined(separator: "\n"))
                for (li, p) in pts.enumerated() {
                    if let c = p.color { marks.append(NoteMark(block: b.id, line: li, text: "• " + p.text, color: c == 0 ? nil : c)) }
                }
                blocks.append(b)
            }
            // a table, a 圖解, example sentences with what they show highlighted
            let rows = NoteTable.from(s["table"])
            if !rows.isEmpty { var b = NoteBlock(kind: .table); b.rows = rows; blocks.append(b) }
            if let d = NoteDiagram.from(s["diagram"]) { var b = NoteBlock(kind: .diagram); b.diagram = d; blocks.append(b) }
            for x in s["samples"] as? [[String: Any]] ?? [] {
                let t = (x["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                var b = NoteBlock(kind: .sample, text: t)
                b.trans = (x["trans"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                b.word = (x["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                blocks.append(b)
            }
            // each grammar pattern: its form as a small heading (no part of its own), how it's used, its sentences,
            // how it differs from the ones like it, a common mistake
            for g in s["grammar"] as? [[String: Any]] ?? [] {
                let form = (g["form"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !form.isEmpty else { continue }
                var gh = NoteBlock(kind: .heading, text: form)
                gh.sense = 2
                blocks.append(gh)
                if let u = (g["use"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
                    blocks.append(NoteBlock(kind: .text, text: u))
                }
                for e in g["examples"] as? [[String: Any]] ?? [] {
                    let t = (e["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { continue }
                    var b = NoteBlock(kind: .example, text: t)
                    b.trans = (e["trans"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    blocks.append(b)
                }
                let c = (g["contrast"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let m = (g["mistake"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                var lines: [String] = []
                if !c.isEmpty { lines.append("↔ " + c) }
                if !m.isEmpty { lines.append("✗ " + m) }
                if !lines.isEmpty { blocks.append(NoteBlock(kind: .text, text: lines.joined(separator: "\n\n"))) }
            }
            if let k = (s["key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty {
                blocks.append(NoteBlock(kind: .callout, text: k))
            }
            for c in t.children { add(c, depth: depth + 1) }
        }
        for t in tree { add(t, depth: 0) }
        if blocks.isEmpty { blocks = [NoteBlock(kind: .text)] }
        return Made(title: (j["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), tree: tree, links: links, blocks: blocks, marks: marks)
    }
}

enum NoteMakerError: LocalizedError {
    case nothingToRead
    /// (the AI answered with nothing to put in)
    case empty
    var errorDescription: String? {
        switch self {
        case .nothingToRead: tr("檔案裡讀不到文字。掃描的 PDF 請先用「文字辨識」，Keynote 請先輸出成 PDF。")
        case .empty: tr("AI 沒有做出東西，再試一次。")
        }
    }
}

/// 從檔案做筆記: the files chosen, a title (or the AI's), the language to write in, the theme; then the note made
struct NoteImportSheet: View {
    let urls: [URL]
    let lang: Int
    var theme: String = ""
    let onDone: (UUID) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var notes = Notes.shared
    @State private var title = ""
    @AppStorage("noteImportLanguage") private var language = 0
    @State private var chosenTheme = ""
    @State private var busy = false
    @State private var failed: String?
    @State private var step = 0
    @State private var started: Date?
    /// 額外要求: what you'd like added (worked into the notes, as part of them)
    @State private var request = ""

    private var ready: Bool { !Gemini.key.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(urls, id: \.self) { u in
                        HStack(spacing: 10) {
                            Image(systemName: u.pathExtension.lowercased() == "pdf" ? "doc.richtext" : "rectangle.on.rectangle")
                                .foregroundStyle(T.blueInk).frame(width: 24)
                            Text(u.lastPathComponent).lineLimit(2)
                        }
                    }
                } header: { Text(tr("檔案")) } footer: {
                    Text(tr("Gemini 讀這些檔案，整理成乾淨的筆記，再畫一張各部分怎麼連起來的圖；筆記的標題就是圖上的各部分。"))
                }
                Section(tr("筆記")) {
                    TextField(tr("標題（空著：讓 AI 取）"), text: $title)
                    Picker(tr("用什麼語言寫"), selection: $language) {
                        ForEach(NoteMaker.languages.indices, id: \.self) { i in Text(trs(NoteMaker.languages[i].name)).tag(i) }
                    }
                    let themes = notes.themes(lang)
                    if !themes.isEmpty {
                        Picker(tr("主題"), selection: $chosenTheme) {
                            Text(tr("沒有主題")).tag("")
                            ForEach(themes, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                Section {
                    TextField(tr("例如：每個語法點多三個例句、和英文比較、補上課本沒講的…"), text: $request, axis: .vertical)
                        .lineLimit(3...8)
                } header: { Text(tr("額外要求")) }
                Section {
                    if !ready {
                        Text(tr("要用 Gemini：在設定 → AI 填上你的 Gemini 金鑰。")).foregroundStyle(T.muted)
                    } else if busy {
                        progress
                    } else {
                        Button { Task { await make() } } label: {
                            Label(tr("做筆記"), systemImage: "wand.and.stars").ffFont(.body, .semibold)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    if let failed {
                        Text(failed).ffFont(.footnote).foregroundStyle(T.rustInk)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("從檔案做筆記"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() }.disabled(busy) } }
            .onAppear { chosenTheme = theme }
            .interactiveDismissDisabled(busy)
        }
    }

    /// what's happening, step by step (reading takes a while: a minute or two for a long file)
    private var progress: some View {
        let steps = [trs("讀檔案"), trs("找出各部分和它們的關係"), trs("寫筆記")]
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(steps.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    ZStack {
                        if i < step { Image(systemName: "checkmark.circle.fill").foregroundStyle(T.greenInk) }
                        else if i == step { ProgressView().controlSize(.small) }
                        else { Image(systemName: "circle").foregroundStyle(T.muted.opacity(0.5)) }
                    }
                    .frame(width: 22)
                    Text(steps[i]).foregroundStyle(i <= step ? T.glyph : T.muted)
                }
                .transition(.opacity)
            }
            Text(tr("長的檔案要一兩分鐘。")).ffFont(.caption).foregroundStyle(T.muted)
        }
        .animation(.snappy, value: step)
    }

    private func make() async {
        failed = nil
        withAnimation(.snappy) { busy = true; step = 0 }
        // (the steps move on while Gemini works: it answers all at once)
        let ticker = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation(.snappy) { step = 1 }
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            withAnimation(.snappy) { step = 2 }
        }
        defer { ticker.cancel() }
        do {
            let m = try await NoteMaker.make(urls, language: language, request: request)
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            var n = Note(lang: lang, title: t.isEmpty ? (m.title.isEmpty ? urls.first?.deletingPathExtension().lastPathComponent ?? tr("筆記") : m.title) : t,
                         theme: chosenTheme)
            n.blocks = m.blocks; n.tree = m.tree; n.links = m.links; n.marks = m.marks
            notes.insert(n)
            withAnimation(.snappy) { step = 3 }
            dismiss()
            onDone(n.id)
        } catch {
            withAnimation(.snappy) { busy = false }
            failed = (error as? NoteMakerError)?.errorDescription ?? Gemini.message(error)
        }
    }
}
