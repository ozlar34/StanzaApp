import XCTest
import AppKit
@testable import StandingDeskTimer

final class TimerTests: XCTestCase {
    var date = Date(timeIntervalSinceReferenceDate: 700000000)
    var engine: TimerEngine!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() {
        reload()
    }
    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }
    private func reload() {
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"), settings: .patient)
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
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
    private func advance(_ seconds: Double, idle: Double = 0, held: Bool = false) {
        date.addTimeInterval(seconds)
        engine.tick(idle: idle, displayHeld: held)
    }

    func testPostureCorrectionKeepsCountdownEvenWhenDue() {
        advance(400)
        engine.setPosture(.standing)
        XCTAssertEqual(engine.currentSeconds, 1100)
        advance(1102)
        XCTAssertTrue(engine.isBreakDue)
        engine.setPosture(.sitting)
        // Changing posture never replaces a break or restarts the clock.
        XCTAssertTrue(engine.isBreakDue)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.posture, .sitting)
    }

    func testCountdownRingUsesCurrentInterval() {
        XCTAssertEqual(engine.remainingFraction, 1)
        advance(375)
        engine.setPosture(.standing)
        XCTAssertEqual(engine.remainingFraction, 0.75)
        advance(1126)
        XCTAssertEqual(engine.remainingFraction, 0)
        engine.snooze(minutes: 10)
        advance(300)
        XCTAssertEqual(engine.remainingFraction, 0.5)
        engine.takeBreak()
        advance(3)
        XCTAssertEqual(engine.remainingFraction, 0.99, accuracy: 0.0001)
        engine.undoBreak()
        XCTAssertEqual(engine.remainingFraction, 297.0 / 600)
    }

    func testSnoozeFromNow() {
        advance(1580)
        engine.snooze(minutes: 5)
        XCTAssertEqual(engine.caption, "Snoozed, break in")
        advance(299)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testSnoozeForChosenMinutes() {
        advance(1500)
        engine.snooze(minutes: 15)
        XCTAssertEqual(engine.currentSeconds, 900)
        advance(899)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testReminderStaysVisibleUntilDismissed() {
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
        advance(21)
        XCTAssertTrue(engine.reminderVisible)
        advance(600, idle: 600)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertTrue(engine.isBreakDue)
        engine.dismiss()
        XCTAssertFalse(engine.reminderVisible)
        advance(600)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertEqual(chimes, 1)
    }

    func testDismissalSurvivesRelaunch() {
        advance(1501)
        engine.dismiss()
        reload()
        advance(650)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertTrue(engine.isBreakDue)
    }

    func testMeetingFreezesAndDoesNotCreditMovement() {
        advance(1495)
        engine.setMeeting(true)
        advance(1800, idle: 1700)
        XCTAssertEqual(engine.currentSeconds, 5)
        XCTAssertEqual(engine.pauseReason, .meeting)
        engine.setMeeting(false)
        advance(6)
        XCTAssertFalse(engine.reminderVisible)
        advance(54)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testMeetingInterruptsVisibleCard() {
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        advance(1501)
        engine.setMeeting(true)
        XCTAssertFalse(engine.reminderVisible)
        engine.setMeeting(false)
        advance(60)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(chimes, 1)
    }

    func testManualPauseSurvivesCallsLockAndRelaunch() {
        advance(345)
        engine.pause()
        engine.setMeeting(true)
        engine.systemPause()
        advance(900)
        engine.systemResume()
        engine.setMeeting(false)
        reload()
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.start()
        XCTAssertEqual(engine.currentSeconds, 1155)
    }

    func testTimedPauseRestoresAndYieldsToMeeting() {
        advance(50)
        engine.pause(minutes: 30)
        advance(500)
        reload()
        XCTAssertEqual(engine.pauseReason, .timed)
        engine.setMeeting(true)
        advance(1300)
        XCTAssertEqual(engine.pauseReason, .meeting)
        engine.setMeeting(false)
        XCTAssertTrue(engine.isRunning)
        XCTAssertEqual(engine.currentSeconds, 1450)
    }

    func testOverrideUntilCallEnds() {
        engine.setMeeting(true)
        engine.start()
        advance(1)
        engine.setMeeting(true)
        XCTAssertTrue(engine.isRunning)
        engine.setMeeting(false)
        engine.setMeeting(true)
        XCTAssertEqual(engine.pauseReason, .meeting)
    }

    func testIdleThenLockCountsOnce() {
        advance(950)
        advance(230, idle: 230)
        engine.systemPause(idleSeconds: 230)
        advance(75)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testShortLockDoesNotCountReadingWithReminderVisibleAsABreak() {
        advance(1500)
        advance(320, idle: 320)
        XCTAssertTrue(engine.reminderVisible)
        engine.systemPause(idleSeconds: 320)
        date.addTimeInterval(10)
        engine.systemResume()
        engine.onPhaseDue = { XCTFail("Returning to the same reminder should be silent") }
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.currentSeconds, -321)
    }

    func testShortLockAndLongLunch() {
        advance(1000)
        engine.systemPause()
        advance(299)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 500)
        engine.systemPause()
        advance(2400)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testDeferWhileIdleThenReturn() {
        advance(1400)
        advance(101, idle: 101)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testNaturalBreakAndVideo() {
        advance(400, idle: 400, held: true)
        XCTAssertEqual(engine.state, .desk)
        advance(299, idle: 699)
        XCTAssertEqual(engine.state, .desk)
        advance(1, idle: 700)
        XCTAssertEqual(engine.state, .away)
        XCTAssertTrue(engine.breakHidden)
        advance(1200, idle: 1900)
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testBreakSpansLockAndWaitsForInput() {
        engine.takeBreak()
        advance(40)
        engine.systemPause()
        advance(500)
        XCTAssertEqual(engine.state, .away)
        engine.systemResume()
        advance(1, idle: 501)
        XCTAssertEqual(engine.currentSeconds, -241)
        advance(1)
        XCTAssertEqual(engine.state, .desk)
    }

    func testWakeUpdatesWalkBeforeNextHeartbeatAndSkipsMissedChime() {
        engine.takeBreak()
        advance(290)
        engine.systemPause()
        date.addTimeInterval(11)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, -1)
        engine.onPhaseDue = { XCTFail("The walk ended while asleep") }
        advance(1, idle: 12)
        XCTAssertEqual(engine.state, .away)
        advance(1)
        XCTAssertEqual(engine.state, .desk)
    }

    func testRunningBreakCannotBeHidden() throws {
        engine.takeBreak()
        engine.dismiss()
        XCTAssertFalse(engine.breakHidden)
        advance(20)
        engine.saveState()
        // Older versions could hide the card of a running break, and saved that.
        let file = directory.appendingPathComponent("state.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["breakHidden"] = true
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        reload()
        XCTAssertEqual(CardModel.visibleKind(for: engine), .onBreak)
        XCTAssertEqual(engine.currentSeconds, 280)
    }

    func testRelaunchAfterLongAbsenceEndsBreak() {
        engine.setPosture(.standing)
        engine.takeBreak()
        date.addTimeInterval(300)
        reload()
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertNil(CardModel.visibleKind(for: engine))
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testTimedPauseExpiresWhileAppIsClosed() {
        advance(1200)
        engine.pause(minutes: 15)
        date.addTimeInterval(915)
        reload()
        XCTAssertEqual(engine.state, .desk)
        XCTAssertNil(engine.pausedUntil)
        XCTAssertEqual(engine.currentSeconds, 285)
    }

    func testDelayedTickCountsTimeSinceTimedPauseExpired() throws {
        advance(1200)
        engine.pause(minutes: 15)
        advance(915)
        XCTAssertEqual(engine.currentSeconds, 285)
        let saved = try TimerEngine.PersistedState.read(from: directory.appendingPathComponent("state.json"))
        XCTAssertEqual(saved.currentSeconds, 285)
        XCTAssertEqual(saved.deadline, date.addingTimeInterval(285))
        reload()
        XCTAssertEqual(engine.currentSeconds, 285)
    }

    func testLockBetweenPauseExpiryAndHeartbeatPreservesElapsedTime() {
        advance(1200)
        engine.pause(minutes: 15)
        date.addTimeInterval(915)
        engine.systemPause()
        date.addTimeInterval(30)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 285)
        reload()
        XCTAssertEqual(engine.currentSeconds, 285)
    }

    func testCallStartingBetweenPauseExpiryAndHeartbeatFreezesAtCallStart() {
        advance(1200)
        engine.pause(minutes: 15)
        date.addTimeInterval(915)
        engine.setMeeting(true)
        engine.tick()
        XCTAssertEqual(engine.pauseReason, .meeting)
        XCTAssertEqual(engine.currentSeconds, 285)
    }

    func testCallEndingAfterPauseExpiryDoesNotConsumeMeetingTime() {
        advance(1200)
        engine.pause(minutes: 15)
        engine.setMeeting(true)
        date.addTimeInterval(915)
        engine.setMeeting(false)
        engine.tick()
        XCTAssertTrue(engine.isRunning)
        XCTAssertEqual(engine.currentSeconds, 300)
    }

    func testRelaunchKeepsRemainingMeetingGrace() {
        advance(1495)
        engine.setMeeting(true)
        engine.setMeeting(false)
        date.addTimeInterval(20)
        reload()
        advance(39)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testMeetingEndingDuringShortLockStillGivesGrace() {
        advance(1499)
        engine.setMeeting(true)
        engine.systemPause()
        advance(10)
        engine.setMeeting(false)
        advance(5)
        engine.systemResume()
        advance(54)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testStreamDeckPressUsesDeadlineBetweenTicks() {
        advance(1499.5)
        date.addTimeInterval(0.6)
        engine.keyPress()
        XCTAssertEqual(engine.state, .away)
        XCTAssertFalse(engine.canUndoBreak)
        // A press does not end a running break, up to its last second.
        engine.keyPress()
        XCTAssertEqual(engine.state, .away)
        date.addTimeInterval(298.5)
        engine.keyPress()
        XCTAssertEqual(engine.state, .away)
        date.addTimeInterval(2)
        engine.keyPress()
        XCTAssertEqual(engine.state, .desk)
        engine.keyPress()
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.keyPress()
        XCTAssertTrue(engine.isRunning)
    }

    func testStaleCardActionsCannotSilenceNextIntervalOrCancelPause() {
        advance(1500)
        engine.snooze(minutes: 5)
        engine.dismiss()
        advance(300)
        XCTAssertTrue(engine.reminderVisible)
        engine.takeBreak()
        engine.pause()
        engine.backToDesk()
        XCTAssertEqual(engine.pauseReason, .manual)
        XCTAssertEqual(engine.activeMode, .away)
    }

    func testLockClearsUndoEvenForARunningWalk() {
        engine.takeBreak()
        engine.systemPause()
        engine.systemResume()
        XCTAssertFalse(engine.canUndoBreak)
    }

    func testSleepAcrossTimedPauseExpiryFreezesDeskUntilWake() {
        advance(1200)
        engine.pause(minutes: 15)
        advance(890)
        engine.systemPause()
        date.addTimeInterval(30) // No heartbeat while asleep.
        engine.systemResume()
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 299)
    }

    func testLongSleepAfterTimedPauseExpiryStartsFreshInterval() {
        advance(1200)
        engine.pause(minutes: 15)
        engine.systemPause()
        date.addTimeInterval(1200)
        engine.systemResume()
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 1499)
    }

    func testPostureChangeKeepsOverdueStateBetweenTicks() {
        advance(1499.5)
        date.addTimeInterval(0.5)
        engine.setPosture(.standing)
        advance(1)
        XCTAssertTrue(engine.isBreakDue)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(engine.posture, .standing)
    }

    func testFirstLaunchDoesNotReportMissingStateAsFailure() {
        engine.onSaveFailure = { XCTFail("No save file is normal on first launch") }
        XCTAssertFalse(engine.restoreState())
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 1499)
    }

    func testOutOfRangeSavedTimesRecoverSafely() throws {
        let url = directory.appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var failures = 0
        engine.onSaveFailure = { failures += 1 }
        for field in [#""currentSeconds":-9223372036854775808"#, #""currentSeconds":10,"deadline":1e100"#] {
            let json = #"{"state":"sitting","isRunning":true,"savedAt":700000000,\#(field)}"#
            try Data(json.utf8).write(to: url)
            XCTAssertFalse(engine.restoreState())
            XCTAssertEqual(engine.currentSeconds, 1500)
            XCTAssertTrue(engine.isRunning)
        }
        XCTAssertEqual(failures, 2)
    }

    func testLegacyState() throws {
        let data = #"{"state":"standing","currentSeconds":96,"isRunning":true,"savedAt":700000000}"#
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(data.utf8).write(to: directory.appendingPathComponent("state.json"))
        advance(12)
        reload()
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.currentSeconds, 84)
    }

    func testDelayedCallbacksAndFormatting() {
        advance(100.2)
        XCTAssertEqual(engine.currentSeconds, 1400)
        advance(1401)
        XCTAssertEqual(engine.formattedTime, "00:01")
        XCTAssertEqual(TimerEngine.clock(-7323), "2:02:03")
        XCTAssertEqual(TimerEngine.ago(-59), "just now")
        XCTAssertEqual(TimerEngine.ago(-61), "1 min ago")
        XCTAssertEqual(TimerEngine.ago(-3900), "1 h 5 min ago")
    }

    func testCallSignalDelayHoldAndTwoWayAudio() {
        var monitor = CallMonitor()
        // Brief signals (under 10 s, like a quick camera check or chime) do not pause.
        XCTAssertFalse(monitor.update(signalActive: false, now: date))
        XCTAssertFalse(monitor.update(signalActive: true, now: date))
        XCTAssertFalse(monitor.update(signalActive: true, now: date.addingTimeInterval(5)))
        XCTAssertFalse(monitor.update(signalActive: false, now: date.addingTimeInterval(8)))
        // Continuous signal for 10 s starts the call pause.
        XCTAssertFalse(monitor.update(signalActive: true, now: date.addingTimeInterval(10)))
        XCTAssertFalse(monitor.update(signalActive: true, now: date.addingTimeInterval(15)))
        XCTAssertTrue(monitor.update(signalActive: true, now: date.addingTimeInterval(20)))
        // Release waits 15 s of silence; a brief return resets the countdown.
        XCTAssertTrue(monitor.update(signalActive: false, now: date.addingTimeInterval(25)))
        XCTAssertTrue(monitor.update(signalActive: false, now: date.addingTimeInterval(35)), "Only ten silent seconds")
        XCTAssertTrue(monitor.update(signalActive: true, now: date.addingTimeInterval(36)))
        XCTAssertTrue(monitor.update(signalActive: false, now: date.addingTimeInterval(40)))
        XCTAssertTrue(monitor.update(signalActive: false, now: date.addingTimeInterval(50)))
        XCTAssertFalse(monitor.update(signalActive: false, now: date.addingTimeInterval(55)))
        monitor.reset()
        XCTAssertFalse(monitor.isTracking)

        // App owner grouping and two-way audio matching.
        let chromeMain = CallMonitor.appOwner(bundleID: "com.google.Chrome",
                                              executablePath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        let chromeHelper = CallMonitor.appOwner(bundleID: "com.google.Chrome.helper",
                                                executablePath: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
        let voiceInk = CallMonitor.appOwner(bundleID: "com.prakashjoshipax.VoiceInk",
                                            executablePath: "/Applications/VoiceInk.app/Contents/MacOS/VoiceInk")
        XCTAssertEqual(chromeMain, chromeHelper)
        XCTAssertNotEqual(chromeMain, voiceInk)

        // Dictating in VoiceInk while YouTube plays in Chrome is not a call.
        XCTAssertFalse(CallMonitor.hasTwoWayAudio(in: [
            .init(input: true, output: false, owner: voiceInk),
            .init(input: false, output: true, owner: chromeHelper)
        ]))
        // One process doing both input and output (e.g. FaceTime or browser audio service) is a call.
        XCTAssertTrue(CallMonitor.hasTwoWayAudio(in: [
            .init(input: true, output: true, owner: nil)
        ]))
        // Two helpers inside the same app bundle doing input and output is a call.
        XCTAssertTrue(CallMonitor.hasTwoWayAudio(in: [
            .init(input: true, output: false, owner: chromeMain),
            .init(input: false, output: true, owner: chromeHelper)
        ]))

        // Smoke-test live macOS Core Audio and CoreMediaIO hardware listeners.
        let watcher = CallHardwareWatcher()
        watcher.start()
        _ = CallMonitor.hasTwoWayAudio()
        _ = CallMonitor.hasActiveCamera()
        watcher.stop()
    }

    func testMenuBarTimeWithoutSeconds() {
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "25m")
        advance(59)
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "25m")
        advance(1)
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "24m")
        advance(1379) // 61 s left
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "2m")
        advance(1) // 60 s left
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "01:00")
        advance(1) // 59 s left
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "00:59")
        advance(59) // 0 s left
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "00:00")
        advance(30) // -30 s
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "00:00")
        advance(30) // -60 s
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "+1m")
        advance(3540) // -3600 s
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "+1h")
        advance(60) // -3660 s
        XCTAssertEqual(engine.menuBarTime(showSeconds: false), "+1h 1m")
    }

    func testAboutToPromptJustBeforeACardOrChime() {
        XCTAssertFalse(engine.isAboutToPrompt)
        advance(1498)
        XCTAssertFalse(engine.isAboutToPrompt)
        // A late tick: the engine still shows two seconds.
        date.addTimeInterval(1)
        XCTAssertTrue(engine.isAboutToPrompt)
        engine.pause(minutes: 15)
        XCTAssertFalse(engine.isAboutToPrompt)
        date.addTimeInterval(900)
        XCTAssertTrue(engine.isAboutToPrompt, "The pause ends with the next tick")
        engine.start()
        // Overdue without a card, because nobody is there: it can come any second.
        advance(65, idle: 100)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertTrue(engine.isAboutToPrompt)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertFalse(engine.isAboutToPrompt)
        engine.dismiss()
        XCTAssertFalse(engine.isAboutToPrompt)
        engine.takeBreak()
        advance(299, idle: 299)
        XCTAssertTrue(engine.isAboutToPrompt)
        advance(1, idle: 300)
        XCTAssertFalse(engine.isAboutToPrompt)
    }

    func testPendingReminderReturnsAfterRelaunch() {
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
        reload()
        engine.onPhaseDue = { XCTFail("No second chime for the same reminder") }
        advance(2)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testRestartWhilePausedAndResume() {
        advance(123)
        engine.pause()
        engine.restartTimer()
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.start()
        advance(2)
        XCTAssertEqual(engine.currentSeconds, 1498)
    }

    func testEarlyBreakUndoRestoresDeadlineAndPosture() {
        advance(1200)
        engine.setPosture(.standing)
        let deadline = engine.deadline
        engine.takeBreak()
        advance(1)
        XCTAssertTrue(engine.canUndoBreak)
        engine.undoBreak()
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(engine.deadline, deadline)
        XCTAssertEqual(engine.currentSeconds, 299)
        XCTAssertFalse(engine.canUndoBreak)
        reload()
        XCTAssertEqual(engine.currentSeconds, 299)
    }

    func testUndoFromSnoozePreservesOriginalDueTime() {
        advance(1501)
        engine.snooze(minutes: 10)
        advance(598)
        engine.takeBreak()
        advance(4)
        engine.undoBreak()
        XCTAssertEqual(engine.intervalSeconds, 600)
        XCTAssertTrue(engine.snoozed)
        XCTAssertEqual(engine.currentSeconds, -2)
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        advance(1)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(chimes, 1)
    }

    func testUndoExpiresAndDoesNotInterruptOtherPhases() {
        engine.takeBreak()
        advance(TimerEngine.undoSeconds)
        engine.undoBreak()
        XCTAssertEqual(engine.state, .away)
        engine.backToDesk()
        engine.takeBreak()
        engine.restartTimer()
        XCTAssertFalse(engine.canUndoBreak)
        engine.backToDesk()
        engine.takeBreak()
        engine.setMeeting(true)
        engine.undoBreak()
        XCTAssertEqual(engine.pauseReason, .meeting)
        engine.setMeeting(false)
        XCTAssertFalse(engine.canUndoBreak)
        engine.backToDesk()
        advance(1500)
        engine.takeBreak()
        XCTAssertFalse(engine.canUndoBreak)
        engine.backToDesk()
        advance(310, idle: 310)
        XCTAssertFalse(engine.canUndoBreak)
    }

    func testCallAndPauseClearTheScreenAndTheBreakGoesOnAfter() {
        engine.takeBreak()
        advance(22)
        engine.setMeeting(true)
        XCTAssertNil(CardModel.visibleKind(for: engine))
        advance(600)
        engine.setMeeting(false)
        XCTAssertEqual(CardModel.visibleKind(for: engine), .onBreak)
        XCTAssertEqual(engine.currentSeconds, 278)
        engine.pause()
        XCTAssertNil(CardModel.visibleKind(for: engine))
        engine.start()
        XCTAssertEqual(CardModel.visibleKind(for: engine), .onBreak)
        XCTAssertEqual(engine.currentSeconds, 278)
    }

    func testDismissedReminderCanBeSnoozedOrRestarted() {
        advance(1501)
        engine.dismiss()
        reload()
        XCTAssertTrue(engine.reminderDismissed)
        XCTAssertEqual(engine.caption, "Card hidden")
        engine.snooze(minutes: 5)
        XCTAssertFalse(engine.reminderDismissed)
        advance(300)
        XCTAssertTrue(engine.reminderVisible)
        engine.dismiss()
        engine.restartTimer()
        XCTAssertFalse(engine.reminderDismissed)
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testOvertimeSignAndSpokenState() {
        advance(1380)
        XCTAssertEqual(engine.menuBarTime, "02:00")
        advance(240)
        XCTAssertEqual(engine.menuBarTime, "+02:00")
        XCTAssertTrue(engine.statusDescription.contains("overdue"))
        advance(3479)
        XCTAssertEqual(engine.menuBarTime, "+59:59")
        advance(1)
        XCTAssertEqual(engine.menuBarTime, "+1:00:00")
        engine.takeBreak()
        advance(360, idle: 80)
        XCTAssertEqual(engine.menuBarTime, "+01:00")
        XCTAssertTrue(engine.statusDescription.contains("elapsed"))
    }

    func testPanelCommandsFollowState() throws {
        func run(_ key: String) throws {
            let commands = PanelCommand.available(for: engine)
            XCTAssertEqual(Set(commands.map(\.key)).count, commands.count)
            try XCTUnwrap(commands.first { $0.key == key }).perform()
        }
        try run("1")
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(PanelCommand.available(for: engine).map(\.title), ["Undo break", "Pause"], "No quick way back")
        try run("z")
        XCTAssertEqual(engine.state, .desk)
        try run("p")
        XCTAssertEqual(engine.pauseReason, .manual)
        try run("1")
        advance(1500)
        try run(".")
        XCTAssertTrue(engine.reminderDismissed)
        engine.snooze(minutes: 5)
        advance(300)
        try run("1")
        advance(300, idle: 300)
        // An entry from a menu that stayed open must not end the next break.
        let back = try XCTUnwrap(PanelCommand.available(for: engine).first { $0.title == "Back to desk" })
        back.perform()
        XCTAssertEqual(engine.state, .desk)
        engine.takeBreak()
        back.perform()
        XCTAssertEqual(engine.state, .away)
    }

    func testSitStandRhythmThreeSitOneStandAndPomodoroLongBreak() {
        engine.updateRhythm(enabled: true, sit: 3, stand: 1, pomodoroLongBreak: true)
        XCTAssertEqual(engine.posture, .sitting)
        XCTAssertEqual(engine.rhythmCaption, "Sitting 1 of 3")

        // Session 1 (Sit 1/3) -> normal 5-min break, stays sitting.
        advance(1500)
        engine.takeBreak()
        XCTAssertEqual(engine.intervalSeconds, 300)
        XCTAssertFalse(engine.isLongBreak)
        XCTAssertNil(engine.nextPostureChange)
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .sitting)
        XCTAssertEqual(engine.rhythmCaption, "Sitting 2 of 3")

        // Session 2 (Sit 2/3) with snooze still counts as completed.
        advance(1500)
        engine.snooze(minutes: 5)
        advance(120)
        engine.takeBreak()
        XCTAssertEqual(engine.intervalSeconds, 300)
        XCTAssertNil(engine.nextPostureChange)
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .sitting)
        XCTAssertEqual(engine.rhythmCaption, "Sitting 3 of 3")

        // Session 3 (Sit 3/3) -> break signals Stand up next, auto-switches on return.
        advance(1500)
        engine.takeBreak()
        XCTAssertEqual(engine.intervalSeconds, 300)
        XCTAssertFalse(engine.isLongBreak)
        XCTAssertEqual(engine.nextPostureChange, .standing)
        advance(305, idle: 305)
        XCTAssertEqual(engine.caption, "Stand up next")
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(engine.rhythmCaption, "Standing")
        XCTAssertTrue(engine.rhythm.nextBreakIsLong)

        // Session 4 (Standing) -> Pomodoro 15-min long break, signals Sit down next.
        advance(1500)
        engine.takeBreak()
        XCTAssertEqual(engine.intervalSeconds, 900)
        XCTAssertEqual(engine.currentSeconds, 900)
        XCTAssertTrue(engine.isLongBreak)
        XCTAssertEqual(engine.nextPostureChange, .sitting)
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .sitting)
        XCTAssertEqual(engine.rhythmCaption, "Sitting 1 of 3")
        XCTAssertFalse(engine.isLongBreak)
    }

    func testRhythmIdleAndEarlyBreakDoNotAdvanceCycle() {
        engine.updateRhythm(enabled: true, sit: 3, stand: 1)
        // Finish session 1 so we are on Sitting 2 of 3.
        advance(1500)
        engine.takeBreak()
        engine.backToDesk()
        XCTAssertEqual(engine.rhythmCaption, "Sitting 2 of 3")

        // Early break at 10 minutes does not advance cycle.
        advance(600)
        engine.takeBreak()
        XCTAssertNil(engine.nextPostureChange)
        engine.backToDesk()
        XCTAssertEqual(engine.rhythmCaption, "Sitting 2 of 3")

        // Idle 5 minutes mid-session resets clock but keeps Sitting 2 of 3.
        advance(500)
        advance(300, idle: 300)
        XCTAssertEqual(engine.state, .away)
        advance(5, idle: 0)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.rhythmCaption, "Sitting 2 of 3")

        // Long lock while reminder is already due counts the session and advances to Sitting 3 of 3.
        advance(1500)
        XCTAssertTrue(engine.isBreakDue)
        engine.systemPause()
        date.addTimeInterval(360)
        engine.systemResume()
        XCTAssertEqual(engine.rhythmCaption, "Sitting 3 of 3")
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testRhythmSkipSwitchUndoAndNewDayReset() {
        engine.updateRhythm(enabled: true, sit: 1, stand: 1)
        // Finish Sitting -> break offers Stand up next.
        advance(1500)
        engine.takeBreak()
        XCTAssertEqual(engine.nextPostureChange, .standing)
        // User decides to stay sitting this turn.
        engine.toggleSkipNextSwitch()
        XCTAssertNil(engine.nextPostureChange)
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .sitting)
        // Next completed sitting session offers Stand up next again.
        advance(1500)
        engine.takeBreak()
        XCTAssertEqual(engine.nextPostureChange, .standing)
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .standing)

        // Undo early break during snooze restores rhythm state.
        advance(1500)
        engine.snooze(minutes: 5)
        advance(60)
        engine.takeBreak()
        XCTAssertEqual(engine.nextPostureChange, .sitting)
        engine.undoBreak()
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertTrue(engine.sessionCompleted)

        // Persistence round-trip preserves rhythm and pending posture.
        engine.takeBreak()
        reload()
        XCTAssertEqual(engine.nextPostureChange, .sitting)
        engine.backToDesk()
        XCTAssertEqual(engine.posture, .sitting)

        // Next morning after 4 am resets cycle to Sitting 1.
        engine.updateRhythm(enabled: true, sit: 3, stand: 1)
        advance(1500)
        engine.takeBreak()
        engine.backToDesk()
        XCTAssertEqual(engine.rhythmCaption, "Sitting 2 of 3")
        date.addTimeInterval(24 * 3600)
        engine.tick()
        XCTAssertEqual(engine.rhythmCaption, "Sitting 1 of 3")
        XCTAssertEqual(engine.posture, .sitting)
    }

    func testPomodoroLongBreakWithoutPostureRhythm() {
        engine.updateRhythm(enabled: false, pomodoroLongBreak: true)
        for i in 1...3 {
            advance(1500)
            engine.takeBreak()
            XCTAssertEqual(engine.intervalSeconds, 300, "Break \(i) should be 5 min")
            XCTAssertFalse(engine.isLongBreak)
            engine.backToDesk()
        }
        XCTAssertTrue(engine.rhythm.nextBreakIsLong)
        advance(1500)
        engine.takeBreak()
        XCTAssertEqual(engine.intervalSeconds, 900)
        XCTAssertTrue(engine.isLongBreak)
    }

    @MainActor func testSetupBlocksTimerShortcutsAndEscapeReturnsToWelcome() throws {
        let preferences = Preferences()
        let hold = BreakHold(engine: engine)
        var closed = false
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false, keyCode: 53))
        let start = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: 0, context: nil, characters: "1", charactersIgnoringModifiers: "1",
            isARepeat: false, keyCode: 18))
        func handle(_ event: NSEvent) -> Bool {
            PanelCommand.handle(event, engine: engine, preferences: preferences, hold: hold) { closed = true }
        }
        preferences.page = .setup
        XCTAssertFalse(handle(start))
        XCTAssertTrue(handle(escape))
        XCTAssertEqual(preferences.page, .welcome)
        XCTAssertFalse(closed)
        XCTAssertFalse(handle(start))
        XCTAssertEqual(engine.state, .desk)
        XCTAssertTrue(handle(escape))
        XCTAssertTrue(closed)
    }

    @MainActor func testPanelKeysIgnoreRepeatsAndEscapeCloses() throws {
        let preferences = Preferences()
        let hold = BreakHold(engine: engine)
        var closed = false
        func press(_ key: String, flags: NSEvent.ModifierFlags = .command, repeating: Bool = false) throws -> Bool {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: repeating, keyCode: key == "\u{1B}" ? 53 : 0))
            return PanelCommand.handle(event, engine: engine, preferences: preferences, hold: hold) { closed = true }
        }
        advance(1501)
        XCTAssertTrue(try press("\u{1B}", flags: [], repeating: true))
        XCTAssertFalse(closed)
        XCTAssertFalse(try press("5", flags: []))
        XCTAssertFalse(try press("5", flags: [.command, .shift]))
        var uptime: TimeInterval = 0, down = true
        hold.clock = { uptime }
        hold.keyIsDown = { _ in down }
        func wait(_ seconds: TimeInterval) { for _ in 0..<Int(seconds * 10) { uptime += 0.1; hold.look() } }
        XCTAssertTrue(try press("5"))
        wait(1)
        XCTAssertTrue(engine.isBreakDue, "A short press does not snooze")
        down = false
        wait(3)
        XCTAssertTrue(engine.isBreakDue)
        XCTAssertFalse(hold.isHeld)
        down = true
        XCTAssertTrue(try press("5"))
        XCTAssertTrue(try press("5", repeating: true))
        wait(2.1)
        XCTAssertEqual(preferences.page, .timer)
        XCTAssertEqual(engine.currentSeconds, 300)
        XCTAssertTrue(try press("1"))
        XCTAssertTrue(try press("1", repeating: true))
        XCTAssertEqual(engine.state, .away)
        XCTAssertTrue(try press("\u{1B}", flags: []))
        XCTAssertTrue(closed)
    }

    func testBreakLengthKeepsTheTimeAlreadyAway() {
        engine.setBreak(minutes: 15)
        XCTAssertEqual(engine.state, .desk)
        engine.takeBreak()
        advance(30)
        engine.setBreak(minutes: 15)
        XCTAssertEqual(engine.currentSeconds, 870)
        XCTAssertEqual(engine.remainingFraction, 870.0 / 900)
        engine.setBreak(minutes: 2)
        XCTAssertEqual(engine.currentSeconds, 90)
        engine.setBreak(minutes: 7)
        XCTAssertEqual(engine.intervalSeconds, 120)
        engine.setBreak(minutes: 5)
        advance(120)
        XCTAssertFalse(engine.canSetBreak(minutes: 2))
        engine.setBreak(minutes: 2)
        XCTAssertEqual(engine.currentSeconds, 150)
        engine.setBreak(minutes: 15)
        engine.restartTimer()
        XCTAssertEqual(engine.currentSeconds, 900)
        engine.pause()
        engine.restartTimer()
        engine.start()
        XCTAssertEqual(engine.currentSeconds, 900)
        engine.backToDesk()
        engine.takeBreak()
        XCTAssertEqual(engine.currentSeconds, 300)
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

    func testStateErrorRecovery() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: directory.appendingPathComponent("state.json"))
        var reported = false
        engine.onSaveFailure = { reported = true }
        XCTAssertFalse(engine.restoreState())
        XCTAssertTrue(reported)
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 1499)
    }
}

extension TimerSettings {
    /// As Stanza was before January 2027: 25 minutes, no warning, and a card that waits.
    static let patient: TimerSettings = {
        var settings = TimerSettings()
        settings.work = 25
        settings.warning = 0
        settings.autoBreak = false
        return settings
    }()
}
