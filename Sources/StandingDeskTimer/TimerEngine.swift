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
    static let meetingGrace = 60
    static let meetingCaption = "Paused for a meeting"
    static let undoSeconds: TimeInterval = 10
    /// A break that came by itself can still be snoozed for this long.
    static let lateSnoozeSeconds: TimeInterval = 60
    /// After this long without any input nobody sees a card, even when an app keeps
    /// the display awake. The break then waits for the next input.
    static let nobodyThere: TimeInterval = 1800
    /// The card after a change of position goes away by itself.
    static let postureCardSeconds: TimeInterval = 60

    /// The desk time before this uninterrupted break: to undo an early start, or to snooze a break that came by itself.
    private struct DeskInterval {
        let breakNumber: Int
        let deadline: Date
        let duration: Int
        let snoozed: Bool
        let posture: Posture
        let rhythm: PostureRhythm
        let sessionCompleted: Bool
        let quietUntil: Date?
        let started: Date
        var wasEarly: Bool { deadline > started }
    }
    private var beforeBreak: DeskInterval?

    @Published private(set) var settings = TimerSettings()
    /// A snooze button is held right now.
    var isBeingSnoozed: () -> Bool = { false }

    @Published private(set) var activeMode: TimerState = .desk
    @Published private(set) var currentSeconds = TimerSettings().work * 60
    @Published private(set) var posture: Posture = .sitting
    @Published private(set) var pauseReason: PauseReason?
    @Published private(set) var reminderVisible = false
    /// An absence that already counted as a break needs no screen.
    @Published private(set) var breakHidden = false
    /// This break continues without its screen, because Stanza hung while showing it.
    @Published private(set) var breakUncovered = false
    @Published private(set) var pausedUntil: Date?
    @Published private(set) var snoozed = false
    @Published private(set) var rhythm = PostureRhythm()
    @Published private(set) var sessionCompleted = false
    @Published private(set) var isLongBreak = false
    @Published private(set) var pendingPosture: Posture?
    @Published private(set) var skipNextSwitch = false
    private(set) var intervalSeconds = TimerSettings().work * 60
    private(set) var deadline: Date?
    private var systemPausedAt: Date?
    private var meeting = false
    private var ignoreThisMeeting = false
    private var idleSince = Date.distantPast
    private var quietUntil: Date?
    /// The card came in this interval. A pause or a relaunch lets it come again.
    private var warned = false
    private var chimed = false
    /// You closed the card. The break still comes, unless it waits for you.
    @Published private var cardClosed = false
    /// The position to take after the last break, while its card is on screen.
    @Published private(set) var postureCard: Posture?
    private var postureCardUntil: Date?
    /// Counts the breaks, so each one brings another cue.
    private(set) var breakNumber = 0
    private let stateFileURL: URL
    var now: () -> Date = Date.init
    var onPhaseDue: (() -> Void)?
    var onSaveFailure: (() -> Void)?

    init(stateFileURL: URL = TimerEngine.defaultStateFileURL, settings: TimerSettings = TimerSettings()) {
        self.stateFileURL = stateFileURL
        self.settings = settings
        currentSeconds = settings.work * 60
        intervalSeconds = settings.work * 60
    }

    var state: TimerState { isRunning ? activeMode : .paused }
    var isRunning: Bool { pauseReason == nil }
    var isOvertime: Bool { currentSeconds <= 0 }
    var isBreakDue: Bool { state == .desk && isOvertime }
    /// Only holding for three seconds ends a running break. After that the next input does.
    var breakRunning: Bool { state == .away && secondsRemaining(at: now()) > 0 }
    var reminderDismissed: Bool { isBreakDue && cardClosed }
    var deskSeconds: Int { settings.work * 60 }
    var awayThreshold: TimeInterval { TimeInterval(settings.away * 60) }
    /// A short snooze gets a shorter warning, or the card would come straight back.
    var warningSeconds: Int { min(settings.warning, intervalSeconds / 2) }
    /// The last minute before the break.
    var breakIsNear: Bool { state == .desk && currentSeconds <= warningSeconds }
    var canSnooze: Bool { breakIsNear || canSnoozeBreak }
    /// The break came by itself a moment ago, perhaps in the middle of a sentence.
    var canSnoozeBreak: Bool {
        guard breakRunning, let beforeBreak, !beforeBreak.wasEarly else { return false }
        return now() < beforeBreak.started.addingTimeInterval(Self.lateSnoozeSeconds)
    }
    var cue: BreakCue { settings.cue(for: breakNumber) }
    /// The position after the coming break, when it changes.
    var postureAfterBreak: Posture? {
        guard activeMode == .desk else { return nextPostureChange }
        let next = rhythm.nextPosture
        return rhythm.enabled && next != posture ? next : nil
    }
    /// A card or a chime can come with the next tick.
    var isAboutToPrompt: Bool {
        // Use the time of now, because the last tick can be late.
        if pauseReason == .timed { return pausedUntil.map { $0.timeIntervalSince(now()) <= 1 } ?? false }
        guard isRunning else { return false }
        let left = secondsRemaining(at: now())
        if activeMode == .away { return left <= 1 && currentSeconds > 0 }
        return warned ? settings.autoBreak && left <= 1 : left <= warningSeconds + 1
    }
    var canUndoBreak: Bool {
        guard state == .away, let beforeBreak, beforeBreak.wasEarly else { return false }
        return now() < beforeBreak.started.addingTimeInterval(Self.undoSeconds)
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

    /// A session counts when at least four fifths of it are done, so a break that
    /// starts a little early still moves the round on.
    private func counts(remaining: Int) -> Bool {
        sessionCompleted || remaining <= max(warningSeconds, intervalSeconds / 5)
    }

    // MARK: - Settings

    /// New times count from now on. A running session keeps the time you already worked.
    func apply(_ new: TimerSettings) {
        guard new != settings else { return }
        let old = settings
        settings = new
        if activeMode == .desk && !snoozed && new.work != old.work && intervalSeconds == old.work * 60 {
            let change = (new.work - old.work) * 60
            if let deadline { self.deadline = deadline.addingTimeInterval(Double(change)) }
            currentSeconds = deadline == nil ? currentSeconds + change : secondsRemaining(at: now())
            intervalSeconds = new.work * 60
            if currentSeconds > 0 { sessionCompleted = false }
        }
        // The card may come at another moment now, and always before the break does.
        if activeMode == .desk && [new.work != old.work, new.warning != old.warning, new.autoBreak != old.autoBreak].contains(true) {
            withdrawCard()
        }
        saveState()
    }

    /// The card can come again, for example after a pause. Closed stays closed when the break waits for you.
    private func withdrawCard() {
        reminderVisible = false
        warned = cardClosed && !settings.autoBreak
    }

    // MARK: - Desk and break actions

    func switchPosture() {
        setPosture(posture.opposite)
    }

    func setPosture(_ new: Posture) {
        guard activeMode == .desk, posture != new else { return }
        posture = new
        postureCard = nil
        saveState()
    }

    /// The new position of the rhythm, and a card that says so.
    private func change(to target: Posture) {
        guard target != posture else { return }
        posture = target
        guard settings.postureCard else { return }
        postureCard = target
        postureCardUntil = nil
    }

    func closePostureCard() {
        postureCard = nil
    }

    /// The button on the card after the break: stay as you were, and change after the next break.
    func keepPosture() {
        guard let target = postureCard else { return }
        posture = target.opposite
        rhythm.stepBack()
        postureCard = nil
        saveState()
    }

    func updateRhythm(enabled: Bool? = nil, sit: Int? = nil, stand: Int? = nil,
                      pomodoroLongBreak: Bool? = nil, longBreakAfter: Int? = nil) {
        let wasEnabled = rhythm.enabled
        rhythm.configure(enabled: enabled, sit: sit, stand: stand,
                         pomodoroLongBreak: pomodoroLongBreak, longBreakAfter: longBreakAfter, currentPosture: posture, at: now())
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
        if deskDeadlineReached || reminderVisible { takeBreak() }
        else if state == .away { if !breakRunning { backToDesk() } }
        else if isRunning { pause() }
        else { start() }
    }

    func takeBreak() {
        guard state == .desk else { return }
        let date = now()
        let finished = counts(remaining: secondsRemaining(at: date))
        let previous = deadline.map {
            DeskInterval(breakNumber: breakNumber, deadline: $0, duration: intervalSeconds, snoozed: snoozed,
                         posture: posture, rhythm: rhythm, sessionCompleted: sessionCompleted,
                         quietUntil: quietUntil, started: date)
        }
        var breakLength = settings.shortBreak * 60
        var longBreak = false
        var nextSwitch: Posture?
        if finished {
            longBreak = rhythm.recordCompletedSession(at: date)
            if longBreak { breakLength = settings.longBreak * 60 }
            if rhythm.enabled && rhythm.currentPosture != posture {
                nextSwitch = rhythm.currentPosture
            }
        }
        isLongBreak = longBreak
        pendingPosture = nextSwitch
        skipNextSwitch = false
        sessionCompleted = false
        breakNumber += 1
        begin(.away, seconds: breakLength, interval: breakLength)
        beforeBreak = previous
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
        state == .away && settings.breakLengths.contains(minutes)
            && secondsRemaining(at: now()) + minutes * 60 - intervalSeconds > 0
    }

    func undoBreak() {
        guard canUndoBreak, let previous = beforeBreak else { return }
        let remaining = Int(previous.deadline.timeIntervalSince(now()).rounded(.up))
        leaveBreak(for: previous)
        resetClock(remaining, interval: previous.duration)
        deadline = previous.deadline
        sessionCompleted = previous.sessionCompleted
        snoozed = previous.snoozed
        quietUntil = previous.quietUntil
        reconcilePause()
        saveState()
    }

    /// As if this break had not begun.
    private func leaveBreak(for previous: DeskInterval) {
        activeMode = .desk
        breakHidden = false
        breakUncovered = false
        isLongBreak = false
        pendingPosture = nil
        skipNextSwitch = false
        posture = previous.posture
        rhythm = previous.rhythm
        breakNumber = previous.breakNumber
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
                change(to: target)
            }
        }
        isLongBreak = false
        pendingPosture = nil
        skipNextSwitch = false
        sessionCompleted = false
        begin(.desk, seconds: deskSeconds)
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
        beforeBreak = nil
        currentSeconds = seconds
        intervalSeconds = interval ?? seconds
        deadline = isRunning ? now().addingTimeInterval(Double(seconds)) : nil
        idleSince = now()
        snoozed = false
        quietUntil = nil
        reminderVisible = false
        warned = false
        chimed = false
        cardClosed = false
        if activeMode == .away { postureCard = nil }
    }

    func restartTimer() {
        let seconds = activeMode == .away ? intervalSeconds : deskSeconds
        breakHidden = false
        if activeMode == .desk { sessionCompleted = false }
        resetClock(seconds, interval: seconds)
        if isRunning { deadline = now().addingTimeInterval(Double(seconds)) }
        saveState()
    }

    /// Moves the break. Shortly after it came by itself, this takes you back to the desk.
    func snooze(minutes: Int) {
        guard canSnooze, settings.snoozes.contains(minutes) else { return }
        if activeMode == .away, let beforeBreak { leaveBreak(for: beforeBreak) }
        sessionCompleted = true
        resetClock(minutes * 60)
        snoozed = true
        saveState()
    }

    /// Closes the card. The break still comes, unless you chose that it waits for you.
    func dismiss() {
        guard state == .desk, reminderVisible else { return }
        cardClosed = true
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
        beforeBreak = nil
        if deadline != nil {
            currentSeconds = secondsRemaining(at: now())
            deadline = nil
        }
        withdrawCard()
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
        beforeBreak = nil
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
        if pauseReason == .system && date.timeIntervalSince(since) >= awayThreshold {
            if counts(remaining: currentSeconds) {
                rhythm.recordCompletedSession(at: date)
                if rhythm.enabled { change(to: rhythm.currentPosture) }
            }
            sessionCompleted = false
            resetClock(deskSeconds)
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
        guard !locked else { return }
        if postureCard != nil {
            // Its minute starts when you are there to read it.
            if let until = postureCardUntil { if date >= until { postureCard = nil } }
            else { postureCardUntil = date.addingTimeInterval(Self.postureCardSeconds) }
        }
        // Once you had the warning, the break comes, even during quiet reading.
        if warned && settings.autoBreak {
            if remaining <= 0 && !isBeingSnoozed() { takeBreak() }
            return
        }
        // A card that waits for you needs an answer.
        guard !reminderVisible else { return }
        if displayHeld { idleSince = date }
        let absent = min(idle, date.timeIntervalSince(idleSince))
        if absent >= awayThreshold {
            var nextSwitch: Posture?
            // The clock ran on without you, so take the absence off.
            if counts(remaining: remaining + Int(absent)) || sessionCompleted {
                rhythm.recordCompletedSession(at: date)
                if rhythm.enabled && rhythm.currentPosture != posture {
                    nextSwitch = rhythm.currentPosture
                }
            }
            isLongBreak = false
            pendingPosture = nextSwitch
            skipNextSwitch = false
            sessionCompleted = false
            let length = settings.away * 60
            begin(.away, seconds: length - Int(absent), interval: length, hidden: true)
            return
        }
        guard remaining <= warningSeconds, !warned, absent < 60, idle < Self.nobodyThere,
              date >= (quietUntil ?? .distantPast) else { return }
        // Nobody was there, or a call just ended: the warning is still as long as always.
        if settings.autoBreak && remaining < warningSeconds - 2 {
            self.deadline = date.addingTimeInterval(Double(warningSeconds))
            currentSeconds = warningSeconds
        }
        warned = true
        reminderVisible = true
        postureCard = nil
        // Comes back silently after a pause or a relaunch.
        if !chimed {
            chimed = true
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
            nextReminder: cardClosed ? -1 : chimed ? 1 : 0, breakHidden: breakHidden, snoozed: snoozed,
            appRunning: appRunning, quietUntil: quietUntil, rhythm: rhythm,
            sessionCompleted: sessionCompleted, isLongBreak: isLongBreak,
            pendingPosture: pendingPosture, skipNextSwitch: skipNextSwitch,
            breakNumber: breakNumber, skipHoldSeconds: settings.skipHold)
        do {
            try snapshot.write(to: stateFileURL)
        } catch {
            onSaveFailure?()
        }
    }

    @discardableResult
    func restoreState() -> Bool {
        beforeBreak = nil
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
        resetClock(deskSeconds)
    }

    private func restore(_ saved: PersistedState, at date: Date) {
        rhythm = saved.rhythm ?? PostureRhythm()
        let newDay = rhythm.startDay(at: date)
        posture = (newDay && rhythm.enabled) ? .sitting : (saved.posture ?? .sitting)
        activeMode = saved.state == .away ? .away : .desk
        currentSeconds = saved.currentSeconds
        intervalSeconds = saved.intervalSeconds ?? (activeMode == .away ? settings.shortBreak * 60 : deskSeconds)
        snoozed = saved.snoozed ?? false
        // Older versions could hide a running break.
        breakHidden = (saved.breakHidden ?? false) && saved.currentSeconds <= 0
        isLongBreak = saved.isLongBreak ?? false
        pendingPosture = newDay ? nil : saved.pendingPosture
        skipNextSwitch = newDay ? false : (saved.skipNextSwitch ?? false)
        sessionCompleted = saved.sessionCompleted ?? false
        quietUntil = saved.quietUntil
        idleSince = date
        breakNumber = max(0, saved.breakNumber ?? 0)
        cardClosed = saved.nextReminder == -1
        chimed = saved.nextReminder != 0
        withdrawCard()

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
        guard date.timeIntervalSince(absentSince) < awayThreshold else {
            if !newDay {
                if activeMode == .away {
                    if let target = pendingPosture {
                        if skipNextSwitch { rhythm.stepBack() } else { change(to: target) }
                    }
                } else if counts(remaining: currentSeconds) {
                    rhythm.recordCompletedSession(at: date)
                    if rhythm.enabled { change(to: rhythm.currentPosture) }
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
