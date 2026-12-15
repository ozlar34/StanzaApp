import SwiftUI

/// Today's sits as one row of dots, oldest left: filled indigo = clean,
/// hollow ring = too long. Shape carries the meaning, so it reads without
/// colour too. On the right, "4 of 5 clean"; before the first sit, "No sits yet".
struct StanzaStrip: View {
    let sits: [TimerEngine.Sit]

    static let clean = Color(red: 0.40, green: 0.55, blue: 1.0)
    private static let dot: CGFloat = 8
    /// More dots than fit would push the score off; show the latest ones.
    private static let maxDots = 14

    var body: some View {
        HStack(spacing: 8) {
            if sits.isEmpty {
                Text("No sits yet")
            } else {
                HStack(spacing: 4) {
                    ForEach(Array(sits.suffix(Self.maxDots).enumerated()), id: \.offset) { _, sit in
                        if sit.clean {
                            Circle().fill(Self.clean)
                        } else {
                            Circle().strokeBorder(Color.secondary, lineWidth: 1.5)
                        }
                    }
                    .frame(width: Self.dot, height: Self.dot)
                }
                Spacer(minLength: 0)
                Text("\(sits.filter(\.clean).count) of \(sits.count) clean")
                    .monospacedDigit()
            }
        }
        .font(.system(size: 12))
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Today's sits. A filled dot is clean (up within 30 min); a ring was too long.")
    }
}
