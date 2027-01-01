import Foundation

/// Optional repeating posture plan (for example, 3 sitting sessions then 1 standing session)
/// and optional Pomodoro 15-minute long breaks at the end of each cycle.
struct PostureRhythm: Codable, Equatable {
    static let defaultSitSessions = 3
    static let defaultStandSessions = 1
    static let sessionRange = 1...4
    static let pomodoroRound = 4

    var enabled = false
    var sitSessions = defaultSitSessions
    var standSessions = defaultStandSessions
    var pomodoroLongBreak = false
    /// Completed 25-minute sessions in the current cycle (0 ..< cycleLength).
    private(set) var completedInCycle = 0
    private var day: Date?

    /// Total 25-minute sessions in one full cycle.
    var cycleLength: Int {
        enabled ? sitSessions + standSessions : Self.pomodoroRound
    }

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

    /// Short summary for menus, such as "3 sit, 1 stand".
    var summary: String {
        "\(sitSessions) sit, \(standSessions) stand"
    }

    /// Whether completing the current session finishes a cycle (triggering a Pomodoro long break).
    var nextBreakIsLong: Bool {
        pomodoroLongBreak && (completedInCycle + 1) % cycleLength == 0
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
                            pomodoroLongBreak: Bool? = nil, currentPosture: Posture, at date: Date) {
        let wasEnabled = self.enabled
        if let sit { sitSessions = min(Self.sessionRange.upperBound, max(Self.sessionRange.lowerBound, sit)) }
        if let stand { standSessions = min(Self.sessionRange.upperBound, max(Self.sessionRange.lowerBound, stand)) }
        if let enabled { self.enabled = enabled }
        if let pomodoroLongBreak { self.pomodoroLongBreak = pomodoroLongBreak }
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

    /// Advances the cycle after a finished 25-minute session. Returns whether this break is a Pomodoro long break.
    @discardableResult
    mutating func recordCompletedSession(at date: Date) -> Bool {
        day = Self.day(of: date)
        guard enabled || pomodoroLongBreak else { return false }
        let longBreak = nextBreakIsLong
        completedInCycle = (completedInCycle + 1) % cycleLength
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
