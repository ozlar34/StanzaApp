import XCTest
import SwiftUI
@testable import StandingDeskTimer

/// Words sit in the middle of what holds them: measured on the drawn letters, not on their frames.
final class CenteringTests: XCTestCase {
    /// How far the middle of the bright pixels is from the middle of the view, in points.
    @MainActor private func shift<V: View>(_ view: V, bright: Int = 300) throws -> CGSize {
        let host = NSHostingView(rootView: view.background(Color.black).environment(\.colorScheme, .dark))
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        defer { window.contentView = nil }
        let wide = Int(host.bounds.width) * 2, high = Int(host.bounds.height) * 2
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try XCTUnwrap(rep.bitmapData)
        var (left, right, top, bottom) = (wide, 0, high, 0)
        for y in 0..<high {
            for x in 0..<wide {
                let pixel = data + y * rep.bytesPerRow + x * 4
                guard Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]) > bright else { continue }
                (left, right, top, bottom) = (min(left, x), max(right, x + 1), min(top, y), max(bottom, y + 1))
            }
        }
        XCTAssertLessThan(left, right, "Nothing was drawn")
        return CGSize(width: Double(left + right - wide) / 4, height: Double(top + bottom - high) / 4)
    }

    /// The buttons come in last. Until you can see them, a click presses nothing.
    @MainActor func testAClickDuringTheEntrancePressesNothing() async throws {
        _ = NSApplication.shared
        let hold = BreakHold(allowed: { _ in true }, done: { _ in })
        let host = FirstClickHostingView(rootView: HoldButton(hold: hold, ink: .white))
        let panel = BreakPanel(frame: NSRect(origin: .zero, size: host.fittingSize))
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(nanoseconds: 250_000_000)
        let middle = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        panel.deafUntil = .distantFuture
        try Screen.mouse(.leftMouseDown, middle, in: panel)
        XCTAssertFalse(hold.isHeld)
        panel.deafUntil = .distantPast
        try Screen.mouse(.leftMouseDown, middle, in: panel)
        XCTAssertTrue(hold.isHeld)
        try Screen.mouse(.leftMouseUp, middle, in: panel)
    }

    @MainActor func testWordsAreInTheMiddle() throws {
        _ = NSApplication.shared
        let hold = BreakHold(allowed: { _ in true }, done: { _ in })
        for scale in [1, 1.4] as [CGFloat] {
            for action in [BreakHold.Action.skip, .snooze(5), .snooze(15)] {
                let found = try shift(HoldButton(hold: hold, ink: .white, action: action, scale: scale, width: 132, height: 34, corner: 11), bright: 475)
                XCTAssertLessThanOrEqual(abs(found.width), 1, "\(action) \(scale)")
                XCTAssertLessThanOrEqual(abs(found.height), 1.5, "\(action) \(scale)")
            }
        }
        for size in [183, 146] as [CGFloat] {
            for words in ["until your break", ""] {
                let ring = RingClock(seconds: 1122, total: 3000, onBreak: false, theme: .of(.dark), size: size, words: words)
                let found = try shift(ring.mask(Circle().padding(14)))
                XCTAssertLessThanOrEqual(abs(found.width), 1.5, "\(size) \(words)")
                XCTAssertLessThanOrEqual(abs(found.height), 1, "\(size) \(words)")
            }
        }
    }

    /// The time on the break screen, which is 280 pt high on a large screen, also with a first "1".
    @MainActor func testTheLargeTimeIsInTheMiddle() throws {
        _ = NSApplication.shared
        let size = CGSize(width: 2560, height: 1440)
        let model = CardModel()
        model.kind = .onBreak
        for seconds in [288, 1788, 700, 100] {
            model.seconds = seconds
            model.total = 1800
            let screen = BreakScreen(model: model, hold: BreakHold(allowed: { _ in true }, done: { _ in }), size: size, actions: CardActions())
            // Only the band with the digits: over the line and under the time of day.
            let band = screen.mask(Rectangle().frame(width: 900, height: 200).position(x: size.width / 2, y: 500))
            XCTAssertLessThanOrEqual(abs(try shift(band, bright: 600).width), 8, "\(seconds)")
        }
    }

    /// The time keeps its full size and no side of it is cut off: the drawn digits are as wide as their letters.
    /// On all three screens one unit is about 11.5 pt.
    @MainActor func testTheLargeTimeIsWhole() throws {
        _ = NSApplication.shared
        let model = CardModel()
        model.kind = .onBreak
        model.total = 1800
        for size in [CGSize(width: 2560, height: 1440), CGSize(width: 1080, height: 1920), CGSize(width: 768, height: 1366)] {
            for seconds in [288, 900] {
                model.seconds = seconds
                let screen = BreakScreen(model: model, hold: BreakHold(allowed: { _ in true }, done: { _ in }), size: size, actions: CardActions())
                let host = NSHostingView(rootView: screen)
                host.frame.size = size
                let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                defer { window.contentView = nil }
                let rep = try XCTUnwrap(NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                rep.size = size
                host.cacheDisplay(in: host.bounds, to: rep)
                let data = try XCTUnwrap(rep.bitmapData)
                // Only the digits: under the time of day and over the words.
                let band = Int(size.height * 0.2)..<Int(size.height * 0.44)
                func bright(_ x: Int) -> Int {
                    band.filter { y in let p = data + y * rep.bytesPerRow + x * 4; return Int(p[0]) + Int(p[1]) + Int(p[2]) > 690 }.count
                }
                let columns = (0..<rep.pixelsWide).filter { bright($0) > 0 }
                let first = try XCTUnwrap(columns.first), last = try XCTUnwrap(columns.last)
                let time = TimerEngine.short(seconds)
                let font = NSFont.monospacedDigitSystemFont(ofSize: (size.width < size.height && time.count < 5 ? 26.5 : 24.5) * 11.5, weight: .regular)
                let whole = NSAttributedString(string: time, attributes: [.font: font, .kern: -11.5]).size().width
                XCTAssertGreaterThan(Double(last - first), whole * 0.86, "\(size) \(time)")
                XCTAssertGreaterThan(first, 20, "\(size) \(time)")
                XCTAssertLessThan(last, rep.pixelsWide - 20, "\(size) \(time)")
            }
        }
    }
}
