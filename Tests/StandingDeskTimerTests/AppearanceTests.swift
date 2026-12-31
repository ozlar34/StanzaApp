import XCTest
import SwiftUI
@testable import StandingDeskTimer

final class AppearanceTests: XCTestCase {
    /// One click on a snooze time in the real card at both sizes.
    @MainActor func testSnoozeClicks() async throws {
        _ = NSApplication.shared
        for compact in [false, true] {
            let model = CardModel()
            model.compact = compact
            model.show(.reminder, seconds: 0)
            var minutes: [Int] = []
            var breaks = 0
            let host = FirstClickHostingView(rootView: BreakCardView(
                model: model, onBreak: { breaks += 1 }, onSnooze: { minutes.append($0) },
                onBack: {}, onClose: {}))
            let size = compact ? BreakAlertController.compactSize : BreakAlertController.cardSize
            XCTAssertEqual(host.fittingSize, size)
            let panel = CardPanel(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil); panel.contentView = nil }
            let edge: CGFloat = compact ? 15 : 18
            let width = size.width - 2 * edge
            func click(_ x: CGFloat, _ y: CGFloat = 17) async throws {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: NSPoint(x: edge + x, y: edge + y), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                }
                try await Task.sleep(nanoseconds: 300_000_000)
            }
            try await Task.sleep(nanoseconds: 200_000_000)
            for part in [1.0, 3, 5] { try await click(width * part / 6) }
            XCTAssertEqual(minutes, [5, 10, 15])
            try await click(width / 4, compact ? 80 : 84)
            XCTAssertEqual(breaks, 1)
        }
    }

    @MainActor func testDimBackdropFollowsCardAndCornerStyle() async throws {
        _ = NSApplication.shared
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        var now = Date()
        let engine = TimerEngine(stateFileURL: temporary.appendingPathComponent("state.json"))
        engine.now = { now }
        engine.restoreState()
        let preferences = Preferences()
        let savedCorner = preferences.corner
        defer { preferences.corner = savedCorner }
        preferences.corner = false

        let controller = BreakAlertController(engine: engine, preferences: preferences)
        XCTAssertTrue(controller.backdrops.isEmpty)

        now.addTimeInterval(1505)
        engine.tick()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(controller.backdrops.count, NSScreen.screens.count)
        for backdrop in controller.backdrops {
            XCTAssertTrue(backdrop.ignoresMouseEvents)
            XCTAssertEqual(backdrop.sharingType, .none)
            XCTAssertEqual(backdrop.contentView?.alphaValue ?? -1, 0.34, accuracy: 0.001)
        }

        engine.takeBreak()
        try await Task.sleep(nanoseconds: 100_000_000)
        for backdrop in controller.backdrops {
            XCTAssertEqual(backdrop.contentView?.alphaValue ?? -1, 0.24, accuracy: 0.001)
        }

        engine.backToDesk()
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertTrue(controller.backdrops.isEmpty)

        preferences.corner = true
        now.addTimeInterval(1505)
        engine.tick()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.backdrops.isEmpty)
        engine.dismiss()
        try await Task.sleep(nanoseconds: 600_000_000)
    }

    func testWordsAreReadableOnEverySurface() throws {
        func light(_ color: Color) throws -> Double {
            let rgb = try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB))
            func channel(_ c: CGFloat) -> Double { c <= 0.03928 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4) }
            return 0.2126 * channel(rgb.redComponent) + 0.7152 * channel(rgb.greenComponent) + 0.0722 * channel(rgb.blueComponent)
        }
        func contrast(_ a: Color, _ b: Color) throws -> Double {
            let (x, y) = (try light(a), try light(b))
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }
        for scheme in [ColorScheme.light, .dark] {
            for alert in [false, true] {
                let theme = Theme.of(scheme, alert: alert)
                for words in [theme.ink, theme.muted] { XCTAssertGreaterThanOrEqual(try contrast(words, theme.ground), 4.5) }
                XCTAssertGreaterThanOrEqual(try contrast(theme.ring, theme.ground), 3)
                XCTAssertGreaterThanOrEqual(try contrast(theme.mainText, theme.main), 4.5)
                XCTAssertGreaterThanOrEqual(try contrast(theme.quietText, theme.quiet), 4.5)
            }
        }
    }

    /// Set STANZA_PREVIEWS to an existing directory to export the real SwiftUI views.
    @MainActor func testAppearance() throws {
        _ = NSApplication.shared
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let preferences = Preferences()
        var now = Date()
        func timer(_ elapsed: Double) -> TimerEngine {
            let engine = TimerEngine(stateFileURL: temporary.appendingPathComponent(UUID().uuidString))
            engine.now = { now }
            engine.restoreState()
            now.addTimeInterval(elapsed)
            engine.tick()
            return engine
        }
        let working = timer(378)
        let due = timer(1514)
        let standing = timer(0)
        standing.setPosture(.standing)
        now.addTimeInterval(1550)
        standing.tick()
        let call = timer(176)
        call.setMeeting(true)
        let overdueCall = timer(1514)
        overdueCall.setMeeting(true)
        let timed = timer(450)
        timed.pause(minutes: 15)
        let manual = timer(378)
        manual.pause()
        let pausedBreak = timer(0)
        pausedBreak.takeBreak()
        now.addTimeInterval(92)
        pausedBreak.pause()
        let finished = timer(0)
        finished.takeBreak()
        now.addTimeInterval(371)
        finished.tick(idle: 100)
        let walk = timer(0)
        walk.takeBreak()
        now.addTimeInterval(92)
        walk.tick()
        let intro = Preferences()
        intro.page = .welcome
        let setup = Preferences()
        setup.page = .setup
        let welcomeNotice = Preferences()
        welcomeNotice.page = .welcome
        welcomeNotice.notice = .message("⌃⇧⌘S unavailable. Shortcut disabled.")
        let dismissed = timer(1570)
        dismissed.dismiss()
        let preview = Preferences()
        preview.page = .preview
        let login = Preferences()
        login.notice = .login
        func chosen(_ engine: TimerEngine, _ text: String = "Video script intro") -> TimerEngine {
            engine.updateThing { $0.choose(text, at: now) }
            return engine
        }
        let asking = timer(378)
        let thing = chosen(timer(378))
        let longThing = chosen(timer(378), "Video script intro for the Verluna Academy series")
        let thingDue = chosen(timer(1514))
        let thingClosed = chosen(timer(1514))
        thingClosed.dismiss()
        let thingPaused = chosen(timer(378))
        thingPaused.pause()
        let thingWalk = chosen(timer(0))
        thingWalk.takeBreak()
        now.addTimeInterval(92)
        thingWalk.tick()
        let thingBack = chosen(timer(0))
        thingBack.takeBreak()
        now.addTimeInterval(371)
        thingBack.tick(idle: 100)
        let checked = chosen(timer(378))
        checked.checkThing()
        let checkedDue = chosen(timer(1514))
        checkedDue.checkThing()
        // Last, because Undo break lasts ten seconds of this clock.
        let early = timer(1200)
        early.takeBreak()
        for engine in [working, due, standing, walk, early, finished, dismissed] {
            engine.setEnoughForToday(true)
        }
        let changing = Preferences()
        changing.page = .change
        let choosingThing = Preferences()
        choosingThing.page = .choose
        let rhythmPage = Preferences()
        rhythmPage.page = .rhythm

        let rhythmDesk = timer(378)
        rhythmDesk.updateRhythm(enabled: true, sit: 3, stand: 1, pomodoroLongBreak: true)
        rhythmDesk.setEnoughForToday(true)
        let rhythmStandNext = timer(0)
        rhythmStandNext.updateRhythm(enabled: true, sit: 1, stand: 1, pomodoroLongBreak: true)
        rhythmStandNext.setEnoughForToday(true)
        now.addTimeInterval(1500)
        rhythmStandNext.tick()
        rhythmStandNext.takeBreak()
        now.addTimeInterval(92)
        rhythmStandNext.tick()
        let rhythmLongBreak = timer(0)
        rhythmLongBreak.updateRhythm(enabled: true, sit: 1, stand: 1, pomodoroLongBreak: true)
        rhythmLongBreak.setEnoughForToday(true)
        now.addTimeInterval(1500)
        rhythmLongBreak.tick()
        rhythmLongBreak.takeBreak()
        rhythmLongBreak.backToDesk()
        now.addTimeInterval(1500)
        rhythmLongBreak.tick()
        rhythmLongBreak.takeBreak()
        now.addTimeInterval(240)
        rhythmLongBreak.tick()
        let rhythmDone = timer(0)
        rhythmDone.updateRhythm(enabled: true, sit: 1, stand: 1)
        rhythmDone.setEnoughForToday(true)
        now.addTimeInterval(1500)
        rhythmDone.tick()
        rhythmDone.takeBreak()
        now.addTimeInterval(371)
        rhythmDone.tick(idle: 100)
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            let panel = HStack(spacing: 16) {
                ForEach([working, due, call], id: \.selfID) { engine in
                    MenuView(engine: engine, preferences: preferences).clipShape(RoundedRectangle(cornerRadius: MenuView.cornerRadius, style: .continuous))
                }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(panel, "panel-" + suffix)
            let things = VStack(spacing: 16) {
                HStack(spacing: 16) {
                    MenuView(engine: asking, preferences: Preferences())
                    MenuView(engine: thing, preferences: preferences)
                    MenuView(engine: checked, preferences: Preferences())
                }
                HStack(spacing: 16) {
                    MenuView(engine: thingDue, preferences: preferences)
                    MenuView(engine: thingClosed, preferences: preferences)
                    MenuView(engine: checkedDue, preferences: preferences)
                }
                HStack(spacing: 16) {
                    MenuView(engine: thingWalk, preferences: preferences)
                    MenuView(engine: thingBack, preferences: preferences)
                    MenuView(engine: thingPaused, preferences: preferences)
                }
                HStack(spacing: 16) {
                    MenuView(engine: longThing, preferences: preferences)
                    MenuView(engine: longThing, preferences: changing)
                    MenuView(engine: asking, preferences: login)
                }
                HStack(spacing: 16) {
                    MenuView(engine: walk, preferences: choosingThing)
                    MenuView(engine: due, preferences: choosingThing)
                    MenuView(engine: manual, preferences: choosingThing)
                }
            }.environment(\.colorScheme, scheme)
            try render(things, "thing-" + suffix)
            let thingCards = VStack(spacing: 14) {
                HStack(spacing: 14) { card(thingDue); card(checkedDue) }
                HStack(spacing: 14) { card(thingWalk); card(thingBack) }
                HStack(spacing: 14) {
                    card(thingDue, compact: true)
                    card(chosen(timer(1514), "Video script intro for the Verluna Academy series"), compact: true)
                    card(thingWalk, compact: true)
                    card(thingBack, compact: true)
                }
            }.environment(\.colorScheme, scheme)
            try render(thingCards, "thing-card-" + suffix)
            let shortWalk = timer(0)
            shortWalk.takeBreak()
            shortWalk.setBreak(minutes: 2)
            now.addTimeInterval(35)
            shortWalk.tick()
            let longWalk = timer(0)
            longWalk.takeBreak()
            longWalk.setBreak(minutes: 15)
            now.addTimeInterval(240)
            longWalk.tick()
            for engine in [shortWalk, longWalk] { engine.setEnoughForToday(true) }
            let breakLengths = HStack(spacing: 14) {
                card(shortWalk); card(walk); card(longWalk)
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(breakLengths, "breaks-" + suffix)
            let onboarding = HStack(spacing: 16) {
                MenuView(engine: working, preferences: intro)
                MenuView(engine: working, preferences: setup)
                MenuView(engine: working, preferences: welcomeNotice)
            }.environment(\.colorScheme, scheme)
            try render(onboarding, "onboarding-" + suffix)
            let extra = HStack(spacing: 16) {
                MenuView(engine: working, preferences: intro)
                MenuView(engine: standing, preferences: preferences)
                MenuView(engine: walk, preferences: preferences)
            }.environment(\.colorScheme, scheme)
            try render(extra, "extra-" + suffix)
            let recovery = HStack(spacing: 16) {
                MenuView(engine: due, preferences: preferences)
                MenuView(engine: dismissed, preferences: preferences)
                MenuView(engine: early, preferences: preferences)
            }.environment(\.colorScheme, scheme)
            try render(recovery, "recovery-" + suffix)
            let settings = HStack(spacing: 16) {
                MenuView(engine: working, preferences: preview)
                MenuView(engine: working, preferences: login)
            }.environment(\.colorScheme, scheme)
            try render(settings, "settings-" + suffix)
            let pauses = HStack(spacing: 16) {
                MenuView(engine: manual, preferences: preferences)
                MenuView(engine: pausedBreak, preferences: preferences)
                MenuView(engine: call, preferences: login)
            }.environment(\.colorScheme, scheme)
            try render(pauses, "pauses-" + suffix)
            let undo = HStack(spacing: 16) {
                card(early)
                card(early, compact: true)
            }.environment(\.colorScheme, scheme)
            try render(undo, "undo-" + suffix)
            let overtime = HStack(spacing: 16) {
                ForEach([timed, overdueCall, finished], id: \.selfID) { engine in
                    MenuView(engine: engine, preferences: preferences)
                }
            }.environment(\.colorScheme, scheme)
            try render(overtime, "overtime-" + suffix)
            let cards = VStack(spacing: 14) {
                HStack(spacing: 14) { card(due); card(rhythmLongBreak) }
                HStack(spacing: 14) { card(rhythmStandNext); card(rhythmDone, seconds: -71) }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(cards, "card-" + suffix)
            let compact = VStack(spacing: 12) {
                HStack(spacing: 12) {
                    card(due, compact: true)
                    card(standing, compact: true)
                }
                HStack(spacing: 12) {
                    card(walk, compact: true)
                    card(early, compact: true)
                    card(walk, seconds: -71, compact: true)
                }
            }.environment(\.colorScheme, scheme)
            try render(compact, "compact-" + suffix)
            let rhythmPreview = VStack(spacing: 16) {
                HStack(spacing: 16) {
                    MenuView(engine: rhythmDesk, preferences: preferences)
                    MenuView(engine: rhythmDesk, preferences: rhythmPage)
                    MenuView(engine: rhythmStandNext, preferences: preferences)
                    MenuView(engine: rhythmDone, preferences: preferences)
                }
                HStack(spacing: 14) {
                    card(rhythmStandNext)
                    card(rhythmDone, seconds: -71)
                    card(rhythmLongBreak)
                    card(rhythmStandNext, compact: true)
                }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(rhythmPreview, "rhythm-" + suffix)
        }
    }

    private func card(_ engine: TimerEngine, seconds: Int? = nil, compact: Bool = false) -> some View {
        let model = CardModel()
        model.compact = compact
        model.posture = engine.posture
        model.canUndoBreak = engine.canUndoBreak
        model.isLongBreak = engine.isLongBreak
        model.pendingPosture = engine.pendingPosture
        model.skipNextSwitch = engine.skipNextSwitch
        model.thing = engine.oneThing
        model.show(engine.isBreakDue ? .reminder : .onBreak, seconds: seconds ?? engine.currentSeconds)
        model.until = engine.deadline
        model.total = engine.intervalSeconds
        return BreakCardView(model: model, onBreak: {}, onSnooze: { _ in }, onBack: {}, onClose: {})
    }

    @MainActor private func render<V: View>(_ view: V, _ name: String) throws {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        defer { window.contentView = nil }
        // Always twice the size, also on a Mac without a Retina screen.
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width) * 2, pixelsHigh: Int(host.bounds.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertGreaterThan(rep.pixelsWide, 0)
        if let path = ProcessInfo.processInfo.environment["STANZA_PREVIEWS"] {
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
    }
}

private extension TimerEngine {
    var selfID: ObjectIdentifier { ObjectIdentifier(self) }
}
