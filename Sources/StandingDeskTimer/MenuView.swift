import SwiftUI
import AppKit

/// The menu bar panel: where you are, the clock, what to do next.
struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = NSSize(width: 280, height: 204)
    private static let round = RoundedRectangle(cornerRadius: 9, style: .continuous)

    private var theme: Theme { .of(scheme) }
    private var paused: Bool { engine.state == .paused }
    private var away: Bool { engine.activeMode == .away }

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: 0)
            Text(caption)
                .font(.system(size: 13))
                .foregroundColor(theme.secondary)
            Text(engine.formattedTime)
                .font(.system(size: 44, weight: engine.isBreakDue ? .semibold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(engine.isBreakDue ? theme.standing : theme.text)
                .lineLimit(1)
            Spacer(minLength: 0)
            controls
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(theme.background)
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.posture)
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.3), value: engine.state)
    }

    // MARK: - Parts

    private var header: some View {
        HStack(spacing: 8) {
            if away {
                Label("Away", systemImage: "figure.walk")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.standing)
                    .padding(.leading, 4)
                Spacer()
            } else {
                postureSwitch
            }
            Menu {
                Button("Restart timer") { engine.restartTimer() }
                Button(paused ? "Resume" : "Pause") { engine.toggleRunning() }
                Divider()
                Button("Quit Stanza") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(theme.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Restart, pause, quit")
        }
        .frame(height: 32)
    }

    private var postureSwitch: some View {
        HStack(spacing: 2) {
            ForEach(Posture.allCases, id: \.self) { posture in
                let on = engine.posture == posture
                Button { engine.setPosture(posture) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: posture.symbol)
                        Text(posture.title)
                    }
                    .font(.system(size: 12, weight: on ? .semibold : .regular))
                    .foregroundColor(on ? theme.accent(posture) : theme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(on ? theme.selected : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Self.round.fill(theme.quietFill))
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 8) {
            if paused {
                button("Resume", loud: true) { engine.start() }
            } else if away {
                if !engine.isOvertime { pauseButton }
                button("Back to desk", loud: engine.isOvertime) { engine.backToDesk() }
            } else if engine.isBreakDue {
                button("Take a break", loud: true) { engine.takeBreak() }
                button("+5 min", width: 76) { engine.snooze() }
                    .accessibilityLabel("Remind in 5 minutes")
                    .help("Remind in 5 minutes")
            } else {
                pauseButton
                button("Take a break") { engine.takeBreak() }
            }
        }
    }

    private var pauseButton: some View {
        Button { engine.pause() } label: {
            Image(systemName: "pause.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(theme.text)
                .frame(width: 44, height: 36)
                .background(Self.round.fill(theme.quietFill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pause")
        .help("Pause")
    }

    /// Filled only when it is the thing to do now.
    private func button(_ title: String, loud: Bool = false, width: CGFloat? = nil,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(loud ? theme.actionText : theme.text)
                .frame(maxWidth: width ?? .infinity, minHeight: 36)
                .background(Self.round.fill(loud ? theme.action : theme.quietFill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Says what the clock under it counts.
    private var caption: String {
        if paused { return "Paused" }
        if away {
            if engine.currentSeconds > 0 { return "Break left" }
            return engine.currentSeconds == 0 ? "Break complete" : "Extra break time"
        }
        return engine.isOvertime ? "Break due" : "Break in"
    }
}

extension Posture {
    var symbol: String {
        switch self {
        case .sitting:
            let name = "figure.seated.side"
            return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "chair.fill"
        case .standing:
            return "figure.stand"
        }
    }
}
