import SwiftUI

struct CountdownRing<Icon: View>: View {
    let remaining: Double
    let lineWidth: CGFloat
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: lineWidth)
            Circle().trim(from: 0, to: remaining)
                .stroke(Color(hex: 0xF8EBBB), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            icon()
        }
    }
}

enum ButtonEmphasis { case primary, secondary, subtle }

/// Floating controls on the desk panel and meadow reminder.
struct DeskButton: ButtonStyle {
    var emphasis: ButtonEmphasis = .secondary
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        let primary = emphasis == .primary
        let subtle = emphasis == .subtle
        configuration.label
            .font(.system(size: 13, weight: primary ? .semibold : .medium))
            .imageScale(.large)
            .foregroundStyle(primary ? Color(hex: 0x162E24) : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background {
                if primary {
                    shape.fill(Color(hex: 0xFBF0C9))
                } else if opaque {
                    shape.fill(Color(hex: 0x183A30))
                } else if subtle {
                    // Maintain contrast over the moving meadow without a glass rim.
                    shape.fill(Color(hex: 0x102827).opacity(0.58))
                } else {
                    shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                    shape.fill(Color(hex: 0x113529).opacity(0.44))
                }
            }
            .overlay(shape.fill((primary ? Color.black : Color.white)
                .opacity(configuration.isPressed ? 0.20 : hovered ? 0.10 : 0)))
            .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.85 : emphasis == .secondary ? 0.25 : 0)))
            .shadow(color: .black.opacity(emphasis == .secondary ? 0.11 : 0), radius: 4, y: 2)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

struct GlassSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    private let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        ZStack {
            if opaque {
                shape.fill(Color(hex: 0x284339))
            } else {
                shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                shape.fill(LinearGradient(colors: [Color(hex: 0xE9FFF3).opacity(0.24),
                                                   Color(hex: 0x214D38).opacity(0.49)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0.15)],
                                              startPoint: .top, endPoint: .bottom))
        }
        .shadow(color: Color.black.opacity(0.16), radius: 9, y: 5)
    }
}

struct GlassButton: ButtonStyle {
    enum Kind { case primary, secondary, duration }
    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    init(_ kind: Kind) {
        self.kind = kind
    }

    func makeBody(configuration: Configuration) -> some View {
        let bright = kind == .primary || (kind == .duration && hovered)
        let fill = LinearGradient(colors: [Color(hex: 0xFFFEF4), Color(hex: 0xF8EBBB)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(bright ? Color(hex: 0x162E24) : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background {
                Capsule().fill(.white.opacity(kind == .duration ? 0.13 : (hovered ? 0.14 : 0)))
                Capsule().fill(fill).opacity(bright ? 1 : 0)
            }
            .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.85 : (kind == .secondary ? 0 : 0.25))))
            .clipShape(Capsule())
            .compositingGroup()
            .shadow(color: .black.opacity(bright ? 0.12 : 0), radius: 3, y: 1)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.16), value: hovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { hovered = $0 }
    }
}

struct ReminderActions<Actions: View>: View {
    @Binding var open: Bool
    var menu = false
    let onSnooze: (Int) -> Void
    @ViewBuilder var actions: Actions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var swap: AnyTransition {
        let duration = reduceMotion ? 0.06 : 0.11
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: duration).delay(duration)),
                           removal: .opacity.animation(.easeIn(duration: duration)))
    }

    // Keep Cancel in the same position as Snooze so a double-click is harmless.
    var body: some View {
        HStack(spacing: menu ? 0 : 20) {
            ZStack(alignment: .leading) {
                if open {
                    HStack(spacing: menu ? 7 : 10) {
                        ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                            duration(minutes)
                                .accessibilityLabel("Snooze for \(minutes) minutes")
                        }
                    }
                    .transition(swap)
                } else {
                    actions.transition(swap)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if menu {
                Rectangle().fill(.white.opacity(0.32)).frame(width: 1, height: 20)
                    .padding(.leading, open ? 6 : 4)
            }
            disclosure.accessibilityLabel(open ? "Cancel snooze" : "Show snooze choices")
        }
    }

    @ViewBuilder private func duration(_ minutes: Int) -> some View {
        if menu {
            Button { onSnooze(minutes) } label: {
                HStack(spacing: 4) {
                    SnoozeDial(minutes: minutes)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(minutes)").font(.system(size: 14, weight: .medium, design: .rounded))
                        Text("min").font(.system(size: 12, weight: .medium))
                    }
                }
            }
            .buttonStyle(GlassButton(.duration))
        } else {
            Button("\(minutes) min") { onSnooze(minutes) }.buttonStyle(DeskButton())
        }
    }

    @ViewBuilder private var disclosureLabel: some View {
        if open {
            Text("Cancel")
        } else if menu {
            HStack(spacing: 5) {
                Image(systemName: "clock")
                Text("Snooze")
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .semibold))
            }
        } else {
            Label("Snooze", systemImage: "clock")
        }
    }

    @ViewBuilder private var disclosure: some View {
        if menu {
            Button { open.toggle() } label: {
                disclosureLabel.id(open).transition(swap)
            }
            .buttonStyle(GlassButton(.secondary))
            .frame(width: 100).padding(.leading, 5)
        } else {
            Button { open.toggle() } label: {
                disclosureLabel
            }
            .buttonStyle(DeskButton(emphasis: open ? .subtle : .secondary)).frame(width: 116)
        }
    }
}

/// A clock face with a highlighted 5, 10 or 15 minute sector.
private struct SnoozeDial: View {
    let minutes: Int

    var body: some View {
        let angle = Angle.degrees(Double(minutes) * 6)
        ZStack {
            Circle().strokeBorder(lineWidth: 1.4)
            Circle().trim(from: 0, to: CGFloat(minutes) / 60)
                .stroke(lineWidth: 6)
                .frame(width: 7, height: 7)
                .rotationEffect(.degrees(-90))
                .opacity(0.55)
            ForEach([Angle.zero, angle], id: \.degrees) { rotation in
                Capsule().frame(width: 1.4, height: 7)
                    .offset(y: -2.9)
                    .rotationEffect(rotation)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}
