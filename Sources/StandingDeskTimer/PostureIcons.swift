import AppKit
import SwiftUI

extension Posture {
    var icon: PostureIcon { self == .sitting ? .sitting : .standing }
}

/// Stanza's own figures (designed by GPT-6.3-Astra): one family with matching
/// heads, rounded strokes and near-equal ink, so sitting, standing and away
/// read at the same scale. Drawn, not SF Symbols: the seated and standing
/// symbols differ in width, weight and facing.
enum PostureIcon {
    case sitting, standing, away

    /// Fixed, so the status item does not change width with the icon.
    private static let modeIconCanvas = NSSize(width: 30, height: 18)

    var panelImage: Image {
        Image(nsImage: glyph(panel: true)).renderingMode(.template)
    }

    /// Smaller figure for compact headers and banners.
    var smallImage: Image {
        Image(nsImage: glyph(side: 13)).renderingMode(.template)
    }

    func statusImage(paused: Bool, meeting: Bool) -> NSImage {
        let title: String
        switch self {
        case .sitting: title = "Sitting"
        case .standing: title = "Standing"
        case .away: title = "Away"
        }
        let mode = glyph(panel: false)
        let camera = meeting ? Self.symbol(["video.fill", "video"], 13, .regular) : nil
        let bars = (paused || meeting) ? Self.symbol(["pause.fill", "pause"], 12, .regular) : nil
        let image = NSImage(size: Self.modeIconCanvas, flipped: false) { bounds in
            if let camera {
                Self.draw(camera, center: bounds.midX, maxSize: bounds.size)
            } else if let bars {
                // Leave a 2 pt gap even for a wide seated glyph.
                Self.draw(bars, center: 6.5, maxSize: NSSize(width: 11, height: 16))
                Self.draw(mode, center: 21.5, maxSize: NSSize(width: 15, height: 15), alpha: 0.4)
            } else {
                Self.draw(mode, center: bounds.midX, maxSize: bounds.size)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = meeting ? TimerEngine.meetingCaption : paused ? "Paused, " + title : title
        return image
    }

    private static func draw(_ image: NSImage, center: CGFloat, maxSize: NSSize, alpha: CGFloat = 1) {
        let size = image.size
        let k = min(1, maxSize.width / size.width, maxSize.height / size.height)
        let rect = NSRect(x: center - size.width * k / 2, y: 9 - size.height * k / 2,
                          width: size.width * k, height: size.height * k)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
    }

    private static func symbol(_ names: [String], _ size: CGFloat, _ weight: NSFont.Weight) -> NSImage? {
        for name in names {
            if let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: weight)) {
                return image
            }
        }
        return nil
    }

    private func glyph(panel: Bool) -> NSImage {
        glyph(side: panel ? 16 : 18, panel: panel)
    }

    private func glyph(side: CGFloat, panel: Bool = true) -> NSImage {
        // Draw in an 18 pt square with the origin at top left. The status
        // canvas and the panel can tint the same alpha mask independently.
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let t = NSAffineTransform()
            t.translateX(by: 0, yBy: side)
            t.scaleX(by: side / 18, yBy: -side / 18)
            t.concat()
            NSColor.black.set()
            let extra: CGFloat = panel ? 0.15 : 0
            func head(_ x: CGFloat, _ y: CGFloat = 2.8) {
                let r = 1.8 + extra / 2
                NSBezierPath(ovalIn: NSRect(x: x-r, y: y-r, width: 2*r, height: 2*r)).fill()
            }
            func line(_ width: CGFloat, _ points: (CGFloat, CGFloat)...) {
                let path = NSBezierPath()
                path.lineWidth = width + extra
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                for (i, p) in points.enumerated() {
                    let point = NSPoint(x: p.0, y: p.1)
                    if i == 0 { path.move(to: point) } else { path.line(to: point) }
                }
                path.stroke()
            }

            switch self {
            case .sitting:
                head(7)
                line(3.2, (7, 7.2), (7, 10.3))
                line(2.2, (7, 10.6), (12.6, 10.6), (13.5, 16))
                line(1.6, (3, 7.6), (3.5, 13.6), (9.8, 13.6))
                line(1.6, (5, 13.6), (5, 16.2))
            case .standing:
                head(9)
                line(3.6, (9, 7.3), (9, 10.4))
                line(1.7, (4.6, 11.4), (5.6, 7.3), (7.1, 6.5), (10.9, 6.5), (12.4, 7.3), (13.4, 11.4))
                line(2.1, (7, 16), (8.1, 10), (9.9, 10), (11, 16))
            case .away:
                head(10.5)
                line(3.1, (9.6, 7.1), (8.5, 10.2))
                line(1.75, (3.8, 10.9), (5.2, 7.8), (9.5, 6.5), (12.2, 9.4), (14.9, 9.1))
                line(2.1, (3.9, 15.9), (7.2, 13.4), (8.6, 10), (11.7, 12.7), (13.5, 15.9))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Minimalist kitchen-timer tomato mark for Pomodoro long breaks.
struct TomatoMark: View {
    var size: CGFloat = 14
    var active = true
    let theme: Theme

    var body: some View {
        Canvas { context, canvas in
            let s = min(canvas.width, canvas.height) / 18
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }

            // Plump tomato silhouette with a gentle dimple under the stem.
            var body = Path()
            body.move(to: p(9, 6.1))
            body.addCurve(to: p(15.6, 10.7), control1: p(11.8, 5.1), control2: p(15.6, 6.8))
            body.addCurve(to: p(9, 16.3), control1: p(15.6, 14.3), control2: p(12.6, 16.3))
            body.addCurve(to: p(2.4, 10.7), control1: p(5.4, 16.3), control2: p(2.4, 14.3))
            body.addCurve(to: p(9, 6.1), control1: p(2.4, 6.8), control2: p(6.2, 5.1))
            body.closeSubpath()
            context.fill(body, with: .color(active ? theme.slice : theme.muted.opacity(0.65)))

            // Tiny stem and two calyx leaves.
            var stem = Path()
            stem.move(to: p(9, 5.6))
            stem.addQuadCurve(to: p(9.7, 2.4), control: p(9.0, 3.6))
            stem.move(to: p(5.6, 4.7))
            stem.addQuadCurve(to: p(9, 5.7), control: p(7.4, 4.4))
            stem.addQuadCurve(to: p(12.4, 4.7), control: p(10.6, 4.4))
            let leafColor = active ? Color(hex: 0x3D8B4F) : theme.muted.opacity(0.65)
            context.stroke(stem, with: .color(leafColor),
                           style: StrokeStyle(lineWidth: 1.55 * s, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
