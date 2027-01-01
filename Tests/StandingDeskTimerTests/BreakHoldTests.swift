import AppKit
import SwiftUI
import XCTest
@testable import StandingDeskTimer

/// The break can only be skipped by holding for three seconds.
final class BreakHoldTests: XCTestCase {
    var date = Date(timeIntervalSinceReferenceDate: 700_000_000)
    var uptime: TimeInterval = 1000
    var pressed = true
    var engine: TimerEngine!
    var hold: BreakHold!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() {
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"))
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
        engine.setEnoughForToday(true)
        engine.takeBreak()
        pressed = true
        hold = BreakHold(engine: engine)
        hold.clock = { [unowned self] in self.uptime }
        hold.pointerIsDown = { [unowned self] in self.pressed }
    }

    override func tearDown() {
        hold.cancel()
        try? FileManager.default.removeItem(at: directory)
    }

    /// Time as it passes while the app runs: a look every tenth of a second.
    private func wait(_ seconds: TimeInterval, _ each: () -> Void = {}) {
        for _ in 0..<Int((seconds * 10).rounded()) {
            uptime += 0.1
            date.addTimeInterval(0.1)
            each()
            hold.look()
        }
    }

    func testOneSecondDoesNothingAndThreeSecondsEndTheBreak() {
        for source in [BreakHold.Source.pointer, .escape] {
            hold.begin(source)
            wait(1)
            hold.end(source)
            XCTAssertFalse(hold.isHeld)
            wait(4)
            XCTAssertEqual(engine.state, .away)
            hold.begin(source)
            wait(2.8)
            XCTAssertEqual(engine.state, .away)
            XCTAssertTrue(hold.isHeld)
            wait(0.3)
            XCTAssertEqual(engine.state, .desk)
            XCTAssertEqual(engine.currentSeconds, 1500)
            XCTAssertFalse(hold.isHeld)
            engine.takeBreak()
        }
    }

    func testShortHoldsDoNotAddUp() {
        for _ in 0..<5 {
            hold.begin(.pointer)
            wait(1)
            hold.end(.pointer)
        }
        XCTAssertEqual(engine.state, .away)
    }

    func testLostMouseUpEndsTheHold() {
        hold.begin(.pointer)
        wait(1)
        pressed = false
        wait(3)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(engine.state, .away)
    }

    func testStreamDeckHoldNeedsItsMessages() {
        hold.begin(.streamDeck)
        wait(1)
        XCTAssertFalse(hold.isHeld, "Silence means that the key is up")
        XCTAssertEqual(engine.state, .away)
        hold.begin(.streamDeck)
        wait(3.1) { hold.begin(.streamDeck) }
        XCTAssertEqual(engine.state, .desk)
    }

    func testTimeInWhichTheAppWasStuckDoesNotCount() {
        hold.begin(.escape)
        wait(1)
        uptime += 20
        hold.look()
        XCTAssertEqual(engine.state, .away)
        wait(1.5)
        XCTAssertEqual(engine.state, .away)
        wait(0.6)
        XCTAssertEqual(engine.state, .desk)
    }

    func testAnotherSourceCannotStealOrEndAHold() {
        hold.begin(.pointer)
        wait(2)
        hold.begin(.escape)
        hold.end(.escape)
        XCTAssertEqual(hold.source, .pointer)
        wait(1.1)
        XCTAssertEqual(engine.state, .desk)
    }

    func testCallPauseOrFinishedBreakEndTheHold() {
        hold.begin(.escape)
        wait(1)
        engine.setMeeting(true)
        wait(0.1)
        XCTAssertFalse(hold.isHeld)
        engine.setMeeting(false)
        hold.begin(.escape)
        wait(1)
        engine.pause()
        wait(3)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.start()
        XCTAssertEqual(engine.state, .away)
        // A finished break needs no hold. The next input starts desk time.
        date.addTimeInterval(400)
        hold.begin(.escape)
        XCTAssertFalse(hold.isHeld)
        engine.tick(idle: 0)
        XCTAssertEqual(engine.state, .desk)
        hold.begin(.escape)
        XCTAssertFalse(hold.isHeld)
    }

    func testFinishedBreakStartsDeskTimeWithTheNextInput() {
        date.addTimeInterval(301)
        engine.tick(idle: 301)
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.caption, "Break complete")
        date.addTimeInterval(60)
        engine.tick(idle: 361)
        XCTAssertEqual(engine.state, .away)
        date.addTimeInterval(1)
        engine.tick(idle: 0.2)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    /// The real windows: mouse, Escape and every other key on the break screen.
    @MainActor func testBreakWindowsOnlyEndWithAHold() async throws {
        _ = NSApplication.shared
        engine.backToDesk()
        let preferences = Preferences()
        let corner = preferences.corner
        defer { preferences.corner = corner }
        preferences.corner = false
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        XCTAssertTrue(controller.screens.isEmpty)
        engine.takeBreak()
        try await Task.sleep(nanoseconds: 900_000_000)
        XCTAssertEqual(controller.screens.map(\.frame), NSScreen.screens.map(\.frame))
        XCTAssertNil(controller.card)
        let window = try XCTUnwrap(controller.screens.first)
        XCTAssertGreaterThan(window.level.rawValue, NSWindow.Level.mainMenu.rawValue, "It covers the menu bar")

        func key(_ type: NSEvent.EventType, _ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], repeating: Bool = false) throws {
            window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: repeating, keyCode: code)))
        }
        for (characters, code, flags) in [("1", 18, .command), (".", 47, .command), ("w", 13, .command), ("\r", 36, []), (" ", 49, [])]
            as [(String, UInt16, NSEvent.ModifierFlags)] {
            try key(.keyDown, characters, code, flags)
            try key(.keyUp, characters, code, flags)
        }
        XCTAssertEqual(engine.state, .away)

        try key(.keyDown, "\u{1b}", 53)
        wait(1) { try? key(.keyDown, "\u{1b}", 53, repeating: true) }
        XCTAssertTrue(hold.isHeld)
        try key(.keyUp, "\u{1b}", 53)
        XCTAssertFalse(hold.isHeld)
        try key(.keyDown, "\u{1b}", 53)
        window.resignKey()
        XCTAssertFalse(hold.isHeld, "Another window took the keyboard, so the key-up would get lost")

        let skip = try XCTUnwrap(Screen.element("Skip break", in: window))
        try Screen.click(skip.center, in: window)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(engine.state, .away)
        try Screen.mouse(.leftMouseDown, skip.center, in: window)
        XCTAssertEqual(hold.source, .pointer)
        // A screen that is unplugged takes the button with it.
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(engine.state, .away)
        wait(3.1)
        XCTAssertEqual(engine.state, .desk)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(window.isVisible)
    }

    @MainActor func testCallAndCornerStyleLeaveTheScreensFree() async throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        let corner = preferences.corner
        defer { preferences.corner = corner }
        preferences.corner = false
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        XCTAssertFalse(controller.screens.isEmpty)
        engine.setMeeting(true)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        engine.setMeeting(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(controller.screens.isEmpty)
        engine.backToDesk()
        try await Task.sleep(nanoseconds: 100_000_000)
        preferences.corner = true
        engine.takeBreak()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        XCTAssertNotNil(controller.card)
        engine.backToDesk()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertNil(controller.card)
    }

    func testThreeCuesInOrderOneAMinute() {
        let titles = (0..<7).map { BreakCue.at(elapsed: $0 * 60 + 30).title }
        XCTAssertEqual(titles, ["Take a short walk", "Look far away", "Have some water",
                                "Take a short walk", "Look far away", "Have some water", "Take a short walk"])
        XCTAssertEqual(BreakCue.all.map(\.line), ["To the kitchen and back is enough",
                                                  "Find the most distant thing outside the window",
                                                  "Fill your glass on the way back"])
        XCTAssertEqual(BreakCue.at(elapsed: 0).title, "Take a short walk")
        XCTAssertEqual(BreakCue.at(elapsed: 59).title, "Take a short walk")
        XCTAssertEqual(BreakCue.at(elapsed: 60).title, "Look far away")
        XCTAssertEqual(BreakCue.at(elapsed: -5).title, "Take a short walk")
    }

    func testHangGuardActsOnlyWhenTheMainThreadStops() {
        let hang = expectation(description: "hang")
        let guardian = HangGuard { hang.fulfill() }
        guardian.start()
        // The main thread is busy for good: nothing answers the guard.
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(description: "answers")], timeout: 3), .timedOut)
        Thread.sleep(forTimeInterval: 11)
        wait(for: [hang], timeout: 1)

        let calm = expectation(description: "no hang")
        calm.isInverted = true
        let other = HangGuard { calm.fulfill() }
        other.start()
        wait(for: [calm], timeout: 11)
        other.stop()
    }
}
