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

    var onCycleComplete: (() -> Void)?

    private var timer: Timer?
    private var previousState: TimerState = .sitting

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

    // MARK: - Controls

    func start() {
        guard !isRunning else { return }
        isRunning = true
        if state == .paused {
            state = previousState
        }
        startTimer()
    }

    func pause() {
        guard isRunning else { return }
        isRunning = false
        previousState = state
        state = .paused
        stopTimer()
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
    }

    func resetCurrent() {
        switch state {
        case .sitting: currentSeconds = TimerEngine.sittingDuration
        case .standing: currentSeconds = TimerEngine.standingDuration
        case .paused: currentSeconds = TimerEngine.sittingDuration
        }
    }

    /// Nudges the current cycle's remaining time. Positive delta adds time, negative subtracts.
    /// Clamps at 1 second on the low end (never 0 or negative). No upper clamp.
    /// Does NOT change `state`, `previousState`, `isRunning`, or the running Timer — safe to call while running OR paused.
    /// `@Published` on `currentSeconds` propagates the update to the UI automatically.
    func adjustCurrentCycle(bySeconds delta: Int) {
        currentSeconds = max(1, currentSeconds + delta)
    }

    // MARK: - Internal

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        if currentSeconds > 0 {
            currentSeconds -= 1
        } else {
            advanceCycle()
            onCycleComplete?()
        }
    }

    private func advanceCycle() {
        switch state {
        case .sitting, .paused:
            state = .standing
            currentSeconds = TimerEngine.standingDuration
        case .standing:
            state = .sitting
            currentSeconds = TimerEngine.sittingDuration
        }
        previousState = state
    }

    // MARK: - Persistence

    struct PersistedState: Codable {
        let state: TimerState
        let currentSeconds: Int
        let isRunning: Bool
        let savedAt: Date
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
            savedAt: Date()
        )
        if let data = try? JSONEncoder().encode(ps) {
            try? data.write(to: stateFileURL)
        }
    }

    func restoreState() {
        guard let data = try? Data(contentsOf: stateFileURL),
              let ps = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }

        // Adjust for time elapsed while app was closed
        let elapsed = Int(Date().timeIntervalSince(ps.savedAt))
        var adjustedSeconds = ps.currentSeconds

        if ps.isRunning {
            adjustedSeconds = max(0, ps.currentSeconds - elapsed)
        }

        state = ps.state
        previousState = ps.state
        currentSeconds = adjustedSeconds
        isRunning = false  // Always start paused; user must re-engage
    }
}
