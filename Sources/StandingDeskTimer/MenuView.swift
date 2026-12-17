import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Keep the full composition of the reminder at 80% of its size.
    static let size = NSSize(width: BreakAlertController.cardSize.width * 0.8,
                             height: (BreakAlertController.cardSize.height * 0.8).rounded())
    static let cornerRadius: CGFloat = 18
    private var theme: Theme { .of(scheme) }
    private var away: Bool { engine.activeMode == .away }
    private var paused: Bool { !engine.isRunning }

    private var canSnooze: Bool { engine.isBreakDue && !engine.reminderDismissed }
    private var pickingSnooze: Bool { preferences.page == .snooze && canSnooze }
    private var cardVisible: Bool { engine.reminderVisible || (engine.state == .away && !engine.breakHidden) }
    private var corner: Binding<Bool> {
        Binding(get: { preferences.corner },
                set: { preferences.chooseCorner($0, cardVisible: cardVisible) })
    }

    var body: some View {
        VStack(spacing: 0) {
            if preferences.page == .preview {
                CornerPreview(enabled: corner) { preferences.page = .timer }
            } else if preferences.welcome {
                welcome
            } else {
                meadow
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.text).background(theme.background)
        .onChange(of: canSnooze) { available in
            if !available && preferences.page == .snooze { preferences.page = .timer }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("A little more movement").font(.system(size: 22, weight: .semibold, design: .rounded))
            Text("Every 25 minutes, take a five-minute break or change position. Need more time? Choose Snooze.")
                .fixedSize(horizontal: false, vertical: true)
            if let notice = preferences.notice {
                noticeBar(notice)
            } else if #available(macOS 14.2, *) {
                Text("Stanza can pause for Teams calls without recording audio.")
                    .foregroundStyle(theme.secondary)
            } else {
                Text("Choose Pause for… before a meeting.").foregroundStyle(theme.secondary)
            }
            HStack(spacing: 12) {
                Toggle("Launch at login", isOn: login).toggleStyle(.checkbox)
                Spacer(minLength: 0)
                Button { preferences.page = .preview } label: { Text("Preview corner card").underline() }
                    .buttonStyle(.plain)
                Button { preferences.welcome = false } label: {
                    Text("Got it").fontWeight(.medium).frame(width: 65, height: 32)
                }.buttonStyle(PanelButton(theme: theme, loud: true)).keyboardShortcut(.defaultAction)
            }
        }.font(.system(size: 13)).padding(.horizontal, 18)
    }

    private var login: Binding<Bool> {
        Binding(get: { preferences.login }, set: { _ in preferences.toggleLogin() })
    }

    private func noticeBar(_ notice: Preferences.Notice) -> some View {
        HStack(spacing: 8) {
            switch notice {
            case .message(let text):
                Text(text)
            case .login:
                Text("Login needs approval.")
                Button("Open Login Items", action: preferences.openLoginItems)
                    .buttonStyle(.plain).fontWeight(.semibold).underline()
            }
            Spacer(minLength: 0)
            Button { preferences.notice = nil } label: {
                Image(systemName: "xmark").frame(width: 26, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Dismiss notice").help("Dismiss notice")
        }
        .font(.system(size: 12)).foregroundStyle(theme.text)
        .padding(.leading, 12).padding(.trailing, 3)
        .background(Capsule().fill(theme.quietFill))
    }

    private var meadow: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Crossfade phase changes without animating each tick.
            ZStack(alignment: .topLeading) {
                headline.id(engine.caption).transition(.opacity)
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
            .padding(.leading, 9).padding(.top, preferences.notice == nil ? 7 : 0)
            Spacer(minLength: 0)
            if let notice = preferences.notice { noticeBar(notice).padding(.bottom, 6) }
            toolbar
                .frame(height: 36)
                .padding(7)
                .background(GlassSurface())
        }
        .padding(12)
        .foregroundStyle(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(MeadowBackground(complete: paused || (away && engine.isOvertime)))
        .overlay(alignment: .topTrailing) { options }
        .clipped()
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(engine.caption)
                .font(.system(size: paused ? 24 : 28, weight: .semibold, design: .rounded))
                .tracking(-0.35).lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            if engine.isOvertime {
                Text(pickingSnooze ? "Remind me again in…" :
                     engine.reminderDismissed ? "No more prompts this interval." :
                     (away ? "Finished " : "Due ") + TimerEngine.ago(engine.currentSeconds))
                    .font(.system(size: 14, weight: .regular))
            } else {
                Text(engine.formattedTime)
                    .font(.system(size: preferences.notice == nil ? 36 : 30, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel(TimerEngine.spokenTime(engine.currentSeconds))
            }
        }
        .shadow(color: Color(hex: 0x002F37).opacity(0.6), radius: 4, y: 1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var toolbar: some View {
        if canSnooze {
            ReminderActions(open: Binding(get: { pickingSnooze }, set: { preferences.page = $0 ? .snooze : .timer }),
                            menu: true, onSnooze: { engine.snooze(minutes: $0) }) {
                HStack(spacing: 0) { primaryAction; postureAction }
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.22), value: pickingSnooze)
        } else {
            HStack(spacing: 0) {
                primaryAction
                if engine.reminderDismissed {
                    Button("Remind in 5 min") { engine.snooze() }
                        .buttonStyle(GlassButton(.secondary, menu: true))
                        .help("Snooze for 5 minutes (⌘5)")
                    Button("Restart 25 min", action: engine.restartTimer)
                        .buttonStyle(GlassButton(.secondary, menu: true))
                } else {
                    if !away { postureAction }
                    if engine.canUndoBreak {
                        Button("Undo break", action: engine.undoBreak)
                            .buttonStyle(GlassButton(.secondary, menu: true))
                            .help("Restore the previous desk countdown (⌘Z)")
                    }
                    if !paused {
                        if !away { Rectangle().fill(.white.opacity(0.32)).frame(width: 1, height: 20) }
                        Button { engine.pause() } label: {
                            Label("Pause", systemImage: "pause.fill")
                        }.buttonStyle(GlassButton(.secondary, menu: true))
                            .help("Pause (⌘P)").frame(width: away ? nil : 100).padding(.leading, 4)
                    }
                }
            }
        }
    }

    private var options: some View {
        Menu {
            ForEach(PanelCommand.available(for: engine)) { command in
                Button(command.title, action: command.perform)
                    .keyboardShortcut(KeyEquivalent(Character(command.key)))
            }
            if !paused {
                Menu("Pause for…") {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button("\(minutes) minutes") { engine.pause(minutes: minutes) }
                    }
                }
            }
            Button(away ? "Restart break" : "Restart 25 min") { engine.restartTimer() }
            Divider()
            Menu("Reminder style") {
                Picker("Style", selection: corner) {
                    Text("Full meadow").tag(false)
                    Text("Compact corner card").tag(true)
                }.labelsHidden().pickerStyle(.inline)
                Button("Preview corner card…") { preferences.page = .preview }
            }
            if #available(macOS 14.2, *) {
                Toggle("Pause for Teams calls", isOn: $preferences.teams)
            }
            Menu("Sound") {
                Picker("Sound", selection: $preferences.sounds) {
                    ForEach(SoundChoice.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.inline)
            }
            Toggle("Launch at login", isOn: login)
            Toggle("Enable panel shortcut    ⌃⇧⌘S", isOn: Binding(get: { preferences.shortcut }, set: {
                preferences.shortcut = $0
                preferences.updateShortcut?()
            }))
            Divider()
            Button("Quit Stanza") { NSApplication.shared.terminate(nil) }
        } label: {
            // Keep the native menu's label insets out of the dot alignment.
            Text(verbatim: " ")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
        .environment(\.colorScheme, .dark)
        .frame(width: 26, height: 26)
        .background(Circle().fill(Color(hex: 0x122E2B).opacity(0.46)))
        .overlay(Circle().strokeBorder(.white.opacity(0.28)).allowsHitTesting(false))
        .overlay {
            HStack(spacing: 2) {
                ForEach(0..<3) { _ in
                    Circle().fill(.white).frame(width: 3, height: 3)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(width: 46, height: 46).contentShape(Rectangle())
        .accessibilityLabel("Timer options and settings").help("Timer options and settings")
    }

    @ViewBuilder private var primaryAction: some View {
        if paused {
            Button { engine.start() } label: {
                Label(engine.pauseReason == .meeting ? "Resume now" : "Resume", systemImage: "play.fill")
            }.buttonStyle(GlassButton(.primary, menu: true))
                .help(engine.pauseReason == .meeting ? "Resume for this call only (⌘1)" : "Resume (⌘1)")
                .accessibilityHint(engine.pauseReason == .meeting ? "Overrides this call only. Future meetings still pause." : "Resumes the countdown")
        } else if away {
            Button("Back to desk") { engine.backToDesk() }
                .buttonStyle(GlassButton(.primary, menu: true)).help("Back to desk (⌘1)")
        } else {
            Button { engine.takeBreak() } label: {
                HStack(spacing: 5) { PostureIcon.away.panelImage; Text("Break") }
            }.buttonStyle(GlassButton(.primary, menu: true))
                .help("Start a 5-minute break (⌘1)")
        }
    }

    private var postureAction: some View {
        Button { engine.setPosture(engine.opposite) } label: {
            HStack(spacing: 5) { engine.opposite.icon.panelImage; Text(engine.postureAction) }
        }
        .buttonStyle(GlassButton(.secondary, menu: true))
        .accessibilityValue(engine.posture.title)
        .accessibilityHint(engine.isBreakDue ? "Starts a new 25-minute interval" : "Keeps the current countdown")
        .help(engine.isBreakDue ? "Starts 25 minutes (⌘2)" : "Currently " + engine.posture.title)
    }
}

/// A noninteractive sample of the actual compact card. No timer changes or dimming.
private struct CornerPreview: View {
    @Binding var enabled: Bool
    let done: () -> Void
    @Environment(\.colorScheme) private var scheme
    private var sample: CardModel {
        let model = CardModel()
        model.compact = true
        return model
    }

    var body: some View {
        HStack(spacing: 14) {
            BreakCardView(model: sample, onBreak: {}, onPosture: {}, onSnooze: { _ in }, onBack: {}, onClose: {})
                .scaleEffect(0.70).frame(width: 241, height: 135)
                .allowsHitTesting(false).accessibilityHidden(true)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 10) {
                Text("Corner card").font(.system(size: 17, weight: .semibold, design: .rounded))
                Text("A still reminder without dimming your screens.").font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Use compact", isOn: $enabled).toggleStyle(.checkbox).font(.system(size: 12))
                Button(action: done) {
                    Text("Done").fontWeight(.medium).frame(width: 106, height: 29)
                }.buttonStyle(PanelButton(theme: .of(scheme), loud: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 18)
    }
}

/// Capsule button: accent-filled when loud, a quiet fill otherwise.
struct PanelButton: ButtonStyle {
    let theme: Theme
    let loud: Bool
    @Environment(\.colorSchemeContrast) var contrast
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(loud ? theme.actionText : theme.text)
            .background(Capsule().fill(loud ? theme.action : theme.quietFill))
            .overlay(Capsule().strokeBorder(theme.secondary.opacity(contrast == .increased ? 1 : hovered ? 0.35 : 0)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule()).onHover { hovered = $0 }
    }
}
