import AppKit
import SwiftUI
import XCTest
@testable import StandingDeskTimer

/// Every entry of the two menus, and the settings that took over the rest.
final class MenuTests: XCTestCase {
    var date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
    var engine: TimerEngine!
    var preferences: Preferences!
    var menus: TimerMenu!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() {
        _ = NSApplication.shared
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"), settings: .patient)
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
        preferences = Preferences()
        menus = TimerMenu(engine: engine, preferences: preferences)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func advance(_ seconds: Double, idle: Double = 0) {
        date.addTimeInterval(seconds)
        engine.tick(idle: idle)
    }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "—" : $0.title } }

    private func choose(_ path: String..., in menu: NSMenu, line: UInt = #line) throws {
        var menu = menu
        for (i, title) in path.enumerated() {
            let index = menu.indexOfItem(withTitle: title)
            XCTAssertGreaterThanOrEqual(index, 0, "\(title) is missing in \(titles(menu))", line: line)
            guard index >= 0 else { return }
            if i == path.count - 1 { menu.performActionForItem(at: index) }
            else { menu = try XCTUnwrap(menu.items[index].submenu, line: line) }
        }
    }

    func testRightClickMenuInEveryState() throws {
        XCTAssertEqual(titles(menus.quick()), ["Start break", "Pause", "Stand up", "Pause for…", "Restart timer", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"])
        advance(1500)
        XCTAssertEqual(titles(menus.quick()), ["Start break", "Hide card", "Pause", "Pause for…", "Restart timer", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"])
        engine.takeBreak()
        XCTAssertEqual(titles(menus.quick()), ["Pause", "Pause for…", "Restart break", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"], "No way back while the break runs")
        advance(300, idle: 300)
        XCTAssertTrue(titles(menus.quick()).contains("Back to desk"))
        engine.backToDesk()
        engine.setMeeting(true)
        XCTAssertEqual(titles(menus.quick()), ["Resume now", "Stand up", "Restart timer", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"])
    }

    func testRightClickMenuEntriesWork() throws {
        try choose("Stand up", in: menus.quick())
        XCTAssertEqual(engine.posture, .standing)
        try choose("Sit down", in: menus.quick())
        XCTAssertEqual(engine.posture, .sitting)
        for minutes in [15, 30, 60] {
            try choose("Pause for…", "\(minutes) minutes", in: menus.quick())
            XCTAssertEqual(engine.pausedUntil, date.addingTimeInterval(Double(minutes) * 60))
            try choose("Resume", in: menus.quick())
            XCTAssertTrue(engine.isRunning)
        }
        try choose("Pause", in: menus.quick())
        XCTAssertEqual(engine.pauseReason, .manual)
        try choose("Resume", in: menus.quick())
        advance(600)
        try choose("Start break", in: menus.quick())
        XCTAssertEqual(engine.state, .away)
        try choose("Undo break", in: menus.quick())
        XCTAssertEqual(engine.currentSeconds, 900)
        try choose("Restart timer", in: menus.quick())
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(1500)
        try choose("Hide card", in: menus.quick())
        XCTAssertTrue(engine.reminderDismissed)
        engine.takeBreak()
        advance(60)
        try choose("Restart break", in: menus.quick())
        XCTAssertEqual(engine.currentSeconds, 300)
        advance(300, idle: 300)
        try choose("Back to desk", in: menus.quick())
        XCTAssertEqual(engine.state, .desk)
        engine.setMeeting(true)
        try choose("Resume now", in: menus.quick())
        XCTAssertTrue(engine.isRunning)
        var opened: [String] = []
        menus.openPanel = { opened.append("panel") }
        menus.openSettings = { opened.append("settings") }
        menus.quit = { opened.append("quit") }
        for title in ["Open Stanza", "Settings…", "Quit Stanza"] { try choose(title, in: menus.quick()) }
        XCTAssertEqual(opened, ["panel", "settings", "quit"])
    }

    func testOptionsMenuIsShortAndItsEntriesWork() throws {
        XCTAssertEqual(titles(menus.options()),
                       ["Stand up", "Pause for…", "Restart timer", "—", "Settings…", "Quit Stanza"])
        try choose("Stand up", in: menus.options())
        XCTAssertEqual(engine.posture, .standing)
        try choose("Pause for…", "30 minutes", in: menus.options())
        XCTAssertEqual(engine.pauseReason, .timed)
        engine.start()
        advance(300)
        try choose("Restart timer", in: menus.options())
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(1500)
        let close = try XCTUnwrap(menus.options().item(withTitle: "Hide card"))
        XCTAssertEqual(close.keyEquivalent, ".")
        try choose("Hide card", in: menus.options())
        XCTAssertTrue(engine.reminderDismissed)
        engine.takeBreak()
        XCTAssertFalse(titles(menus.options()).contains("Back to desk"))
        var opened = false
        menus.openSettings = { opened = true }
        try choose("Settings…", in: menus.options())
        XCTAssertTrue(opened)
    }

    // MARK: - Settings

    private let keys = ["sounds", "teams", "showSeconds", "panelShortcut", "cornerCards", "times", "otherScreens", "chime"]

    /// Keeps the settings of the test runner as they were.
    private func keepingDefaults(_ body: () throws -> Void) rethrows {
        let before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        try body()
    }

    func testSettingsOfOlderVersionsAreRead() {
        keepingDefaults {
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            let fresh = Preferences()
            XCTAssertEqual(fresh.sounds, .reminders)
            XCTAssertTrue(fresh.calls && fresh.showSeconds && fresh.shortcut)
            XCTAssertFalse(fresh.corner)
            XCTAssertEqual(fresh.times, TimerSettings())
            XCTAssertEqual(fresh.otherScreens, .gradient)
            XCTAssertEqual(fresh.chime, "Glass")
            UserDefaults.standard.set("Reminders and break end", forKey: "sounds")
            for key in ["teams", "showSeconds", "panelShortcut"] { UserDefaults.standard.set(false, forKey: key) }
            UserDefaults.standard.set(true, forKey: "cornerCards")
            let saved = Preferences()
            XCTAssertEqual(saved.sounds, .both)
            XCTAssertFalse(saved.calls || saved.showSeconds || saved.shortcut)
            XCTAssertTrue(saved.corner)
        }
    }

    /// Versions until January 2027 also saved one thing for the day. Its words leave the file with the next save.
    func testStateWithOneThingLoadsAndDropsIt() throws {
        let file = directory.appendingPathComponent("state.json")
        advance(400)
        engine.setPosture(.standing)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["oneThing"] = ["current": "Draft", "enough": false, "day": 0]
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        engine = TimerEngine(stateFileURL: file, settings: .patient)
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
        XCTAssertEqual(engine.currentSeconds, 1100)
        XCTAssertEqual(engine.posture, .standing)
        engine.saveState()
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("Draft"))
    }

    /// Presses every control of every page, in the real window.
    @MainActor func testEverySettingWorks() throws {
        try keepingDefaults {
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            let preferences = Preferences()
            var registered = 0
            preferences.updateShortcut = { registered += 1 }
            @MainActor func window(_ page: SettingsPage) -> SettingsWindow {
                let window = SettingsWindow(engine: engine, preferences: preferences, page: page)
                window.orderFrontRegardless()
                settle()
                return window
            }
            func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }
            @MainActor func press(_ label: String, _ window: NSWindow, line: UInt = #line) throws {
                let item = try XCTUnwrap(Screen.elements(in: window).first {
                    $0.label == label && ["AXButton", "AXCheckBox"].contains($0.role)
                }, "\(label) not found in \(Screen.elements(in: window).map { $0.label + " " + $0.role })", line: line)
                XCTAssertTrue(item.press(), label, line: line)
                settle()
            }

            let general = window(.general)
            XCTAssertEqual(general.frame.size, SettingsView.size)
            try press("Show seconds in the menu bar", general)
            XCTAssertFalse(preferences.showSeconds)
            XCTAssertNotNil(Screen.element("Open Stanza when you log in", in: general))
            try press("Work and breaks", general)
            XCTAssertNotNil(Screen.element("Work: 50", in: general), "The sidebar opens the page")
            general.close()

            let times = window(.times)
            for work in TimerSettings.workChoices {
                try press("Work: \(work)", times)
                XCTAssertEqual(preferences.times.work, work)
            }
            try press("Break: 10", times)
            XCTAssertEqual(preferences.times.shortBreak, 10)
            let long = engine.rhythm.pomodoroLongBreak
            try press("Long breaks", times)
            XCTAssertEqual(engine.rhythm.pomodoroLongBreak, !long)
            try press("Which break is long: Every 2nd", times)
            XCTAssertEqual(engine.rhythm.longBreakAfter, 2)
            try press("Long break: 20", times)
            XCTAssertEqual(preferences.times.longBreak, 20)
            try press("Start breaks by themselves", times)
            XCTAssertFalse(preferences.times.autoBreak)
            try press("Time away counts as a break after: 10", times)
            XCTAssertEqual(preferences.times.away, 10)
            preferences.times.cues = [BreakCue(title: "Mine", line: "")]
            settle()
            try press("Reset", times)
            XCTAssertEqual(preferences.times.work, 50)
            XCTAssertEqual(preferences.times.cues.map(\.title), ["Mine"], "Your suggestions stay")
            XCTAssertNil(Screen.element("Reset", in: times))
            times.close()

            let reminders = window(.reminders)
            try press("Show the card: 2 min", reminders)
            XCTAssertEqual(preferences.times.warning, 120)
            try press("Snooze for: 2 · 5 · 10", reminders)
            XCTAssertEqual(preferences.times.snoozes, [2, 5, 10])
            try press("Hold to snooze: 3 s", reminders)
            XCTAssertEqual(preferences.times.snoozeHold, 3)
            for (title, choice) in [("Before and after", SoundChoice.both), ("Never", .off), ("Before a break", .reminders), ("Never", .off)] {
                try press("Play a sound: " + title, reminders)
                XCTAssertEqual(preferences.sounds, choice)
            }
            reminders.close()

            let screen = window(.screen)
            for look in OtherScreens.allCases {
                try press("Your other screens: " + look.name, screen)
                XCTAssertEqual(preferences.otherScreens, look)
            }
            try press("Hold to skip a break: 5 s", screen)
            XCTAssertEqual(preferences.times.skipHold, 5)
            try press("Add", screen)
            XCTAssertEqual(preferences.times.cues.count, 2)
            try press("Remove suggestion 1", screen)
            XCTAssertEqual(preferences.times.cues.map(\.title), [""])
            try press("Use the original ones", screen)
            XCTAssertEqual(preferences.times.cues, BreakCue.all)
            try press("Small card, In the corner", screen)
            XCTAssertTrue(preferences.corner)
            try press("Whole screen, The break covers it", screen)
            XCTAssertFalse(preferences.corner)
            screen.close()

            let rhythm = window(.rhythm)
            try press("Alternate sitting and standing", rhythm)
            XCTAssertTrue(engine.rhythm.enabled)
            try press("Sitting sessions in a row: 2", rhythm)
            try press("Standing sessions in a row: 4", rhythm)
            XCTAssertEqual([engine.rhythm.sitSessions, engine.rhythm.standSessions], [2, 4])
            try press("Reset", rhythm)
            XCTAssertEqual([engine.rhythm.sitSessions, engine.rhythm.standSessions], [1, 1])
            try press("Remind me after the break", rhythm)
            XCTAssertFalse(preferences.times.postureCard)
            rhythm.close()

            let calls = window(.calls)
            try press("Pause during calls", calls)
            XCTAssertFalse(preferences.calls)
            try press("Pause for 30 minutes", calls)
            XCTAssertEqual(engine.pausedUntil, date.addingTimeInterval(1800))
            try press("Resume", calls)
            XCTAssertTrue(engine.isRunning)
            calls.close()

            let keyboard = window(.keys)
            try press("Open Stanza from any app", keyboard)
            XCTAssertFalse(preferences.shortcut)
            XCTAssertEqual(registered, 1)
            keyboard.cancelOperation(nil)
            XCTAssertFalse(keyboard.isVisible, "Escape closes the window")

            let saved = Preferences()
            XCTAssertFalse(saved.showSeconds || saved.calls || saved.shortcut)
            XCTAssertEqual(saved.sounds, .off)
            XCTAssertEqual(saved.times, preferences.times)
            XCTAssertEqual(saved.otherScreens, .free)
        }
    }
}
