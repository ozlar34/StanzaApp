import SwiftUI

/// The break, on the screen you used last: one cue, one time, and the buttons at the foot.
struct BreakScreen: View {
    @ObservedObject var model: CardModel
    @ObservedObject var hold: BreakHold
    let size: CGSize
    let actions: CardActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The design was drawn on 1120 × 469 (wide) and 540 × 960 (upright) points.
    private var drawn: CGFloat { min(size.width / 540, size.height / 469) }
    /// Everything grows with the screen. On a small one the buttons stay large enough to hold.
    private var words: CGFloat { max(0.8, drawn) }
    private var foot: CGFloat { max(1, drawn * 0.94) }
    private var complete: Bool { model.seconds <= 0 }

    private var title: String {
        guard complete else { return model.cue.title }
        switch model.nextPostureChange {
        case .standing: return "Stand up next"
        case .sitting: return "Sit down next"
        case nil: return "Break complete"
        }
    }
    private var line: String { complete ? "Type or move the mouse to start" : model.cue.line }

    var body: some View {
        ZStack {
            Glow(shade: 520 * drawn)
            VStack(spacing: 0) {
                clock.padding(.top, 26 * words)
                Spacer(minLength: 8)
                message
                Spacer(minLength: 8)
                buttons.frame(minHeight: 38 * foot).padding(.bottom, 34 * words)
            }
            .padding(.horizontal, 24)
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var clock: some View {
        HStack(spacing: 5 * words) {
            Image(systemName: "clock").font(.system(size: 12 * words, weight: .medium))
            Text(model.wallClock).font(.system(size: 14 * words, weight: .medium)).monospacedDigit()
        }
        .opacity(0.7)
        .accessibilityElement(children: .combine)
    }

    private var message: some View {
        VStack(spacing: 0) {
            if model.isLongBreak && !complete {
                HStack(spacing: 6 * words) {
                    TomatoMark(size: 15 * words)
                    Text("Long break").font(.system(size: 15 * words, weight: .semibold))
                }
                .opacity(0.9).padding(.bottom, 10 * words)
            }
            ZStack {
                VStack(spacing: 8 * words) {
                    Text(title).font(.system(size: 56 * words, weight: .bold)).tracking(-1.4 * words)
                        .accessibilityAddTraits(.isHeader)
                    Text(line).font(.system(size: 18 * words, weight: .medium)).foregroundStyle(Color(hex: 0xCCD6FF))
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .id(title)
                .transition(change)
            }
            .animation(.default, value: title)
            Capsule().fill(.white.opacity(0.28)).frame(width: 72 * words, height: 1.5 * words).padding(.vertical, 24 * words)
            Group {
                if complete {
                    Image(systemName: "checkmark").font(.system(size: 36 * words, weight: .semibold))
                        .accessibilityLabel("The break is over")
                } else {
                    Text(TimerEngine.short(model.seconds)).font(.system(size: 42 * words, weight: .semibold)).monospacedDigit()
                        .accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                }
            }
            .foregroundStyle(Theme.glowText)
            .frame(height: 50 * words)
            notes
        }
    }

    /// The posture after this break, when it changes.
    @ViewBuilder private var notes: some View {
        if let pending = model.pendingPosture, !complete {
            NextPosture(target: pending, skipped: model.skipNextSwitch, ink: .white, scale: foot * 0.9, onToggle: actions.toggleSkip)
                .padding(.top, 22 * words)
        }
    }

    /// The old words leave before the new ones come.
    private var change: AnyTransition {
        let half = reduceMotion ? 0.15 : 0.5
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: half).delay(half)),
                           removal: .opacity.animation(.easeIn(duration: half)))
    }

    @ViewBuilder private var buttons: some View {
        if !complete {
            // An upright screen has no room for all of them beside each other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10 * foot) { leaving; length }
                VStack(spacing: 12 * foot) {
                    HStack(spacing: 10 * foot) { leaving }
                    length
                }
            }
        }
    }

    private var length: some View {
        BreakLength(model: model, ink: .white, scale: foot, action: actions.length)
    }

    @ViewBuilder private var leaving: some View {
        HoldButton(hold: hold, ink: .white, scale: foot)
        if model.canUndoBreak {
            Button(action: actions.undo) {
                Text("Undo break").font(.system(size: 14 * foot, weight: .semibold))
                    .padding(.horizontal, 18 * foot).frame(height: 38 * foot)
                    .background(Capsule().fill(.white.opacity(0.08)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Go back to the countdown from before (⌘Z)")
        } else if model.canSnooze {
            HStack(spacing: 6 * foot) {
                SnoozeLabel(hold: hold, color: .white.opacity(0.7), size: 12.5 * foot).padding(.leading, 11 * foot)
                ForEach(model.snoozes, id: \.self) {
                    HoldButton(hold: hold, ink: .white, action: .snooze($0), scale: foot, width: 44, height: 30)
                }
            }
            .padding(4 * foot)
            .background(Capsule().fill(.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.8).allowsHitTesting(false))
        }
    }
}

/// What the screens beside the break show. Nothing to read and nothing to press.
enum OtherScreens: String, CaseIterable {
    case gradient, black, dim, same, free

    var name: String {
        switch self {
        case .gradient: return "Gradient"
        case .black: return "Black"
        case .dim: return "Dimmed"
        case .same: return "The break"
        case .free: return "Leave free"
        }
    }
}

struct QuietScreen: View {
    let look: OtherScreens
    let size: CGSize

    var body: some View {
        Group {
            switch look {
            case .black: Color.black
            case .dim: Color.black.opacity(0.72)
            default: Glow(shade: max(size.width, size.height) * 0.5)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
