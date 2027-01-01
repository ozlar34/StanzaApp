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

/// Changing posture keeps the current countdown.
enum Posture: String, Codable {
    case sitting
    case standing

    var title: String { self == .sitting ? "Sitting" : "Standing" }
    var opposite: Posture { self == .sitting ? .standing : .sitting }
}

enum PauseReason: String, Codable { case manual, timed, meeting, system }

/// The app supplies a heartbeat, tests supply a clock. Both phases use a deadline
/// so delayed callbacks and actions between ticks agree on the time remaining.
final class TimerEngine: ObservableObject {
    static let deskDuration = 1500
    static let awayDuration = 300
    static let longBreakDuration = 900
    static let snoozeMinutes = [5, 10, 15]
    static let breakMinutes = [2, 5, 15]
    static let awayThreshold = TimeInterval(awayDuration)
    static let meetingGrace = 60
    static let meetingCaption = "Paused for a meeting"
    static let undoSeconds: TimeInterval = 10

    // Keep an early start reversible only during this uninterrupted break.
    private struct DeskInterval {
        let deadline: Date
        let duration: Int
        let snoozed: Bool
        let posture: Posture
        let rhythm: PostureRhythm
        let sessionCompleted: Bool
        let quietUntil: Date?
        let expires: Date
    }
    private var undoInterval: DeskInterval?

    @Published private(set) var activeMode: TimerState = .desk
    @Published private(set) var currentSeconds = deskDuration
    @Published private(set) var posture: Posture = .sitting
    @Published private(set) var pauseReason: PauseReason?
    @Published private(set) var reminderVisible = false
    /// An absence that already counted as a break needs no screen.
    @Published private(set) var breakHidden = false
    /// This break continues without its screen, because Stanza hung while showing it.
    @Published private(set) var breakUncovered = false
    @Published private(set) var pausedUntil: Date?
    @Published private(set) var snoozed = false
    @Published private(set) var oneThing = OneThing()
    @Published private(set) var rhythm = PostureRhythm()
    @Published private(set) var sessionCompleted = false
    @Published private(set) var isLongBreak = false
    @Published private(set) var pendingPosture: Posture?
    @Published private(set) var skipNextSwitch = false
    private(set) var intervalSeconds = deskDuration
    private(set) var deadline: Date?
    private var systemPausedAt: Date?
    private var meeting = false
    private var ignoreThisMeeting = false
    private var idleSince = Date.distantPast
    private var quietUntil: Date?
    // Zero is the first reminder, a positive overtime schedules a silent return,
    // and nil means the reminder was closed.
    @Published private var nextReminder: Int? = 0
    private let stateFileURL: URL
    var now: () -> Date = Date.init
    var onPhaseDue: (() -> Void)?
    var onSaveFailure: (() -> Void)?

    init(stateFileURL: URL = TimerEngine.defaultStateFileURL) {
        self.stateFileURL = stateFileURL
    }

    var state: TimerState { isRunning ? activeMode : .paused }
    var isRunning: Bool { pauseReason == nil }
    var isOvertime: Bool { currentSeconds <= 0 }
    var isBreakDue: Bool { state == .desk && isOvertime }
    /// Only holding for three seconds ends a running break. After that the next input does.
    var breakRunning: Bool { state == .away && secondsRemaining(at: now()) > 0 }
    var reminderDismissed: Bool { isBreakDue && nextReminder == nil }
    /// A card or a chime can come with the next tick.
    var isAboutToPrompt: Bool {
        // Use the time of now, because the last tick can be late.
        if pauseReason == .timed { return pausedUntil.map { $0.timeIntervalSince(now()) <= 1 } ?? false }
        guard isRunning, !reminderVisible, secondsRemaining(at: now()) <= 1 else { return false }
        return activeMode == .desk ? nextReminder != nil : currentSeconds > 0
    }
    var canUndoBreak: Bool {
        guard state == .away, let undoInterval else { return false }
        return now() < undoInterval.expires
    }
    /// Non-nil during a break when the next desk session switches to a different posture.
    var nextPostureChange: Posture? {
        guard activeMode == .away, !skipNextSwitch else { return nil }
        return pendingPosture
    }
    var canTogglePostureSwitch: Bool {
        activeMode == .away && pendingPosture != nil
    }

    private var deskDeadlineReached: Bool {
        state == .desk && (deadline.map { $0 <= now() } ?? isOvertime)
    }

    private func secondsRemaining(at date: Date) -> Int {
        guard let deadline else { return currentSeconds }
        return Int(deadline.timeIntervalSince(date).rounded(.up))
    }

    // MARK: - Desk and break actions

    func switchPosture() {
        setPosture(posture.opposite)
    }

    func setPosture(_ new: Posture) {
        guard activeMode == .desk, posture != new else { return }
        posture = new
        saveState()
    }

    func updateRhythm(enabled: Bool? = nil, sit: Int? = nil, stand: Int? = nil, pomodoroLongBreak: Bool? = nil) {
        let wasEnabled = rhythm.enabled
        rhythm.configure(enabled: enabled, sit: sit, stand: stand,
                         pomodoroLongBreak: pomodoroLongBreak, currentPosture: posture, at: now())
        if rhythm.enabled && !wasEnabled && activeMode == .desk {
            posture = rhythm.currentPosture
        }
        saveState()
    }

    func resetRhythmToDefault() {
        rhythm.resetToDefault(at: now())
        if rhythm.enabled && activeMode == .desk {
            posture = rhythm.currentPosture
        }
        saveState()
    }

    func toggleSkipNextSwitch() {
        guard canTogglePostureSwitch else { return }
        skipNextSwitch.toggle()
        saveState()
    }

    /// One press of the Stream Deck key. It cannot end a running break: see BreakHold.
    func keyPress() {
        if deskDeadlineReached { takeBreak() }
        else if state == .away { if !breakRunning { backToDesk() } }
        else if isRunning { pause() }
        else { start() }
    }

    func takeBreak() {
        guard state == .desk else { return }
        let date = now()
        let finished = sessionCompleted || deskDeadlineReached
        let previous = deadline.flatMap { end in
            end > date ? DeskInterval(deadline: end, duration: intervalSeconds, snoozed: snoozed,
                                      posture: posture, rhythm: rhythm, sessionCompleted: sessionCompleted,
                                      quietUntil: quietUntil,
                                      expires: date.addingTimeInterval(Self.undoSeconds)) : nil
        }
        var breakLength = Self.awayDuration
        var longBreak = false
        var nextSwitch: Posture?
        if finished {
            longBreak = rhythm.recordCompletedSession(at: date)
            if longBreak { breakLength = Self.longBreakDuration }
            if rhythm.enabled && rhythm.currentPosture != posture {
                nextSwitch = rhythm.currentPosture
            }
        }
        isLongBreak = longBreak
        pendingPosture = nextSwitch
        skipNextSwitch = false
        sessionCompleted = false
        begin(.away, seconds: breakLength, interval: breakLength)
        undoInterval = previous
    }

    /// Changes the length of this break only. The time already away still counts.
    func setBreak(minutes: Int) {
        guard canSetBreak(minutes: minutes), let end = deadline else { return }
        deadline = end.addingTimeInterval(Double(minutes * 60 - intervalSeconds))
        intervalSeconds = minutes * 60
        currentSeconds = secondsRemaining(at: now())
        breakHidden = false
        saveState()
    }

    /// A length that is already over would end the break at once.
    func canSetBreak(minutes: Int) -> Bool {
        state == .away && Self.breakMinutes.contains(minutes)
            && secondsRemaining(at: now()) + minutes * 60 - intervalSeconds > 0
    }

    func undoBreak() {
        guard canUndoBreak, let previous = undoInterval else { return }
        let remaining = Int(previous.deadline.timeIntervalSince(now()).rounded(.up))
        activeMode = .desk
        breakHidden = false
        isLongBreak = false
        pendingPosture = nil
        skipNextSwitch = false
        resetClock(remaining, interval: previous.duration)
        deadline = previous.deadline
        posture = previous.posture
        rhythm = previous.rhythm
        sessionCompleted = previous.sessionCompleted
        snoozed = previous.snoozed
        quietUntil = previous.quietUntil
        reconcilePause()
        saveState()
    }

    func uncoverBreak() {
        guard state == .away else { return }
        breakUncovered = true
    }

    func backToDesk() {
        guard state == .away else { return }
        if let target = pendingPosture {
            if skipNextSwitch {
                rhythm.stepBack()
            } else {
                posture = target
            }
        }
        isLongBreak = false
        pendingPosture = nil
        skipNextSwitch = false
        sessionCompleted = false
        begin(.desk, seconds: Self.deskDuration)
    }

    private func begin(_ mode: TimerState, seconds: Int, interval: Int? = nil, hidden: Bool = false) {
        activeMode = mode
        breakHidden = hidden
        breakUncovered = false
        resetClock(seconds, interval: interval)
        reconcilePause()
        saveState()
    }

    private func resetClock(_ seconds: Int, interval: Int? = nil) {
        undoInterval = nil
        currentSeconds = seconds
        intervalSeconds = interval ?? (activeMode == .away ? Self.awayDuration : seconds)
        deadline = isRunning ? now().addingTimeInterval(Double(seconds)) : nil
        idleSince = now()
        snoozed = false
        quietUntil = nil
        reminderVisible = false
        nextReminder = 0
    }

    func updateThing(_ change: (inout OneThing) -> Void) {
        var thing = oneThing
        change(&thing)
        guard thing != oneThing else { return }
        oneThing = thing
        saveState()
    }

    func restartTimer() {
        let seconds = activeMode == .away ? intervalSeconds : Self.deskDuration
        breakHidden = false
        if activeMode == .desk { sessionCompleted = false }
        resetClock(seconds, interval: seconds)
        if isRunning { deadline = now().addingTimeInterval(Double(seconds)) }
        saveState()
    }

    func snooze(minutes: Int = 5) {
        guard isBreakDue, Self.snoozeMinutes.contains(minutes) else { return }
        sessionCompleted = true
        resetClock(minutes * 60)
        snoozed = true
        saveState()
    }

    /// Silences the reminder for this interval. A break has nothing to close.
    func dismiss() {
        guard state == .desk, reminderVisible else { return }
        nextReminder = nil
        reminderVisible = false
        saveState()
    }

    // MARK: - Pauses

    func pause(minutes: Int? = nil) {
        pausedUntil = minutes.map { now().addingTimeInterval(Double($0) * 60) }
        freeze(minutes == nil ? .manual : .timed)
        saveState()
    }

    private func freeze(_ reason: PauseReason) {
        undoInterval = nil
        if deadline != nil {
            currentSeconds = secondsRemaining(at: now())
            deadline = nil
        }
        reminderVisible = false
        pauseReason = reason
    }

    /// Explicit resume overrides this meeting only. Timed pauses never override a call.
    func start() {
        guard !isRunning else { return }
        if pauseReason == .meeting { ignoreThisMeeting = true }
        reconcilePause(resumeAt: now())
        saveState()
    }

    func setMeeting(_ active: Bool) {
        guard active != meeting else { return }
        // Account for elapsed time under the previous meeting state first.
        expireTimedPause(at: now())
        meeting = active
        if !active {
            if !ignoreThisMeeting && activeMode == .desk {
                quietUntil = now().addingTimeInterval(Double(Self.meetingGrace))
            }
            ignoreThisMeeting = false
        }
        reconcilePause()
        saveState()
    }

    func systemPause(idleSeconds: TimeInterval = 0) {
        guard systemPausedAt == nil else { return }
        let date = now()
        expireTimedPause(at: date)
        undoInterval = nil
        // Reading with a reminder open doesn't become a break when the display sleeps.
        let prior = isRunning && !reminderVisible ? min(idleSeconds, date.timeIntervalSince(idleSince)) : 0
        systemPausedAt = date.addingTimeInterval(-max(0, prior))
        reconcilePause()
        saveState()
    }

    func systemResume() {
        let date = now()
        // Only time asleep after a timed pause expires counts toward a break.
        if systemPausedAt != nil { expireTimedPause(at: date) }
        guard let since = systemPausedAt else { return }
        systemPausedAt = nil
        if pauseReason == .system && date.timeIntervalSince(since) >= Self.awayThreshold {
            if sessionCompleted || currentSeconds <= 0 {
                rhythm.recordCompletedSession(at: date)
                if rhythm.enabled { posture = rhythm.currentPosture }
            }
            sessionCompleted = false
            resetClock(Self.deskDuration)
        } else if activeMode == .away && isRunning {
            // A break can finish in sleep. Don't replay its chime on the next tick.
            currentSeconds = secondsRemaining(at: date)
        }
        reconcilePause()
        saveState()
    }

    @discardableResult
    private func expireTimedPause(at date: Date) -> Bool {
        guard pauseReason == .timed, let until = pausedUntil, date >= until else { return false }
        if activeMode == .desk, let since = systemPausedAt {
            systemPausedAt = max(since, until)
        }
        reconcilePause(resumeAt: until)
        return true
    }

    private func reconcilePause(resumeAt: Date? = nil) {
        if resumeAt != nil { pausedUntil = nil }
        else if pauseReason == .manual || pauseReason == .timed { return }
        if activeMode == .desk && systemPausedAt != nil { freeze(.system) }
        else if meeting && !ignoreThisMeeting { freeze(.meeting) }
        else if !isRunning {
            let resumed = resumeAt ?? now()
            pauseReason = nil
            idleSince = resumed
            deadline = resumed.addingTimeInterval(Double(currentSeconds))
        }
    }

    // MARK: - Heartbeat

    /// idle is the macOS session counter, never the events themselves.
    func tick(idle: TimeInterval = 0, displayHeld: Bool = false, locked: Bool = false) {
        let date = now()
        updateThing { $0.startDay(at: date) }
        if rhythm.startDay(at: date) {
            if rhythm.enabled && activeMode == .desk { posture = .sitting }
            pendingPosture = nil
            skipNextSwitch = false
            saveState()
        }
        if expireTimedPause(at: date) { saveState() }
        guard isRunning, let deadline else { return }
        let before = currentSeconds
        let remaining = secondsRemaining(at: date)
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
        if remaining <= 0 && !sessionCompleted { sessionCompleted = true }
        // Once presented, the reminder needs an explicit response, even during quiet reading.
        guard !locked, !reminderVisible else { return }
        if displayHeld { idleSince = date }
        let absent = min(idle, date.timeIntervalSince(idleSince))
        if absent >= Self.awayThreshold {
            var nextSwitch: Posture?
            if sessionCompleted {
                rhythm.recordCompletedSession(at: date)
                if rhythm.enabled && rhythm.currentPosture != posture {
                    nextSwitch = rhythm.currentPosture
                }
            }
            isLongBreak = false
            pendingPosture = nextSwitch
            skipNextSwitch = false
            sessionCompleted = false
            begin(.away, seconds: Self.awayDuration - Int(absent), interval: Self.awayDuration, hidden: true)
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

    // MARK: - State file

    func saveState(appRunning: Bool = true) {
        let date = now()
        let snapshot = PersistedState(
            state: activeMode, currentSeconds: secondsRemaining(at: date),
            isRunning: isRunning, savedAt: date, wasPaused: !isRunning,
            systemPausedAt: systemPausedAt, posture: posture, intervalSeconds: intervalSeconds,
            pauseReason: pauseReason, pausedUntil: pausedUntil, deadline: deadline,
            nextReminder: nextReminder ?? -1, breakHidden: breakHidden, snoozed: snoozed,
            appRunning: appRunning, quietUntil: quietUntil, oneThing: oneThing,
            rhythm: rhythm, sessionCompleted: sessionCompleted, isLongBreak: isLongBreak,
            pendingPosture: pendingPosture, skipNextSwitch: skipNextSwitch)
        do {
            try snapshot.write(to: stateFileURL)
        } catch {
            onSaveFailure?()
        }
    }

    @discardableResult
    func restoreState() -> Bool {
        undoInterval = nil
        systemPausedAt = nil
        pauseReason = nil
        pausedUntil = nil
        reminderVisible = false
        deadline = nil

        do {
            try restore(PersistedState.read(from: stateFileURL), at: now())
            return true
        } catch {
            if (error as? CocoaError)?.code != .fileReadNoSuchFile { onSaveFailure?() }
            resetToDesk()
            return false
        }
    }

    private func resetToDesk() {
        activeMode = .desk
        breakHidden = false
        isLongBreak = false
        pendingPosture = nil
        skipNextSwitch = false
        sessionCompleted = false
        resetClock(Self.deskDuration)
    }

    private func restore(_ saved: PersistedState, at date: Date) {
        oneThing = saved.oneThing ?? OneThing()
        oneThing.startDay(at: date)
        rhythm = saved.rhythm ?? PostureRhythm()
        let newDay = rhythm.startDay(at: date)
        posture = (newDay && rhythm.enabled) ? .sitting : (saved.posture ?? .sitting)
        activeMode = saved.state == .away ? .away : .desk
        currentSeconds = saved.currentSeconds
        intervalSeconds = saved.intervalSeconds ?? (activeMode == .away ? Self.awayDuration : Self.deskDuration)
        snoozed = saved.snoozed ?? false
        // Older versions could hide a running break.
        breakHidden = (saved.breakHidden ?? false) && saved.currentSeconds <= 0
        isLongBreak = saved.isLongBreak ?? false
        pendingPosture = newDay ? nil : saved.pendingPosture
        skipNextSwitch = newDay ? false : (saved.skipNextSwitch ?? false)
        sessionCompleted = saved.sessionCompleted ?? false
        quietUntil = saved.quietUntil
        idleSince = date
        nextReminder = saved.reminderThreshold

        var absentSince = saved.systemPausedAt ?? saved.savedAt
        var runningSince = saved.isRunning ? saved.savedAt : date
        switch saved.effectivePause {
        case .manual:
            freeze(.manual)
            return
        case .timed:
            if let until = saved.pausedUntil {
                if until > date {
                    pausedUntil = until
                    freeze(.timed)
                    return
                }
                // Time deliberately paused doesn't count as time away.
                absentSince = max(absentSince, until)
                if saved.systemPausedAt == nil || activeMode == .away { runningSince = until }
            }
        case .meeting:
            quietUntil = date.addingTimeInterval(Double(Self.meetingGrace))
        case .system, nil:
            break
        }
        guard date.timeIntervalSince(absentSince) < Self.awayThreshold else {
            if !newDay {
                if activeMode == .away {
                    if let target = pendingPosture {
                        if skipNextSwitch { rhythm.stepBack() } else { posture = target }
                    }
                } else if sessionCompleted || currentSeconds <= 0 {
                    rhythm.recordCompletedSession(at: date)
                    if rhythm.enabled { posture = rhythm.currentPosture }
                }
            }
            resetToDesk()
            return
        }
        let savedDeadline = saved.isRunning ? saved.deadline : nil
        deadline = savedDeadline ?? runningSince.addingTimeInterval(Double(currentSeconds))
        currentSeconds = secondsRemaining(at: date)
    }
}
