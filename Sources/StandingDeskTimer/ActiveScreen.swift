import AppKit

/// The screen you used last. The break shows its words there, and the card opens there.
enum ActiveScreen {
    static var current: NSScreen? {
        let screens = NSScreen.screens
        func age(_ types: [CGEventType]) -> TimeInterval {
            types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
        }
        // While you type, the window you type in counts, and not where the pointer was left.
        if age([.keyDown]) < age([.mouseMoved, .leftMouseDown, .leftMouseDragged, .scrollWheel]),
           let window = frontWindow, let screen = screen(for: window, in: screens) { return screen }
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? screens.first
    }

    /// The screen that shows most of this frame.
    private static func screen(for frame: NSRect, in screens: [NSScreen]) -> NSScreen? {
        func shared(_ screen: NSScreen) -> CGFloat {
            let part = screen.frame.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        return screens.max { shared($0) < shared($1) }.flatMap { shared($0) > 0 ? $0 : nil }
    }

    /// The frame of a window needs no permission. Its title and content would.
    private static var frontWindow: NSRect? {
        guard let app = NSWorkspace.shared.frontmostApplication, let main = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier
            && window[kCGWindowLayer as String] as? Int == 0 {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            // Core Graphics counts down from the top of the first screen.
            return NSRect(x: frame.minX, y: main.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        }
        return nil
    }
}
