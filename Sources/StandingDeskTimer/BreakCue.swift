import Foundation

/// What the break screen suggests. One cue for a whole break: whoever walks away
/// never sees a second one. The next break brings the next cue.
struct BreakCue: Codable, Equatable {
    var title, line: String

    static let all = [
        BreakCue(title: "Take a short walk", line: "To the kitchen and back is enough"),
        BreakCue(title: "Look far away", line: "Find the most distant thing outside the window"),
        BreakCue(title: "Have some water", line: "Fill your glass on the way back")
    ]
}
