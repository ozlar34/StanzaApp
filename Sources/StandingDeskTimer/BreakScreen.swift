import SwiftUI

/// The break, on the screen you used last: the time left, very large, over a line that runs
/// out, then one cue. The buttons are in one dock at the foot.
struct BreakScreen: View {
    @ObservedObject var model: CardModel
    @ObservedObject var hold: BreakHold
    let size: CGSize
    let actions: CardActions
    /// The parts come in one after the other. Without it they are there at once.
    var entrance = false
    @State private var waiting = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var upright: Bool { size.height > size.width }
    /// One part in a hundred of the height, less when the screen is narrow. Everything is a multiple of it.
    /// It stops growing on a very large screen: you sit as close to that one as to a small one.
    private var unit: CGFloat {
        min(11.5, upright ? min(size.height * 0.0084, size.width * 0.0152) : min(size.height * 0.01, size.width * 0.0052))
    }
    /// The buttons are drawn for 5 pt units. They never get smaller than on a card, and never much larger.
    private var foot: CGFloat { min(1.4, max(1, unit / 5)) }
    private var arrived: Bool { !entrance || !waiting }
    private var complete: Bool { model.complete }
    private var accent: Color { Dusk(tone: model.tone).accent }
    private var strong: Bool { contrast == .increased }
    /// The edge of the dock and of the capsules.
    private var edge: Color { .white.opacity(strong ? 0.6 : 0.11) }
    private var fade: Double { reduceMotion ? 0.15 : 0.6 }

    var body: some View {
        ZStack {
            Dusk(tone: model.tone, entrance: entrance).animation(.easeInOut(duration: fade), value: model.tone)
            VStack(spacing: 0) {
                clock.padding(.top, 5.2 * unit).arrives(arrived, after: 0.2, rise: 0)
                Spacer(minLength: unit)
                Group { if complete { over } else { running } }
                    .frame(maxWidth: size.width * 0.86)
                Spacer(minLength: unit)
                // Without buttons the same room stays free at the foot, so the words are in the middle.
                if complete { clock.padding(.bottom, 5.2 * unit).hidden() }
                else { dock.padding(.bottom, 5.4 * unit).arrives(arrived, after: 0.85, rise: 3 * unit) }
            }
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(Color(hex: 0xF4F6FA))
        .environment(\.colorScheme, .dark)
        .onAppear { waiting = false }
    }

    private var clock: some View {
        HStack(spacing: 1.1 * unit) {
            Image(systemName: "clock").font(.system(size: 2.6 * unit, weight: .medium))
            Text(model.wallClock).font(.system(size: 3 * unit, weight: .medium)).monospacedDigit()
        }
        .opacity(strong ? 1 : 0.62)
        .accessibilityElement(children: .combine)
    }

    private var running: some View {
        VStack(spacing: 0) {
            if model.isLongBreak {
                HStack(spacing: 1.3 * unit) {
                    TomatoMark(size: 3.2 * unit)
                    Text("Long break").font(.system(size: 2.9 * unit, weight: .semibold)).foregroundStyle(Color(hex: 0xFFC6AB))
                }
                .padding(.leading, 2 * unit).padding(.trailing, 2.5 * unit).padding(.vertical, 1.1 * unit)
                .background(Capsule().fill(accent.opacity(0.13))).overlay(Capsule().strokeBorder(accent.opacity(0.28)))
                .padding(.bottom, 2.4 * unit)
                .arrives(arrived, after: 0.25, rise: 2 * unit)
            }
            Text(time)
                .font(.system(size: (upright ? 26.5 : 24.5) * unit)).tracking(-unit).monospacedDigit()
                .lineLimit(1).frame(height: 23 * unit)
                .offset(x: timeShift)
                .shadow(color: .black.opacity(0.35), radius: 2 * unit, y: unit)
                .accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                .arrives(arrived, after: 0.25, rise: 3 * unit, from: 0.9)
            Meridian(part: Double(model.seconds) / Double(max(1, model.total)), minutes: model.total / 60, accent: accent, unit: unit)
                .frame(width: min(size.width * (upright ? 0.78 : 0.74), 90 * unit))
                .arrives(arrived, after: 0.45, rise: 0, from: 0, height: 1)
                .padding(.top, 4.4 * unit).padding(.bottom, 6 * unit)
            words(model.cue.title, model.cue.line, title: 7, line: 3.6)
                .arrives(arrived, after: 0.6, rise: 3 * unit)
            if let pending = model.pendingPosture {
                NextPosture(target: pending, skipped: model.skipNextSwitch, ink: .white, scale: max(1, unit / 6.5), accent: accent, onToggle: actions.toggleSkip)
                    .padding(.leading, 2 * unit).padding(.trailing, unit).padding(.vertical, unit)
                    .background(Capsule().fill(.white.opacity(0.06))).overlay(Capsule().strokeBorder(edge))
                    .padding(.top, 4.8 * unit)
                    .arrives(arrived, after: 0.7, rise: 3 * unit)
            }
        }
    }

    private var time: String { TimerEngine.short(model.seconds) }
    /// The tight spacing, and the empty left side of a first "1", would push the time to the right.
    private var timeShift: CGFloat { -unit / 2 - (time.hasPrefix("1") ? 1.3 * unit : 0) }

    /// No time and no buttons: the next input starts desk time.
    private var over: some View {
        VStack(spacing: 0) {
            Group {
                if let next = model.nextPostureChange { next.icon.image(side: 8.4 * unit) }
                else { Image(systemName: "checkmark").font(.system(size: 6.4 * unit, weight: .semibold)) }
            }
            .foregroundStyle(Color(hex: 0xDDF2FF))
            .frame(width: 18.5 * unit, height: 18.5 * unit)
            .background(Circle().fill(accent.opacity(0.12))).overlay(Circle().strokeBorder(accent.opacity(0.34)))
            .accessibilityLabel("The break is over")
            Meridian(part: 1, minutes: 0, accent: accent, unit: unit)
                .frame(width: min(size.width * 0.74, 90 * unit))
                .padding(.top, 4.6 * unit).padding(.bottom, 4.8 * unit)
            words(model.completeTitle, "Type or move the mouse to start", title: 11.2, line: 3.8)
        }
    }

    /// A cue you wrote yourself can be long, so both lines may wrap once.
    private func words(_ title: String, _ line: String, title large: CGFloat, line small: CGFloat) -> some View {
        ZStack {
            VStack(spacing: 1.8 * unit) {
                Text(title).font(.system(size: large * unit, weight: .medium)).tracking(-0.024 * large * unit)
                    .accessibilityAddTraits(.isHeader)
                Text(line).font(.system(size: small * unit)).foregroundStyle(Color(hex: 0xD6E0EE).opacity(strong ? 1 : 0.84))
            }
            .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.6)
            .frame(maxWidth: 18 * large * unit)
            .id(title)
            .transition(change)
        }
        .animation(.easeInOut(duration: fade), value: title)
    }

    /// The old words leave before the new ones come.
    private var change: AnyTransition {
        let half = fade / 2
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: half).delay(half)),
                           removal: .opacity.animation(.easeIn(duration: half)))
    }

    // MARK: - The dock

    @ViewBuilder private var dock: some View {
        if !complete {
            // One dock on a wide screen. A narrow one has no room for all of it in a row.
            ViewThatFits(in: .horizontal) {
                island { skip(hint: true); if middleShown { divider; middle }; divider; length(labelled: true) }
                VStack(spacing: 10 * foot) {
                    island { skip(hint: !upright); divider; length(labelled: !upright) }
                    if middleShown { island { middle.padding(.leading, model.canUndoBreak ? 0 : 8 * foot) } }
                }
            }
            .frame(maxWidth: size.width * 0.94)
        }
    }

    private func island<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17 * foot, style: .continuous)
        return HStack(spacing: 10 * foot, content: content)
            .padding(6 * foot)
            .background(shape.fill(Color(hex: 0x0E121A).opacity(0.55)))
            .overlay(shape.strokeBorder(edge).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.28), radius: 12 * foot, y: 5 * foot)
            .fixedSize()
    }

    private var divider: some View { Rectangle().fill(edge).frame(width: 1, height: 22 * foot) }

    private func skip(hint: Bool) -> some View {
        HStack(spacing: 8 * foot) {
            HoldButton(hold: hold, ink: .white, scale: foot, width: 132, height: 34, corner: 11)
            if hint { KeyHint(key: "Esc", scale: foot) }
        }
    }

    private func length(labelled: Bool) -> some View {
        BreakLength(model: model, ink: .white, scale: foot, labelled: labelled, action: actions.length)
    }

    private var middleShown: Bool { model.canUndoBreak || model.canSnooze }

    /// An early break can be undone for a moment. A break that came by itself can be moved.
    @ViewBuilder private var middle: some View {
        if model.canUndoBreak {
            let shape = RoundedRectangle(cornerRadius: 11 * foot, style: .continuous)
            HStack(spacing: 8 * foot) {
                Button(action: actions.undo) {
                    Text("Undo break").font(.system(size: 14 * foot, weight: .semibold)).padding(.bottom, foot)
                        .padding(.horizontal, 15 * foot).frame(height: 34 * foot)
                        .background(shape.fill(.white.opacity(0.08))).overlay(shape.strokeBorder(edge))
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .help("Go back to the countdown from before (⌘Z)")
                KeyHint(key: "⌘Z", scale: foot)
            }
        } else {
            HStack(spacing: 10 * foot) {
                SnoozeLabel(hold: hold, color: .white.opacity(strong ? 1 : 0.62), size: 12.5 * foot, holding: Color(hex: 0xFFA082)).padding(.bottom, foot)
                SnoozePills(hold: hold, minutes: model.snoozes, ink: .white, corner: 10.5, scale: foot)
            }
        }
    }
}

/// The time left as a line, with one mark for each minute of the break, like the scale of a kitchen timer.
private struct Meridian: View {
    /// How much of the break is left, 0 to 1.
    let part: Double
    /// No marks for 0.
    let minutes: Int
    let accent: Color
    let unit: CGFloat

    var body: some View {
        VStack(spacing: 1.3 * unit) {
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.11))
                    Capsule().fill(LinearGradient(colors: [accent.opacity(0.75), accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: box.size.width * min(1, max(0, part)))
                }
            }
            .frame(height: max(2, 0.65 * unit))
            if minutes > 0 && minutes <= 60 {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0...minutes, id: \.self) { mark in
                        let major = mark % 5 == 0 || mark == minutes
                        if mark > 0 { Spacer(minLength: 0) }
                        Rectangle()
                            .fill(Double(mark) / Double(minutes) <= part ? accent.opacity(0.8) : .white.opacity(major ? 0.34 : 0.18))
                            .frame(width: max(1, 0.12 * unit), height: max(3, (major ? 1.7 : 1.1) * unit))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// One calm step of the entrance: it fades in, rises and grows to its size. `from` is the first size, and its height if that differs.
    func arrives(_ arrived: Bool, after delay: Double, rise: CGFloat, from scale: CGFloat = 1, height: CGFloat? = nil) -> some View {
        opacity(arrived ? 1 : 0)
            .scaleEffect(x: arrived ? 1 : scale, y: arrived ? 1 : height ?? scale)
            .offset(y: arrived ? 0 : rise)
            .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1).delay(delay), value: arrived)
    }
}

/// What the screens beside the break show. Nothing to read and nothing to press.
enum OtherScreens: String, CaseIterable {
    case gradient, black, dim, same, free

    var name: String {
        switch self {
        case .gradient: return "The sky"
        case .black: return "Black"
        case .dim: return "Dimmed"
        case .same: return "The break"
        case .free: return "Leave free"
        }
    }
}

struct QuietScreen: View {
    @ObservedObject var model: CardModel
    let look: OtherScreens
    let size: CGSize
    var entrance = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch look {
            case .black: Color.black
            case .dim: Color.black.opacity(0.72)
            // The same sky as the break.
            default: Dusk(tone: model.tone, entrance: entrance).animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.6), value: model.tone)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
