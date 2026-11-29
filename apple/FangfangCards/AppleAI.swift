import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Apple 智慧 (the model on the device, 設定 → 詞典 → AI 查詞 → 用哪個 AI)
//
// The same questions as Gemini's, answered by Apple's own model on the iPhone / iPad: no key, nothing sent anywhere,
// and it works offline. Needs iOS 26 and a device with Apple 智慧 turned on (iPhone 15 Pro or newer, an iPad with an M
// chip or A17 Pro); the model may still be downloading the first time.

enum AppleAI {
    /// whether it can answer now
    static var available: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// why it can't, in words (nil: it can)
    static var whyNot: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(let r):
                switch r {
                case .deviceNotEligible: return tr("這台裝置不支援 Apple 智慧。")
                case .appleIntelligenceNotEnabled: return tr("Apple 智慧還沒打開：iOS 設定 → Apple 智慧與 Siri。")
                case .modelNotReady: return tr("Apple 智慧的模型還在下載，晚一點再試。")
                @unknown default: return tr("Apple 智慧現在不能用。")
                }
            }
        }
        #endif
        return tr("要 iOS 26 才有裝置上的 Apple 智慧。")
    }

    enum Failure: Error { case unavailable(String), failed(String) }

    /// one question; the answer's text (asked to be one JSON object)
    static func ask(_ prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard available else { throw Failure.unavailable(whyNot ?? "") }
            let session = LanguageModelSession(instructions: "You help a language learner use a dictionary. Answer with one JSON object only, exactly in the form asked for, with no other text and no code block.")
            do {
                let r = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.2))
                return r.content
            } catch {
                throw Failure.failed(error.localizedDescription)
            }
        }
        #endif
        throw Failure.unavailable(whyNot ?? "")
    }
}
