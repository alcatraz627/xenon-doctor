import Foundation

/// What the desktop widget shows, written by the app. The widget compiles this file too,
/// so it uses nothing else of the app.
struct PadState: Codable, Equatable {
    struct Pad: Codable, Equatable, Identifiable {
        var mark: String
        var on: Bool
        /// 0 to 1, when the pad says.
        var battery: Double?
        var id: String { mark }
    }
    struct Row: Codable, Equatable, Identifiable {
        var title: String
        var symbol: String
        /// 0 fine, 1 a button in the app fixes it, 2 needs a person, 3 not known.
        var level: Int
        var idle: Bool
        var id: String { title }
    }
    var word: String
    var level: Int
    var playing: Bool
    /// The one thing wrong, and what to do about it.
    var trouble: String?
    var pads: [Pad]
    var rows: [Row]

    /// The battery falls all day and is not worth a redraw by itself.
    var headline: String { "\(word)|\(playing)|\(trouble ?? "")" + pads.map { "|\($0.mark)\($0.on)" }.joined() }
}
