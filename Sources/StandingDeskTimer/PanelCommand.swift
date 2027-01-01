import AppKit

/// The keys of the focused panel. The menus and the settings window list the
/// same commands, so shortcuts and their availability stay in sync.
struct PanelCommand: Identifiable {
    let title: String
    let key: String
    let perform: () -> Void
    var id: String { key }

    static func handle(_ event: NSEvent, engine: TimerEngine, preferences: Preferences, hold: BreakHold, close: () -> Void) -> Bool {
        if event.keyCode == 53 { // Escape backs out one level.
            if !event.isARepeat {
                switch preferences.page {
                case .setup: preferences.page = .welcome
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
        guard preferences.page == .timer else { return false }
        // Snoozing needs the same hold as its buttons. Repeats of the key keep it alive.
        if key == "5", engine.canSnooze {
            if let minutes = engine.settings.snoozes.first { hold.begin(.key(event.keyCode), .snooze(minutes)) }
            return true
        }
        // Still holding ⌘1 from starting the break is no wrong key, so no warning sound.
        guard let command = available(for: engine).first(where: { $0.key == key }) else { return event.isARepeat }
        if !event.isARepeat { command.perform() }
        return true
    }

    /// A running break offers no way back here, and a snooze is no entry either. Both need a hold: see BreakHold.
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
            if engine.reminderVisible { add("Hide card", ".", engine.dismiss) }
        case .away:
            if !engine.breakRunning { add("Back to desk", "1") { if !engine.breakRunning { engine.backToDesk() } } }
            if engine.canUndoBreak { add("Undo break", "z", engine.undoBreak) }
        }
        if engine.isRunning { add("Pause", "p") { engine.pause() } }
        return commands
    }
}
