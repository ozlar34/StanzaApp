import AppKit
import XCTest

/// Finds what a view shows through its accessibility tree, and clicks at that place.
enum Screen {
    struct Element {
        let label, role: String
        /// In the coordinates of the window.
        let frame: NSRect
        fileprivate let object: NSObject
        var center: NSPoint { NSPoint(x: frame.midX, y: frame.midY) }

        /// What VoiceOver does with a control.
        func press() -> Bool {
            let press = #selector(NSAccessibilityProtocol.accessibilityPerformPress)
            guard object.responds(to: press) else { return false }
            typealias Press = @convention(c) (NSObject, Selector) -> Bool
            return unsafeBitCast(object.method(for: press), to: Press.self)(object, press)
        }
    }

    static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    @MainActor static func elements(in window: NSWindow) -> [Element] {
        // SwiftUI builds the tree only when a program such as VoiceOver asks for it.
        let wanted = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        NSApplication.shared.accessibilitySetValue(true, forAttribute: wanted)
        var found: [Element] = []
        // The nodes of SwiftUI have these methods, but not the protocol.
        func value(_ name: String, of object: NSObject) -> Any? {
            object.responds(to: Selector((name))) ? object.value(forKey: name) : nil
        }
        func walk(_ item: Any, _ depth: Int) {
            guard depth < 40, let object = item as? NSObject else { return }
            let labels = [value("accessibilityLabel", of: object), value("accessibilityTitle", of: object)]
            if let label = labels.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }),
               let frame = (value("accessibilityFrame", of: object) as? NSValue)?.rectValue {
                found.append(Element(label: label, role: value("accessibilityRole", of: object) as? String ?? "",
                                     frame: window.convertFromScreen(frame), object: object))
            }
            (value("accessibilityChildren", of: object) as? [Any] ?? []).forEach { walk($0, depth + 1) }
        }
        if let content = window.contentView { walk(content, 0) }
        return found
    }

    @MainActor static func element(_ label: String, in window: NSWindow) -> Element? {
        elements(in: window).first { $0.label == label }
    }

    @MainActor static func mouse(_ type: NSEvent.EventType, _ point: NSPoint, in window: NSWindow) throws {
        window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }

    /// The pointer comes into the window, as macOS reports it to the tracking area of the view.
    @MainActor static func enter(_ window: NSWindow) throws {
        let view = try XCTUnwrap(window.contentView)
        let event = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseEntered, location: NSPoint(x: window.frame.width / 2, y: window.frame.height / 2), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, trackingNumber: 0, userData: nil))
        // An event made by hand has no tracking area, and SwiftUI then ignores it.
        let real = try XCTUnwrap(class_getInstanceMethod(NSEvent.self, #selector(getter: NSEvent.trackingArea)))
        let ours = try XCTUnwrap(class_getInstanceMethod(NSEvent.self, #selector(getter: NSEvent.areaForTests)))
        NSEvent.area = view.trackingAreas.first { $0.owner === view }
        method_exchangeImplementations(real, ours)
        view.mouseEntered(with: event)
        method_exchangeImplementations(real, ours)
        NSEvent.area = nil
    }

    @MainActor static func click(_ point: NSPoint, in window: NSWindow) throws {
        try mouse(.leftMouseDown, point, in: window)
        try mouse(.leftMouseUp, point, in: window)
    }
}

private extension NSEvent {
    static var area: NSTrackingArea?
    @objc var areaForTests: NSTrackingArea? { Self.area }
}
