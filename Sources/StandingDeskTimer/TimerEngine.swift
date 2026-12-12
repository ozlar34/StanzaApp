import Foundation
import Combine

enum TimerState: String, Codable {
    case sitting
    case standing
    case paused
}

class TimerEngine: ObservableObject {
    static let sittingDuration = 1800  // 30 minutes
    static let standingDuration = 900  // 15 minutes

    @Published var state: TimerState = .sitting
    @Published var currentSeconds: Int = sittingDuration
    @Published var isRunning: Bool = false

    /// Transient UI flag — true while MenuView's custom-time TextField is active.
    /// Exposed so AppDelegate's panel key monitor can route Esc to cancel-edit
    /// instead of close-panel. NOT persisted.
    @Published var isEditingCustomTime: Bool = false

    /// Total seconds spent in each mode today. Keyed by local calendar day —
    /// rolls over automatically when the date changes.
    @Published private(set) var todaySittingSeconds: Int = 0
    @Published private(set) var todayStandingSeconds: Int = 0

    var onCycleComplete: (() -> Void)?

    private var timer: Timer?
    private var previousState: TimerState = .sitting

    /// Set when the system (screen lock, sleep) paused the timer, not the user.
    /// Only a system pause auto-resumes; a manual pause stays paused.
    private var systemPausedAt: Date?

    /// Away at least this long → resume into a fresh sitting cycle, because
    /// being away already counted as a break.
    static let freshCycleAfterAway: TimeInterval = 300
    private var todayKey: String = TimerEngine.currentDayKey()

    private enum Keys {
        static let todayKey = "todayKey"
        static let todaySittingSeconds = "todaySittingSeconds"
        static let todayStandingSeconds = "todayStandingSeconds"
    }

    init() {
        // Restore today's totals if they belong to today; otherwise start fresh.
        let defaults = UserDefaults.standard
        let savedDay = defaults.string(forKey: Keys.todayKey)
        if savedDay == todayKey {
            self.todaySittingSeconds = defaults.integer(forKey: Keys.todaySittingSeconds)
            self.todayStandingSeconds = defaults.integer(forKey: Keys.todayStandingSeconds)
        } else {
            persistTodayTotals()
        }
    }

    var formattedTime: String {
        let minutes = currentSeconds / 60
        let seconds = currentSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var stateLabel: String {
        switch state {
        case .sitting: return "Sit"
        case .standing: return "Stand"
        case .paused: return "Paused"
        }
    }

    /// The mode whose cycle is currently on the clock. When running, this is
    /// `state`; when paused, it's the mode the user paused from — so UI that
    /// needs the current cycle's duration (e.g. the progress ring) stays
    /// correct while paused instead of reverting to sitting.
    var activeMode: TimerState {
        state == .paused ? previousState : state
    }

    // MARK: - Controls

    func start() {
        guard !isRunning else { return }
        systemPausedAt = nil
        isRunning = true
        if state == .paused {
            state = previousState
        }
        startTimer()
    }

    func pause() {
        guard isRunning else { return }
        systemPausedAt = nil
        isRunning = false
        previousState = state
        state = .paused
        stopTimer()
    }

    /// Pause because the screen locked or the Mac slept. Unlike `pause()`,
    /// this one is undone automatically by `systemResume()`.
    func systemPause() {
        guard isRunning else { return }
        pause()
        systemPausedAt = Date()
        saveState()
    }

    /// Resume after unlock/wake — only if the system (not the user) paused.
    func systemResume() {
        guard state == .paused, let pausedAt = systemPausedAt else { return }
        if Date().timeIntervalSince(pausedAt) >= TimerEngine.freshCycleAfterAway {
            beginFreshSittingCycle()
        }
        start()
    }

    private func beginFreshSittingCycle() {
        previousState = .sitting
        currentSeconds = TimerEngine.sittingDuration
    }

    func toggleRunning() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    func switchNow() {
        stopTimer()
        advanceCycle()
        if isRunning {
            startTimer()
        }
        saveState()  // while paused, no @Published mode change fires the saver
    }

    func resetCurrent() {
        switch state {
        case .sitting: currentSeconds = TimerEngine.sittingDuration
        case .standing: currentSeconds = TimerEngine.standingDuration
        case .paused:
            currentSeconds = (previousState == .standing) ? TimerEngine.standingDuration : TimerEngine.sittingDuration
        }
        saveState()  // time-only change: persist now so external readers (Stream Deck) stay in sync
    }

    /// Nudges the current cycle's remaining time. Positive delta adds time, negative subtracts.
    /// Clamps at 1 second on the low end (never 0 or negative). No upper clamp.
    /// Does NOT change `state`, `previousState`, `isRunning`, or the running Timer — safe to call while running OR paused.
    /// `@Published` on `currentSeconds` propagates the update to the UI automatically.
    func adjustCurrentCycle(bySeconds delta: Int) {
        currentSeconds = max(1, currentSeconds + delta)
        saveState()
    }

    /// Sets the current cycle's remaining time to an absolute value in seconds.
    /// Clamps at 1 second on the low end (never 0 or negative). No upper clamp —
    /// caller is expected to have validated MM:SS input.
    /// Does NOT change `state`, `previousState`, `isRunning`, or the running Timer —
    /// safe to call while running OR paused. `@Published` on `currentSeconds`
    /// propagates the update to the UI automatically.
    func setCurrentCycleSeconds(_ seconds: Int) {
        currentSeconds = max(1, seconds)
        saveState()
    }

    // MARK: - Internal

    private func startTimer() {
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        rolloverTodayIfNeeded()
        if currentSeconds > 0 {
            // Credit the mode that owns this second, then tick down. Only
            // credit when seconds remain so we don't over-credit the outgoing
            // mode on the cycle boundary (see HI-01).
            switch state {
            case .sitting: todaySittingSeconds += 1
            case .standing: todayStandingSeconds += 1
            case .paused: break
            }
            currentSeconds -= 1
        } else {
            advanceCycle()
            onCycleComplete?()
        }
    }

    /// Moves to the other mode. Uses `activeMode` so a switch while paused in
    /// standing goes to sitting (it used to go to standing), and stays paused
    /// so "not running" always shows as paused.
    private func advanceCycle() {
        let next: TimerState = (activeMode == .standing) ? .sitting : .standing
        currentSeconds = (next == .standing) ? TimerEngine.standingDuration : TimerEngine.sittingDuration
        previousState = next
        if state != .paused {
            state = next
        }
    }

    // MARK: - Daily totals

    private static func currentDayKey() -> String {
        let f = DateFormatter()
        f.calendar = .current
        f.locale = .current
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    func rolloverTodayIfNeeded() {
        let now = TimerEngine.currentDayKey()
        guard now != todayKey else { return }
        todayKey = now
        todaySittingSeconds = 0
        todayStandingSeconds = 0
        persistTodayTotals()
    }

    func resetTodayTotals() {
        todaySittingSeconds = 0
        todayStandingSeconds = 0
        persistTodayTotals()
    }

    private func persistTodayTotals() {
        let d = UserDefaults.standard
        d.set(todayKey, forKey: Keys.todayKey)
        d.set(todaySittingSeconds, forKey: Keys.todaySittingSeconds)
        d.set(todayStandingSeconds, forKey: Keys.todayStandingSeconds)
    }

    // MARK: - Persistence

    struct PersistedState: Codable {
        let state: TimerState          // the active mode (never .paused on disk)
        let currentSeconds: Int
        let isRunning: Bool
        let savedAt: Date
        let wasPaused: Bool?           // optional for backward compat with pre-kgx state.json
        let systemPausedAt: Date?      // set only for a lock/sleep pause; optional for old files

        enum CodingKeys: String, CodingKey {
            case state, currentSeconds, isRunning, savedAt, wasPaused, systemPausedAt
        }
    }

    private var stateFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("StandingDeskTimer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }

    func saveState() {
        let ps = PersistedState(
            state: state == .paused ? previousState : state,
            currentSeconds: currentSeconds,
            isRunning: isRunning,
            savedAt: Date(),
            wasPaused: state == .paused,
            systemPausedAt: systemPausedAt
        )
        if let data = try? JSONEncoder().encode(ps) {
            // Atomic, so the Stream Deck plugin never reads a half-written file.
            try? data.write(to: stateFileURL, options: .atomic)
        }
        persistTodayTotals()
    }

    func restoreState() {
        guard let data = try? Data(contentsOf: stateFileURL),
              let ps = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            start()  // first launch: run by default
            return
        }

        // Adjust for time elapsed while app was closed.
        let elapsed = Int(Date().timeIntervalSince(ps.savedAt))
        var restoredState = ps.state
        var adjustedSeconds = ps.currentSeconds

        if ps.isRunning && elapsed > 0 {
            // Walk forward through cycles until the remaining elapsed time
            // fits within the current cycle. Each iteration consumes one
            // full cycle. Bounded by elapsed / standingDuration iterations.
            // We do NOT fire onCycleComplete — silent advance only, to avoid
            // queueing many missed notifications.
            var remaining = elapsed
            while remaining >= adjustedSeconds {
                remaining -= adjustedSeconds
                switch restoredState {
                case .sitting:
                    restoredState = .standing
                    adjustedSeconds = TimerEngine.standingDuration
                case .standing:
                    restoredState = .sitting
                    adjustedSeconds = TimerEngine.sittingDuration
                case .paused:
                    // saveState never writes .paused as `state`, but handle defensively.
                    restoredState = .standing
                    adjustedSeconds = TimerEngine.standingDuration
                }
            }
            adjustedSeconds -= remaining
        }

        state = restoredState
        previousState = restoredState
        currentSeconds = adjustedSeconds
        isRunning = false

        // A manual pause survives a relaunch. Anything else — it was running,
        // or the system paused it for lock/sleep — runs again, so the app is
        // never silently stopped after login. Away 5+ min → fresh sit cycle.
        let manuallyPaused = ps.wasPaused == true && ps.systemPausedAt == nil
        if manuallyPaused {
            state = .paused
            return
        }
        let awaySince = ps.systemPausedAt ?? ps.savedAt
        if Date().timeIntervalSince(awaySince) >= TimerEngine.freshCycleAfterAway {
            state = .sitting
            beginFreshSittingCycle()
        }
        start()
    }
}
