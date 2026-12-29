import SwiftUI

/// purple 「自訂」 label: a word you added yourself, not from the MOE dictionary
struct OwnChip: View {
    var body: some View { Chip(text: tr("自訂"), fill: T.own, edge: T.ownEdge, ink: T.ownInk) }
}

/// 詞典 → 自訂: the words you added yourself
struct OwnPane: View {
    let dict: Dict
    @EnvironmentObject var store: Store
    @AppStorage("rom") private var rom = 0
    @State private var adding = false
    @State private var picking = false
    @State private var csv: CsvFile?
    @State private var message: String?
    @State private var exporting = false
    @State private var shareItem: ShareItem?

    var body: some View {
        let keys = store.ownKeys
        List {
            Section {
                Button { adding = true } label: {
                    Label(tr("新增詞"), systemImage: "plus.circle.fill")
                        .ffFont(.headline).foregroundStyle(T.ownInk)
                }.tip("新增詞")
                Button { picking = true } label: {
                    Label(tr("匯入 CSV"), systemImage: "tablecells")
                        .ffFont(.headline).foregroundStyle(T.ownInk)
                }.tip("匯入 CSV")
                if !keys.isEmpty {
                    Button { exporting = true } label: {
                        Label(tr("匯出 CSV"), systemImage: "square.and.arrow.up")
                            .ffFont(.headline).foregroundStyle(T.ownInk)
                    }.tip("匯出 CSV")
                }
                if let message {
                    Text(message).ffFont(.footnote).foregroundStyle(T.muted)
                }
            } footer: {
                HelpNote(tr("自己加的詞不是教育部辭典的內容，在「轉換」和「詞典」都會用紫色和「自訂」標示。CSV 檔：一行一個詞，漢字和讀音一定要有，意思和例句可以有；加入之前可以選哪一欄是什麼。匯出的時候可以選讀音用哪一種寫法。"))
            }
            .listRowBackground(T.fn.opacity(0.7))
            if !keys.isEmpty {
                Section {
                    ForEach(keys, id: \.self) { k in
                        NavigationLink(value: DictKey(k: k)) { row(k) }.tip("#詞條")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { withAnimation { store.removeOwn(k) } } label: {
                                    Label(tr("刪除"), systemImage: "trash")
                                }
                            }
                    }
                } header: {
                    Text(tr("\(keys.count) 個詞（往左滑刪除）"))
                }
                .listRowBackground(T.fn.opacity(0.7))
            }
        }
        .scrollContentBackground(.hidden)
        .sheet(isPresented: $adding) {
            AddOwnWordSheet(dict: dict).environmentObject(store)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let text = CsvText.decode(data) else { message = trs("無法讀取檔案"); return }
            let rows = CsvText.rows(text)
            if rows.isEmpty { message = trs("檔案是空的"); return }
            message = nil
            csv = CsvFile(name: url.lastPathComponent, rows: rows)
        }
        .confirmationDialog(tr("選擇拼寫"), isPresented: $exporting, titleVisibility: .visible) {
            Button(tr("皓羅")) { export(0) }
            Button(tr("台羅")) { export(1) }
            Button(tr("白話字")) { export(2) }
            Button(tr("方音")) { export(3) }
            Button(tr("取消"), role: .cancel) {}
        }
        .sheet(item: $shareItem) { ShareSheet(url: $0.url) }
        .sheet(item: $csv) { f in
            CsvImportSheet(dict: dict, file: f) { n in message = tr("已加入 \(n) 個詞") }.environmentObject(store)
        }
    }

    /// your words as a CSV file (漢字, 讀音 in the spelling picked, 意思, 例句): the same columns 從 CSV 檔加入 reads
    private func export(_ sys: Int) {
        func q(_ s: String) -> String {
            s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var rows = ["characters,reading,meaning,example"]
        for k in store.ownKeys {
            let i = store.ownInfo(k)
            rows.append([Dict.hanOf(k), dict.codes(Dict.codesOf(k), sys, -1), i.meaning, i.example].map(q).joined(separator: ","))
        }
        // (with the mark at the start that tells Excel the file is UTF-8)
        let text = "\u{FEFF}" + rows.joined(separator: "\r\n") + "\r\n"
        let name = ["方方-自訂詞-皓羅.csv", "方方-自訂詞-台羅.csv", "方方-自訂詞-白話字.csv", "方方-自訂詞-方音.csv"][sys]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        if (try? Data(text.utf8).write(to: url, options: .atomic)) != nil { shareItem = ShareItem(url: url) }
        else { message = trs("匯出失敗。") }
    }

    private func row(_ k: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(Dict.hanOf(k)).scaledFont(20, weight: .semibold).foregroundStyle(T.ownInk)
            Text(dict.codes(Dict.codesOf(k), TwRom.lat(rom), -1)).latFont(16).foregroundStyle(T.readingInk)
            Text(dict.codes(Dict.codesOf(k), 3, -1)).ffFont(.footnote).foregroundStyle(T.purpleInk).hongimLine()
            // (its meaning, if you gave it one)
            let m = store.ownInfo(k).meaning
            if !m.isEmpty { Text(m).ffFont(.footnote).foregroundStyle(T.muted).lineLimit(1) }
            Spacer(minLength: 0)
            OwnChip()
        }
    }
}

/// add a word: 漢字 and its reading (typed in 皓羅, 台羅, 白話字 or 方音)
struct AddOwnWordSheet: View {
    let dict: Dict
    var han0 = ""
    /// (a reading known already, written in the spelling chosen)
    var codes0: [String] = []
    var meaning0 = ""
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rom") private var rom = 0
    /// the spelling the reading is written in (0 皓羅, 1 台羅, 2 白話字, 3 方音), as last picked; -1: not yet, the app's own
    @AppStorage("ownRom") private var picked = -1
    @State private var han = ""
    @State private var reading = ""
    @State private var meaning = ""
    @State private var example = ""
    @State private var engine: ConvertEngine?

    private var system: Int { (0...3).contains(picked) ? picked : TwRom.lat(rom) }
    private func filled(_ s: Int) -> String { codes0.isEmpty ? "" : dict.codes(codes0.joined(separator: " "), s, -1) }
    /// 揣頭路 in that spelling
    private var hint: String {
        let c = dict.hanMap["揣頭路"]?.first ?? ""
        return c.isEmpty ? tr("讀音") : trs("例：") + " " + dict.codes(c, system, -1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("漢字")) {
                    TextField(tr("例：揣頭路"), text: $han)
                        .autocorrectionDisabled()
                        .clearButton($han)
                }
                Section(tr("讀音")) {
                    Picker(tr("讀音的寫法"), selection: Binding(get: { system }, set: { s in
                        // (one filled in and not changed: written anew)
                        if !codes0.isEmpty, reading == filled(system) { reading = filled(s) }
                        picked = s
                    })) {
                        Text(tr("皓羅")).tag(0)
                        Text(tr("台羅")).tag(1)
                        Text(tr("白話字")).tag(2)
                        Text(tr("方音")).tag(3)
                    }.tip("讀音的寫法")
                    .fitSegments()
                    TextField(hint, text: $reading)
                        .latFont(17)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .clearButton($reading)
                }
                Section {
                    TextField(tr("意思（選填）"), text: $meaning, axis: .vertical)
                    TextField(tr("例句（選填）"), text: $example, axis: .vertical)
                } header: {
                    Text(tr("意思和例句"))
                }
                Section(tr("結果")) {
                    switch check {
                    case .ok(let codes):
                        let cs = codes.joined(separator: " ")
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(han.trimmingCharacters(in: .whitespaces)).scaledFont(24, weight: .semibold).foregroundStyle(T.ownInk)
                            OwnChip()
                        }
                        Text(dict.codes(cs, 0, -1)).latFont(17).foregroundStyle(T.readingInk)
                        Text(dict.codes(cs, 1, -1) + "　" + dict.codes(cs, 2, -1)).latFont(14).foregroundStyle(T.readingInk.opacity(0.8))
                        Text(dict.codes(cs, 3, -1)).foregroundStyle(T.purpleInk)
                    case .problem(let msg):
                        Text(msg).ffFont(.footnote).foregroundStyle(T.muted)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .navigationTitle(tr("新增詞"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() }.barTip("取消") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("加入")) {
                        if case .ok(let codes) = check {
                            store.addOwn(han.trimmingCharacters(in: .whitespaces) + "\t" + codes.joined(separator: " "), meaning: meaning, example: example)
                            dismiss()
                        }
                    }.barTip("加入")
                    .disabled({ if case .ok = check { return false }; return true }())
                }
            }
            .onAppear {
                if han.isEmpty { han = han0 }
                if reading.isEmpty { reading = filled(system) }
                if meaning.isEmpty { meaning = meaning0 }
                if engine == nil { engine = ConvertEngine(dict: dict) }
            }
        }
    }

    private enum Check { case ok([String]), problem(String) }

    /// the reading as syllable codes, one per 漢字 (the same check as a CSV file's words)
    private var check: Check {
        guard let engine else { return .problem("") }
        switch OwnWordCheck.check(han: han, reading: reading, system: system, engine: engine, dict: dict, store: store) {
        case .ok(let c): return .ok(c)
        case .problem(let p): return .problem(p)
        }
    }
}
