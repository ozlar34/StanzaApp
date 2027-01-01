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

/// The small card: the warning before a break, the new position after one, and the break
/// itself when you chose the corner. The words are above, and a tray with the buttons below.
struct CardView: View {
    @ObservedObject var model: CardModel
    @ObservedObject var hold: BreakHold
    let actions: CardActions
    static let width: CGFloat = 404
    static let cornerWidth: CGFloat = 316
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var theme: Theme { .of(scheme) }
    private var compact: Bool { model.compact }
    private var side: CGFloat { compact ? 13 : 15 }
    private var tile: CGFloat { compact ? 34 : 38 }

    var body: some View {
        VStack(spacing: 0) {
            switch model.kind {
            case .reminder: reminder
            case .onBreak: rest
            case .posture: position
            }
        }
        .foregroundStyle(theme.ink)
        .frame(width: compact ? Self.cornerWidth : Self.width)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .modifier(Glass(radius: 20, solid: true))
        .contentShape(Rectangle())
        .onHover { model.pointed = $0 }
        .fixedSize()
    }

    // MARK: - The parts

    private func head<Sign: View, Trailing: View>(_ title: String, _ line: String, @ViewBuilder sign: () -> Sign,
                                                 @ViewBuilder trailing: () -> Trailing = { EmptyView() }) -> some View {
        HStack(spacing: compact ? 10 : 12) {
            sign()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: compact ? 14.5 : 15, weight: .semibold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(line).font(.system(size: compact ? 12.5 : 13)).foregroundStyle(theme.muted)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, side).padding(.top, side).padding(.bottom, side - 1)
    }

    private func time(_ seconds: Int) -> some View {
        Text(TimerEngine.short(seconds)).font(.system(size: compact ? 17.5 : 20, weight: .semibold)).monospacedDigit()
            .fixedSize().accessibilityLabel(TimerEngine.spokenTime(seconds))
    }

    /// The line between the words and the tray. It runs out with the time when it has a colour.
    private func seam(_ part: Double = 0, _ colour: LinearGradient = Theme.warm) -> some View {
        Rectangle().fill(theme.rule).frame(height: part > 0 ? 2 : 1)
            .overlay(alignment: .leading) {
                GeometryReader { box in Rectangle().fill(colour).frame(width: box.size.width * min(1, part)) }
            }
    }

    private func tray<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding(.horizontal, side).padding(.top, compact ? 10 : 11).padding(.bottom, side - 2)
            .frame(maxWidth: .infinity)
            .background(theme.tray)
    }

    private func button(_ title: String, main: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(TrayButton(theme: theme, main: main, strong: contrast == .increased))
    }

    private var snoozes: some View {
        HStack(spacing: 8) {
            SnoozeLabel(hold: hold, color: theme.ink.opacity(0.5), size: 11.5, holding: theme.holding)
            Spacer(minLength: 0)
            SnoozePills(hold: hold, minutes: model.snoozes, ink: theme.ink, corner: 9.5)
        }
    }

    // MARK: - The cards

    /// Before the break it counts down. After zero, when the break waits for you, it asks you to move.
    private var reminder: some View {
        let near = model.seconds > 0
        let start = button(near ? "Start now" : "Start break", main: true, action: actions.start)
            .help("Start a \(model.nextBreakMinutes)-minute break. You can then change its length.")
        return Group {
            head(near ? "Break coming up" : "Time to move",
                 near ? TimerEngine.warningLine(minutes: model.nextBreakMinutes, then: model.postureAfterBreak)
                      : TimerEngine.reminderLine(over: -model.seconds, interval: model.total, snoozed: model.snoozed,
                                                 longBreak: model.longBreakNext, brief: compact)) {
                Badge(size: tile)
                    // A soft ring when the break is due.
                    .padding(3).background(RoundedRectangle(cornerRadius: tile * 0.27 + 3, style: .continuous)
                        .fill(Theme.warmColors[1].opacity(near ? 0 : 0.2))).padding(-3)
            } trailing: {
                if near { time(model.seconds) }
                closeButton
            }
            seam(near ? Double(model.seconds) / Double(max(1, model.lead)) : 1, contrast == .increased ? Theme.strong : Theme.warm)
            tray {
                if compact {
                    start.frame(maxWidth: .infinity)
                    snoozes
                } else {
                    HStack(spacing: 10) {
                        start.frame(width: 106)
                        snoozes
                    }
                }
            }
        }
    }

    /// The first mouse move clears the break screen, so the new position needs its own card.
    private var position: some View {
        let target = model.posture
        return Group {
            head(target == .standing ? "Now stand up" : "Now sit down", TimerEngine.until("Until your break", model.until, "at")) {
                target.icon.image(side: tile * 0.55).foregroundStyle(theme.figure).frame(width: tile, height: tile)
                    .background(RoundedRectangle(cornerRadius: tile * 0.27, style: .continuous).fill(theme.figure.opacity(0.14)))
            }
            seam()
            tray {
                HStack(spacing: 8) {
                    button("Done", main: true, action: actions.closePosture)
                    button("Stay \(target.opposite.title.lowercased())", action: actions.keepPosture)
                        .help("Change after the next break instead")
                }
            }
        }
    }

    /// Small, so it never has the long cue beside the time.
    private var rest: some View {
        let complete = model.seconds <= 0
        let ring = theme.ring(onBreak: true, strong: contrast == .increased)
        return Group {
            head(complete ? model.nextPostureChange.map { $0 == .standing ? "Stand up next" : "Sit down next" } ?? "Break complete" : model.cue.title,
                 complete ? "Type or move the mouse to start" : model.isLongBreak ? "Long break" : TimerEngine.until("Break", model.until)) {
                Group {
                    if complete { Image(systemName: "checkmark").font(.system(size: tile * 0.42, weight: .bold)) }
                    else { PostureIcon.away.image(side: tile * 0.55) }
                }
                .foregroundStyle(theme.figure).frame(width: tile, height: tile)
                .background(RoundedRectangle(cornerRadius: tile * 0.27, style: .continuous).fill(theme.figure.opacity(0.14)))
                .accessibilityHidden(true)
            } trailing: {
                if !complete { time(model.seconds) }
            }
            if !complete {
                seam(Double(model.seconds) / Double(max(1, model.total)), ring)
                tray {
                    if let pending = model.pendingPosture {
                        NextPosture(target: pending, skipped: model.skipNextSwitch, ink: theme.ink, scale: 0.95, accent: theme.figure, onToggle: actions.toggleSkip)
                    }
                    if model.canUndoBreak {
                        button("Undo break", action: actions.undo).help("Go back to the countdown from before")
                    } else if model.canSnooze {
                        snoozes
                    }
                    HStack(spacing: 8) {
                        HoldButton(hold: hold, ink: theme.ink, width: nil, height: 34, corner: 10)
                        BreakLength(model: model, ink: theme.ink, scale: 0.9, labelled: false, action: actions.length)
                    }
                }
            }
        }
    }

    private var closeButton: some View {
        Button(action: actions.close) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(theme.muted)
                .frame(width: 22, height: 22)
                .background(Circle().fill(theme.quiet))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Quiet until the pointer is on the card.
        .opacity(model.pointed ? 1 : 0.6)
        .animation(.easeOut(duration: 0.15), value: model.pointed)
        .accessibilityLabel("Hide card")
        .help(model.seconds > 0 && model.autoBreak ? "Hide the card. The break still starts." : "Hide the card. The timer runs on.")
    }
}

/// A button in the tray of a card: orange for the main one, a light key for the other.
private struct TrayButton: ButtonStyle {
    let theme: Theme
    let main: Bool
    let strong: Bool
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .font(.system(size: 13.5, weight: main ? .semibold : .medium)).lineLimit(1)
            .foregroundStyle(main ? .white : theme.ink)
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(main ? AnyShapeStyle(strong ? Theme.strong : Theme.warm) : AnyShapeStyle(theme.key), in: shape)
            .overlay(shape.fill((main ? Color.white : theme.ink).opacity(configuration.isPressed ? 0.16 : hovered ? 0.08 : 0)))
            .overlay(shape.strokeBorder(strong ? theme.ink : main ? .white.opacity(0.18) : theme.keyEdge, lineWidth: strong ? 1 : 0.5))
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}
