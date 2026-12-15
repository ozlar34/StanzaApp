import SwiftUI

/// Today's sits as bars, oldest left, the sit in progress last. Bar height is
/// the sit's length; the dashed line is the 30-minute clean limit. Filled
/// indigo = clean, hollow outline = too long, so it reads without colour too.
struct StanzaStrip: View {
    let sits: [TimerEngine.Sit]
    /// The sit in progress (seconds), or 0 when none is running.
    let current: Int
    var height: CGFloat = 28

    static let clean = Color(red: 0.40, green: 0.55, blue: 1.0)
    private static let gap: CGFloat = 4

    private var bars: [(seconds: Int, live: Bool)] {
        sits.map { ($0.seconds, false) } + (current > 0 ? [(current, true)] : [])
    }

    /// The top of the strip: 45 min, or the longest sit, up to 90 min.
    private var scale: Double {
        let longest = bars.map(\.seconds).max() ?? 0
        return Double(min(max(longest, 2700), 5400))
    }

    var body: some View {
        GeometryReader { geo in
            let n = max(bars.count, 8)
            let w = max(1, min(12, (geo.size.width - Self.gap * CGFloat(n - 1)) / CGFloat(n)))
            let limitY = geo.size.height * (1 - Double(TimerEngine.cleanSitLimit) / scale)
            ZStack(alignment: .bottomLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: limitY))
                    p.addLine(to: CGPoint(x: geo.size.width, y: limitY))
                }
                .stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                HStack(alignment: .bottom, spacing: Self.gap) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                        let isLong = bar.seconds > TimerEngine.cleanSitLimit
                        let h = max(3, geo.size.height * min(1, Double(bar.seconds) / scale))
                        Group {
                            if isLong {
                                RoundedRectangle(cornerRadius: 2)
                                    .strokeBorder(Color.primary.opacity(0.45), lineWidth: 1.5)
                            } else {
                                RoundedRectangle(cornerRadius: 2).fill(Self.clean)
                            }
                        }
                        .opacity(bar.live ? 0.5 : 1)
                        .frame(width: w, height: h)
                    }
                }
            }
        }
        .frame(height: height)
        .help("Today's sits. Under the dashed line (30 min) is clean; a hollow bar was too long. The faint bar is the sit in progress.")
    }
}

/// "5 of 6 clean today", or "No sits yet today".
struct StanzaScore: View {
    let sits: [TimerEngine.Sit]
    var size: CGFloat = 18

    var body: some View {
        let clean = sits.filter(\.clean).count
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(sits.isEmpty ? "No sits yet" : "\(clean) of \(sits.count)")
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(sits.isEmpty ? .secondary : .primary)
            Text(sits.isEmpty ? "today" : "clean today")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
    }
}
