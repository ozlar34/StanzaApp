import AppKit

/// The keys of the focused panel. The menus and the settings window list the
/// same commands, so shortcuts and their availability stay in sync.
struct PanelCommand: Identifiable {
    let title: String
    let key: String
    let perform: () -> Void
    var id: String { key }

    /// True when the panel shows the "One thing" text field (either opened explicitly
    /// or shown automatically beside a running desk clock).
    static func isEditingThing(engine: TimerEngine, preferences: Preferences) -> Bool {
        if preferences.page == .choose { return true }
        if preferences.page == .change && engine.oneThing.current != nil { return true }
        let atDesk = engine.state == .desk && !engine.isOvertime
        return preferences.page == .timer && engine.oneThing.current == nil && atDesk && !engine.oneThing.enough
    }

    static func handle(_ event: NSEvent, engine: TimerEngine, preferences: Preferences, close: () -> Void) -> Bool {
        if event.keyCode == 53 { // Escape backs out one level.
            if !event.isARepeat {
                switch preferences.page {
                case .setup: preferences.page = .welcome
                case .choose, .change: preferences.page = .timer
                case .welcome, .timer: close()
                }
            }
            return true
        }
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if key == ",", preferences.page != .welcome, preferences.page != .setup {
            if !event.isARepeat { preferences.openSettings?() }
            return true
        }
        guard preferences.page == .timer, !isEditingThing(engine: engine, preferences: preferences) else { return false }
        // Still holding ⌘1 from starting the break is no wrong key, so no warning sound.
        guard let command = available(for: engine).first(where: { $0.key == key }) else { return event.isARepeat }
        if !event.isARepeat { command.perform() }
        return true
    }

    /// A running break offers no way back here. That takes three seconds: see BreakHold.
    static func available(for engine: TimerEngine) -> [PanelCommand] {
        var commands: [PanelCommand] = []
        func add(_ title: String, _ key: String, _ perform: @escaping () -> Void) {
            commands.append(PanelCommand(title: title, key: key, perform: perform))
        }
        switch engine.state {
        case .paused:
            add(engine.pauseReason == .meeting ? "Resume now" : "Resume", "1", engine.start)
        case .desk:
            add("Start break", "1", engine.takeBreak)
            if engine.isBreakDue {
                add("Snooze for 5 min", "5") { engine.snooze() }
                if engine.reminderVisible { add("Close reminder", ".", engine.dismiss) }
            }
        case .away:
            if !engine.breakRunning { add("Back to desk", "1") { if !engine.breakRunning { engine.backToDesk() } } }
            if engine.canUndoBreak { add("Undo break", "z", engine.undoBreak) }
        }
        if engine.isRunning { add("Pause", "p") { engine.pause() } }
        return commands
    }
}
