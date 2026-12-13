import Foundation
import Combine

enum TimerState: String, Codable {
    case sitting
    case standing
    case paused
}

class TimerEngine: ObservableObject {
    static let sittingDuration = 1500  // 25 minutes
    static let standingDuration = 300  // 5 minutes "up": stand and move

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

    /// Seconds sat since the last time the user stood (or was away 5+ min).
    /// Unlike `currentSeconds`, a snooze does not reset it, so the stand card
    /// can say "Sitting 40 min straight" after a snooze chain.
    @Published private(set) var sittingStreakSeconds: Int = 0

    var onCycleComplete: (() -> Void)?

    private var timer: Timer?
    private var previousState: TimerState = .sitting

    /// Set when the system (screen lock, sleep) paused the timer, not the user.
    /// Only a system pause auto-resumes; a manual pause stays paused.
    private var systemPausedAt: Date?

    /// Away at least this long → resume into a fresh sitting cycle, because
    /// being away already counted as a break.
    static let freshCycleAfterAway: TimeInterval = 300

    /// Sitting overtime this long → alert one more time. One alert at 0 is
    /// easy to miss; one reminder catches that without nagging every minute.
    static let sitReminderAfter = 600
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
        let total = abs(currentSeconds)
        let mmss = String(format: "%02d:%02d", total / 60, total % 60)
        return currentSeconds < 0 ? "+" + mmss : mmss
    }

    /// The phase's time is up and the user has not switched yet. The timer
    /// keeps counting (negative = overtime) and keeps crediting the mode the
    /// user is really in — a phase never switches on its own.
    var isOvertime: Bool { currentSeconds <= 0 }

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

    /// No keyboard/mouse input for `idleSeconds` → the user left the desk
    /// without locking (e.g. breakfast). Pause as if they locked the screen
    /// when they left: the idle time is taken back from today's totals, and
    /// `systemPausedAt` is backdated so `systemResume()` sees the real absence.
    func idlePause(idleSeconds: Int) {
        guard isRunning else { return }
        let mode = state
        pause()
        switch mode {
        case .sitting:
            todaySittingSeconds = max(0, todaySittingSeconds - idleSeconds)
            sittingStreakSeconds = max(0, sittingStreakSeconds - idleSeconds)
        case .standing:
            todayStandingSeconds = max(0, todayStandingSeconds - idleSeconds)
        case .paused: break
        }
        systemPausedAt = Date().addingTimeInterval(-TimeInterval(idleSeconds))
        saveState()
    }

    /// When the clock last started (start, resume, phase switch). Idle time
    /// before this was never credited, so away detection must not count it.
    private(set) var clockStartedAt: Date?

    /// Paused by lock, sleep or idle — not by the user.
    var isSystemPaused: Bool { state == .paused && systemPausedAt != nil }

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
        sittingStreakSeconds = 0  // being away counted as a break
    }

    /// Hotkey / Stream Deck key. During sitting overtime the press means "I
    /// stood up"; during the whole up phase it means "I'm back" (sit down),
    /// also before 0:00. Otherwise it pauses or resumes. The popover's pause
    /// button calls `toggleRunning()` and always pauses.
    func keyPress() {
        if isRunning && (isOvertime || state == .standing) {
            switchNow()
        } else {
            toggleRunning()
        }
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

    /// Gives the current phase `seconds` more, counted from now when in
    /// overtime (`adjustCurrentCycle` would subtract the overtime first).
    func snooze(bySeconds seconds: Int) {
        currentSeconds = max(0, currentSeconds) + seconds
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
        clockStartedAt = Date()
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
        // Credit the mode the user is in, then count down — past zero into
        // overtime. The switch waits for the user to confirm it, so standing
        // time is only counted once they actually stand.
        switch state {
        case .sitting:
            todaySittingSeconds += 1
            sittingStreakSeconds += 1
        case .standing: todayStandingSeconds += 1
        case .paused: break
        }
        currentSeconds -= 1
        if currentSeconds == 0
            || (state == .sitting && currentSeconds == -TimerEngine.sitReminderAfter) {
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
        if next == .standing { sittingStreakSeconds = 0 }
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
        let sittingStreakSeconds: Int? // optional for old files

        enum CodingKeys: String, CodingKey {
            case state, currentSeconds, isRunning, savedAt, wasPaused, systemPausedAt, sittingStreakSeconds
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
            systemPausedAt: systemPausedAt,
            sittingStreakSeconds: sittingStreakSeconds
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

        // Adjust for time elapsed while the app was closed. Phases never
        // switch on their own, so the time just runs on (into overtime).
        // saveState never writes .paused as `state`; map it defensively.
        let elapsed = Int(Date().timeIntervalSince(ps.savedAt))
        let restoredState: TimerState = (ps.state == .standing) ? .standing : .sitting
        var adjustedSeconds = ps.currentSeconds
        if ps.isRunning && elapsed > 0 {
            adjustedSeconds -= elapsed
        }

        state = restoredState
        previousState = restoredState
        currentSeconds = adjustedSeconds
        isRunning = false
        // A sitting streak keeps growing while the app was closed and running.
        let closedSitting = ps.isRunning && restoredState == .sitting ? max(0, elapsed) : 0
        sittingStreakSeconds = (ps.sittingStreakSeconds ?? 0) + closedSitting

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
