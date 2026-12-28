import Foundation
import SafariServices

// Safari 查詞: the extension's native part. The words are looked up in the extension's own files (background.js), and
// words saved in it go to the app through its 傳到 App button (fangfangcards://…). What it does: keeps a copy of
// everything the add-on has stored (settings, users, words, minutes), in the extension's own folder, which an update of
// the app leaves alone. Safari can lose what it stores for an add-on when the app is installed again: background.js
// then gets it back from here. (No shared folder with the app is needed, so it works however the app was installed.)
//   {op: "keep", data: "<JSON>"} → {ok}          {op: "back"} → {ok, data: "<JSON>" or none}
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let msg = item?.userInfo?[SFExtensionMessageKey] as? [String: Any]
        var out: [String: Any] = ["ok": true]
        switch msg?["op"] as? String {
        case "keep": out["ok"] = Self.keep(msg?["data"] as? String ?? "")
        case "back":
            do { if let s = try Self.kept() { out["data"] = s } } catch { out["ok"] = false }
        default: break
        }
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: out]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }

    private static func file() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("kept.json")
    }
    private static func keep(_ s: String) -> Bool {
        guard s.hasPrefix("{"), s.count > 2, let url = try? file() else { return false }
        return (try? Data(s.utf8).write(to: url, options: .atomic)) != nil
    }
    /// (nothing kept yet: nil; there but can't be read: an error, so it isn't written over)
    private static func kept() throws -> String? {
        let url = try file()
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return String(decoding: try Data(contentsOf: url), as: UTF8.self)
    }
}
