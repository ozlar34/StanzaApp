import AppKit

/// The nonactivating panel handles these keys locally. The options menu shows
/// the same commands so shortcuts and their availability stay in sync.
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
                case .choose, .change, .preview: preferences.page = .timer
                case .welcome, .timer: close()
                }
            }
            return true
        }
        guard preferences.page == .timer,
              !isEditingThing(engine: engine, preferences: preferences),
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased(),
              let command = available(for: engine).first(where: { $0.key == key }) else { return false }
        if !event.isARepeat {
            preferences.page = .timer
            command.perform()
        }
        return true
    }

    static func available(for engine: TimerEngine) -> [PanelCommand] {
        var commands: [PanelCommand] = []
        func add(_ title: String, _ key: String, _ perform: @escaping () -> Void) {
            commands.append(PanelCommand(title: title, key: key, perform: perform))
        }
        switch engine.state {
        case .paused:
            add(engine.pauseReason == .meeting ? "Resume now" : "Resume", "1", engine.start)
        case .desk:
            add("Break", "1", engine.takeBreak)
            if engine.isBreakDue {
                add(engine.postureAction, "2", engine.switchPosture)
                add("Snooze for 5 min", "5") { engine.snooze() }
                if engine.reminderVisible { add("Dismiss reminder", ".", engine.dismiss) }
            }
        case .away:
            add("Back to desk", "1", engine.backToDesk)
            if engine.canUndoBreak { add("Undo break", "z", engine.undoBreak) }
            if engine.breakHidden { add("Show break timer", ".", engine.showBreakTimer) }
            else { add("Hide break timer", ".", engine.dismiss) }
        }
        if engine.isRunning { add("Pause", "p") { engine.pause() } }
        return commands
    }
}
