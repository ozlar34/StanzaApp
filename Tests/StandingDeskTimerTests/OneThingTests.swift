import AppKit
import SwiftUI
import XCTest
@testable import StandingDeskTimer

final class OneThingTests: XCTestCase {
    // Noon, so that a few hours never cross the 4 am day change.
    var date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
    var engine: TimerEngine!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var file: URL { directory.appendingPathComponent("state.json") }

    override func setUp() { reload() }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }
    private func reload() {
        engine = TimerEngine(stateFileURL: file)
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
    }
    private func advance(_ seconds: Double, idle: Double = 0) {
        date.addTimeInterval(seconds)
        engine.tick(idle: idle)
    }

    func testFirstThingStartsFreshIntervalAndNextKeepsClock() {
        advance(400)
        engine.startThing("  Video \n script ")
        XCTAssertEqual(engine.oneThing.current, "Video script")
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(600)
        engine.checkThing()
        XCTAssertNil(engine.oneThing.current)
        XCTAssertEqual(engine.oneThing.finished, "Video script")
        engine.startThing("Call the insurance")
        XCTAssertEqual(engine.oneThing.current, "Call the insurance")
        XCTAssertNil(engine.oneThing.finished)
        XCTAssertEqual(engine.currentSeconds, 900)
    }

    func testEmptyTextDoesNothing() {
        advance(400)
        engine.startThing(" \n ")
        XCTAssertNil(engine.oneThing.current)
        XCTAssertEqual(engine.currentSeconds, 1100)
        engine.startThing(String(repeating: "a", count: 200))
        XCTAssertEqual(engine.oneThing.current?.count, OneThing.maxLength)
    }

    func testRenameAndUncheckKeepClock() {
        engine.startThing("Draft")
        advance(300)
        engine.renameThing("Second draft")
        engine.renameThing("  ")
        XCTAssertEqual(engine.oneThing.current, "Second draft")
        engine.checkThing()
        engine.uncheckThing()
        XCTAssertEqual(engine.oneThing.current, "Second draft")
        XCTAssertEqual(engine.currentSeconds, 1200)
    }

    func testSnoozeKeepsThing() {
        engine.startThing("Draft")
        advance(1501)
        XCTAssertTrue(engine.reminderVisible)
        engine.snooze(minutes: 10)
        XCTAssertEqual(engine.currentSeconds, 600)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertEqual(engine.oneThing.current, "Draft")
    }

    func testThingSurvivesBreakLunchAndRelaunch() {
        engine.startThing("Draft")
        engine.takeBreak()
        advance(301)
        advance(10)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.oneThing.current, "Draft")
        engine.systemPause()
        date.addTimeInterval(3600)
        engine.systemResume()
        XCTAssertEqual(engine.oneThing.current, "Draft")
        engine.saveState()
        date.addTimeInterval(3600)
        reload()
        XCTAssertEqual(engine.currentSeconds, 1500)
        XCTAssertEqual(engine.oneThing.current, "Draft")
    }

    func testNextMorningSuggestsOpenThing() {
        engine.startThing("Draft")
        date.addTimeInterval(14 * 3600) // 2 am still belongs to the evening.
        engine.tick()
        XCTAssertEqual(engine.oneThing.current, "Draft")
        engine.pause()
        date.addTimeInterval(6 * 3600)
        engine.tick()
        XCTAssertNil(engine.oneThing.current)
        XCTAssertEqual(engine.oneThing.suggestion, "Draft")
        reload()
        XCTAssertEqual(engine.oneThing.suggestion, "Draft")
        date.addTimeInterval(24 * 3600)
        engine.tick()
        XCTAssertEqual(engine.oneThing.suggestion, "Draft")
    }

    func testEnoughLastsUntilTomorrow() {
        engine.startThing("Draft")
        engine.setEnoughForToday(true)
        XCTAssertFalse(engine.oneThing.enough)
        engine.checkThing()
        engine.setEnoughForToday(true)
        XCTAssertNil(engine.oneThing.shown)
        reload()
        XCTAssertTrue(engine.oneThing.enough)
        date.addTimeInterval(24 * 3600)
        reload()
        XCTAssertEqual(engine.oneThing.enough, false)
        XCTAssertNil(engine.oneThing.suggestion)
        XCTAssertNil(engine.oneThing.finished)
    }

    func testStateFromOlderVersionLoads() throws {
        engine.saveState()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "oneThing"))
        json["posture"] = "standing"
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        reload()
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(engine.oneThing, OneThing())
    }

    /// Types into the real panel through the same key path as the app.
    @MainActor func testTypingEditingKeysAndReturn() async throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        let panel = MenuPanel(contentRect: NSRect(origin: .zero, size: MenuView.size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = ArrowCursorHostingView(rootView: MenuView(engine: engine, preferences: preferences))
        panel.orderFrontRegardless()
        panel.makeKey()
        defer { panel.orderOut(nil); panel.contentView = nil }
        for _ in 0..<40 where !(panel.firstResponder is NSTextView) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let text = try XCTUnwrap(panel.firstResponder as? NSTextView, "The field takes focus when the panel opens")
        func key(_ character: String, _ flags: NSEvent.ModifierFlags = .command, code: UInt16 = 0) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                           windowNumber: panel.windowNumber, context: nil, characters: character,
                                           charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
        }
        text.insertText("Video script", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(preferences.draft, "Video script")
        XCTAssertTrue(panel.editText(try key("a")))
        XCTAssertEqual(text.selectedRange().length, 12)
        // Put the user's clipboard back after the paste.
        let clipboard = NSPasteboard.general
        let before = clipboard.string(forType: .string)
        clipboard.clearContents()
        clipboard.setString("Pasted", forType: .string)
        XCTAssertTrue(panel.editText(try key("v")))
        clipboard.clearContents()
        if let before { clipboard.setString(before, forType: .string) }
        XCTAssertEqual(text.string, "Pasted")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(text.allowsUndo)
        XCTAssertNotNil(text.undoManager)
        XCTAssertTrue(panel.editText(try key("z")))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(text.string, "Video script")
        XCTAssertEqual(preferences.draft, "Video script")
        XCTAssertTrue(panel.editText(try key("z", [.command, .shift])))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(preferences.draft, "Pasted")
        XCTAssertTrue(panel.editText(try key("z")))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(panel.editText(try key("p")))
        XCTAssertFalse(panel.editText(try key("a", [])))
        panel.sendEvent(try key("\r", [], code: 36))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(engine.oneThing.current, "Video script")
        XCTAssertEqual(preferences.draft, "")
    }

    @MainActor func testTextPointerAndCheckCircleClick() async throws {
        _ = NSApplication.shared
        let panel = MenuPanel(contentRect: NSRect(origin: .zero, size: MenuView.size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = ArrowCursorHostingView(rootView: MenuView(engine: engine, preferences: Preferences()))
        panel.contentView = host
        panel.orderFrontRegardless()
        panel.makeKey()
        defer { panel.orderOut(nil); panel.contentView = nil }
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(panel.isOverText(at: NSPoint(x: 150, y: MenuView.size.height - 268)))
        XCTAssertFalse(panel.isOverText(at: NSPoint(x: 80, y: MenuView.size.height - 313)))

        engine.startThing("Draft")
        try await Task.sleep(nanoseconds: 300_000_000)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let click = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 119, y: MenuView.size.height - 263), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            panel.sendEvent(click)
        }
        XCTAssertEqual(engine.oneThing.current, "Draft", "The check shows before the thing is replaced")
        try await Task.sleep(nanoseconds: 900_000_000)
        XCTAssertEqual(engine.oneThing.finished, "Draft")
        XCTAssertNil(engine.oneThing.current)
    }

    func testChoosingAfterNotToday() {
        engine.setEnoughForToday(true)
        engine.pause()
        engine.startThing("Draft")
        XCTAssertEqual(engine.oneThing.current, "Draft")
        XCTAssertEqual(engine.pauseReason, .manual)
        XCTAssertFalse(engine.oneThing.enough)
        engine.start()
        engine.checkThing()
        engine.setEnoughForToday(true)
        engine.takeBreak()
        advance(60)
        engine.startThing("Next")
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.currentSeconds, 240)
    }

    func testEscapeLeavesChangeFirst() throws {
        let preferences = Preferences()
        preferences.page = .change
        var closed = false
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                    windowNumber: 0, context: nil, characters: "\u{1b}",
                                                    charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        XCTAssertTrue(PanelCommand.handle(escape, engine: engine, preferences: preferences) { closed = true })
        XCTAssertEqual(preferences.page, .timer)
        XCTAssertFalse(closed)
    }

    func testClearThingKeepsClockAndSuppressesPromptUntilTomorrow() {
        engine.startThing("Draft")
        advance(400)
        engine.clearThing()
        XCTAssertNil(engine.oneThing.current)
        XCTAssertNil(engine.oneThing.finished)
        XCTAssertNil(engine.oneThing.shown)
        XCTAssertTrue(engine.oneThing.enough)
        XCTAssertEqual(engine.currentSeconds, 1100)
        reload()
        XCTAssertTrue(engine.oneThing.enough)
        date.addTimeInterval(24 * 3600)
        reload()
        XCTAssertFalse(engine.oneThing.enough)
        XCTAssertNil(engine.oneThing.suggestion)
    }

    @MainActor func testTimerShortcutsBlockedWhileTypingInAutomaticThingForm() throws {
        let preferences = Preferences()
        let cmd1 = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                  timestamp: 0, windowNumber: 0, context: nil, characters: "1",
                                                  charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18))
        let cmdP = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                  timestamp: 0, windowNumber: 0, context: nil, characters: "p",
                                                  charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35))
        // Panel opens straight into "One thing for today" while page is still .timer.
        XCTAssertTrue(PanelCommand.isEditingThing(engine: engine, preferences: preferences))
        XCTAssertFalse(PanelCommand.handle(cmd1, engine: engine, preferences: preferences, close: {}))
        XCTAssertFalse(PanelCommand.handle(cmdP, engine: engine, preferences: preferences, close: {}))
        XCTAssertEqual(engine.state, .desk)
        // Once a thing is chosen, shortcuts work again.
        engine.startThing("Draft")
        XCTAssertFalse(PanelCommand.isEditingThing(engine: engine, preferences: preferences))
        XCTAssertTrue(PanelCommand.handle(cmdP, engine: engine, preferences: preferences, close: {}))
        XCTAssertEqual(engine.pauseReason, .manual)
    }
}
