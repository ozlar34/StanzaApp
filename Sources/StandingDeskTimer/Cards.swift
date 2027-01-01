import SwiftUI

/// What the buttons on the cards and the break screen do.
struct CardActions {
    var start: () -> Void = {}
    var length: (_ minutes: Int) -> Void = { _ in }
    var close: () -> Void = {}
    var undo: () -> Void = {}
    var toggleSkip: () -> Void = {}
    /// The card after a change of position.
    var keepPosture: () -> Void = {}
    var closePosture: () -> Void = {}
}

/// The small glass card: the warning before a break, the new position after one, and
/// the break itself when you chose the corner.
struct CardView: View {
    @ObservedObject var model: CardModel
    @ObservedObject var hold: BreakHold
    let actions: CardActions
    static let width: CGFloat = 404
    static let cornerWidth: CGFloat = 316
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { .of(scheme) }
    private var compact: Bool { model.compact }

    var body: some View {
        Group {
            switch model.kind {
            case .reminder: reminder
            case .onBreak: rest
            case .posture: position
            }
        }
        .foregroundStyle(theme.ink)
        .padding(15)
        .frame(width: compact ? Self.cornerWidth : Self.width)
        .overlay(alignment: .topTrailing) { if model.kind == .reminder { closeButton } }
        .modifier(Glass())
        .contentShape(Rectangle())
        .onHover { model.pointed = $0 }
        .fixedSize()
    }

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: compact ? 16 : 17, weight: .semibold)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Text(line).font(.system(size: compact ? 13 : 14)).foregroundStyle(theme.ink.opacity(0.78))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Before the break it counts down. After zero, when the break waits for you, it asks you to move.
    private var reminder: some View {
        let near = model.seconds > 0
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                Badge()
                if near {
                    heading("Break coming up", TimerEngine.warningLine(minutes: model.nextBreakMinutes, then: model.postureAfterBreak))
                    Spacer(minLength: 0)
                    Text(TimerEngine.short(model.seconds)).font(.system(size: compact ? 20 : 24, weight: .semibold)).monospacedDigit()
                        .fixedSize().padding(.trailing, 20).accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                } else {
                    heading("Time to move", TimerEngine.reminderLine(over: -model.seconds, interval: model.total,
                                                                     snoozed: model.snoozed, longBreak: model.longBreakNext, brief: compact))
                    Spacer(minLength: 0)
                }
            }
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    start(near)
                    HStack(spacing: 10) { snoozes }
                }
            } else {
                HStack(spacing: 10) {
                    start(near).frame(width: 112)
                    snoozes
                }
            }
        }
    }

    private func start(_ near: Bool) -> some View {
        Button(near ? "Start now" : "Start break", action: actions.start)
            .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true, height: 34))
            .help("Start a \(model.nextBreakMinutes)-minute break. You can then change its length.")
    }

    @ViewBuilder private var snoozes: some View {
        SnoozeLabel(hold: hold, color: theme.muted)
        SnoozePills(hold: hold, minutes: model.snoozes, ink: theme.ink)
    }

    /// The first mouse move clears the break screen, so the new position needs its own card.
    private var position: some View {
        let target = model.posture
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                target.icon.image(side: 24).frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.quiet))
                heading(target == .standing ? "Now stand up" : "Now sit down", TimerEngine.until("Until your break", model.until, "at"))
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button("Done", action: actions.closePosture)
                    .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true, height: 34))
                Button("Stay \(target.opposite.title.lowercased())", action: actions.keepPosture)
                    .buttonStyle(CalmButton(theme: theme, wide: true, height: 34))
                    .help("Change after the next break instead")
            }
        }
    }

    /// Small, so it never has the long cue beside the time.
    private var rest: some View {
        let complete = model.seconds <= 0
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 13) {
                SmallRing(fraction: complete ? 1 : Double(model.seconds) / Double(max(1, model.total)), done: complete, theme: theme)
                if complete {
                    heading(model.nextPostureChange.map { $0 == .standing ? "Stand up next" : "Sit down next" } ?? "Break complete",
                            "Type or move the mouse to start")
                    Spacer(minLength: 0)
                } else {
                    heading(model.cue.title, model.isLongBreak ? "Long break" : TimerEngine.until("Break", model.until))
                    Spacer(minLength: 0)
                    Text(TimerEngine.short(model.seconds)).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                        .fixedSize().accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                }
            }
            if let pending = model.pendingPosture, !complete {
                NextPosture(target: pending, skipped: model.skipNextSwitch, ink: theme.ink, scale: 0.95, onToggle: actions.toggleSkip)
            }
            if !complete {
                if model.canUndoBreak {
                    Button("Undo break", action: actions.undo)
                        .buttonStyle(CalmButton(theme: theme, wide: true, height: 34))
                        .help("Go back to the countdown from before")
                } else if model.canSnooze {
                    HStack(spacing: 10) { snoozes }
                }
                HStack(spacing: 8) {
                    HoldButton(hold: hold, ink: theme.ink, width: nil, height: 38)
                    BreakLength(model: model, ink: theme.ink, action: actions.length)
                }
            }
        }
    }

    private var closeButton: some View {
        Button(action: actions.close) {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(theme.ink.opacity(0.8))
                .frame(width: 20, height: 20)
                .background(Circle().fill(theme.quiet))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(10)
        // Like a notification: only there when the pointer is on the card.
        .opacity(model.pointed ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: model.pointed)
        .accessibilityLabel("Hide card")
        .help(model.seconds > 0 && model.autoBreak ? "Hide the card. The break still starts." : "Hide the card. The timer runs on.")
    }
}

/// The ring of the corner card, as large as the badge.
private struct SmallRing: View {
    let fraction: Double
    let done: Bool
    let theme: Theme
    @Environment(\.colorSchemeContrast) private var contrast
    private var colour: LinearGradient { theme.ring(onBreak: true, strong: contrast == .increased) }

    var body: some View {
        ZStack {
            Circle().stroke(theme.track, lineWidth: 4)
            Circle().trim(from: 0, to: fraction).stroke(colour, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if done { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(colour) }
            else { PostureIcon.away.image(side: 19).opacity(0.8) }
        }
        .frame(width: 38, height: 38).padding(2)
        .accessibilityHidden(true)
    }
}
