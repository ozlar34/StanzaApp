import Foundation
import Combine

/// The phase on the clock. Raw values are the names older versions wrote to
/// state.json (and the Stream Deck plugin reads): "standing" was always the
/// 5-minute break, never working at a raised desk. That is `Posture`.
enum TimerState: String, Codable {
    case desk = "sitting"
    case away = "standing"
    case paused
}

/// How you work at the desk. Changing it never touches the timer.
enum Posture: String, Codable, CaseIterable {
    case sitting
    case standing

    var title: String { self == .sitting ? "Sitting" : "Standing" }
}

/// One clock: 25 min at the desk, 5 min away. At zero it counts on as
/// overtime ("+01:23") until you switch.
class TimerEngine: ObservableObject {
    static let deskDuration = 1500  // 25 minutes
    static let awayDuration = 300   // 5 minutes
    static let snoozeDuration = 300 // "Remind in 5 min"

    @Published private(set) var state: TimerState = .desk
    @Published private(set) var currentSeconds: Int = deskDuration
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var posture: Posture = .sitting

    /// Full length of the interval on the clock, for the Stream Deck ring.
    private(set) var intervalSeconds: Int = deskDuration

    /// This break was noticed (5 min without input), not chosen: no card.
    private(set) var breakWasDetected = false

    /// The clock just reached zero. `state` says which phase ran out.
    var onPhaseDue: (() -> Void)?

    /// Set by AppDelegate. Seconds since the last keyboard or mouse input.
    var secondsSinceInput: () -> TimeInterval = { .infinity }
    var isSessionLocked: () -> Bool = { false }
    /// Replaced in tests.
    var now: () -> Date = { Date() }

    private var timer: Timer?
    private var previousState: TimerState = .desk

    /// Set when the system (screen lock, sleep) paused the timer, not the user.
    /// Only a system pause auto-resumes; a manual pause stays paused.
    private var systemPausedAt: Date?

    /// When the running break reaches zero. A break follows the wall clock, so
    /// it stays right while the display or the Mac sleeps.
    private var breakEndsAt: Date?

    /// When the clock last started (start, resume, phase switch). Idle time
    /// before this was never on the clock, so away detection must not count it.
    private(set) var clockStartedAt: Date?

    /// Gone this long = a full break, so the next desk interval starts fresh.
    static let awayThreshold = 300

    private let stateFileURL: URL

    init(stateFileURL: URL = TimerEngine.defaultStateFileURL) {
        self.stateFileURL = stateFileURL
    }

    var formattedTime: String { Self.clock(currentSeconds) }

    /// The one time format: MM:SS, minutes may pass 59, "+" after zero.
    static func clock(_ seconds: Int) -> String {
        let t = abs(seconds)
        return (seconds < 0 ? "+" : "") + String(format: "%02d:%02d", t / 60, t % 60)
    }

    var isOvertime: Bool { currentSeconds <= 0 }

    /// The phase on the clock, also while paused.
    var activeMode: TimerState { state == .paused ? previousState : state }

    /// Desk time is up and the clock is running: time for a break.
    var isBreakDue: Bool { state == .desk && isOvertime }

    // MARK: - Controls

    func start() {
        guard !isRunning else { return }
        systemPausedAt = nil
        isRunning = true
        if state == .paused { state = previousState }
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

    func toggleRunning() {
        if isRunning { pause() } else { start() }
    }

    /// Hotkey / Stream Deck key: the obvious next step. Break due → take it,
    /// away → back to desk, otherwise pause or resume.
    func keyPress() {
        if isBreakDue {
            takeBreak()
        } else if state == .away {
            backToDesk()
        } else {
            toggleRunning()
        }
    }

    func takeBreak() { begin(.away, seconds: Self.awayDuration) }

    func backToDesk() { begin(.desk, seconds: Self.deskDuration) }

    func setPosture(_ new: Posture) {
        guard new != posture else { return }
        posture = new
        saveState()
    }

    /// "Remind in 5 min", counted from now, not from when the time ran out.
    func snooze() {
        guard activeMode == .desk else { return }
        setClock(Self.snoozeDuration)
        saveState()
    }

    func restartTimer() {
        setClock(activeMode == .away ? Self.awayDuration : Self.deskDuration)
        saveState()
    }

    // MARK: - Away without telling the app

    /// The screen locked or the Mac slept. A break simply goes on; desk time
    /// freezes until `systemResume()`.
    func systemPause() {
        guard isRunning, state == .desk else { return }
        pause()
        systemPausedAt = now()
        saveState()
    }

    /// Unlocked or awake again. Does nothing after a manual pause.
    func systemResume() {
        guard state == .paused, let pausedAt = systemPausedAt else { return }
        if now().timeIntervalSince(pausedAt) >= TimeInterval(Self.awayThreshold) {
            previousState = .desk
            setClock(Self.deskDuration)
        }
        start()
    }

    /// No input for `idleSeconds` at the desk: you already left. The break is
    /// backdated to when you did, so after 5 minutes it is complete at 00:00.
    func detectBreak(idleSeconds: Int) {
        guard state == .desk else { return }
        begin(.away, seconds: Self.awayDuration - idleSeconds, detected: true)
    }

    // MARK: - Internal

    private func begin(_ phase: TimerState, seconds: Int, detected: Bool = false) {
        stopTimer()
        systemPausedAt = nil
        breakWasDetected = detected
        previousState = phase
        state = phase
        isRunning = true
        setClock(seconds)
        intervalSeconds = phase == .away ? Self.awayDuration : Self.deskDuration
        startTimer()
        saveState()
    }

    private func setClock(_ seconds: Int) {
        currentSeconds = seconds
        intervalSeconds = max(1, seconds)
        breakEndsAt = now().addingTimeInterval(TimeInterval(seconds))
    }

    private func startTimer() {
        clockStartedAt = now()
        breakEndsAt = now().addingTimeInterval(TimeInterval(currentSeconds))
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func tick() {
        switch state {
        case .desk:
            currentSeconds -= 1
            if currentSeconds == 0 { onPhaseDue?() }
        case .away:
            guard let breakEndsAt else { return }
            let before = currentSeconds
            currentSeconds = Int(breakEndsAt.timeIntervalSince(now()).rounded())
            if before > 0 && currentSeconds <= 0 {
                // Much later than zero = the Mac slept through it: no late chime.
                if currentSeconds > -5 { onPhaseDue?() }
            } else if currentSeconds < 0 {
                // Break over: the first input after zero means you are back.
                let idle = secondsSinceInput()
                if idle < 2, idle < TimeInterval(-currentSeconds), !isSessionLocked() { backToDesk() }
            }
        case .paused:
            break
        }
    }

    // MARK: - Persistence

    /// Fields after `savedAt` are optional so files from older versions load.
    struct PersistedState: Codable {
        let state: TimerState          // the phase (never .paused on disk)
        let currentSeconds: Int
        let isRunning: Bool
        let savedAt: Date
        let wasPaused: Bool?
        let systemPausedAt: Date?      // set only for a lock/sleep pause
        let posture: Posture?
        let intervalSeconds: Int?
    }

    static var defaultStateFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("StandingDeskTimer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }

    func saveState() {
        let ps = PersistedState(
            state: activeMode,
            currentSeconds: currentSeconds,
            isRunning: isRunning,
            savedAt: now(),
            wasPaused: state == .paused,
            systemPausedAt: systemPausedAt,
            posture: posture,
            intervalSeconds: intervalSeconds
        )
        if let data = try? JSONEncoder().encode(ps) {
            // Atomic, so the Stream Deck plugin never reads a half-written file.
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }

    /// Picks up where the last run stopped. Returns true when desk time ran
    /// out while the app was closed, so that reminder is still owed.
    func restoreState() -> Bool {
        guard let data = try? Data(contentsOf: stateFileURL),
              let ps = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            start()  // first launch: run by default
            return false
        }
        posture = ps.posture ?? .sitting
        let phase: TimerState = ps.state == .away ? .away : .desk
        state = phase
        previousState = phase
        currentSeconds = ps.currentSeconds
        intervalSeconds = ps.intervalSeconds
            ?? (phase == .away ? Self.awayDuration : Self.deskDuration)

        // A manual pause survives a relaunch. Anything else runs again, so the
        // app is never silently stopped after login.
        if ps.wasPaused == true && ps.systemPausedAt == nil {
            state = .paused
            return false
        }
        let gone = max(0, Int(now().timeIntervalSince(ps.systemPausedAt ?? ps.savedAt)))
        if gone >= Self.awayThreshold {
            state = .desk
            previousState = .desk
            setClock(Self.deskDuration)
        } else if phase == .away || ps.isRunning {
            currentSeconds -= gone  // a locked desk timer was frozen; all else ran on
        }
        start()
        return state == .desk && ps.currentSeconds > 0 && currentSeconds <= 0
    }
}
