import SwiftUI

/// The break, on the screen you used last: the time left, very large, over a line that runs
/// out, then one cue. The buttons are in one dock at the foot.
struct BreakScreen: View {
    @ObservedObject var model: CardModel
    @ObservedObject var hold: BreakHold
    let size: CGSize
    let actions: CardActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var upright: Bool { size.height > size.width }
    /// One part in a hundred of the height, less when the screen is narrow. Everything is a multiple of it.
    private var unit: CGFloat { upright ? min(size.height * 0.0084, size.width * 0.0152) : min(size.height * 0.01, size.width * 0.0052) }
    /// The buttons are drawn for 5 pt units. They never get smaller than on a card.
    private var foot: CGFloat { max(1, unit / 5) }
    private var complete: Bool { model.complete }
    private var accent: Color { Dusk(tone: model.tone).accent }
    private var strong: Bool { contrast == .increased }
    /// The edge of the dock and of the capsules.
    private var edge: Color { .white.opacity(strong ? 0.6 : 0.11) }
    private var fade: Double { reduceMotion ? 0.15 : 0.6 }

    var body: some View {
        ZStack {
            Dusk(tone: model.tone).animation(.easeInOut(duration: fade), value: model.tone)
            VStack(spacing: 0) {
                clock.padding(.top, 5.2 * unit)
                Spacer(minLength: unit)
                Group { if complete { over } else { running } }
                    .frame(maxWidth: size.width * 0.86)
                Spacer(minLength: unit)
                dock.padding(.bottom, 5.4 * unit)
            }
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(Color(hex: 0xF4F6FA))
        .environment(\.colorScheme, .dark)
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
                .padding(.leading, 2 * unit).padding(.trailing, 2.8 * unit).padding(.vertical, 1.1 * unit)
                .background(Capsule().fill(accent.opacity(0.13))).overlay(Capsule().strokeBorder(accent.opacity(0.28)))
                .padding(.bottom, 2.4 * unit)
            }
            Text(TimerEngine.short(model.seconds))
                .font(.system(size: (upright ? 26.5 : 24.5) * unit)).tracking(-unit).monospacedDigit()
                .lineLimit(1).frame(height: 23 * unit)
                .shadow(color: .black.opacity(0.35), radius: 2 * unit, y: unit)
                .accessibilityLabel(TimerEngine.spokenTime(model.seconds))
            Meridian(part: Double(model.seconds) / Double(max(1, model.total)), minutes: model.total / 60, accent: accent, unit: unit)
                .frame(width: min(size.width * (upright ? 0.78 : 0.74), 90 * unit))
                .padding(.top, 4.4 * unit).padding(.bottom, 6 * unit)
            words(model.cue.title, model.cue.line, title: 7, line: 3.6)
            if let pending = model.pendingPosture {
                NextPosture(target: pending, skipped: model.skipNextSwitch, ink: .white, scale: foot, accent: accent, onToggle: actions.toggleSkip)
                    .padding(.leading, 2.4 * unit).padding(.trailing, 1.2 * unit).padding(.vertical, unit)
                    .background(Capsule().fill(.white.opacity(0.06))).overlay(Capsule().strokeBorder(edge))
                    .padding(.top, 4.8 * unit)
            }
        }
    }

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
                VStack(spacing: 2 * unit) {
                    island { skip(hint: !upright); divider; length(labelled: !upright) }
                    if middleShown { island { middle } }
                }
            }
            .frame(maxWidth: size.width * 0.94)
        }
    }

    private func island<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3.6 * unit, style: .continuous)
        return HStack(spacing: 2 * unit, content: content)
            .padding(1.25 * unit)
            .background(shape.fill(Color(hex: 0x0E121A).opacity(0.55)))
            .overlay(shape.strokeBorder(edge).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.28), radius: 2.5 * unit, y: unit)
            .fixedSize()
    }

    private var divider: some View { Rectangle().fill(edge).frame(width: 1, height: 5 * unit) }

    private func skip(hint: Bool) -> some View {
        // An upright screen has less room beside the lengths.
        HoldButton(hold: hold, ink: .white, scale: foot, width: upright ? 132 : 164, corner: 12.5, hint: hint ? "Esc" : nil)
    }

    private func length(labelled: Bool) -> some View {
        BreakLength(model: model, ink: .white, scale: foot, labelled: labelled, action: actions.length)
    }

    private var middleShown: Bool { model.canUndoBreak || model.canSnooze }

    /// An early break can be undone for a moment. A break that came by itself can be moved.
    @ViewBuilder private var middle: some View {
        if model.canUndoBreak {
            let shape = RoundedRectangle(cornerRadius: 12.5 * foot, style: .continuous)
            Button(action: actions.undo) {
                HStack(spacing: 7 * foot) {
                    Text("Undo break").font(.system(size: 14 * foot, weight: .semibold))
                    KeyHint(key: "⌘Z", scale: foot)
                }
                .padding(.horizontal, 15 * foot).frame(height: 38 * foot)
                .background(shape.fill(.white.opacity(0.08))).overlay(shape.strokeBorder(edge))
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Undo break")
            .help("Go back to the countdown from before (⌘Z)")
        } else {
            HStack(spacing: 7 * foot) {
                SnoozeLabel(hold: hold, color: .white.opacity(strong ? 1 : 0.62), size: 12.5 * foot, holding: Color(hex: 0xFFA082)).padding(.leading, 8 * foot)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch look {
            case .black: Color.black
            case .dim: Color.black.opacity(0.72)
            // The same sky as the break.
            default: Dusk(tone: model.tone).animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.6), value: model.tone)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
