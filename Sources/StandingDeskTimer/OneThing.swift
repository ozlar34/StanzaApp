import Foundation

/// The one thing to get done today. It has no history: checking it makes room for the next.
struct OneThing: Codable, Equatable {
    static let maxLength = 80

    private(set) var current: String?
    /// The last checked thing. It stays visible until the next one replaces it.
    private(set) var finished: String?
    /// Yesterday's open thing, offered as text in the field.
    private(set) var suggestion: String?
    /// No more questions today. Stanza is only the movement timer.
    private(set) var enough = false
    private var day: Date?

    /// The open thing, or the one just checked, until the day's questions end.
    var shown: String? { current ?? (enough ? nil : finished) }

    static func clean(_ text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? nil : String(words.prefix(maxLength))
    }

    mutating func choose(_ text: String, at date: Date) {
        guard let text = Self.clean(text) else { return }
        self = OneThing()
        current = text
        day = Self.day(of: date)
    }

    mutating func rename(_ text: String) {
        guard current != nil, let text = Self.clean(text) else { return }
        current = text
    }

    mutating func check() {
        guard let current else { return }
        finished = current
        self.current = nil
    }

    mutating func uncheck() {
        guard current == nil, let finished else { return }
        current = finished
        self.finished = nil
        enough = false
    }

    mutating func setEnough(_ value: Bool, at date: Date) {
        guard current == nil else { return }
        enough = value
        day = Self.day(of: date)
    }

    /// Drops the current thing without marking it done, keeping movement reminders only.
    mutating func clear(at date: Date) {
        guard current != nil || finished != nil else { return }
        current = nil
        finished = nil
        enough = true
        day = Self.day(of: date)
    }

    /// Start clean on a new day and offer what was left open.
    mutating func startDay(at date: Date) {
        let today = Self.day(of: date)
        guard let day, day != today else { return }
        let open = current ?? suggestion
        self = OneThing()
        suggestion = open
        self.day = today
    }

    /// Days turn at 4 in the morning, so working past midnight keeps the evening's thing.
    private static func day(of date: Date) -> Date {
        Calendar.current.startOfDay(for: date.addingTimeInterval(-4 * 3600))
    }
}

extension TimerEngine {
    /// The first thing starts 25 minutes. A next thing keeps the clock, so checking
    /// off small things never postpones the movement break.
    func startThing(_ text: String) {
        guard OneThing.clean(text) != nil else { return }
        let next = oneThing.finished != nil
        updateThing { $0.choose(text, at: now()) }
        if !next && state == .desk { restartTimer() }
    }

    func renameThing(_ text: String) { updateThing { $0.rename(text) } }
    func checkThing() { updateThing { $0.check() } }
    func uncheckThing() { updateThing { $0.uncheck() } }
    func clearThing() { updateThing { $0.clear(at: now()) } }
    func setEnoughForToday(_ value: Bool) { updateThing { $0.setEnough(value, at: now()) } }
}
