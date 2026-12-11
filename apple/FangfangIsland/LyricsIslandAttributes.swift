import ActivityKit
import Foundation

// (the same file is in FangfangIsland/, the Dynamic Island's extension: both sides must read the same thing)

/// 動態島的歌詞: what the Dynamic Island and the Lock Screen show of the song
struct LyricsIslandAttributes: ActivityAttributes {
    /// a piece of text and its colour ("#rrggbb"; nil: the usual one)
    struct Run: Codable, Hashable {
        var t: String
        var c: String?
    }
    /// a word of the line: its characters in their tone colours, and what to look up when it's tapped
    struct Word: Codable, Hashable {
        var runs: [Run]
        var q: String
    }
    struct ContentState: Codable, Hashable {
        /// the line being sung
        var words: [Word]
        /// its reading (拼音, 注音, 台羅 …), in tone colours
        var reading: [Run]
        /// the line after it
        var next: String
    }
    var song: String
    var artist: String
}
