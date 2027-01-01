import AppKit

/// The ring in the menu bar: the time left, in the colour of the menu bar. Each
/// state has its own shape, so it also reads without colour.
struct MenuBarIcon: Equatable {
    enum Kind { case desk, due, away, done, paused, call }
    /// A new drawing for each of these steps, not for each second.
    static let steps = 60
    let kind: Kind
    /// The part of the ring that is left.
    let step: Int

    init(_ kind: Kind, fraction: Double = 1) {
        self.kind = kind
        switch kind {
        case .desk, .away, .paused: step = min(Self.steps, max(0, Int((fraction * Double(Self.steps)).rounded(.up))))
        case .due, .done, .call: step = Self.steps
        }
    }

    init(engine: TimerEngine) {
        let away = engine.activeMode == .away
        let total = away ? engine.intervalSeconds : TimerEngine.deskDuration
        let fraction = engine.isOvertime ? 1 : Double(engine.currentSeconds) / Double(max(1, total))
        switch engine.pauseReason {
        case .meeting: self.init(.call)
        case .manual, .timed, .system: self.init(.paused, fraction: fraction)
        case nil: self.init(engine.isOvertime ? (away ? .done : .due) : away ? .away : .desk, fraction: fraction)
        }
    }

    private var words: String {
        switch kind {
        case .desk: return "At your desk"
        case .due: return "Time to move"
        case .away: return "On a break"
        case .done: return "Break complete"
        case .paused: return "Paused"
        case .call: return TimerEngine.meetingCaption
        }
    }

    /// Fixed size, so the clock beside it never moves.
    func image() -> NSImage {
        let kind = kind, fraction = Double(step) / Double(Self.steps)
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { bounds in
            let center = NSPoint(x: bounds.midX - 0.5, y: bounds.midY)
            func stroke(_ width: CGFloat, _ alpha: CGFloat = 1, _ build: (NSBezierPath) -> Void) {
                let path = NSBezierPath()
                path.lineWidth = width
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                build(path)
                NSColor.black.withAlphaComponent(alpha).setStroke()
                path.stroke()
            }
            func ring(_ part: Double, _ alpha: CGFloat) {
                guard part > 0 else { return }
                stroke(2.1, alpha) { path in
                    if part >= 1 {
                        path.appendOval(in: NSRect(x: center.x - 6.2, y: center.y - 6.2, width: 12.4, height: 12.4))
                    } else {
                        path.appendArc(withCenter: center, radius: 6.2, startAngle: 90, endAngle: 90 - 360 * part, clockwise: true)
                    }
                }
            }
            func line(_ width: CGFloat, _ points: (CGFloat, CGFloat)...) {
                stroke(width) { path in
                    for (i, p) in points.enumerated() {
                        let point = NSPoint(x: center.x + p.0, y: center.y + p.1)
                        if i == 0 { path.move(to: point) } else { path.line(to: point) }
                    }
                }
            }
            switch kind {
            case .desk:
                ring(1, 0.32)
                ring(fraction, 1)
            case .due: // The hand of the badge, back at the top.
                ring(1, 1)
                line(2.1, (0, 3.4), (0, -0.4))
            case .away:
                ring(1, 0.32)
                ring(fraction, 1)
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 2.1, y: center.y - 2.1, width: 4.2, height: 4.2)).fill()
            case .done:
                ring(1, 1)
                line(1.7, (-2.6, 0.1), (-0.7, -1.9), (2.7, 2.1))
            case .paused:
                ring(1, 0.32)
                ring(fraction, 0.55)
                line(1.7, (-1.6, 2), (-1.6, -2))
                line(1.7, (1.6, 2), (1.6, -2))
            case .call:
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: center.x - 8, y: center.y - 5, width: 11, height: 10), xRadius: 2.6, yRadius: 2.6).fill()
                let lens = NSBezierPath()
                lens.move(to: NSPoint(x: center.x + 4.2, y: center.y + 1.4))
                lens.line(to: NSPoint(x: center.x + 7.6, y: center.y + 3.6))
                lens.line(to: NSPoint(x: center.x + 7.6, y: center.y - 3.6))
                lens.line(to: NSPoint(x: center.x + 4.2, y: center.y - 1.4))
                lens.close()
                lens.lineWidth = 1.2
                lens.lineJoinStyle = .round
                NSColor.black.setStroke()
                lens.fill()
                lens.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = words
        return image
    }
}
