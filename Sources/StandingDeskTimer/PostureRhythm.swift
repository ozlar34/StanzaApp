import Foundation

/// Optional repeating posture plan (for example, 1 sitting session then 1 standing session)
/// and an optional long break after every few sessions.
struct PostureRhythm: Codable, Equatable {
    static let defaultSitSessions = 1
    static let defaultStandSessions = 1
    static let sessionRange = 1...4
    static let longBreakChoices = [2, 3, 4, 6]

    var enabled = false
    var sitSessions = defaultSitSessions
    var standSessions = defaultStandSessions
    var pomodoroLongBreak = false
    var longBreakAfter = 4
    /// Completed sessions in the current cycle (0 ..< cycleLength).
    private(set) var completedInCycle = 0
    /// Completed sessions since the last long break.
    private(set) var sinceLongBreak = 0
    private var day: Date?

    init() {}

    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try saved.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        sitSessions = try saved.decodeIfPresent(Int.self, forKey: .sitSessions) ?? Self.defaultSitSessions
        standSessions = try saved.decodeIfPresent(Int.self, forKey: .standSessions) ?? Self.defaultStandSessions
        pomodoroLongBreak = try saved.decodeIfPresent(Bool.self, forKey: .pomodoroLongBreak) ?? false
        completedInCycle = try saved.decodeIfPresent(Int.self, forKey: .completedInCycle) ?? 0
        day = try saved.decodeIfPresent(Date.self, forKey: .day)
        if let after = try saved.decodeIfPresent(Int.self, forKey: .longBreakAfter) {
            longBreakAfter = after
            sinceLongBreak = try saved.decodeIfPresent(Int.self, forKey: .sinceLongBreak) ?? 0
        } else if sitSessions == 3 && standSessions == 1 {
            // Until January 2027 a session took 25 minutes and this was the default.
            sinceLongBreak = completedInCycle
            completedInCycle = enabled && completedInCycle == 3 ? 1 : 0
            sitSessions = 1
        }
        configure(sit: sitSessions, stand: standSessions, longBreakAfter: longBreakAfter,
                  currentPosture: .sitting, at: day.map { $0.addingTimeInterval(12 * 3600) } ?? Date())
    }

    /// Total sessions in one full cycle.
    var cycleLength: Int { sitSessions + standSessions }

    var isDefaultCounts: Bool {
        sitSessions == Self.defaultSitSessions && standSessions == Self.defaultStandSessions
    }

    /// The posture planned for the current slot in the cycle.
    var currentPosture: Posture {
        slot(at: completedInCycle).posture
    }

    /// Position within the current posture run (1-indexed) and total in that run.
    var currentRun: (posture: Posture, number: Int, total: Int) {
        slot(at: completedInCycle)
    }

    /// Short label for the current slot, such as "Sitting 2 of 3" or "Standing".
    var currentLabel: String {
        let run = currentRun
        return run.total > 1 ? "\(run.posture.title) \(run.number) of \(run.total)" : run.posture.title
    }

    /// The posture planned after the current session.
    var nextPosture: Posture { slot(at: completedInCycle + 1).posture }

    /// Whether the break after the current session is a long one.
    var nextBreakIsLong: Bool {
        pomodoroLongBreak && sinceLongBreak + 1 >= longBreakAfter
    }

    private func slot(at index: Int) -> (posture: Posture, number: Int, total: Int) {
        let len = max(1, sitSessions + standSessions)
        let i = ((index % len) + len) % len
        if i < sitSessions {
            return (.sitting, i + 1, sitSessions)
        }
        return (.standing, i - sitSessions + 1, standSessions)
    }

    mutating func configure(enabled: Bool? = nil, sit: Int? = nil, stand: Int? = nil,
                            pomodoroLongBreak: Bool? = nil, longBreakAfter: Int? = nil, currentPosture: Posture, at date: Date) {
        let wasEnabled = self.enabled
        if let sit { sitSessions = min(Self.sessionRange.upperBound, max(Self.sessionRange.lowerBound, sit)) }
        if let stand { standSessions = min(Self.sessionRange.upperBound, max(Self.sessionRange.lowerBound, stand)) }
        if let enabled { self.enabled = enabled }
        if let pomodoroLongBreak { self.pomodoroLongBreak = pomodoroLongBreak }
        if let longBreakAfter, Self.longBreakChoices.contains(longBreakAfter) { self.longBreakAfter = longBreakAfter }
        day = Self.day(of: date)

        if self.enabled && !wasEnabled {
            // Respect the user's current posture when turning the rhythm on.
            completedInCycle = currentPosture == .standing ? sitSessions : 0
        } else {
            normalize()
        }
    }

    mutating func resetToDefault(at date: Date) {
        sitSessions = Self.defaultSitSessions
        standSessions = Self.defaultStandSessions
        day = Self.day(of: date)
        normalize()
    }

    /// Advances the cycle after a finished session. Returns whether this break is a long one.
    @discardableResult
    mutating func recordCompletedSession(at date: Date) -> Bool {
        day = Self.day(of: date)
        guard enabled || pomodoroLongBreak else { return false }
        let longBreak = nextBreakIsLong
        if enabled { completedInCycle = (completedInCycle + 1) % cycleLength }
        sinceLongBreak = longBreak ? 0 : sinceLongBreak + 1
        return longBreak
    }

    /// Steps back one slot when the user chooses to stay in their previous posture after a break.
    mutating func stepBack() {
        guard enabled else { return }
        completedInCycle = (completedInCycle - 1 + cycleLength) % cycleLength
    }

    /// Resets the cycle to Sitting 1 at 4 am each morning. Returns true if a new day began.
    @discardableResult
    mutating func startDay(at date: Date) -> Bool {
        let today = Self.day(of: date)
        guard let day else {
            self.day = today
            return false
        }
        guard day != today else { return false }
        self.day = today
        completedInCycle = 0
        sinceLongBreak = 0
        return true
    }

    private mutating func normalize() {
        let len = cycleLength
        if completedInCycle < 0 || completedInCycle >= len {
            completedInCycle = 0
        }
    }

    /// Days turn at 4 in the morning, so working past midnight still counts as the evening.
    private static func day(of date: Date) -> Date {
        Calendar.current.startOfDay(for: date.addingTimeInterval(-4 * 3600))
    }
}
