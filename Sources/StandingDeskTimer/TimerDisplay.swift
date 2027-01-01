import Foundation

/// Labels shared by the panel, reminder card, and menu bar.
extension TimerEngine {
    var formattedTime: String { Self.clock(currentSeconds) }
    var menuBarTime: String { menuBarTime(showSeconds: true) }

    /// With seconds hidden, shows whole minutes ("19m") until the final minute ("01:00"…"00:00"),
    /// then whole overdue minutes ("+1m") once past a minute.
    func menuBarTime(showSeconds: Bool) -> String {
        if showSeconds { return (currentSeconds < 0 ? "+" : "") + formattedTime }
        if currentSeconds > 60 {
            let m = (currentSeconds + 59) / 60
            return m >= 60 ? (m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m") : "\(m)m"
        }
        if currentSeconds >= 0 { return Self.clock(currentSeconds) }
        let elapsed = Int(currentSeconds.magnitude) / 60
        if elapsed == 0 { return "00:00" }
        if elapsed < 60 { return "+\(elapsed)m" }
        return elapsed % 60 == 0 ? "+\(elapsed / 60)h" : "+\(elapsed / 60)h \(elapsed % 60)m"
    }
    var remainingFraction: Double {
        min(1, max(0, Double(currentSeconds) / Double(intervalSeconds)))
    }
    var postureAction: String {
        posture == .sitting ? "Stand up" : "Sit down"
    }
    /// Plain-words header for the desk clock when a sit/stand rhythm is active.
    var rhythmCaption: String? {
        guard rhythm.enabled, activeMode == .desk else { return nil }
        return posture == rhythm.currentPosture ? rhythm.currentLabel : posture.title
    }
    var caption: String {
        switch pauseReason {
        case .meeting: return Self.meetingCaption
        case .timed: return "Paused until " + (pausedUntil?.formatted(date: .omitted, time: .shortened) ?? "")
        case .manual, .system: return activeMode == .desk ? "Desk timer paused" : "Break paused"
        case nil: break
        }
        if state == .away {
            if isOvertime {
                if let next = nextPostureChange {
                    return next == .standing ? "Stand up next" : "Sit down next"
                }
                return "Break complete"
            }
            return isLongBreak ? "Long break remaining" : "Break remaining"
        }
        if reminderDismissed { return "Card hidden" }
        if isBreakDue { return "Time to move" }
        if breakIsNear { return "Break coming up" }
        return snoozed ? "Snoozed, break in" : "Next break in"
    }

    /// "Break at 14:46", or only the words when no end is known.
    static func until(_ words: String, _ end: Date?, _ joint: String = "until") -> String {
        guard let end else { return words }
        return words + " " + joint + " " + end.formatted(date: .omitted, time: .shortened)
    }

    /// Cards use elapsed words after zero. The menu bar adds its own sign.
    static func clock(_ seconds: Int) -> String {
        let t = seconds.magnitude
        let minutes = String(format: "%02d:%02d", Int(t / 60 % 60), Int(t % 60))
        return t < 3600 ? minutes : "\(t / 3600):" + minutes
    }

    /// The large clocks: "18:42", "3:28", "1:02:03". The menu bar keeps the leading zero for a steady width.
    static func short(_ seconds: Int) -> String {
        let t = seconds.magnitude
        return t < 600 ? "\(t / 60):" + String(format: "%02d", Int(t % 60)) : clock(seconds)
    }

    /// The small words under the time in the ring: what the time counts to.
    var ringWords: String {
        if activeMode == .away { return isLongBreak ? "left of your long break" : "left of your break" }
        if isBreakDue { return "over your time" }
        if snoozed { return "of your snooze" }
        return rhythm.nextBreakIsLong ? "until your long break" : "until your break"
    }

    /// The line on the card before a break.
    static func warningLine(minutes: Int, then posture: Posture?) -> String {
        let length = "\(minutes) minutes"
        switch posture {
        case .standing: return length + ", then stand up"
        case .sitting: return length + ", then sit down"
        case nil: return length + ". Finish your thought."
        }
    }

    /// The line under "Time to move". Whole minutes, so it changes once a minute.
    /// The small card only has room for the first half.
    static func reminderLine(over: Int, interval: Int, snoozed: Bool, longBreak: Bool, brief: Bool = false) -> String {
        func words(_ m: Int) -> String {
            if m < 60 { return snoozed ? "\(m) min" : m == 1 ? "1 minute" : "\(m) minutes" }
            return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
        }
        let late = max(0, over) / 60
        let first = !snoozed ? words(interval / 60 + late) + " at your desk."
            : late == 0 ? "Your snooze is over." : words(late) + " past your snooze."
        if brief && !longBreak { return first }
        return first + (longBreak ? " Take a long break." : " A short walk helps.")
    }

    /// How long ago a phase ended, in words: "just now", "3 min ago", "1 h 5 min ago".
    static func ago(_ seconds: Int) -> String {
        let t = seconds < 0 ? seconds.magnitude : 0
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
}
