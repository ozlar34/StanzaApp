import Foundation

/// Every time you can choose. The app saves it with the other settings, and the timer reads it.
struct TimerSettings: Codable, Equatable {
    static let workChoices = [20, 25, 30, 45, 50, 60, 90]
    static let breakChoices = [2, 3, 5, 10, 15]
    static let longBreakChoices = [10, 15, 20, 30]
    static let warningChoices = [30, 60, 120, 300]
    static let awayChoices = [3, 5, 10, 15]
    static let snoozeChoices = [[2, 5, 10], [5, 10, 15], [10, 20, 30]]
    static let snoozeHoldChoices = [1, 2, 3, 5]
    static let skipHoldChoices = [2, 3, 5, 10]

    /// Minutes at the desk before each break.
    var work = 50
    /// Minutes.
    var shortBreak = 5
    var longBreak = 15
    /// How many seconds before the break the card comes.
    var warning = 60
    /// The break starts by itself when the time is over. Otherwise the card waits for you.
    var autoBreak = true
    /// Minutes without input, or with a locked screen, that count as a break.
    var away = 5
    var snoozes = [5, 10, 15]
    /// Seconds to hold.
    var snoozeHold = 2
    var skipHold = 3
    /// A small card after a break that changes sitting to standing, or back.
    var postureCard = true
    var cues = BreakCue.all

    init() {}

    /// A missing or impossible value becomes the default, and never costs the others.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable & Equatable>(_ key: CodingKeys, _ path: WritableKeyPath<Self, Value>, _ choices: [Value]) {
            if let value = try? saved.decode(Value.self, forKey: key), choices.contains(value) { self[keyPath: path] = value }
        }
        read(.work, \.work, Self.workChoices)
        read(.shortBreak, \.shortBreak, Self.breakChoices)
        read(.longBreak, \.longBreak, Self.longBreakChoices)
        read(.warning, \.warning, Self.warningChoices)
        read(.autoBreak, \.autoBreak, [true, false])
        read(.away, \.away, Self.awayChoices)
        read(.snoozes, \.snoozes, Self.snoozeChoices)
        read(.snoozeHold, \.snoozeHold, Self.snoozeHoldChoices)
        read(.skipHold, \.skipHold, Self.skipHoldChoices)
        read(.postureCard, \.postureCard, [true, false])
        if let cues = try? saved.decode([BreakCue].self, forKey: .cues) { self.cues = cues }
    }

    /// What you can choose during a break: two minutes, and the two usual lengths.
    var breakLengths: [Int] { Set([2, shortBreak, longBreak]).sorted() }

    /// Each break shows one cue, and the next break the next one. Cues without a title are left out.
    func cue(for number: Int) -> BreakCue {
        let usable = cues.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        let list = usable.isEmpty ? BreakCue.all : usable
        return list[max(0, number - 1) % list.count]
    }
}
