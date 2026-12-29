import SwiftUI
import PhotosUI
import Vision
import UIKit

// MARK: - 拍文字: 轉換's camera button
//
// A photo (taken, or chosen from the album) read by the phone's own text recognition (Vision, on the device), the
// text then put in 轉換's box.
//
// 台語 characters: the recognition knows the usual 漢字 well, but not the ones only 台語 writes (𪜶, 𤆬, 𨑨迌, 𠢕…), and
// with its language correction on it turns words into 華語 ones. So it's read with the correction off, several
// readings of each line are asked for, and the one with the most 台語 dictionary words is kept. Then the characters
// it often reads in place of a 台語 one (因 for 𪜶, 母 for 毋…) are put right where that makes a word of the dictionary,
// and the ones it can't be sure of are listed to change with a tap. The text can be edited before it goes in.

/// a 台語 character the recognition often reads as another one: what it reads → what it may be
enum TaigiLookalikes {
    static let table: [Character: [String]] = [
        "因": ["𪜶"], "伊": ["𪜶"], "個": ["𪜶"], "囚": ["𪜶"],
        "母": ["毋"], "毌": ["毋"], "册": ["毋"],
        "帶": ["𤆬"], "炁": ["𤆬"], "茶": ["𤆬"],
        "七": ["𨑨"], "迫": ["𨑨"], "佳": ["𨑨"], "进": ["𨑨"],
        "伫": ["佇"], "宁": ["佇"], "竚": ["佇"],
        "冗": ["囥"], "亢": ["囥"], "园": ["囥"],
        "婧": ["媠"], "嫷": ["媠"], "隋": ["媠"],
        "決": ["袂"], "诀": ["袂"], "秧": ["袂"],
        "子": ["予"], "矛": ["予"],
        "勥": ["𠢕"], "動": ["𠢕"],
        "仝": ["𫝛"], "全": ["𫝛"],
        "冇": ["𠕇"], "有": ["𠕇"],
        "鴞": ["枵"], "胶": ["跤"], "較": ["跤"],
    ]
}

/// reading a photo's text, 台語-wise
enum TextScan {
    struct Fix: Identifiable, Hashable {
        let id = UUID()
        /// where (in the text) and what was read, and what it may be
        let at: Int
        let read: String
        let maybe: String
        /// put right already (a word of the dictionary that way); otherwise only offered
        var done: Bool
    }

    /// the photo's lines, top to bottom (each the reading that has the most 台語 words), and the changes
    static func read(_ image: UIImage, dict: Dict?) async -> (text: String, fixes: [Fix]) {
        guard let cg = image.cgImage else { return ("", []) }
        let lines: [[String]] = await withCheckedContinuation { cont in
            // (answered once: the request's own answer, or its failure)
            let once = Once()
            let req = VNRecognizeTextRequest { req, _ in
                let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                // (top to bottom, then left to right; the y of Vision's boxes grows upwards)
                let sorted = obs.sorted { a, b in
                    abs(a.boundingBox.midY - b.boundingBox.midY) > 0.01 ? a.boundingBox.midY > b.boundingBox.midY
                                                                         : a.boundingBox.minX < b.boundingBox.minX
                }
                if once.first() { cont.resume(returning: sorted.map { $0.topCandidates(5).map(\.string) }) }
            }
            req.recognitionLevel = .accurate
            // (the correction would turn 台語 words into 華語 ones)
            req.usesLanguageCorrection = false
            req.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation(image.imageOrientation))
            DispatchQueue.global(qos: .userInitiated).async {
                do { try handler.perform([req]) } catch { if once.first() { cont.resume(returning: []) } }
            }
        }
        var out: [String] = []
        for cands in lines where !cands.isEmpty {
            out.append(cands.max { score($0, dict) < score($1, dict) } ?? cands[0])
        }
        var text = out.joined(separator: "\n")
        var fixes: [Fix] = []
        guard let dict else { return (text, []) }
        // 台語 characters read as others: put right where it makes a (longer) word of the dictionary; offered otherwise
        var chars = Array(text)
        for i in chars.indices {
            guard let alts = TaigiLookalikes.table[chars[i]] else { continue }
            for a in alts {
                var t = chars; t.replaceSubrange(i...i, with: Array(a))
                let before = longestWord(chars, at: i, dict), after = longestWord(t, at: i, dict)
                if after >= 2 && after > before {
                    fixes.append(Fix(at: i, read: String(chars[i]), maybe: a, done: true))
                    chars = t
                    break
                } else if after > 0 && before < 2 && Self.offerAlone.contains(a) {
                    fixes.append(Fix(at: i, read: String(chars[i]), maybe: a, done: false))
                }
            }
        }
        text = String(chars)
        return (text, fixes)
    }

    /// 台語 characters that are words by themselves (offered even when they make no longer word)
    static let offerAlone: Set<String> = ["𪜶", "毋", "𠕇", "予", "佇", "𫝛"]

    /// how 台語 a line is: its characters in words of the dictionary (longer words count more)
    static func score(_ s: String, _ dict: Dict?) -> Int {
        guard let dict else { return 0 }
        let c = Array(s)
        var i = 0, n = 0
        while i < c.count {
            var best = 0
            for len in stride(from: min(6, c.count - i), through: 1, by: -1) where dict.hanMap[String(c[i..<i + len])] != nil {
                best = len; break
            }
            if best == 0 { i += 1 } else { n += best * best; i += best }
        }
        return n
    }

    /// the longest word of the dictionary with the character at i in it
    static func longestWord(_ c: [Character], at i: Int, _ dict: Dict) -> Int {
        var best = 0
        for start in max(0, i - 5)...i {
            for end in (i + 1)...min(c.count, start + 6) where end - start > best {
                if dict.hanMap[String(c[start..<end])] != nil { best = end - start }
            }
        }
        return best
    }

    private static func orientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch o {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

/// true the first time only
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}

/// the camera (UIImagePickerController)
struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (UIImage?) -> Void
        init(_ f: @escaping (UIImage?) -> Void) { onPick = f }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPick(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onPick(nil) }
    }
}

/// 拍文字: take or choose a photo, see what was read (and what was put right), then into the box
struct TextScanSheet: View {
    /// the text, and whether it goes after what's in the box already
    let onDone: (String, Bool) -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var text = ""
    @State private var fixes: [TextScan.Fix] = []
    @State private var reading = false
    let hasText: Bool

    init(onDone: @escaping (String, Bool) -> Void, hasText: Bool) {
        self.onDone = onDone
        self.hasText = hasText
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FitRow(spacing: 10) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { camera = true } label: {
                                Label(tr("拍照"), systemImage: "camera").frame(maxWidth: .infinity)
                            }.tip("拍照")
                            .prominentButton()
                        }
                        PhotosPicker(selection: $item, matching: .images) {
                            Label(tr("選照片"), systemImage: "photo").frame(maxWidth: .infinity)
                        }.tip("選照片")
                        .softButton()
                    }
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity)
                    }
                    if reading {
                        HStack { ProgressView(); Text(tr("辨識中…")).ffFont(.subheadline).foregroundStyle(T.muted) }
                    } else if image != nil {
                        Text(tr("辨識結果")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                        TextEditor(text: $text)
                            .scaledFont(18)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 120, maxHeight: 260)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.7)))
                            .autocorrectionDisabled()
                        if !fixes.isEmpty { fixList }
                        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(tr("未辨識到文字")).ffFont(.footnote).foregroundStyle(T.muted)
                        }
                    }
                    HelpNote(tr("在手機上讀，照片不會傳出去。台語特有的字（𪜶、毋、𤆬…）常常被讀成別的字：會照詞典改，改不了的列在上面，點一下換。"))
                        .ffFont(.caption).foregroundStyle(T.muted)
                }
                .padding()
            }
            .appBackground()
            .navigationTitle(tr("拍文字"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() }.barTip("取消") }
                ToolbarItem(placement: .confirmationAction) {
                    Menu {
                        Button(tr("取代原文")) { onDone(text, false); dismiss() }
                        if hasText { Button(tr("加在後面")) { onDone(text, true); dismiss() } }
                    } label: { Text(tr("放進去")).bold() } primaryAction: { onDone(text, false); dismiss() }.barTip("放進去")
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reading)
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { img in
                    camera = false
                    if let img { read(img) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: item) { _, it in
                guard let it else { return }
                Task {
                    if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { read(img) }
                    item = nil
                }
            }
        }
    }

    /// the 台語 characters put right, and the ones offered
    private var fixList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("台語字")).ffFont(.caption, .bold).foregroundStyle(T.muted)
            ForEach(fixes) { f in
                FitRow(spacing: 8) {
                    Text(f.done ? tr("已更正：「\(f.read)」→「\(f.maybe)」") : tr("可能是：「\(f.read)」→「\(f.maybe)」"))
                        .ffFont(.subheadline).foregroundStyle(T.glyph)
                    Spacer()
                    Button(f.done ? tr("改回來") : tr("換")) { toggle(f) }.tip("改回來")
                        .softButton()
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.fn.opacity(0.55)))
    }

    /// a change made, or taken back (where the text still has it)
    private func toggle(_ f: TextScan.Fix) {
        var c = Array(text)
        let from = f.done ? Array(f.maybe) : Array(f.read)
        let to = f.done ? Array(f.read) : Array(f.maybe)
        guard f.at < c.count, c[f.at] == from[0] else { return }
        c.replaceSubrange(f.at...f.at, with: to)
        text = String(c)
        if let i = fixes.firstIndex(of: f) { fixes[i].done.toggle() }
    }

    private func read(_ img: UIImage) {
        image = img; reading = true; text = ""; fixes = []
        let dict = store.dict
        Task {
            let r = await TextScan.read(img, dict: dict)
            text = r.text; fixes = r.fixes; reading = false
        }
    }
}
