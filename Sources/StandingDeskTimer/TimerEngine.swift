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

/// Correcting posture keeps the countdown. Changing posture when due starts a fresh interval.
enum Posture: String, Codable, CaseIterable {
    case sitting
    case standing

    var title: String { self == .sitting ? "Sitting" : "Standing" }
    var alternative: String { self == .sitting ? "Stand instead" : "Sit instead" }
}

enum PauseReason: String, Codable { case manual, timed, meeting, system }

/// Only tick() advances time. The app supplies a single heartbeat, tests supply a clock.
/// Timer callbacks can be late, so both phases use the same deadline.
final class TimerEngine: ObservableObject {
    static let deskDuration = 1500
    static let awayDuration = 300
    static let snoozeMinutes = [5, 10, 15]
    static let awayThreshold = 300
    private static let legacyReminderDelay = 600
    static let meetingGrace = 60
    static let meetingCaption = "Paused for a meeting"
    static let undoSeconds: TimeInterval = 10

    // Keep an early start reversible only during this uninterrupted break.
    private struct DeskInterval {
        let deadline: Date
        let duration: Int
        let snoozed: Bool
        let posture: Posture
        let quietUntil: Date?
        let expires: Date
    }
    private var undoInterval: DeskInterval?

    @Published private(set) var state: TimerState = .desk
    @Published private(set) var currentSeconds = deskDuration
    @Published private(set) var posture: Posture = .sitting
    @Published private(set) var pauseReason: PauseReason?
    @Published private(set) var reminderVisible = false
    @Published private(set) var breakHidden = false
    @Published private(set) var pausedUntil: Date?
    @Published private(set) var snoozed = false
    private(set) var intervalSeconds = deskDuration
    private(set) var deadline: Date?
    private var previousState: TimerState = .desk
    private var systemPausedAt: Date?
    private var meeting = false
    private var ignoreThisMeeting = false
    private var idleSince = Date.distantPast
    private var quietUntil: Date?
    // Zero is the first reminder, a positive overtime schedules a silent return,
    // and nil means the reminder was dismissed.
    @Published private var nextReminder: Int? = 0
    private let stateFileURL: URL
    var now: () -> Date = Date.init
    var onPhaseDue: (() -> Void)?
    var onSaveFailure: (() -> Void)?

    init(stateFileURL: URL = TimerEngine.defaultStateFileURL) {
        self.stateFileURL = stateFileURL
    }

    var activeMode: TimerState { state == .paused ? previousState : state }
    var isRunning: Bool { state != .paused }
    var isOvertime: Bool { currentSeconds <= 0 }
    var isBreakDue: Bool { state == .desk && isOvertime }
    var reminderDismissed: Bool { isBreakDue && nextReminder == nil }
    var canUndoBreak: Bool {
        guard state == .away, let undoInterval else { return false }
        return now() < undoInterval.expires
    }
    var formattedTime: String { Self.clock(currentSeconds) }
    var menuBarTime: String { (currentSeconds < 0 ? "+" : "") + formattedTime }
    var opposite: Posture { posture == .sitting ? .standing : .sitting }
    var postureAction: String {
        if isBreakDue { return posture.alternative }
        return posture == .sitting ? "Stand up" : "Sit down"
    }
    var caption: String {
        switch pauseReason {
        case .meeting: return Self.meetingCaption
        case .timed: return "Paused until " + (pausedUntil?.formatted(date: .omitted, time: .shortened) ?? "")
        case .manual, .system: return activeMode == .desk ? "Desk timer paused" : "Break paused"
        case nil: break
        }
        if state == .away { return isOvertime ? "Break complete" : "Break remaining" }
        if reminderDismissed { return "Reminder dismissed" }
        if isBreakDue { return "Time to move" }
        return snoozed ? "Reminder in" : "Next break in"
    }

    /// Cards use elapsed words after zero. The menu bar adds its own sign.
    static func clock(_ seconds: Int) -> String {
        let t = seconds.magnitude
        if t >= 3600 { return String(format: "%d:%02d:%02d", Int(t/3600), Int(t/60%60), Int(t%60)) }
        return String(format: "%02d:%02d", Int(t/60), Int(t%60))
    }

    /// How long ago a phase ended, in words: "just now", "3 min ago", "1 h 5 min ago".
    static func ago(_ seconds: Int) -> String {
        let t = max(0, -seconds)
        if t < 60 { return "just now" }
        if t < 3600 { return "\(t / 60) min ago" }
        return "\(t / 3600) h \(t / 60 % 60) min ago"
    }

    static func spokenTime(_ seconds: Int) -> String {
        let t = seconds.magnitude
        let m = t / 60, s = t % 60
        let minutes = m == 0 ? "" : "\(m) minute\(m == 1 ? "" : "s") "
        let time = minutes + "\(s) second\(s == 1 ? "" : "s")"
        return seconds < 0 ? time + " elapsed" : time
    }

    var statusDescription: String {
        let place = activeMode == .desk ? posture.title : "Away"
        let time = currentSeconds < 0 && activeMode == .desk
            ? Self.spokenTime(-currentSeconds) + " overdue" : Self.spokenTime(currentSeconds)
        return "Stanza, \(place), \(caption), \(time)"
    }

    func setPosture(_ new: Posture) {
        guard posture != new else { return }
        posture = new
        // A correction during work keeps the interval. Accepting a due prompt resets it.
        if isBreakDue { backToDesk() } else { saveState() }
    }

    func keyPress() {
        if isBreakDue { takeBreak() }
        else if state == .away { backToDesk() }
        else if isRunning { pause() }
        else { start() }
    }

    func takeBreak() {
        guard state == .desk else { return }
        let date = now()
        let previous = deadline.flatMap { end in
            end > date ? DeskInterval(deadline: end, duration: intervalSeconds, snoozed: snoozed,
                                      posture: posture, quietUntil: quietUntil,
                                      expires: date.addingTimeInterval(Self.undoSeconds)) : nil
        }
        begin(.away, seconds: Self.awayDuration)
        undoInterval = previous
    }

    func undoBreak() {
        guard canUndoBreak, let previous = undoInterval else { return }
        let remaining = Int(previous.deadline.timeIntervalSince(now()).rounded(.up))
        state = .desk
        previousState = .desk
        breakHidden = false
        resetClock(remaining)
        deadline = previous.deadline
        intervalSeconds = previous.duration
        posture = previous.posture
        snoozed = previous.snoozed
        quietUntil = previous.quietUntil
        reconcilePause()
        saveState()
    }

    func showBreakTimer() {
        guard state == .away, breakHidden else { return }
        breakHidden = false
        saveState()
    }

    func backToDesk() { begin(.desk, seconds: Self.deskDuration) }

    private func begin(_ mode: TimerState, seconds: Int, hidden: Bool = false) {
        state = mode
        previousState = mode
        pauseReason = nil
        pausedUntil = nil
        breakHidden = hidden
        resetClock(seconds)
        if mode == .away { intervalSeconds = Self.awayDuration }
        reconcilePause()
        saveState()
    }

    private func resetClock(_ seconds: Int) {
        undoInterval = nil
        currentSeconds = seconds
        intervalSeconds = seconds
        deadline = isRunning ? now().addingTimeInterval(Double(seconds)) : nil
        idleSince = now()
        snoozed = false
        quietUntil = nil
        reminderVisible = false
        nextReminder = 0
    }

    func restartTimer() {
        resetClock(activeMode == .away ? Self.awayDuration : Self.deskDuration)
        saveState()
    }

    func snooze(minutes: Int = 5) {
        guard isBreakDue else { return }
        resetClock(minutes * 60)
        snoozed = true
        saveState()
    }

    func dismiss() {
        if activeMode == .away { breakHidden = true }
        else { nextReminder = nil }
        reminderVisible = false
        saveState()
    }

    func pause(minutes: Int? = nil) {
        pausedUntil = minutes.map { now().addingTimeInterval(Double($0) * 60) }
        freeze(minutes == nil ? .manual : .timed)
        saveState()
    }

    private func freeze(_ reason: PauseReason) {
        undoInterval = nil
        if isRunning {
            if let deadline { currentSeconds = Int(deadline.timeIntervalSince(now()).rounded(.up)) }
            previousState = state
            state = .paused
            deadline = nil
        }
        reminderVisible = false
        pauseReason = reason
    }

    /// Explicit resume overrides this meeting only. Timed pauses never override a call.
    func start() {
        guard !isRunning else { return }
        if pauseReason == .meeting { ignoreThisMeeting = true }
        pausedUntil = nil
        pauseReason = nil
        reconcilePause()
        saveState()
    }

    func setMeeting(_ active: Bool) {
        guard active != meeting else { return }
        meeting = active
        if !active { ignoreThisMeeting = false }
        reconcilePause()
        saveState()
    }

    func systemPause(idleSeconds: TimeInterval = 0) {
        guard systemPausedAt == nil else { return }
        undoInterval = nil
        let prior = min(max(0, idleSeconds), max(0, now().timeIntervalSince(idleSince)))
        systemPausedAt = now().addingTimeInterval(isRunning ? -prior : 0)
        reconcilePause()
        saveState()
    }

    func systemResume() {
        guard let since = systemPausedAt else { return }
        systemPausedAt = nil
        if pauseReason == .system && now().timeIntervalSince(since) >= Double(Self.awayThreshold) {
            resetClock(Self.deskDuration)
        }
        reconcilePause()
        saveState()
    }

    private func reconcilePause() {
        guard pauseReason != .manual && pauseReason != .timed else { return }
        if activeMode == .desk && systemPausedAt != nil { freeze(.system) }
        else if meeting && !ignoreThisMeeting { freeze(.meeting) }
        else if state == .paused {
            if pauseReason == .meeting && activeMode == .desk {
                quietUntil = now().addingTimeInterval(Double(Self.meetingGrace))
            }
            state = previousState
            pauseReason = nil
            idleSince = now()
            deadline = now().addingTimeInterval(Double(currentSeconds))
        }
    }

    /// idle is the macOS session counter, never the events themselves.
    func tick(idle: TimeInterval = 0, displayHeld: Bool = false, locked: Bool = false) {
        let date = now()
        if pauseReason == .timed, let until = pausedUntil, date >= until {
            pausedUntil = nil
            pauseReason = nil
            reconcilePause()
            saveState()
        }
        guard isRunning, let deadline else { return }
        let before = currentSeconds
        let remaining = Int(deadline.timeIntervalSince(date).rounded(.up))
        if before != remaining { currentSeconds = remaining }
        if state == .away {
            guard !locked, systemPausedAt == nil else { return }
            if remaining <= 0 {
                if remaining < 0 && idle < date.timeIntervalSince(deadline) {
                    backToDesk()
                } else if before > 0 && remaining > -5 { onPhaseDue?() }
            }
            return
        }
        // Once presented, the reminder needs an explicit response, even during quiet reading.
        guard !locked, !reminderVisible else { return }
        if displayHeld { idleSince = date }
        let absent = min(idle, date.timeIntervalSince(idleSince))
        if absent >= Double(Self.awayThreshold) {
            begin(.away, seconds: Self.awayDuration - Int(absent), hidden: true)
            return
        }
        guard remaining <= 0,
              let threshold = nextReminder, -remaining >= threshold,
              absent < 60, date >= (quietUntil ?? .distantPast) else { return }
        reminderVisible = true
        if threshold == 0 {
            // Repeat silently if a pause or relaunch interrupts this reminder.
            nextReminder = 1
            onPhaseDue?()
        }
        saveState()
    }

    // MARK: - State file (backwards compatible with pre-0c280cf saves)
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
    }

    static var defaultStateFileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StandingDeskTimer/state.json")
    }

    func saveState(appRunning: Bool = true) {
        let ps = PersistedState(state: activeMode, currentSeconds: currentSeconds,
            isRunning: isRunning, savedAt: now(), wasPaused: !isRunning,
            systemPausedAt: systemPausedAt, posture: posture, intervalSeconds: intervalSeconds,
            pauseReason: pauseReason, pausedUntil: pausedUntil, deadline: deadline,
            nextReminder: nextReminder ?? -1, breakHidden: breakHidden, snoozed: snoozed,
            appRunning: appRunning)
        do {
            try FileManager.default.createDirectory(at: stateFileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(ps).write(to: stateFileURL, options: .atomic)
        } catch { onSaveFailure?() }
    }

    @discardableResult
    func restoreState() -> Bool {
        guard FileManager.default.fileExists(atPath: stateFileURL.path) else {
            resetClock(Self.deskDuration)
            return false
        }
        do {
            let ps = try JSONDecoder().decode(PersistedState.self, from: Data(contentsOf: stateFileURL))
            let date = now()
            posture = ps.posture ?? .sitting
            previousState = ps.state == .away ? .away : .desk
            state = previousState
            currentSeconds = ps.currentSeconds
            intervalSeconds = ps.intervalSeconds ?? (state == .away ? Self.awayDuration : Self.deskDuration)
            snoozed = ps.snoozed ?? false
            breakHidden = ps.breakHidden ?? false
            // The old app never recorded dismissals. Give an overdue migration
            // one silent follow-up ten minutes after upgrade, never an alert on launch.
            nextReminder = ps.nextReminder ?? (currentSeconds > 0 ? 0 : Self.legacyReminderDelay - currentSeconds)
            if nextReminder == -1 { nextReminder = nil }
            idleSince = date
            if ps.wasPaused == true {
                let reason = ps.pauseReason ?? (ps.systemPausedAt == nil ? .manual : .system)
                if reason == .manual || (reason == .timed && (ps.pausedUntil ?? .distantPast) > date) {
                    pausedUntil = ps.pausedUntil
                    freeze(reason)
                    return true
                }
                if reason == .meeting { quietUntil = date.addingTimeInterval(Double(Self.meetingGrace)) }
            }
            let gone = date.timeIntervalSince(ps.systemPausedAt ?? ps.savedAt)
            if gone >= Double(Self.awayThreshold) {
                resetClock(Self.deskDuration)
            } else {
                let fallback = (ps.isRunning ? ps.savedAt : date).addingTimeInterval(Double(currentSeconds))
                deadline = ps.deadline ?? fallback
                currentSeconds = Int((deadline ?? fallback).timeIntervalSince(date).rounded(.up))
            }
            return true
        } catch {
            resetClock(Self.deskDuration)
            onSaveFailure?()
            return false
        }
    }
}
