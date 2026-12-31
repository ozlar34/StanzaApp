import SwiftUI

/// The time left as a thin line. It never animates.
struct TimeLine: View {
    let remaining: Double
    let theme: Theme

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(theme.track)
            Capsule().fill(theme.accent).frame(width: geometry.size.width * min(1, max(0, remaining)))
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// The large thin clock of the panel and the break card.
struct ClockText: View {
    let seconds: Int
    var size: CGFloat = 44
    var suffix = ""

    var body: some View {
        Text(TimerEngine.clock(seconds))
            .font(.system(size: size, weight: .light)).monospacedDigit().tracking(-1)
            .lineLimit(1)
            .accessibilityLabel(TimerEngine.spokenTime(seconds) + suffix)
    }
}

/// Every button in the panel and on the card.
struct CalmButton: ButtonStyle {
    enum Kind { case main, quiet, plain }
    let theme: Theme
    var kind = Kind.quiet
    /// Icon only.
    var square = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.glow == nil ? 10 : 18, style: .continuous)
        let words = kind == .main ? theme.mainText : kind == .quiet ? theme.quietText : theme.muted
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(words)
            .padding(.horizontal, square ? 0 : kind == .plain ? 10 : 13)
            .frame(width: square ? 36 : nil, height: 36)
            .background(shape.fill(kind == .main ? theme.main : kind == .quiet ? theme.quiet : .clear))
            .overlay(shape.fill(words.opacity(!enabled ? 0 : configuration.isPressed ? 0.16 : hovered ? 0.08 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? words : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
            .fixedSize()
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// Break, change position and Snooze. Snooze swaps the first two for its durations.
struct ReminderActions<Actions: View>: View {
    @Binding var open: Bool
    let theme: Theme
    let onSnooze: (Int) -> Void
    @ViewBuilder var actions: Actions

    // The hidden actions keep their width, so Cancel stays where Snooze was
    // and a double-click is harmless.
    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 4) { actions }
                .opacity(open ? 0 : 1)
                .disabled(open)
                .accessibilityHidden(open)
                .overlay(alignment: .leading) {
                    if open {
                        HStack(spacing: 4) {
                            ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                                Button("\(minutes) min") { onSnooze(minutes) }
                                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
                                    .accessibilityLabel("Snooze for \(minutes) minutes")
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(theme.main.opacity(0.12)))
                        .transition(.opacity)
                    }
                }
            Button(open ? "Cancel" : "Snooze") { open.toggle() }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
                .accessibilityLabel(open ? "Cancel snooze" : "Show snooze choices")
        }
    }
}
