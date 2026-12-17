import SwiftUI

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
    let menu: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    init(_ kind: Kind, menu: Bool = false) {
        self.kind = kind
        self.menu = menu
    }

    func makeBody(configuration: Configuration) -> some View {
        let bright = kind == .primary || (kind == .duration && hovered)
        let fill = LinearGradient(colors: [Color(hex: 0xFFFEF4), Color(hex: 0xF8EBBB)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        configuration.label
            .font(.system(size: menu ? 13 : 14, weight: .medium))
            .foregroundStyle(bright ? Color(hex: 0x162E24) : .white)
            .frame(maxWidth: .infinity)
            .frame(height: menu ? 36 : 44)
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

    // The right-hand button stays put. A second click in place cancels.
    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                if open {
                    HStack(spacing: menu ? 5 : 6) {
                        ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                            Button { onSnooze(minutes) } label: {
                                HStack(spacing: menu ? 4 : 7) {
                                    SnoozeDial(minutes: minutes)
                                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                                        Text("\(minutes)").font(.system(size: menu ? 14 : 17, weight: .medium, design: .rounded))
                                        Text("min").font(.system(size: 12, weight: .medium))
                                    }
                                }
                            }
                            .buttonStyle(GlassButton(.duration, menu: menu))
                            .accessibilityLabel("Snooze for \(minutes) minutes")
                        }
                    }
                    .transition(swap)
                } else {
                    actions.transition(swap)
                }
            }
            .padding(.trailing, menu ? 4 : 8)
            Rectangle().fill(.white.opacity(0.32)).frame(width: 1, height: menu ? 20 : 24)
            Button { open.toggle() } label: {
                HStack(spacing: menu ? 5 : 6) {
                    Image(systemName: open ? "chevron.left" : "clock")
                    Text(open ? "Cancel" : "Snooze")
                    if !open {
                        Image(systemName: "chevron.up").font(.system(size: 10, weight: .semibold))
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .id(open)
                .transition(swap)
            }
            .buttonStyle(GlassButton(.secondary, menu: menu))
            .frame(width: menu ? 100 : 116)
            .padding(.leading, 5)
            .accessibilityLabel(open ? "Cancel snooze" : "Show snooze choices")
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
