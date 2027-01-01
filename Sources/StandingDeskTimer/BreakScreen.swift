import SwiftUI

/// The break, on every screen: one cue, one time, and the buttons at the foot.
struct BreakScreen: View {
    @ObservedObject var model: CardModel
    @ObservedObject var hold: BreakHold
    let size: CGSize
    let actions: CardActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The design was drawn on 1120 × 469 (wide) and 540 × 960 (upright) points.
    private var drawn: CGFloat { min(size.width / 540, size.height / 469) }
    /// The words grow with the screen. The buttons grow less: you see them from the desk.
    private var words: CGFloat { max(0.8, drawn * 0.95) }
    private var foot: CGFloat { max(1, drawn * 0.74) }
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
                buttons.frame(height: 38 * foot).padding(.bottom, 34 * words)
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

    /// Only what you chose yourself: the posture after this break and the one thing for today.
    @ViewBuilder private var notes: some View {
        let thing = model.thing.current
        if (model.pendingPosture != nil && !complete) || thing != nil {
            VStack(spacing: 10 * foot) {
                if let pending = model.pendingPosture, !complete {
                    NextPosture(target: pending, skipped: model.skipNextSwitch, ink: .white, scale: foot * 1.15, onToggle: actions.toggleSkip)
                }
                if let thing {
                    Text("Then: " + thing).font(.system(size: 16 * foot, weight: .medium)).opacity(0.78)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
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
            HStack(spacing: 10 * foot) {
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
                }
                BreakLength(model: model, ink: .white, scale: foot, action: actions.length)
            }
        }
    }
}
