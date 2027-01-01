import XCTest
@testable import StandingDeskTimer

/// The usual times: a warning, a break that starts by itself, and the settings for both.
final class WarningTests: XCTestCase {
    var date = Date(timeIntervalSinceReferenceDate: 700000000)
    var engine: TimerEngine!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }
    /// The breaks that come by themselves, with the usual times.
    private func startUsual(_ change: (inout TimerSettings) -> Void = { _ in }) {
        var settings = TimerSettings()
        change(&settings)
        try? FileManager.default.removeItem(at: directory)
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"), settings: settings)
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
    }
    private func advance(_ seconds: Double, idle: Double = 0) {
        date.addTimeInterval(seconds)
        engine.tick(idle: idle)
    }

    // MARK: - The warning and the break that comes by itself

    func testWarningThenTheBreakStartsByItself() {
        startUsual()
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        XCTAssertEqual(engine.currentSeconds, 3000)
        advance(2939)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertFalse(engine.canSnooze)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.caption, "Break coming up")
        XCTAssertEqual(CardModel.visibleKind(for: engine), .reminder)
        advance(59)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertTrue(engine.isAboutToPrompt, "Look for a call right before the break")
        advance(1)
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.currentSeconds, 300)
        XCTAssertEqual(CardModel.visibleKind(for: engine), .onBreak)
        XCTAssertEqual(chimes, 1)
    }

    func testHiddenCardDoesNotStopTheBreak() {
        startUsual()
        advance(2940)
        engine.dismiss()
        XCTAssertNil(CardModel.visibleKind(for: engine))
        advance(20)
        XCTAssertNil(CardModel.visibleKind(for: engine))
        advance(40)
        XCTAssertEqual(engine.state, .away)
    }

    func testSnoozeFromTheWarningAndFromTheStartOfTheBreak() {
        startUsual()
        engine.updateRhythm(enabled: true)
        engine.snooze(minutes: 5)
        XCTAssertEqual(engine.currentSeconds, 3000, "Nothing to snooze yet")
        advance(2960)
        engine.snooze(minutes: 10)
        XCTAssertEqual(engine.currentSeconds, 600)
        XCTAssertFalse(engine.reminderVisible)
        advance(540)
        XCTAssertTrue(engine.reminderVisible)
        advance(60)
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.nextPostureChange, .standing)
        XCTAssertFalse(engine.canUndoBreak)
        // It came in the middle of a sentence.
        advance(20)
        XCTAssertTrue(engine.canSnooze)
        engine.snooze(minutes: 5)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.currentSeconds, 300)
        XCTAssertEqual(engine.posture, .sitting)
        XCTAssertEqual(engine.rhythmCaption, "Sitting", "The round did not move on")
        XCTAssertEqual(engine.breakNumber, 0)
        advance(240)
        advance(60)
        XCTAssertEqual(engine.nextPostureChange, .standing)
        advance(61)
        XCTAssertFalse(engine.canSnooze)
        engine.snooze(minutes: 5)
        XCTAssertEqual(engine.state, .away)
    }

    func testHeldSnoozeKeepsTheBreakBack() {
        startUsual()
        advance(2940)
        engine.isBeingSnoozed = { true }
        advance(61)
        XCTAssertEqual(engine.state, .desk)
        engine.isBeingSnoozed = { false }
        advance(1)
        XCTAssertEqual(engine.state, .away)
    }

    func testNobodyThereGetsAFullWarningLater() {
        startUsual()
        advance(2800)
        advance(210, idle: 210)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertEqual(engine.state, .desk)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.currentSeconds, 60)
        advance(59)
        XCTAssertEqual(engine.state, .desk)
        advance(1)
        XCTAssertEqual(engine.state, .away)
    }

    /// A Mac that nobody sits at, with an app that keeps the display awake.
    func testNoBreakCoversAScreenWithoutInputForHalfAnHour() {
        startUsual()
        for _ in 0..<80 { date.addTimeInterval(60); engine.tick(idle: 9000, displayHeld: true) }
        XCTAssertEqual(engine.state, .desk)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testCallPauseAndLockHoldTheBreakBack() {
        startUsual()
        advance(2990)
        XCTAssertEqual(engine.currentSeconds, 60)
        engine.setMeeting(true)
        XCTAssertFalse(engine.reminderVisible)
        advance(1800)
        XCTAssertEqual(engine.activeMode, .desk)
        engine.setMeeting(false)
        advance(59)
        XCTAssertFalse(engine.reminderVisible, "A minute of peace after a call")
        XCTAssertEqual(engine.state, .desk)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.currentSeconds, 60)
        advance(30)
        engine.pause()
        advance(600)
        XCTAssertEqual(engine.activeMode, .desk)
        engine.start()
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.currentSeconds, 60)
        engine.systemPause()
        date.addTimeInterval(120)
        engine.tick(locked: true)
        engine.systemResume()
        XCTAssertEqual(engine.state, .desk)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testRelaunchInTheLastMinuteWarnsAgain() {
        startUsual()
        advance(2970)
        date.addTimeInterval(40)
        engine.restoreState()
        engine.onPhaseDue = { XCTFail("No second chime") }
        XCTAssertEqual(engine.state, .desk)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.currentSeconds, 60)
    }

    func testBreakALittleTooEarlyCounts() {
        startUsual()
        engine.updateRhythm(enabled: true)
        advance(2399)
        engine.takeBreak()
        XCTAssertNil(engine.nextPostureChange, "Four fifths are not done yet")
        engine.undoBreak()
        advance(1)
        engine.takeBreak()
        XCTAssertEqual(engine.nextPostureChange, .standing)
        engine.undoBreak()
        XCTAssertEqual(engine.posture, .sitting)
    }

    func testCardSaysTheNewPosition() {
        startUsual()
        engine.updateRhythm(enabled: true)
        advance(2940)
        engine.takeBreak()
        advance(301, idle: 301)
        advance(1)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(CardModel.visibleKind(for: engine), .posture)
        advance(1)
        advance(59)
        XCTAssertNotNil(engine.postureCard)
        advance(1)
        XCTAssertNil(engine.postureCard)

        advance(2900)
        engine.takeBreak()
        engine.backToDesk()
        XCTAssertEqual(engine.postureCard, .sitting)
        engine.keepPosture()
        XCTAssertNil(engine.postureCard)
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(engine.rhythmCaption, "Standing", "The change comes after the next break")
        XCTAssertEqual(engine.postureAfterBreak, .sitting)

        var quiet = engine.settings
        quiet.postureCard = false
        engine.apply(quiet)
        advance(2940)
        engine.takeBreak()
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .sitting)
        XCTAssertNil(engine.postureCard)
    }

    func testEachBreakBringsAnotherCue() {
        startUsual()
        var titles: [String] = []
        for _ in 0..<4 {
            engine.takeBreak()
            titles.append(engine.cue.title)
            advance(200, idle: 200)
            XCTAssertEqual(engine.cue.title, titles.last, "One cue for a whole break")
            engine.backToDesk()
        }
        XCTAssertEqual(titles, ["Take a short walk", "Look far away", "Have some water", "Take a short walk"])
        engine.restoreState()
        engine.takeBreak()
        XCTAssertEqual(engine.cue.title, "Look far away")
        var settings = TimerSettings()
        settings.cues = [BreakCue(title: " ", line: "left out"), BreakCue(title: "Mine", line: "")]
        XCTAssertEqual(settings.cue(for: 1).title, "Mine")
        settings.cues = []
        XCTAssertEqual(settings.cue(for: 1).title, "Take a short walk")
    }

    // MARK: - Choosing the times

    func testNewTimesKeepTheWorkAlreadyDone() {
        startUsual()
        advance(600)
        var settings = TimerSettings()
        settings.work = 30
        settings.shortBreak = 10
        settings.snoozes = [2, 5, 10]
        engine.apply(settings)
        XCTAssertEqual(engine.currentSeconds, 1200)
        XCTAssertEqual(engine.intervalSeconds, 1800)
        engine.pause()
        settings.work = 60
        engine.apply(settings)
        XCTAssertEqual(engine.currentSeconds, 3000)
        engine.start()
        advance(2400)
        // Shorter than the time already worked: still a full warning.
        settings.work = 25
        engine.apply(settings)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.currentSeconds, 60)
        engine.snooze(minutes: 2)
        XCTAssertEqual(engine.currentSeconds, 120)
        XCTAssertFalse(engine.breakIsNear)
        advance(60)
        advance(60)
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.currentSeconds, 600)
        XCTAssertEqual(engine.settings.breakLengths, [2, 10, 15])
        engine.setBreak(minutes: 2)
        XCTAssertEqual(engine.currentSeconds, 120)
    }

    func testAutomaticBreakSwitchedOnWhileTheCardWaits() {
        startUsual { $0.autoBreak = false }
        advance(2940)
        XCTAssertTrue(engine.reminderVisible)
        advance(400)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.caption, "Time to move")
        engine.apply(TimerSettings())
        advance(1)
        XCTAssertEqual(engine.state, .desk, "Not at once")
        XCTAssertEqual(engine.currentSeconds, 60)
        advance(60)
        XCTAssertEqual(engine.state, .away)
    }

    func testSavedTimesSurviveMissingAndBrokenValues() throws {
        var settings = TimerSettings()
        settings.work = 90
        settings.autoBreak = false
        settings.cues = [BreakCue(title: "Stretch", line: "Arms up")]
        XCTAssertEqual(try JSONDecoder().decode(TimerSettings.self, from: JSONEncoder().encode(settings)), settings)
        let odd = #"{"work":0,"shortBreak":"long","snoozes":[],"away":10,"new":1}"#
        settings = try JSONDecoder().decode(TimerSettings.self, from: Data(odd.utf8))
        XCTAssertEqual(settings.work, 50)
        XCTAssertEqual(settings.shortBreak, 5)
        XCTAssertEqual(settings.snoozes, [5, 10, 15])
        XCTAssertEqual(settings.away, 10)
    }

    func testRhythmOfTheVersionBefore() throws {
        func read(_ json: String) throws -> PostureRhythm { try JSONDecoder().decode(PostureRhythm.self, from: Data(json.utf8)) }
        // Three sessions of 25 minutes were the default. With 50 minutes that is one.
        var old = try read(#"{"day":700000000,"completedInCycle":1,"pomodoroLongBreak":true,"enabled":true,"sitSessions":3,"standSessions":1}"#)
        XCTAssertEqual([old.sitSessions, old.standSessions, old.sinceLongBreak], [1, 1, 1])
        XCTAssertEqual(old.currentPosture, .sitting)
        XCTAssertTrue(old.enabled && old.pomodoroLongBreak)
        old = try read(#"{"completedInCycle":3,"pomodoroLongBreak":true,"enabled":true,"sitSessions":3,"standSessions":1}"#)
        XCTAssertEqual(old.currentPosture, .standing)
        XCTAssertTrue(old.nextBreakIsLong)
        // A choice of your own stays, also three and one in the new version.
        old = try read(#"{"completedInCycle":1,"pomodoroLongBreak":false,"enabled":true,"sitSessions":2,"standSessions":2}"#)
        XCTAssertEqual([old.sitSessions, old.standSessions, old.completedInCycle], [2, 2, 1])
        old.configure(sit: 3, stand: 1, currentPosture: .sitting, at: date)
        XCTAssertEqual(try JSONDecoder().decode(PostureRhythm.self, from: JSONEncoder().encode(old)), old)
    }
}
