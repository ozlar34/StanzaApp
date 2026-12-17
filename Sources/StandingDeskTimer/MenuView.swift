import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    static let size = NSSize(width: 316, height: 236)
    private var theme: Theme { .of(scheme) }
    private var away: Bool { engine.activeMode == .away }
    private var paused: Bool { !engine.isRunning }

    var body: some View {
        VStack(spacing: 0) {
            if preferences.welcome {
                VStack(alignment: .leading, spacing: 10) {
                    Text("A little more movement").font(.custom("Georgia", size: 23))
                    Text("After 25 minutes, take a short walk or change position. Five minutes away resets the timer.")
                    if #available(macOS 14.2, *) {
                        Text("Stanza can pause for Teams calls using audio activity, without recording sound.")
                            .foregroundColor(theme.secondary)
                    } else {
                        Text("Use Pause for… in the menu before a meeting.").foregroundColor(theme.secondary)
                    }
                    HStack {
                        Button { preferences.toggleLogin() } label: {
                            Label("Launch at login", systemImage: preferences.login ? "checkmark.square.fill" : "square")
                        }.buttonStyle(.plain)
                        Spacer()
                        Button { preferences.welcome = false } label: {
                            Text("Got it").fontWeight(.semibold).frame(width: 76, height: 32)
                        }.buttonStyle(PanelButton(theme: theme, loud: true))
                            .keyboardShortcut(.defaultAction)
                    }
                }.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).padding(16)
            } else {
                horizon
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.text).background(theme.background)
    }

    /// Sunset scene on top, controls below. The sun sinks as the interval runs
    /// out and sits on the horizon when the break is due; away or paused is twilight.
    private var horizon: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                HorizonScene(progress: away ? 0 : progress, twilight: away || paused,
                             reduceMotion: reduceMotion)
                // A phase change crossfades; a seconds tick stays immediate.
                ZStack(alignment: .topLeading) {
                    headline.id(engine.caption).transition(.opacity)
                }
                .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
                .padding(16)
            }
            .frame(height: Self.size.height - 56).clipped()
            HStack(spacing: 8) {
                if away {
                    Label { Text("Away") } icon: { PostureIcon.away.panelImage }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.standing)
                } else { postureSwitch }
                Spacer(minLength: 0)
                controls
                options
            }
            .padding(.leading, 12).padding(.trailing, 6).frame(height: 56)
        }
    }

    /// 0 = interval just started, 1 = break due.
    private var progress: Double {
        guard engine.intervalSeconds > 0 else { return 1 }
        return min(1, max(0, 1 - Double(engine.currentSeconds) / Double(engine.intervalSeconds)))
    }

    @ViewBuilder private var headline: some View {
        let ink = scheme == .dark ? theme.text : Scenery.of(scheme, twilight: away || paused).foreground
        VStack(alignment: .leading, spacing: 2) {
            if engine.isOvertime {
                // Past zero, words lead: no running "+" number to read as a debt.
                Text(paused ? engine.caption : away ? "Break complete" : "Time to move")
                    .font(.system(size: 32, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                Text((away ? "Finished " : "Due ") + TimerEngine.ago(engine.currentSeconds))
                    .font(.system(size: 13, weight: .medium)).opacity(0.75)
            } else {
                Text(engine.caption.uppercased()).font(.system(size: 10, weight: .semibold)).kerning(0.8)
                    .opacity(0.85)
                Text(engine.formattedTime)
                    .font(.system(size: 46, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityLabel(TimerEngine.spokenTime(engine.currentSeconds))
            }
            if let notice = preferences.notice {
                Button { preferences.notice = nil } label: {
                    HStack(spacing: 4) { Text(notice); Image(systemName: "xmark").imageScale(.small) }.font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(theme.background.opacity(0.7)))
                }.buttonStyle(.plain).foregroundStyle(theme.text).padding(.top, 6).help("Dismiss")
            }
        }
        .foregroundStyle(ink)
        .accessibilityElement(children: .combine)
    }

    private var options: some View {
        Menu {
            if !paused {
                Button("Pause") { engine.pause() }
                Menu("Pause for…") {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button("\(minutes) minutes") { engine.pause(minutes: minutes) }
                    }
                }
            } else { Button("Resume") { engine.start() } }
            Button(away ? "Restart break" : "Restart 25 min") { engine.restartTimer() }
            if engine.reminderVisible || (engine.state == .away && !engine.breakHidden) {
                Button(away ? "Hide break timer" : "Dismiss reminder") { engine.dismiss() }
            }
            Divider()
            if #available(macOS 14.2, *) {
                Toggle("Pause for Teams calls", isOn: $preferences.teams)
            }
            Toggle("Compact corner card", isOn: $preferences.corner)
            Menu("Sound") {
                Picker("Sound", selection: $preferences.sounds) {
                    ForEach(SoundChoice.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.inline)
            }
            Toggle("Launch at login", isOn: Binding(get: { preferences.login }, set: { _ in preferences.toggleLogin() }))
            Toggle("Show panel   ⌃⇧⌘S", isOn: Binding(get: { preferences.shortcut }, set: {
                preferences.shortcut = $0
                preferences.updateShortcut?()
            }))
            Divider()
            Button("Quit Stanza") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Timer options and settings").help("Timer options and settings")
    }

    /// Two icon segments; the current posture is filled with the accent.
    private var postureSwitch: some View {
        HStack(spacing: 0) {
            ForEach(Posture.allCases, id: \.self) { posture in
                let on = engine.posture == posture
                Button { engine.setPosture(posture) } label: {
                    posture.icon.panelImage
                        .foregroundStyle(on ? theme.actionText : theme.secondary)
                        // Recolours with the sliding capsule, not ahead of it.
                        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.75, 0.25, 1, duration: 0.19), value: engine.posture)
                        .frame(width: 34, height: 30)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel(posture.title).accessibilityAddTraits(on ? .isSelected : [])
                .keyboardShortcut(engine.isBreakDue && !on ? KeyboardShortcut("2") : nil)
                .help(engine.isBreakDue && !on ? "\(engine.postureAction) and start 25 minutes (⌘2)" : posture.title)
            }
        }
        // One accent capsule slides between the two icons.
        .background(alignment: .leading) {
            Capsule().fill(theme.action).frame(width: 34, height: 30)
                .offset(x: engine.posture == .standing ? 34 : 0)
                .animation(reduceMotion ? nil : .timingCurve(0.2, 0.75, 0.25, 1, duration: 0.19), value: engine.posture)
        }
        .padding(2).background(Capsule().fill(theme.quietFill))
        .overlay(Capsule().strokeBorder(theme.secondary.opacity(contrast == .increased ? 1 : 0)))
    }

    @ViewBuilder private var controls: some View {
        if paused {
            pill(engine.pauseReason == .meeting ? "Resume now" : "Resume", loud: true) { engine.start() }
        } else {
            if engine.isBreakDue {
                pill("5 min", loud: false) { engine.snooze() }.keyboardShortcut("5").help("Remind in 5 min (⌘5)")
            } else {
                Button { engine.pause() } label: {
                    Image(systemName: "pause.fill").font(.system(size: 11)).frame(width: 32, height: 32)
                }.buttonStyle(PanelButton(theme: theme, loud: false)).accessibilityLabel("Pause").help("Pause")
            }
            if away {
                pill("Back to desk", loud: engine.isOvertime) { engine.backToDesk() }.keyboardShortcut("1")
            } else {
                pill("Break", loud: engine.isBreakDue) { engine.takeBreak() }
                    .keyboardShortcut("1").help("Start a 5-minute break (⌘1)")
            }
        }
    }

    private func pill(_ title: String, loud: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 32)
        }.buttonStyle(PanelButton(theme: theme, loud: loud))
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

/// The break card's landscape at panel size: sky, sun (or moon at twilight), three ridges.
private struct HorizonScene: View {
    /// 0 = sun high, 1 = sun on the horizon.
    let progress: Double
    let twilight: Bool
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            ZStack {
                landscape(g.size, night: true)
                if !twilight {
                    // On top while it fades out, or the night layer hides the fade.
                    landscape(g.size, night: false).transition(.opacity).zIndex(1)
                }
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.32), value: twilight)
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    /// Last Light: when the sun reaches the ridge, a line of sunlight spreads
    /// along the far hill's own contour. The sun follows the 1 Hz heartbeat
    /// without interpolation; only the jump to a fresh interval animates.
    private func landscape(_ size: CGSize, night: Bool) -> some View {
        let s = Scenery.of(scheme, twilight: night)
        let due = !night && progress >= 1
        let t: CGFloat = night ? 0 : (reduceMotion && !due ? 0.35 : CGFloat(progress))
        let far = ridge(size, 0.72, 8, 0.6)
        let soft = Animation.timingCurve(0.2, 0.75, 0.25, 1, duration: 0.34)

        return ZStack {
            LinearGradient(colors: [s.sky, s.horizon], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(LinearGradient(colors: [s.sunTop, s.sunBottom], startPoint: .top, endPoint: .bottom))
                .frame(width: 44, height: 44)
                .shadow(color: s.sunBottom.opacity(0.7), radius: 14)
                .position(x: size.width * 0.76, y: 34 + (size.height * 0.66 - 34) * t)
                // Only the jump to a fresh interval animates, not the last tick into zero.
                .animation(reduceMotion || due ? nil : soft, value: due)
            land(far, size).fill(s.far)
            if !night {
                far.trim(from: due ? 0.58 : 0.76, to: due ? 0.94 : 0.76)
                    .stroke(s.sunTop.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .opacity(due ? 1 : 0)
                    .animation(reduceMotion ? nil : .timingCurve(0.2, 0.75, 0.25, 1, duration: due ? 0.42 : 0.16),
                               value: due)
            }
            land(ridge(size, 0.82, 10, 2.4), size).fill(s.middle)
            land(ridge(size, 0.93, 7, 4.1), size).fill(s.near)
        }
    }

    private func ridge(_ size: CGSize, _ base: CGFloat, _ amplitude: CGFloat, _ phase: CGFloat) -> Path {
        var p = Path()
        for x in stride(from: CGFloat.zero, through: size.width, by: 4) {
            let point = CGPoint(x: x, y: size.height * base - amplitude * sin(x / size.width * 2 * .pi + phase))
            if x == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        return p
    }

    private func land(_ edge: Path, _ size: CGSize) -> Path {
        var p = edge
        p.addLine(to: CGPoint(x: size.width, y: size.height))
        p.addLine(to: CGPoint(x: 0, y: size.height))
        p.closeSubpath()
        return p
    }
}
