import Foundation

extension TimerEngine {
    /// Fields after savedAt are optional for older versions of state.json.
    struct PersistedState: Codable {
        let state: TimerState
        let currentSeconds: Int
        let isRunning: Bool
        let savedAt: Date
        let wasPaused: Bool?
        let systemPausedAt: Date?
        let posture: Posture?
        let intervalSeconds: Int?
        let pauseReason: PauseReason?
        let pausedUntil: Date?
        let deadline: Date?
        let nextReminder: Int?
        let breakHidden: Bool?
        let snoozed: Bool?
        let appRunning: Bool?
        let quietUntil: Date?
        let oneThing: OneThing?
        let rhythm: PostureRhythm?
        let sessionCompleted: Bool?
        let isLongBreak: Bool?
        let pendingPosture: Posture?
        let skipNextSwitch: Bool?

        // JSON can hold dates far outside the range convertible to whole seconds.
        static func read(from url: URL) throws -> Self {
            let saved = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
            let dates = [saved.savedAt, saved.systemPausedAt, saved.pausedUntil, saved.deadline, saved.quietUntil]
            let validDates = Date.distantPast...Date.distantFuture
            guard dates.compactMap({ $0 }).allSatisfy(validDates.contains),
                  Int32(exactly: saved.currentSeconds) != nil,
                  (saved.intervalSeconds ?? 1) > 0,
                  (saved.nextReminder ?? 0) >= -1 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return saved
        }

        func write(to url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            // The Stream Deck key may read the file during a save.
            try JSONEncoder().encode(self).write(to: url, options: .atomic)
        }

        var effectivePause: PauseReason? {
            guard wasPaused == true else { return nil }
            return pauseReason ?? (systemPausedAt == nil ? .manual : .system)
        }

        var reminderThreshold: Int? {
            if let nextReminder { return nextReminder == -1 ? nil : nextReminder }
            // Older versions never recorded dismissals. Give an overdue migration
            // one silent follow-up ten minutes after upgrade.
            return currentSeconds > 0 ? 0 : 600 - currentSeconds
        }
    }

    static var defaultStateFileURL: URL {
        if let folder = TestCopy.folder { return folder.appendingPathComponent("state.json") }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StandingDeskTimer/state.json")
    }
}
