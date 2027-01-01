import Foundation

/// What the break screen suggests. The walk always comes first. A new cue comes
/// once a minute, then round again.
struct BreakCue: Equatable {
    let title, line: String

    static let all = [
        BreakCue(title: "Take a short walk", line: "To the kitchen and back is enough"),
        BreakCue(title: "Look far away", line: "Find the most distant thing outside the window"),
        BreakCue(title: "Have some water", line: "Fill your glass on the way back")
    ]

    static func at(elapsed seconds: Int) -> BreakCue {
        all[max(0, seconds) / 60 % all.count]
    }
}
