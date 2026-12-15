import SwiftUI

/// Today's sits as bars, oldest left, the sit in progress last. Bar height is
/// the sit's length; the dashed line is the 30-minute clean limit. Indigo =
/// clean, coral = too long. One picture of the app's goal, shared by the
/// popover and the stand card.
struct StanzaStrip: View {
    let sits: [TimerEngine.Sit]
    /// The sit in progress (seconds), or 0 when none is running.
    let current: Int
    var height: CGFloat = 28

    static let clean = Color(red: 0.40, green: 0.55, blue: 1.0)
    static let long = Color(red: 1.0, green: 0.42, blue: 0.30)
    private static let gap: CGFloat = 3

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
                .stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                HStack(alignment: .bottom, spacing: Self.gap) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                        let isLong = bar.seconds > TimerEngine.cleanSitLimit
                        RoundedRectangle(cornerRadius: 2)
                            .fill((isLong ? Self.long : Self.clean).opacity(bar.live ? 0.55 : 1))
                            .frame(width: w,
                                   height: max(3, geo.size.height * min(1, Double(bar.seconds) / scale)))
                    }
                }
            }
        }
        .frame(height: height)
        .help("Today's sits. Under the dashed line (30 min) is clean. The faint bar is the sit in progress.")
    }
}

/// "5 of 6 clean today", or a first-sit hint when there is nothing yet.
struct StanzaScore: View {
    let sits: [TimerEngine.Sit]
    var size: CGFloat = 22

    var body: some View {
        let clean = sits.filter(\.clean).count
        if sits.isEmpty {
            Text("No sits yet today")
                .font(.system(size: size * 0.7, weight: .semibold))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(clean) of \(sits.count)")
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("clean today")
                    .font(.system(size: size * 0.55, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
    }
}
